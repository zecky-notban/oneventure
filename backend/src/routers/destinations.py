"""Browse/Search/View Destinations for travelers, Manage Destinations for Admin.

``GET /places`` keeps the shape the Flutter map already consumes
(``OneVentureApi.places()`` -> ``MapPlace.fromJson``): a JSON list with string
``id``, ``name``/``label``, coordinates, ``kind``, and ``town``.

The same table now also holds OpenStreetMap POIs imported by an Admin. They are
stored with ``verification_status = 'pending'`` and are invisible here until
approved. The discovery/review endpoints live in ``src/routers/osm.py``.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field, model_validator

from src import categories
from src.database import get_conn
from src.district import clamp_bbox, ensure_inside
from src.security import get_current_user, get_optional_user, require_admin
from src.services.destination_view import (
    DESTINATION_COLS as _DESTINATION_COLS,
    destination_dict as _destination_dict,
    fetch_destination as _fetch_destination,
)

router = APIRouter(tags=["destinations"])

CATEGORIES = categories.CATEGORIES


class DestinationBody(BaseModel):
    name: str = Field(min_length=2, max_length=160)
    category: str
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)

    @model_validator(mode="after")
    def _inside_district(self) -> "DestinationBody":
        ensure_inside(self.latitude, self.longitude)
        return self

    address: str | None = Field(default=None, max_length=240)
    description: str | None = None
    town: str | None = Field(default=None, max_length=120)
    rating: float | None = Field(default=None, ge=0, le=5)
    rating_count: int = Field(default=0, ge=0)
    opening_hours: str | None = Field(default=None, max_length=160)
    closed_days: str | None = Field(default=None, max_length=160)
    website: str | None = Field(default=None, max_length=500)
    phone: str | None = Field(default=None, max_length=80)
    # Auto-itinerary estimates. NULL means the recommender uses its labelled
    # category default instead of pretending the stop is free.
    estimated_visit_minutes: int | None = Field(default=None, ge=5, le=1440)
    entrance_fee_php: float | None = Field(default=None, ge=0)
    avg_meal_cost_php: float | None = Field(default=None, ge=0)
    lodging_cost_per_night_php: float | None = Field(default=None, ge=0)
    # Gas stations only: the pump price Track compares along the route. NULL
    # everywhere else; estimates keep using the district fuel_prices table.
    fuel_price_php: float | None = Field(default=None, ge=0)


class RatingBody(BaseModel):
    stars: int = Field(ge=1, le=5)


def _approved_condition() -> str:
    return "verification_status = 'approved'"


def _search_conditions(
    conditions: list[str],
    params: list,
    *,
    search: str | None,
    category: str | None,
    source: str | None,
) -> None:
    if search and search.strip():
        term = f"%{search.strip()}%"
        conditions.append(
            "(name ILIKE %s OR category ILIKE %s OR town ILIKE %s OR address ILIKE %s)"
        )
        params += [term, term, term, term]
    if category:
        conditions.append("category = %s")
        params.append(category)
    if source:
        conditions.append("data_source = %s")
        params.append(source)


def _bbox_conditions(
    conditions: list[str],
    params: list,
    *,
    south: float | None,
    west: float | None,
    north: float | None,
    east: float | None,
) -> None:
    if all(value is None for value in (south, west, north, east)):
        return
    s, w, n, e = clamp_bbox(south, west, north, east)
    conditions.append("latitude BETWEEN %s AND %s")
    params += [s, n]
    conditions.append("longitude BETWEEN %s AND %s")
    params += [w, e]


@router.get("/places")
def places(
    search: str | None = Query(default=None, max_length=120),
    category: str | None = Query(default=None),
    source: str | None = Query(default=None),
    south: float | None = Query(default=None, ge=-90, le=90),
    west: float | None = Query(default=None, ge=-180, le=180),
    north: float | None = Query(default=None, ge=-90, le=90),
    east: float | None = Query(default=None, ge=-180, le=180),
    limit: int = Query(default=300, ge=1, le=1000),
    offset: int = Query(default=0, ge=0),
    conn=Depends(get_conn),
) -> list[dict]:
    """Approved map places — the one endpoint the Flutter app already calls.

    The optional bbox lets the map ask for the area it is looking at instead of
    the whole district. A request without a bbox keeps the old behaviour.
    """
    cur = conn.cursor()
    conditions, params = [_approved_condition()], []
    _search_conditions(
        conditions, params, search=search, category=category, source=source
    )
    _bbox_conditions(
        conditions, params, south=south, west=west, north=north, east=east
    )
    sql = (
        f"SELECT {_DESTINATION_COLS} FROM destinations WHERE "
        + " AND ".join(conditions)
        + " ORDER BY name LIMIT %s OFFSET %s"
    )
    cur.execute(sql, params + [limit, offset])
    return [_destination_dict(row) for row in cur.fetchall()]


@router.get("/destinations")
def list_destinations(
    search: str | None = Query(default=None, max_length=120),
    category: str | None = Query(default=None),
    source: str | None = Query(default=None),
    south: float | None = Query(default=None, ge=-90, le=90),
    west: float | None = Query(default=None, ge=-180, le=180),
    north: float | None = Query(default=None, ge=-90, le=90),
    east: float | None = Query(default=None, ge=-180, le=180),
    limit: int | None = Query(default=None, ge=1, le=500),
    offset: int = Query(default=0, ge=0),
    user: dict | None = Depends(get_optional_user),
    conn=Depends(get_conn),
):
    """Approved destination records, optionally paginated/searched/filtered."""
    cur = conn.cursor()
    conditions, params = [_approved_condition()], []
    _search_conditions(
        conditions, params, search=search, category=category, source=source
    )
    _bbox_conditions(
        conditions, params, south=south, west=west, north=north, east=east
    )
    where = " WHERE " + " AND ".join(conditions)

    # The signed-in traveler's own ratings, if any, for the rows we return.
    my_ratings: dict[int, int] = {}
    if limit is None:
        cur.execute(
            f"SELECT {_DESTINATION_COLS} FROM destinations{where} ORDER BY name",
            params,
        )
        rows = cur.fetchall()
        if user is not None and rows:
            ids = [r[0] for r in rows]
            cur.execute(
                "SELECT destination_id, stars FROM destination_ratings "
                "WHERE user_id = %s AND destination_id = ANY(%s)",
                (user["user_id"], ids),
            )
            for did, stars in cur.fetchall():
                my_ratings[did] = stars
        return [_destination_dict(r, my_ratings.get(r[0])) for r in rows]

    cur.execute(f"SELECT COUNT(*) FROM destinations{where}", params)
    total = cur.fetchone()[0]
    cur.execute(
        f"SELECT {_DESTINATION_COLS} FROM destinations{where} ORDER BY name "
        f"LIMIT %s OFFSET %s",
        params + [limit, offset],
    )
    rows = cur.fetchall()
    if user is not None and rows:
        ids = [r[0] for r in rows]
        cur.execute(
            "SELECT destination_id, stars FROM destination_ratings "
            "WHERE user_id = %s AND destination_id = ANY(%s)",
            (user["user_id"], ids),
        )
        for did, stars in cur.fetchall():
            my_ratings[did] = stars
    items = [_destination_dict(r, my_ratings.get(r[0])) for r in rows]
    next_offset = offset + len(items)
    return {
        "items": items,
        "total": total,
        "has_more": next_offset < total,
        "next_offset": next_offset if next_offset < total else None,
    }


@router.get("/destinations/{destination_id}")
def get_destination(
    destination_id: int,
    user: dict | None = Depends(get_optional_user),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    destination = _fetch_destination(cur, destination_id)
    if destination is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Destination not found.")
    if destination["verification_status"] != "approved" and (
        user is None or user.get("role") != "Admin"
    ):
        # Pending/rejected imports are not part of the traveler-facing catalog.
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Destination not found.")
    if user is not None:
        cur.execute(
            "SELECT stars FROM destination_ratings "
            "WHERE user_id = %s AND destination_id = %s",
            (user["user_id"], destination_id),
        )
        row = cur.fetchone()
        if row is not None:
            destination["my_rating"] = row[0]
    return destination


def _check_category(body: DestinationBody) -> None:
    if body.category not in CATEGORIES:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            f"category must be one of: {', '.join(CATEGORIES)}",
        )


@router.post("/destinations", status_code=status.HTTP_201_CREATED)
def create_destination(
    body: DestinationBody,
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    _check_category(body)
    cur = conn.cursor()
    cur.execute(
        """
        INSERT INTO destinations
            (name, category, address, latitude, longitude, description,
             town, rating, rating_count, opening_hours, closed_days,
             website, phone, estimated_visit_minutes, entrance_fee_php,
             avg_meal_cost_php, lodging_cost_per_night_php, fuel_price_php,
             data_source, verification_status)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s,
                %s, %s, %s, %s, %s, 'manual', 'approved')
        RETURNING destination_id
        """,
        (
            body.name.strip(), body.category, body.address, body.latitude,
            body.longitude, body.description, body.town, body.rating,
            body.rating_count, body.opening_hours, body.closed_days,
            body.website, body.phone, body.estimated_visit_minutes,
            body.entrance_fee_php, body.avg_meal_cost_php,
            body.lodging_cost_per_night_php, body.fuel_price_php,
        ),
    )
    destination_id = cur.fetchone()[0]
    return _fetch_destination(cur, destination_id)


@router.put("/destinations/{destination_id}")
def update_destination(
    destination_id: int,
    body: DestinationBody,
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    _check_category(body)
    cur = conn.cursor()
    if _fetch_destination(cur, destination_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Destination not found.")
    # Review state (the LGU and final-admin decisions) is deliberately not
    # touched here. An Admin editing a place fixes its human-readable fields;
    # the submission is decided through the review endpoints instead.
    cur.execute(
        """
        UPDATE destinations SET
            name = %s, category = %s, address = %s, latitude = %s,
            longitude = %s, description = %s, town = %s, rating = %s,
            rating_count = %s, opening_hours = %s, closed_days = %s,
            website = %s, phone = %s, estimated_visit_minutes = %s,
            entrance_fee_php = %s, avg_meal_cost_php = %s,
            lodging_cost_per_night_php = %s, fuel_price_php = %s
        WHERE destination_id = %s
        """,
        (
            body.name.strip(), body.category, body.address, body.latitude,
            body.longitude, body.description, body.town, body.rating,
            body.rating_count, body.opening_hours, body.closed_days,
            body.website, body.phone, body.estimated_visit_minutes,
            body.entrance_fee_php, body.avg_meal_cost_php,
            body.lodging_cost_per_night_php, body.fuel_price_php,
            destination_id,
        ),
    )
    return _fetch_destination(cur, destination_id)


@router.delete("/destinations/{destination_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_destination(
    destination_id: int,
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> None:
    cur = conn.cursor()
    if _fetch_destination(cur, destination_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Destination not found.")
    cur.execute("DELETE FROM destinations WHERE destination_id = %s", (destination_id,))


@router.post("/destinations/{destination_id}/rating")
def rate_destination(
    destination_id: int,
    body: RatingBody,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    destination = _fetch_destination(cur, destination_id)
    if destination is None or destination["verification_status"] != "approved":
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Destination not found.")
    cur.execute(
        """
        INSERT INTO destination_ratings (user_id, destination_id, stars)
        VALUES (%s, %s, %s)
        ON CONFLICT (user_id, destination_id)
        DO UPDATE SET stars = EXCLUDED.stars, rated_at = now()
        """,
        (user["user_id"], destination_id, body.stars),
    )
    cur.execute(
        "SELECT AVG(stars), COUNT(*) FROM destination_ratings WHERE destination_id = %s",
        (destination_id,),
    )
    avg, count = cur.fetchone()
    new_rating = float(avg) if count and count > 0 else None
    cur.execute(
        "UPDATE destinations SET rating = %s, rating_count = %s WHERE destination_id = %s",
        (new_rating, count, destination_id),
    )
    destination = _fetch_destination(cur, destination_id)
    if destination is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Destination not found.")
    destination["my_rating"] = body.stars
    return destination


@router.delete("/destinations/{destination_id}/rating", status_code=status.HTTP_204_NO_CONTENT)
def clear_destination_rating(
    destination_id: int,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> None:
    cur = conn.cursor()
    if _fetch_destination(cur, destination_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Destination not found.")
    cur.execute(
        "DELETE FROM destination_ratings WHERE user_id = %s AND destination_id = %s",
        (user["user_id"], destination_id),
    )
    cur.execute(
        "SELECT AVG(stars), COUNT(*) FROM destination_ratings WHERE destination_id = %s",
        (destination_id,),
    )
    avg, count = cur.fetchone()
    new_rating = float(avg) if count and count > 0 else None
    cur.execute(
        "UPDATE destinations SET rating = %s, rating_count = %s WHERE destination_id = %s",
        (new_rating, count, destination_id),
    )
