"""Create Trip, View Itinerary, Save and View Trips, and Trip Records
(thesis Table 5). Every trip snapshots the vehicle efficiency and the fuel
price used, so later admin updates never rewrite saved trips.

Fuel is priced the same way the itinerary prices it: at the cheapest station
published on the planned drive, falling back to the district-wide row. The
``fuel_price_id`` column keeps the district row the fallback came from, while
``fuel_price_per_litre`` snapshots the price actually charged."""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field

from src.database import get_conn
from src.services import route_planner
from src.services.fuel_estimation import estimate_fuel
from src.services.fuel_pricing import load_fuel_stations, select_route_price
from src.routers.prediction import _destinations, _vehicle
from src.security import get_current_user, require_admin

router = APIRouter(tags=["trips"])

_STATUSES = ("planned", "completed", "cancelled")


class TripCreate(BaseModel):
    vehicle_id: int
    destination_ids: list[int] = Field(min_length=1)
    name: str | None = Field(default=None, max_length=160)
    status: str = "planned"
    optimize: bool = True
    start_lat: float | None = Field(default=None, ge=-90, le=90)
    start_lon: float | None = Field(default=None, ge=-180, le=180)
    start_name: str | None = Field(default=None, max_length=160)
    # Idempotency key from the app. If a slow network makes the client give up
    # while the server is still writing, the retry must return the SAME trip
    # instead of creating a duplicate.
    client_trip_id: str | None = Field(default=None, max_length=120)


class TripUpdate(BaseModel):
    name: str | None = Field(default=None, max_length=160)
    status: str | None = None
    vehicle_id: int | None = None
    destination_ids: list[int] | None = Field(default=None, min_length=1)
    start_lat: float | None = Field(default=None, ge=-90, le=90)
    start_lon: float | None = Field(default=None, ge=-180, le=180)
    start_name: str | None = Field(default=None, max_length=160)
    optimize: bool = True


class TripRecordCreate(BaseModel):
    vehicle_id: int
    distance_km: float = Field(ge=0)
    fuel_used_l: float = Field(ge=0)
    recorded_at: str | None = None


def _load_trip(cur, trip_id: int, user_id: int) -> dict | None:
    cur.execute(
        """
        SELECT trip_id, user_id, vehicle_id, fuel_price_id, name, status,
               total_distance_km, travel_time_min, predicted_fuel_l, trip_expense,
               fuel_type, fuel_price_per_litre, rated_efficiency_snapshot, created_at,
               start_lat, start_lon, start_name, prediction_method, model_version
        FROM trips WHERE trip_id = %s AND user_id = %s
        """,
        (trip_id, user_id),
    )
    row = cur.fetchone()
    if row is None:
        return None
    trip = {
        "trip_id": row[0], "user_id": row[1], "vehicle_id": row[2],
        "fuel_price_id": row[3], "name": row[4],
        "status": row[5], "total_distance_km": float(row[6]),
        "travel_time_min": row[7], "predicted_fuel_l": float(row[8]),
        "trip_expense": float(row[9]), "fuel_type": row[10],
        "fuel_price_per_litre": float(row[11]),
        "rated_efficiency_snapshot": float(row[12]),
        "created_at": row[13].isoformat() if row[13] else None,
        # Flat keys are what the app's trip parser reads; the nested "start"
        # stays for anything that consumed the original shape. The columns are
        # NUMERIC — coerce to float so JSON never leaks a Decimal string.
        "start_lat": float(row[14]) if row[14] is not None else None,
        "start_lon": float(row[15]) if row[15] is not None else None,
        "start_name": row[16],
        "prediction_method": row[17],
        "model_version": row[18],
        "start": (
            {
                "latitude": float(row[14]),
                "longitude": float(row[15]),
                "name": row[16],
            }
            if row[14] is not None and row[15] is not None
            else None
        ),
    }
    cur.execute(
        """
        SELECT td.destination_id, td.stop_order, d.name, d.category, d.town,
               d.latitude, d.longitude
        FROM trip_destinations td
        JOIN destinations d ON d.destination_id = td.destination_id
        WHERE td.trip_id = %s
        ORDER BY td.stop_order
        """,
        (trip_id,),
    )
    trip["stops"] = [
        {
            "destination_id": r[0], "stop_order": r[1], "name": r[2],
            "category": r[3], "town": r[4], "latitude": float(r[5]),
            "longitude": float(r[6]),
        }
        for r in cur.fetchall()
    ]
    return trip


