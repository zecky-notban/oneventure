"""Fuel and expense prediction for Itinerary Planning and Trip Tracking.

The authoritative model is the Decision Tree in
``src/services/ml_prediction.py``.  ``src/services/fuel_estimation.py`` calls
it first and only falls back to the formula (distance / rated efficiency) when
no trained artifact exists, labelling the response so callers can tell the
difference.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from src.database import get_conn
from src.services import route_planner
from src.services.fuel_estimation import (
    estimate_fuel,
    liters_per_km,
)

router = APIRouter(tags=["prediction"])


class PredictRequest(BaseModel):
    distance_km: float = Field(ge=0)
    vehicle_id: int


class EstimateRequest(BaseModel):
    vehicle_id: int
    destination_ids: list[int] = Field(min_length=1)
    start_lat: float | None = Field(default=None, ge=-90, le=90)
    start_lon: float | None = Field(default=None, ge=-180, le=180)
    optimize: bool = True


def _vehicle(cur, vehicle_id: int) -> dict | None:
    cur.execute(
        """
        SELECT vehicle_id, vehicle_type, fuel_type, rated_efficiency,
               vehicle_name, engine_displacement_cc, model_year, transmission
        FROM vehicles WHERE vehicle_id = %s
        """,
        (vehicle_id,),
    )
    row = cur.fetchone()
    if row is None:
        return None
    return {
        "vehicle_id": row[0],
        "vehicle_type": row[1],
        "fuel_type": row[2],
        "rated_efficiency": float(row[3]),
        "vehicle_name": row[4],
        # Optional specs the Decision Tree can use when it was trained with
        # them. NULL is fine: the training pipeline imputes a median.
        "engine_displacement_cc": row[5],
        "model_year": row[6],
        "transmission": row[7],
    }


def _current_price(cur, fuel_type: str) -> float:
    cur.execute(
        "SELECT price_per_liter FROM fuel_prices WHERE fuel_type = %s",
        (fuel_type,),
    )
    row = cur.fetchone()
    if row is None:
        raise HTTPException(
            status.HTTP_404_NOT_FOUND,
            f"No fuel price set for {fuel_type}. The Admin must add one.",
        )
    return float(row[0])


def _destinations(cur, destination_ids: list[int]) -> list[dict]:
    placeholders = ", ".join("%s" for _ in destination_ids)
    cur.execute(
        f"""
        SELECT destination_id, name, latitude, longitude
        FROM destinations WHERE destination_id IN ({placeholders})
        """,
        destination_ids,
    )
    found = {
        row[0]: {"destination_id": row[0], "name": row[1], "latitude": float(row[2]), "longitude": float(row[3])}
        for row in cur.fetchall()
    }
    missing = [d for d in destination_ids if d not in found]
    if missing:
        raise HTTPException(
            status.HTTP_404_NOT_FOUND,
            f"Unknown destination ids: {missing}",
        )
    return [found[d] for d in destination_ids]  # preserve request order


@router.post("/predict")
def predict(body: PredictRequest, conn=Depends(get_conn)) -> dict:
    """Fuel prediction for an explicit distance.

    The Decision Tree is authoritative; the response's ``method`` and
    ``fallback_reason`` say whether the labelled formula ran instead.
    """
    cur = conn.cursor()
    vehicle = _vehicle(cur, body.vehicle_id)
    if vehicle is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")
    price = _current_price(cur, vehicle["fuel_type"])
    prediction = estimate_fuel(
        body.distance_km,
        vehicle["rated_efficiency"],
        vehicle=vehicle,
    )
    return {
        "distance_km": body.distance_km,
        "vehicle_id": vehicle["vehicle_id"],
        "vehicle_type": vehicle["vehicle_type"],
        "fuel_type": vehicle["fuel_type"],
        "rated_efficiency": vehicle["rated_efficiency"],
        "liters_per_km": liters_per_km(vehicle["rated_efficiency"]),
        "price_per_liter": price,
        "predicted_fuel_l": prediction.liters,
        "trip_expense": prediction.liters * price,
        "method": prediction.method,
        "model_version": prediction.model_version,
        "fallback_reason": prediction.fallback_reason,
    }


@router.post("/estimate")
def estimate_route(body: EstimateRequest, conn=Depends(get_conn)) -> dict:
    """Order the stops (route optimization) and produce the full estimate,
    optionally measuring from a starting location."""
    cur = conn.cursor()
    vehicle = _vehicle(cur, body.vehicle_id)
    if vehicle is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")
    price = _current_price(cur, vehicle["fuel_type"])
    stops = _destinations(cur, body.destination_ids)

    start = None
    if body.start_lat is not None and body.start_lon is not None:
        start = {"latitude": body.start_lat, "longitude": body.start_lon}
    ordered = (
        route_planner.optimize(stops, start)
        if body.optimize
        else list(stops)
    )
    points = list(ordered)
    if body.start_lat is not None and body.start_lon is not None:
        points = [
            {"latitude": body.start_lat, "longitude": body.start_lon},
            *points,
        ]
    distance = route_planner.route_distance_km(points)
    prediction = estimate_fuel(
        distance,
        vehicle["rated_efficiency"],
        vehicle=vehicle,
    )
    liters = prediction.liters

    return {
        "vehicle_id": vehicle["vehicle_id"],
        "vehicle_type": vehicle["vehicle_type"],
        "fuel_type": vehicle["fuel_type"],
        "rated_efficiency": vehicle["rated_efficiency"],
        "liters_per_km": liters_per_km(vehicle["rated_efficiency"]),
        "price_per_liter": price,
        "ordered_destination_ids": [stop["destination_id"] for stop in ordered],
        "stops": [
            {"destination_id": stop["destination_id"], "stop_order": index + 1}
            for index, stop in enumerate(ordered)
        ],
        "start": (
            {"latitude": body.start_lat, "longitude": body.start_lon}
            if body.start_lat is not None
            else None
        ),
        "distance_km": distance,
        "travel_time_min": route_planner.travel_time_minutes(distance),
        "predicted_fuel_l": liters,
        "trip_expense": liters * price,
        "method": prediction.method,
        "model_version": prediction.model_version,
        "fallback_reason": prediction.fallback_reason,
    }
