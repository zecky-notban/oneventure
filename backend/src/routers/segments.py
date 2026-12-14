"""Automatic trip-segment recording.

One row per journey segment the Traveler actually completes: the GPS position
where the segment started, the destination that was reached, and the recorded
track in between. The app writes these when its arrival detector confirms a
destination, so the table holds real travel rather than planned routes.

Fuel numbers here come from the Decision Tree in ``ml_prediction.py`` when its
artifact is available, and otherwise from the labelled formula fallback
(`distance / efficiency × price`). Neither is a measurement — no GPS track can
measure litres burned.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Literal
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field

from src.database import get_conn
from src.security import get_current_user, require_admin
from src.services.fuel_estimation import (
    FORMULA_METHOD_LABEL,
    estimate_fuel,
    validate_reported_liters,
)
from src.services.route_planner import haversine_km

router = APIRouter(tags=["trip-segments"])

_COLS = """
    segment_id, client_segment_id, user_id, trip_id, vehicle_id, destination_id,
    sequence_no, status, start_name, start_lat, start_lon, end_name, end_lat,
    end_lon, started_at, arrived_at, duration_s, gps_distance_km,
    planned_distance_km, avg_speed_kmh, fuel_type, vehicle_efficiency,
    engine_displacement_cc, transmission, estimated_fuel_l, estimated_fuel_cost,
    fuel_price_per_litre, created_at, fuel_confirmation_status, confirmed_fuel_l,
    confirmed_at, arrival_accuracy_m, fuel_feedback, prediction_method,
    model_version