def _trip_summary(row) -> dict:
    """Trip row for ``GET /trips``.

    The app rebuilds trips from this response, so it must carry the same
    snapshot fields as the single-trip loader: fuel type and price (the app
    casts ``fuel_price_per_litre`` to a number — a missing key crashed the
    whole sync), plus the starting location.
    """
    return {
        "trip_id": row[0], "user_id": row[1], "vehicle_id": row[2],
        "name": row[3], "status": row[4],
        "total_distance_km": float(row[5]), "travel_time_min": row[6],
        "predicted_fuel_l": float(row[7]), "trip_expense": float(row[8]),
        "created_at": row[9].isoformat() if row[9] else None,
        "fuel_type": row[10],
        "fuel_price_per_litre": float(row[11]) if row[11] is not None else None,
        "start_lat": float(row[12]) if row[12] is not None else None,
        "start_lon": float(row[13]) if row[13] is not None else None,
        "start_name": row[14],
        "prediction_method": row[15],
        "model_version": row[16],
        "start": (
            {"latitude": float(row[12]), "longitude": float(row[13]), "name": row[14]}
            if row[12] is not None and row[13] is not None
            else None
        ),
    }


def _compute_and_persist(
    cur,
    *,
    user_id: int,
    vehicle_id: int,
    destination_ids: list[int],
    name: str | None,
    optimize_route: bool,
    trip_status: str = "planned",
    start: dict | None = None,
    trip_id: int | None = None,
    client_trip_id: str | None = None,
) -> dict:
    """Shared create/update path: estimate, snapshot, write trip + stops."""
    if trip_status not in _STATUSES:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Unknown status.")

    # Idempotent replay: the client may re-send a create whose first attempt
    # actually landed (it gave up waiting on a slow network). Return the
    # original trip rather than writing a duplicate.
    if trip_id is None and client_trip_id:
        cur.execute(
            """
            SELECT trip_id FROM trips
            WHERE user_id = %s AND client_trip_id = %s
            """,
            (user_id, client_trip_id),
        )
        row = cur.fetchone()
        if row is not None:
            return _load_trip(cur, row[0], user_id)

    vehicle = _vehicle(cur, vehicle_id)
    if vehicle is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")
    stops = _destinations(cur, destination_ids)
    # Price and its row id are the same table row — read them together instead
    # of paying two round-trips to the remote database.
    cur.execute(
        """
        SELECT price_per_liter, fuel_price_id
        FROM fuel_prices WHERE fuel_type = %s
        """,
        (vehicle["fuel_type"],),
    )
    price_row = cur.fetchone()
    if price_row is None:
        raise HTTPException(
            status.HTTP_404_NOT_FOUND,
            f"No fuel price set for {vehicle['fuel_type']}. The Admin must add one.",
        )
    price = float(price_row[0])
    price_row_id = price_row[1]

    ordered = (
        route_planner.optimize(stops, start)
        if optimize_route
        else list(stops)
    )
    points = list(ordered)
    if start is not None:
        points = [{"latitude": start["latitude"], "longitude": start["longitude"]}, *points]
    distance = route_planner.route_distance_km(points)
    prediction = estimate_fuel(
        distance,
        vehicle["rated_efficiency"],
        vehicle=vehicle,
    )
    # Price the drive at the cheapest station published along it — the same
    # rule the auto-itinerary uses, so a saved plan never silently re-prices.
    route_price = select_route_price(
        points,
        load_fuel_stations(cur, vehicle["fuel_type"]),
        fallback_price=price,
    )
    liters = prediction.liters
    travel_time = route_planner.travel_time_minutes(distance)
    trip_name = (name or "").strip() or _default_name(ordered)

    if trip_id is None:
        cur.execute(
            """
            INSERT INTO trips
                (user_id, vehicle_id, fuel_price_id, name, status,
                 total_distance_km, travel_time_min, predicted_fuel_l,
                 trip_expense, fuel_type, fuel_price_per_litre,
                 rated_efficiency_snapshot, start_lat, start_lon, start_name,
                 prediction_method, model_version, client_trip_id)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s,
                    %s, %s, %s)
            ON CONFLICT (user_id, client_trip_id) WHERE client_trip_id IS NOT NULL
            DO NOTHING
            RETURNING trip_id
            """,
            (
                user_id, vehicle["vehicle_id"], price_row_id, trip_name,
                trip_status,
                distance, travel_time, liters, liters * route_price.price_per_liter,
                vehicle["fuel_type"], route_price.price_per_liter,
                vehicle["rated_efficiency"],
                start["latitude"] if start else None,
                start["longitude"] if start else None,
                start.get("name") if start else None,
                prediction.method, prediction.model_version,
                client_trip_id,
            ),
        )
        row = cur.fetchone()
        if row is None:
            # A concurrent create with the same client id won the race; serve
            # the trip it wrote instead of writing a second one.
            cur.execute(
                """
                SELECT trip_id FROM trips
                WHERE user_id = %s AND client_trip_id = %s
                """,
                (user_id, client_trip_id),
            )
            existing = cur.fetchone()
            return _load_trip(cur, existing[0], user_id)
        trip_id = row[0]
    else:
        cur.execute(
            """
            UPDATE trips SET
                vehicle_id = %s, fuel_price_id = %s, name = %s,
                total_distance_km = %s, travel_time_min = %s,
                predicted_fuel_l = %s, trip_expense = %s, fuel_type = %s,
                fuel_price_per_litre = %s, rated_efficiency_snapshot = %s,
                start_lat = %s, start_lon = %s, start_name = %s,
                prediction_method = %s, model_version = %s
            WHERE trip_id = %s
            """,
            (
                vehicle["vehicle_id"], price_row_id, trip_name,
                distance, travel_time, liters, liters * route_price.price_per_liter,
                vehicle["fuel_type"], route_price.price_per_liter,
                vehicle["rated_efficiency"],
                start["latitude"] if start else None,
                start["longitude"] if start else None,
                start.get("name") if start else None,
                prediction.method, prediction.model_version,
                trip_id,
            ),
        )
        cur.execute("DELETE FROM trip_destinations WHERE trip_id = %s", (trip_id,))

    cur.execute(
        """
        INSERT INTO trip_destinations (trip_id, destination_id, stop_order)
        VALUES %s
        """.replace(
            "%s",
            ", ".join("(%s, %s, %s)" for _ in ordered),
        ),
        [value for index, stop in enumerate(ordered)
         for value in (trip_id, stop["destination_id"], index + 1)],
    )
    return _load_trip(cur, trip_id, user_id)


