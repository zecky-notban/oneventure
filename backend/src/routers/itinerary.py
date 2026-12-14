"""Structured auto-itinerary recommendation endpoints."""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from src.database import get_conn
from src.routers.prediction import _current_price, _vehicle
from src.services.destination_view import DESTINATION_COLS, destination_dict
from src.services.fuel_pricing import load_fuel_stations
from src.services.itinerary_recommender import (
    candidate_recommendations,
    category_defaults,
    recommend_itinerary,
)

router = APIRouter(tags=["itinerary"])


class ItineraryRequest(BaseModel):
    area: str | None = Field(default=None, max_length=120)
    interests: list[str] = Field(default_factory=list, max_length=12)
    notes: str | None = Field(default=None, max_length=500)
    days: int = Field(default=1, ge=1, le=7)
    travelers: int = Field(default=1, ge=1, le=20)
    budget_php: float = Field(gt=0, le=1_000_000)
    vehicle_id: int
    start_lat: float | None = Field(default=None, ge=-90, le=90)
    start_lon: float | None = Field(default=None, ge=-180, le=180)
    start_name: str | None = Field(default=None, max_length=160)
    max_stops: int | None = Field(default=None, ge=2, le=12)
    lodging_per_night_php: float | None = Field(default=None, ge=0)
    # When present, the Traveler's own picks are priced instead of the
    # recommender choosing a set. Manual picks are never silently dropped.
    destination_ids: list[int] | None = Field(default=None, min_length=1)


def _approved_destinations(cur, area: str | None) -> list[dict]:
    conditions = ["verification_status = 'approved'"]
    params: list = []
    if area and area.strip():
        conditions.append("town ILIKE %s")
        params.append(f"%{area.strip()}%")
    cur.execute(
        f"SELECT {DESTINATION_COLS} FROM destinations WHERE "
        + " AND ".join(conditions)
        + " ORDER BY name",
        params,
    )
    return [destination_dict(row) for row in cur.fetchall()]


def _start(body: ItineraryRequest) -> dict | None:
    if body.start_lat is None or body.start_lon is None:
        return None
    return {
        "latitude": body.start_lat,
        "longitude": body.start_lon,
        "name": body.start_name or "Starting point",
    }


@router.get("/itinerary/defaults")
def itinerary_defaults() -> dict:
    """Category defaults used when a destination has no Admin cost values."""
    return category_defaults()


@router.post("/itinerary/candidates")
def itinerary_candidates(body: ItineraryRequest, conn=Depends(get_conn)) -> dict:
    """Rank approved destinations for the Traveler's picker.

    The response is the backend's decision: each row carries the score, the
    reason, and the whole round-trip cost. Flutter only renders the list.
    """
    cur = conn.cursor()
    vehicle = _vehicle(cur, body.vehicle_id)
    if vehicle is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")
    price = _current_price(cur, vehicle["fuel_type"])
    stations = load_fuel_stations(cur, vehicle["fuel_type"])
    candidates = _approved_destinations(cur, body.area)
    if len(candidates) < 2:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Not enough approved destinations in that area to recommend a trip.",
        )

    items = candidate_recommendations(
        candidates,
        interests=[interest.strip() for interest in body.interests if interest.strip()],
        notes=body.notes,
        area=body.area,
        travelers=body.travelers,
        vehicle=vehicle,
        price_per_liter=price,
        start=_start(body),
        fuel_stations=stations,
    )
    if body.max_stops is not None:
        items = items[: body.max_stops]
    return {
        "items": items,
        "defaults": category_defaults(),
    }


@router.post("/itinerary/recommend")
def recommend(body: ItineraryRequest, conn=Depends(get_conn)) -> dict:
    cur = conn.cursor()
    vehicle = _vehicle(cur, body.vehicle_id)
    if vehicle is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")
    price = _current_price(cur, vehicle["fuel_type"])
    stations = load_fuel_stations(cur, vehicle["fuel_type"])

    candidates = _approved_destinations(cur, body.area)
    if len(candidates) < 2:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Not enough approved destinations in that area to recommend a trip.",
        )

    try:
        result = recommend_itinerary(
            candidates,
            interests=[interest.strip() for interest in body.interests if interest.strip()],
            notes=body.notes,
            area=body.area,
            days=body.days,
            travelers=body.travelers,
            budget_php=body.budget_php,
            vehicle=vehicle,
            price_per_liter=price,
            start=_start(body),
            max_stops=body.max_stops,
            lodging_per_night_php=body.lodging_per_night_php,
            selected_destination_ids=body.destination_ids,
            fuel_stations=stations,
        )
    except ValueError as error:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, str(error)) from error

    response = result.as_dict()
    response["request"] = body.model_dump()
    response["defaults"] = category_defaults()
    return response