"""


class SegmentPoint(BaseModel):
    recorded_at: datetime
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    speed_mps: float | None = Field(default=None, ge=0)
    accuracy_m: float | None = Field(default=None, ge=0)


class SegmentStart(BaseModel):
    client_segment_id: UUID
    vehicle_id: int
    trip_id: int | None = None
    destination_id: int | None = None
    sequence_no: int = Field(default=1, ge=1, le=100)
    start_name: str | None = Field(default=None, max_length=160)
    start_lat: float = Field(ge=-90, le=90)
    start_lon: float = Field(ge=-180, le=180)
    end_name: str | None = Field(default=None, max_length=160)
    end_lat: float | None = Field(default=None, ge=-90, le=90)
    end_lon: float | None = Field(default=None, ge=-180, le=180)
    planned_distance_km: float | None = Field(default=None, ge=0)
    started_at: datetime | None = None
    points: list[SegmentPoint] = Field(default_factory=list, max_length=1000)


class SegmentPoints(BaseModel):
    points: list[SegmentPoint] = Field(min_length=1, max_length=1000)


class SegmentFinish(BaseModel):
    status: Literal["completed", "interrupted"] = "completed"
    arrived_at: datetime | None = None
    end_lat: float | None = Field(default=None, ge=-90, le=90)
    end_lon: float | None = Field(default=None, ge=-180, le=180)
    # Client-side cumulative distance, used only when no track points exist
    # (a manual arrival confirmation with poor GPS).
    gps_distance_km: float | None = Field(default=None, ge=0)
    accuracy_m: float | None = Field(default=None, ge=0)
    points: list[SegmentPoint] = Field(default_factory=list, max_length=1000)


class SegmentFuelConfirmation(BaseModel):
    """The Traveler's rating of the stored estimate.

    `feedback` is the app's one-tap answer: the estimate was `too_low`, `close`,
    or `too_much`. `close` accepts the estimate as the label; the other two are
    kept as a rating without inventing a litres figure. `status` and
    `confirmed_fuel_l` remain for exact corrections.
    """

    feedback: Literal["too_low", "close", "too_much"] | None = None
    status: Literal["confirmed", "corrected", "rated"] | None = None
    confirmed_fuel_l: float | None = Field(default=None, gt=0, le=500)


def _segment_dict(row) -> dict:
    def _f(value):
        return None if value is None else float(value)

    return {
        "segment_id": row[0],
        "client_segment_id": str(row[1]),
        "user_id": row[2],
        "trip_id": row[3],
        "vehicle_id": row[4],
        "destination_id": row[5],
        "sequence_no": row[6],
        "status": row[7],
        "start": {
            "name": row[8],
            "latitude": float(row[9]),
            "longitude": float(row[10]),
        },
        "end": (
            {
                "name": row[11],
                "latitude": float(row[12]),
                "longitude": float(row[13]),
            }
            if row[12] is not None and row[13] is not None
            else None
        ),
        "started_at": row[14].isoformat() if row[14] else None,
        "arrived_at": row[15].isoformat() if row[15] else None,
        "duration_s": row[16],
        "gps_distance_km": _f(row[17]),
        "planned_distance_km": _f(row[18]),
        "avg_speed_kmh": _f(row[19]),
        "fuel_type": row[20],
        "vehicle_efficiency": _f(row[21]),
        "engine_displacement_cc": row[22],
        "transmission": row[23],
        "estimated_fuel_l": _f(row[24]),
        "estimated_fuel_cost": _f(row[25]),
        "fuel_price_per_litre": _f(row[26]),
        "estimated": True,
        "estimation_method": row[33] or FORMULA_METHOD_LABEL,
        "model_version": row[34],
        "created_at": row[27].isoformat() if row[27] else None,
        "fuel_confirmation_status": row[28],
        "confirmed_fuel_l": _f(row[29]),
        "confirmed_at": row[30].isoformat() if row[30] else None,
        "arrival_accuracy_m": _f(row[31]),
        # The app's one-tap rating: too low, close, or too much.
        "fuel_feedback": row[32],
        # How the confirmed figure came about; never called a measurement.
        "fuel_confirmed_as": (
            "accepted_estimate"
            if row[28] == "confirmed"
            else "user_corrected"
            if row[28] == "corrected"
            else None
        ),
    }


def _owned_row(cur, segment_id: int, user_id: int):
    cur.execute(
        f"SELECT {_COLS} FROM trip_segments WHERE segment_id = %s AND user_id = %s",
        (segment_id, user_id),
    )
    row = cur.fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Segment not found.")
    return row


def _insert_points(cur, segment_id: int, points: list[SegmentPoint]) -> None:
    if not points:
        return
    values = ", ".join(["(%s, %s, %s, %s, %s, %s)"] * len(points))
    cur.execute(
        f"""
        INSERT INTO trip_segment_points
            (segment_id, recorded_at, latitude, longitude, speed_mps, accuracy_m)
        VALUES {values}
        """,
        [
            value
            for point in points
            for value in (
                segment_id, point.recorded_at, point.latitude,
                point.longitude, point.speed_mps, point.accuracy_m,
            )
        ],
    )


def _tracked_km(cur, segment_id: int) -> float:
    """Distance along the stored track points, in kilometres."""
    cur.execute(
        """
        SELECT latitude, longitude FROM trip_segment_points
        WHERE segment_id = %s ORDER BY recorded_at, point_id
        """,
        (segment_id,),
    )
    rows = cur.fetchall()
    return sum(
        haversine_km(float(a[0]), float(a[1]), float(b[0]), float(b[1]))
        for a, b in zip(rows, rows[1:])
    )


@router.post("/trip-segments")
def start_segment(
    body: SegmentStart,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    """Open a segment, or return the existing one for a replayed request."""
    cur = conn.cursor()
    cur.execute(
        "SELECT user_id FROM trip_segments WHERE client_segment_id = %s",
        (body.client_segment_id,),
    )
    existing = cur.fetchone()
    if existing is not None:
        if existing[0] != user["user_id"]:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Segment not found.")
        cur.execute(
            f"SELECT {_COLS} FROM trip_segments WHERE client_segment_id = %s",
            (body.client_segment_id,),
        )
        return _segment_dict(cur.fetchone())

    cur.execute(
        """
        SELECT fuel_type, rated_efficiency, engine_displacement_cc, transmission
        FROM vehicles WHERE vehicle_id = %s
        """,
        (body.vehicle_id,),
    )
    vehicle = cur.fetchone()
    if vehicle is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")

    if body.trip_id is not None:
        cur.execute(
            "SELECT 1 FROM trips WHERE trip_id = %s AND user_id = %s",
            (body.trip_id, user["user_id"]),
        )
        if cur.fetchone() is None:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Trip not found.")

    cur.execute(
        f"""
        INSERT INTO trip_segments
            (client_segment_id, user_id, trip_id, vehicle_id, destination_id,
             sequence_no, start_name, start_lat, start_lon, end_name, end_lat,
             end_lon, planned_distance_km, fuel_type, vehicle_efficiency,
             engine_displacement_cc, transmission)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
        RETURNING {_COLS}
        """,
        (
            body.client_segment_id, user["user_id"], body.trip_id, body.vehicle_id,
            body.destination_id, body.sequence_no, body.start_name,
            body.start_lat, body.start_lon, body.end_name, body.end_lat,
            body.end_lon, body.planned_distance_km, vehicle[0],
            vehicle[1], vehicle[2], vehicle[3],
        ),
    )
    row = cur.fetchone()
    _insert_points(cur, row[0], body.points)
    return _segment_dict(row)


@router.post("/trip-segments/{segment_id}/points")
def add_points(
    segment_id: int,
    body: SegmentPoints,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    row = _owned_row(cur, segment_id, user["user_id"])
    if row[7] != "in_progress":
        raise HTTPException(status.HTTP_409_CONFLICT, "Segment already closed.")
    _insert_points(cur, segment_id, body.points)
    return {"segment_id": segment_id, "accepted": len(body.points)}


@router.post("/trip-segments/{segment_id}/finish")
def finish_segment(
    segment_id: int,
    body: SegmentFinish,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    """Close a segment and store its numbers.

    Idempotent: finishing twice returns the stored row instead of writing a
    second record, so a retried request cannot duplicate a journey.
    """
    cur = conn.cursor()
    row = _owned_row(cur, segment_id, user["user_id"])
    if row[7] != "in_progress":
        return _segment_dict(row)

    _insert_points(cur, segment_id, body.points)
    distance_km = _tracked_km(cur, segment_id)
    if distance_km <= 0:
        distance_km = body.gps_distance_km or 0.0

    started_at: datetime | None = row[14]
    arrived_at = body.arrived_at or datetime.now(timezone.utc)
    duration_s = 0
    if started_at is not None:
        duration_s = max(0, int((arrived_at - started_at).total_seconds()))
    avg_speed = round(distance_km / duration_s * 3600, 2) if duration_s > 0 else None

    fuel_type = row[20]
    price = None
    if fuel_type:
        cur.execute(
            "SELECT price_per_liter FROM fuel_prices WHERE fuel_type = %s",
            (fuel_type,),
        )
        price_row = cur.fetchone()
        price = float(price_row[0]) if price_row else None

    # The efficiency snapshotted when the segment started.
    efficiency = float(row[21]) if row[21] is not None else None
    if efficiency is None or efficiency <= 0:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "The vehicle has no fuel efficiency, so no estimate can be recorded.",
        )

    vehicle_meta = {
        "fuel_type": row[20],
        "engine_displacement_cc": row[22],
        "transmission": row[23],
    }
    if row[4] is not None:
        cur.execute(
            "SELECT vehicle_type FROM vehicles WHERE vehicle_id = %s",
            (row[4],),
        )
        vehicle_row = cur.fetchone()
        if vehicle_row is not None:
            vehicle_meta["vehicle_type"] = vehicle_row[0]

    prediction = estimate_fuel(
        distance_km,
        efficiency,
        vehicle=vehicle_meta,
    )
    liters = prediction.liters
    cost = liters * price if price is not None else None

    cur.execute(
        f"""
        UPDATE trip_segments SET
            status = %s, arrived_at = %s, duration_s = %s, gps_distance_km = %s,
            avg_speed_kmh = %s, end_lat = COALESCE(%s, end_lat),
            end_lon = COALESCE(%s, end_lon), vehicle_efficiency = %s,
            estimated_fuel_l = %s, estimated_fuel_cost = %s,
            fuel_price_per_litre = %s, arrival_accuracy_m = COALESCE(%s, arrival_accuracy_m),
            prediction_method = %s, model_version = %s, updated_at = now()
        WHERE segment_id = %s
        RETURNING {_COLS}
        """,
        (
            body.status, arrived_at, duration_s, round(distance_km, 4),
            avg_speed, body.end_lat, body.end_lon, efficiency,
            round(liters, 5), None if cost is None else round(cost, 2),
            price, body.accuracy_m, prediction.method,
            prediction.model_version, segment_id,
        ),
    )
    return _segment_dict(cur.fetchone())


@router.post("/trip-segments/{segment_id}/fuel-confirmation")
def confirm_fuel(
    segment_id: int,
    body: SegmentFuelConfirmation,
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> dict:
    """Record the Traveler's optional rating of a completed segment.

    The segment is already saved and the trip has advanced; this only adds the
    rating. The estimate is never overwritten: `close` copies it into
    `confirmed_fuel_l` as an accepted figure, while `too_low` / `too_much`
    store the direction alone (`rated`, no label). An exact `corrected` figure
    is still accepted.
    Replaying the same answer is idempotent; a different one is refused so a
    stored answer cannot be silently rewritten.
    """
    cur = conn.cursor()
    segment = _segment_dict(_owned_row(cur, segment_id, user["user_id"]))
    if segment["status"] != "completed":
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "Only a completed segment can be confirmed.",
        )
    estimate = segment["estimated_fuel_l"]
    if estimate is None:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "This segment has no fuel estimate to confirm.",
        )

    feedback = body.feedback
    if feedback is not None:
        resolved_status = "confirmed" if feedback == "close" else "rated"
        if body.status is not None and body.status != resolved_status:
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                f"'{feedback}' cannot be sent as '{body.status}'.",
            )
    else:
        if body.status is None:
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                "Rate the estimate as too_low, close, or too_much.",
            )
        if body.status == "rated":
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                "A rating needs feedback (too_low, close, or too_much).",
            )
        resolved_status = body.status

    if segment["fuel_confirmation_status"] != "pending":
        already = segment["fuel_confirmation_status"]
        same_value = (
            body.confirmed_fuel_l is None
            or segment["confirmed_fuel_l"] is None
            or abs(segment["confirmed_fuel_l"] - body.confirmed_fuel_l) < 0.001
        )
        if already == resolved_status and same_value and segment["fuel_feedback"] == feedback:
            return segment
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "This segment's fuel is already confirmed.",
        )

    if resolved_status == "confirmed":
        confirmed_l = estimate
    elif resolved_status == "rated":
        # A direction with no number: never manufacture a litres label.
        confirmed_l = None
    else:
        if body.confirmed_fuel_l is None:
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                "Enter the fuel used in litres.",
            )
        try:
            confirmed_l = validate_reported_liters(
                body.confirmed_fuel_l, segment["gps_distance_km"]
            )
        except ValueError as error:
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY, str(error)
            ) from error

    cur.execute(
        f"""
        UPDATE trip_segments SET
            fuel_confirmation_status = %s, confirmed_fuel_l = %s,
            fuel_feedback = %s, confirmed_at = now(), updated_at = now()
        WHERE segment_id = %s AND fuel_confirmation_status = 'pending'
        RETURNING {_COLS}
        """,
        (resolved_status, confirmed_l, feedback, segment_id),
    )
    updated = cur.fetchone()
    if updated is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "This segment's fuel is already confirmed.",
        )
    return _segment_dict(updated)


@router.get("/trip-segments")
def list_segments(
    segment_status: str | None = Query(default=None, alias="status"),
    trip_id: int | None = None,
    limit: int = Query(default=100, ge=1, le=500),
    user: dict = Depends(get_current_user),
    conn=Depends(get_conn),
) -> list[dict]:
    sql = f"SELECT {_COLS} FROM trip_segments WHERE user_id = %s"
    params: list = [user["user_id"]]
    if segment_status:
        sql += " AND status = %s"
        params.append(segment_status)
    if trip_id is not None:
        sql += " AND trip_id = %s"
        params.append(trip_id)
    sql += " ORDER BY created_at DESC, segment_id DESC LIMIT %s"
    params.append(limit)
    cur = conn.cursor()
    cur.execute(sql, params)
    return [_segment_dict(row) for row in cur.fetchall()]


_DATASET_FLAGS = {
    "not_completed": "segment did not finish",
    "no_distance": "no GPS distance",
    "no_duration": "no duration",
    "unrealistic_speed": "average speed above 130 km/h",
    "missing_vehicle_efficiency": "vehicle efficiency missing",
    "missing_estimate": "fuel estimate missing",
    "fuel_unconfirmed": "traveler has not confirmed the fuel figure",
}


@router.get("/trip-dataset")
def export_dataset(
    limit: int = Query(default=500, ge=1, le=2000),
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    """Completed segments with data-quality flags for ML dataset preparation.

            `estimated_fuel_l` is the formula feature and is kept untouched.
    `confirmed_fuel_l` is the Traveler's label — the accepted estimate
    (`confirmed`) or their own entry (`corrected`). A `rated` row carries only
    the direction (`too_low` / `too_much`) and has no numeric label. Everything
    here is self-reported, not physically measured, and the status travels with
    every row so the cases are never mixed up.
    """
    cur = conn.cursor()
    cur.execute(
        f"SELECT {_COLS} FROM trip_segments WHERE status = 'completed' "
        "ORDER BY created_at DESC LIMIT %s",
        (limit,),
    )
    rows = []
    for raw in cur.fetchall():
        segment = _segment_dict(raw)
        flags = []
        if segment["gps_distance_km"] is None or segment["gps_distance_km"] <= 0:
            flags.append("no_distance")
        if not segment["duration_s"]:
            flags.append("no_duration")
        if (segment["avg_speed_kmh"] or 0) > 130:
            flags.append("unrealistic_speed")
        if segment["vehicle_efficiency"] is None:
            flags.append("missing_vehicle_efficiency")
        if segment["estimated_fuel_l"] is None:
            flags.append("missing_estimate")
        if segment["fuel_confirmation_status"] == "pending":
            flags.append("fuel_unconfirmed")
        feature_flags = [f for f in flags if f != "fuel_unconfirmed"]
        segment["label_fuel_l"] = segment["confirmed_fuel_l"]
        segment["label_kind"] = segment["fuel_confirmed_as"]
        segment["label_feedback"] = segment["fuel_feedback"]
        segment["quality_flags"] = flags
        segment["usable_as_feature_row"] = not feature_flags
        segment["usable_as_training_row"] = (
            not feature_flags and segment["label_fuel_l"] is not None
        )
        segment["usable_as_rating_row"] = (
            not feature_flags and segment["fuel_feedback"] is not None
        )
        rows.append(segment)
    return {
        "count": len(rows),
        "rows": rows,
        "target": "confirmed_fuel_l",
        "target_kind": "self_reported",
        "target_available": any(
            row["usable_as_training_row"] for row in rows
        ),
        "note": (
            "confirmed_fuel_l is the traveler's accepted estimate (status "
            "'confirmed') or their own correction (status 'corrected'). A "
            "'rated' row keeps only the direction in fuel_feedback (too_low / "
            "too_much) and has no numeric label. It is self-reported, not "
            "physically measured; estimated_fuel_l stays the untouched formula "
            "feature."
        ),
        "quality_flags": _DATASET_FLAGS,
    }