def _price_row_id(cur, fuel_type: str) -> int:
    cur.execute("SELECT fuel_price_id FROM fuel_prices WHERE fuel_type = %s", (fuel_type,))
    row = cur.fetchone()
    if row is None:
        raise HTTPException(
            status.HTTP_404_NOT_FOUND,
            f"No fuel price set for {fuel_type}. The Admin must add one.",
        )
    return row[0]


def _default_name(ordered: list[dict]) -> str:
    if not ordered:
        return "New trip"
    town = ordered[0].get("town") or ordered[0].get("name", "Trip")
    return f"{town} Trip" if len(ordered) == 1 else f"{town} Loop"


def _start_from_body(body) -> dict | None:
    if body.start_lat is None or body.start_lon is None:
        return None
    return {
        "latitude": body.start_lat,
        "longitude": body.start_lon,
        "name": (body.start_name or "Starting location"),
    }


@router.post("/trips", status_code=status.HTTP_201_CREATED)
def create_trip(
    body: TripCreate,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    return _compute_and_persist(
        cur,
        user_id=user["user_id"],
        vehicle_id=body.vehicle_id,
        destination_ids=body.destination_ids,
        name=body.name,
        optimize_route=body.optimize,
        trip_status=body.status,
        start=_start_from_body(body),
        client_trip_id=body.client_trip_id,
    )


@router.get("/trips")
def list_trips(
    trip_status: str | None = Query(default=None, alias="status"),
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> list[dict]:
    cur = conn.cursor()
    sql = """
        SELECT trip_id, user_id, vehicle_id, name, status,
               total_distance_km, travel_time_min, predicted_fuel_l,
               trip_expense, created_at, fuel_type, fuel_price_per_litre,
               start_lat, start_lon, start_name, prediction_method, model_version
        FROM trips WHERE user_id = %s
    """
    params: list = [user["user_id"]]
    if trip_status:
        if trip_status not in _STATUSES:
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Unknown status.")
        sql += " AND status = %s"
        params.append(trip_status)
    sql += " ORDER BY created_at DESC, trip_id DESC"
    cur.execute(sql, params)
    rows = cur.fetchall()
    # Summaries include their stops so the app can rebuild full trips. The
    # stops load in one query rather than one per trip — the production
    # database is remote, and a dozen round-trips pushed this endpoint past
    # the app's request timeout.
    trip_ids = [row[0] for row in rows]
    stops_by_trip: dict[int, list[dict]] = {}
    if trip_ids:
        cur.execute(
            """
            SELECT td.trip_id, td.destination_id, td.stop_order
            FROM trip_destinations td
            WHERE td.trip_id = ANY(%s)
            ORDER BY td.trip_id, td.stop_order
            """,
            (trip_ids,),
        )
        for trip_id, destination_id, stop_order in cur.fetchall():
            stops_by_trip.setdefault(int(trip_id), []).append(
                {"destination_id": destination_id, "stop_order": stop_order}
            )
    trips = []
    for row in rows:
        trip = _trip_summary(row)
        trip["stops"] = stops_by_trip.get(int(row[0]), [])
        trips.append(trip)
    return trips


@router.get("/trips/{trip_id}")
def get_trip(
    trip_id: int,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    trip = _load_trip(conn.cursor(), trip_id, user["user_id"])
    if trip is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Trip not found.")
    return trip


@router.put("/trips/{trip_id}")
def update_trip(
    trip_id: int,
    body: TripUpdate,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    current = _load_trip(cur, trip_id, user["user_id"])
    if current is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Trip not found.")

    if body.status is not None and body.status not in _STATUSES:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Unknown status.")
    if body.status is not None:
        cur.execute("UPDATE trips SET status = %s WHERE trip_id = %s", (body.status, trip_id))
    stops_changed = body.destination_ids is not None
    vehicle_changed = body.vehicle_id is not None and body.vehicle_id != current["vehicle_id"]
    start_changed = body.start_lat is not None
    if stops_changed or vehicle_changed or start_changed:
        start = _start_from_body(body) if start_changed else (
            {"latitude": current["start"]["latitude"],
             "longitude": current["start"]["longitude"],
             "name": current["start"].get("name")}
            if current["start"]
            else None
        )
        return _compute_and_persist(
            cur,
            user_id=user["user_id"],
            vehicle_id=body.vehicle_id or current["vehicle_id"],
            destination_ids=body.destination_ids
                or [stop["destination_id"] for stop in current["stops"]],
            name=body.name if body.name is not None else current["name"],
            optimize_route=body.optimize,
            trip_status=current["status"],
            start=start,
            trip_id=trip_id,
        )

    if body.name is not None:
        cur.execute("UPDATE trips SET name = %s WHERE trip_id = %s", (body.name.strip(), trip_id))
    return _load_trip(cur, trip_id, user["user_id"])


@router.delete("/trips/{trip_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_trip(
    trip_id: int,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> None:
    cur = conn.cursor()
    if _load_trip(cur, trip_id, user["user_id"]) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Trip not found.")
    cur.execute("DELETE FROM trips WHERE trip_id = %s", (trip_id,))


@router.post("/trip-records", status_code=status.HTTP_201_CREATED)
def add_trip_record(
    body: TripRecordCreate,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    """Record an actual trip (distance + fuel actually used).

    These rows are the real-world labels used to train and validate the
    Decision Tree (thesis Table 19).
    """
    cur = conn.cursor()
    cur.execute("SELECT 1 FROM vehicles WHERE vehicle_id = %s", (body.vehicle_id,))
    if cur.fetchone() is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")
    cur.execute(
        """
        INSERT INTO trip_records (vehicle_id, distance_km, fuel_used_l, recorded_at)
        VALUES (%s, %s, %s, COALESCE(%s::timestamptz, now()))
        RETURNING record_id, vehicle_id, distance_km, fuel_used_l, recorded_at
        """,
        (body.vehicle_id, body.distance_km, body.fuel_used_l, body.recorded_at),
    )
    row = cur.fetchone()
    return {
        "record_id": row[0], "vehicle_id": row[1],
        "distance_km": float(row[2]), "fuel_used_l": float(row[3]),
        "recorded_at": row[4].isoformat(),
    }


@router.get("/trip-records")
def list_trip_records(
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> list[dict]:
    cur = conn.cursor()
    cur.execute(
        """
        SELECT record_id, vehicle_id, distance_km, fuel_used_l, recorded_at
        FROM trip_records ORDER BY recorded_at DESC LIMIT 500
        """
    )
    return [
        {
            "record_id": row[0], "vehicle_id": row[1],
            "distance_km": float(row[2]), "fuel_used_l": float(row[3]),
            "recorded_at": row[4].isoformat(),
        }
        for row in cur.fetchall()
    ]
