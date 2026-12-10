"""Gas stations managed by the municipal LGU Admin.

An LGU Admin signs up with the municipality they serve, then adds the stations
in that municipality here (``owner_user_id`` on the ``destinations`` row) and
publishes a price for every fuel product each station sells
(``station_fuel_prices``). Stations remain ordinary destination rows, so the
traveler map, the Track fuel corridor and the planner's fuel-stop list pick
them up without a second catalogue.

A new station is approved by its own LGU Admin at the municipal stage but still
needs the final Admin approval, so it stays pending until a super admin accepts
it. Authorization is per row: an LGU Admin can only touch a station whose
``owner_user_id`` matches their own account. The Admin passes every check so
support and moderation still work through the same endpoints.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field, model_validator

from src.database import get_conn
from src.district import ensure_inside
from src.security import require_station_manager
from src.services.destination_view import (
    DESTINATION_COLS,
    destination_dict,
    fetch_destination,
)
from src.station_fuels import STATION_FUEL_TYPES

router = APIRouter(prefix="/stations", tags=["stations"])


class StationBody(BaseModel):
    name: str = Field(min_length=2, max_length=160)
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)

    @model_validator(mode="after")
    def _inside_district(self) -> "StationBody":
        ensure_inside(self.latitude, self.longitude)
        return self

    address: str | None = Field(default=None, max_length=240)
    town: str | None = Field(default=None, max_length=120)
    description: str | None = None
    opening_hours: str | None = Field(default=None, max_length=160)
    closed_days: str | None = Field(default=None, max_length=160)
    website: str | None = Field(default=None, max_length=500)
    phone: str | None = Field(default=None, max_length=80)


class StationPriceItem(BaseModel):
    fuel_type: str
    price_per_liter: float = Field(ge=0)


class StationPricesBody(BaseModel):
    prices: list[StationPriceItem] = Field(default_factory=list)


def _owned_station(cur, station_id: int, user: dict) -> dict:
    """Fetch a station and refuse it unless [user] owns it (Admin exempt)."""
    station = fetch_destination(cur, station_id)
    if station is None or station["category"] != "Gas Station":
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Station not found.")
    if user["role"] != "Admin" and station["owner_user_id"] != user["user_id"]:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "You can only manage stations you own.",
        )
    return station


@router.get("/mine")
def my_stations(
    user: dict = Depends(require_station_manager),
    conn=Depends(get_conn),
) -> list[dict]:
    """Every station added by the signed-in LGU Admin."""
    cur = conn.cursor()
    cur.execute(
        f"""
        SELECT {DESTINATION_COLS}
        FROM destinations
        WHERE owner_user_id = %s AND category = 'Gas Station'
        ORDER BY name
        """,
        (user["user_id"],),
    )
    return [destination_dict(row) for row in cur.fetchall()]


@router.post("", status_code=status.HTTP_201_CREATED)
def create_station(
    body: StationBody,
    user: dict = Depends(require_station_manager),
    conn=Depends(get_conn),
) -> dict:
    """Create a station submitted by the signed-in LGU Admin.

    The LGU stage is already approved because this is the municipal office
    adding its own station. The final Admin approval is still required, so the
    station starts invisible to travelers.
    """
    town = (body.town or "").strip()
    if not town:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Enter the municipality where the station is.",
        )
    is_admin = user["role"] == "Admin"
    cur = conn.cursor()
    cur.execute(
        """
        INSERT INTO destinations
            (name, category, address, latitude, longitude, description,
             town, opening_hours, closed_days, website, phone,
             estimated_visit_minutes, owner_user_id,
             data_source, verification_status, lgu_status)
        VALUES (%s, 'Gas Station', %s, %s, %s, %s, %s, %s, %s, %s, %s,
                10, %s, 'manual', %s, 'approved')
        RETURNING destination_id
        """,
        (
            body.name.strip(), body.address, body.latitude, body.longitude,
            body.description, town, body.opening_hours, body.closed_days,
            body.website, body.phone, user["user_id"],
            "approved" if is_admin else "pending",
        ),
    )
    return fetch_destination(cur, cur.fetchone()[0])


@router.get("/{station_id}")
def get_station(
    station_id: int,
    user: dict = Depends(require_station_manager),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    return _owned_station(cur, station_id, user)


@router.put("/{station_id}")
def update_station(
    station_id: int,
    body: StationBody,
    user: dict = Depends(require_station_manager),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    _owned_station(cur, station_id, user)
    cur.execute(
        """
        UPDATE destinations SET
            name = %s, address = %s, latitude = %s, longitude = %s,
            description = %s, town = %s, opening_hours = %s,
            closed_days = %s, website = %s, phone = %s
        WHERE destination_id = %s
        """,
        (
            body.name.strip(), body.address, body.latitude, body.longitude,
            body.description, body.town, body.opening_hours, body.closed_days,
            body.website, body.phone, station_id,
        ),
    )
    return fetch_destination(cur, station_id)


@router.delete("/{station_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_station(
    station_id: int,
    user: dict = Depends(require_station_manager),
    conn=Depends(get_conn),
) -> None:
    cur = conn.cursor()
    _owned_station(cur, station_id, user)
    cur.execute("DELETE FROM destinations WHERE destination_id = %s", (station_id,))


@router.put("/{station_id}/prices")
def set_station_prices(
    station_id: int,
    body: StationPricesBody,
    user: dict = Depends(require_station_manager),
    conn=Depends(get_conn),
) -> dict:
    """Replace the station's price list with [body.prices].

    Sending an empty list clears it. The legacy single-price column is kept in
    sync (gasoline when present, otherwise the first product) so the map,
    Track corridor and older clients that only read ``fuel_price_php`` still
    show a sensible number.
    """
    cur = conn.cursor()
    _owned_station(cur, station_id, user)

    seen: set[str] = set()
    for item in body.prices:
        if item.fuel_type not in STATION_FUEL_TYPES:
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                f"Unknown fuel type '{item.fuel_type}'. "
                f"Choose from: {', '.join(STATION_FUEL_TYPES)}.",
            )
        if item.fuel_type in seen:
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                f"Duplicate price for '{item.fuel_type}'.",
            )
        seen.add(item.fuel_type)

    cur.execute(
        "DELETE FROM station_fuel_prices WHERE destination_id = %s",
        (station_id,),
    )
    for item in body.prices:
        cur.execute(
            """
            INSERT INTO station_fuel_prices
                (destination_id, fuel_type, price_per_liter)
            VALUES (%s, %s, %s)
            """,
            (station_id, item.fuel_type, item.price_per_liter),
        )

    legacy = next(
        (item for item in body.prices if item.fuel_type == "gasoline"),
        body.prices[0] if body.prices else None,
    )
    cur.execute(
        "UPDATE destinations SET fuel_price_php = %s WHERE destination_id = %s",
        (legacy.price_per_liter if legacy else None, station_id),
    )
    return fetch_destination(cur, station_id)
