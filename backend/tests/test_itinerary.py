"""Tests for the backend auto-itinerary recommender.

These exercise the pure planning logic with in-memory candidates, so they do
not need the database or a trained model.
"""

from __future__ import annotations

import pytest

from src import categories
from src.services.itinerary_recommender import (
    DEFAULT_LODGING_PER_NIGHT,
    DEFAULT_MEAL_PER_DAY_PER_TRAVELER,
    category_defaults,
    recommend_itinerary,
    stop_cost,
)
from src.services.ml_prediction import clear_model_cache


@pytest.fixture(autouse=True)
def _hermetic_fuel_model(tmp_path, monkeypatch):
    """Keep these tests on the labelled formula fallback so the cost
    assertions stay deterministic whether or not a model artifact exists."""
    monkeypatch.setenv(
        "SMARTOUR_FUEL_MODEL_PATH", str(tmp_path / "no-artifact.joblib")
    )
    monkeypatch.setenv(
        "SMARTOUR_FUEL_MODEL_METADATA", str(tmp_path / "no-artifact.json")
    )
    clear_model_cache()
    yield
    clear_model_cache()

VEHICLE = {
    "vehicle_type": "sedan",
    "fuel_type": "gasoline",
    "rated_efficiency": 10.0,
    "engine_displacement_cc": 1500,
    "model_year": 2020,
    "transmission": "automatic",
}
PRICE = 60.0
START = {"latitude": 17.5747, "longitude": 120.3869, "name": "Vigan"}


def _candidate(
    destination_id: int,
    name: str,
    category: str,
    *,
    rating: float = 4.0,
    town: str = "Vigan City",
    latitude: float = 17.58,
    longitude: float = 120.39,
    description: str = "",
    entrance_fee_php=None,
    avg_meal_cost_php=None,
    estimated_visit_minutes=None,
) -> dict:
    return {
        "destination_id": destination_id,
        "name": name,
        "category": category,
        "town": town,
        "description": description,
        "rating": rating,
        "latitude": latitude,
        "longitude": longitude,
        "entrance_fee_php": entrance_fee_php,
        "avg_meal_cost_php": avg_meal_cost_php,
        "estimated_visit_minutes": estimated_visit_minutes,
    }


def _candidates() -> list[dict]:
    return [
        _candidate(1, "Calle Crisologo", categories.HISTORICAL_LANDMARK),
        _candidate(
            2,
            "Paoay Church",
            categories.RELIGIOUS_SITE,
            latitude=18.06,
            longitude=120.52,
        ),
        _candidate(3, "Bantay Bell Tower", categories.HISTORICAL_LANDMARK),
        _candidate(
            4,
            "Vigan Public Market",
            categories.RESTAURANT,
            avg_meal_cost_php=300.0,
        ),
        _candidate(5, "Hidden Garden", categories.PARK),
        _candidate(6, "A hotel", categories.HOTEL),
        _candidate(7, "A gas station", categories.GAS_STATION),
    ]


def test_stop_cost_prefers_admin_values_and_falls_back_to_defaults():
    admin = _candidate(
        1,
        "Priced",
        categories.TOURIST_ATTRACTION,
        entrance_fee_php=75.0,
        avg_meal_cost_php=0.0,
        estimated_visit_minutes=120,
    )
    cost = stop_cost(admin)
    assert cost.visit_minutes == 120
    assert cost.entrance_fee == 75.0

    default = stop_cost(_candidate(2, "Unpriced", categories.TOURIST_ATTRACTION))
    assert default.visit_minutes > 0
    assert default.entrance_fee == 50.0


def test_recommendation_skips_hotels_and_gas_stations():
    result = recommend_itinerary(
        _candidates(),
        interests=[],
        notes=None,
        area=None,
        days=1,
        travelers=2,
        budget_php=100000,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
    )

    categories_used = {stop["category"] for stop in result.stops}
    assert categories.HOTEL not in categories_used
    assert categories.GAS_STATION not in categories_used
    assert len(result.stops) >= 2


def test_budget_is_the_sum_of_fuel_entrance_meals_and_lodging():
    result = recommend_itinerary(
        _candidates(),
        interests=[],
        notes=None,
        area=None,
        days=3,
        travelers=2,
        budget_php=100000,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
        lodging_per_night_php=1000.0,
    )

    assert result.lodging_cost_php == pytest.approx(1000.0 * 2)
    assert result.total_cost_php == pytest.approx(
        result.fuel_cost_php
        + result.entrance_cost_php
        + result.meal_cost_php
        + result.lodging_cost_php
    )
    assert result.remaining_budget_php == pytest.approx(
        result.budget_php - result.total_cost_php
    )
    assert result.fuel_cost_php > 0


def test_one_day_trip_has_no_lodging():
    result = recommend_itinerary(
        _candidates(),
        interests=[],
        notes=None,
        area=None,
        days=1,
        travelers=1,
        budget_php=100000,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
    )

    assert result.lodging_cost_php == 0.0
    assert len(result.days) == 1


def test_default_lodging_and_meal_allowances_are_used():
    result = recommend_itinerary(
        _candidates(),
        interests=[],
        notes=None,
        area=None,
        days=2,
        travelers=2,
        budget_php=100000,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
    )

    assert result.lodging_cost_php == pytest.approx(DEFAULT_LODGING_PER_NIGHT)
    assert result.meal_cost_php >= (
        2 * 2 * DEFAULT_MEAL_PER_DAY_PER_TRAVELER
    )


def test_food_interest_adds_a_food_stop():
    result = recommend_itinerary(
        _candidates(),
        interests=["food"],
        notes=None,
        area=None,
        days=1,
        travelers=2,
        budget_php=100000,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
    )

    assert any(
        stop["category"] in categories.FOOD_CATEGORIES for stop in result.stops
    )


def test_over_budget_request_drops_stops_but_keeps_an_itinerary():
    result = recommend_itinerary(
        _candidates(),
        interests=[],
        notes=None,
        area=None,
        days=1,
        travelers=2,
        budget_php=1.0,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
    )

    assert len(result.stops) == 2
    assert result.total_cost_php > result.budget_php
    assert result.warnings


def test_return_leg_is_counted_when_a_start_is_known():
    with_start = recommend_itinerary(
        _candidates(),
        interests=[],
        notes=None,
        area=None,
        days=1,
        travelers=1,
        budget_php=100000,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
        max_stops=2,
    )
    without_start = recommend_itinerary(
        _candidates(),
        interests=[],
        notes=None,
        area=None,
        days=1,
        travelers=1,
        budget_php=100000,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=None,
        max_stops=2,
    )

    assert with_start.distance_km > without_start.distance_km


def test_category_defaults_explain_the_fallbacks():
    defaults = category_defaults()

    assert defaults["lodging_per_night_php"] == DEFAULT_LODGING_PER_NIGHT
    assert defaults["meal_per_day_per_traveler_php"] == (
        DEFAULT_MEAL_PER_DAY_PER_TRAVELER
    )
    assert categories.RESTAURANT in defaults["meal_cost_php"]


def test_candidates_carry_the_whole_round_trip_cost():
    from src.services.itinerary_recommender import candidate_recommendations

    rows = candidate_recommendations(
        _candidates(),
        interests=["historical"],
        notes=None,
        area=None,
        travelers=2,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
    )

    assert rows
    first = rows[0]
    assert first["distance_km"] > 0
    assert first["fuel_cost_php"] > 0
    assert first["entrance_total_php"] >= 0
    assert first["estimated_trip_cost_php"] == pytest.approx(
        first["fuel_cost_php"]
        + first["entrance_total_php"]
        + first["meal_total_php"]
    )
    assert first["reason"]
    assert categories.HOTEL not in {row["category"] for row in rows}


def test_manual_selection_is_not_silently_dropped():
    selected = [
        row
        for row in _candidates()
        if row["destination_id"] in (1, 2, 3)
    ]
    result = recommend_itinerary(
        _candidates(),
        interests=[],
        notes=None,
        area=None,
        days=1,
        travelers=2,
        budget_php=1.0,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
        selected_destination_ids=[1, 2, 3],
    )

    assert {stop["destination_id"] for stop in result.stops} == {1, 2, 3}
    assert result.total_cost_php > result.budget_php
    assert result.warnings
    # The selected rows are still the ones the caller asked for.
    assert len(selected) == 3


def test_days_and_legs_include_the_return_home():
    result = recommend_itinerary(
        _candidates(),
        interests=[],
        notes=None,
        area=None,
        days=2,
        travelers=1,
        budget_php=100000,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
    )

    assert len(result.days) == 2
    assert result.legs
    assert result.legs[-1]["to"] == START["name"]
    assert result.days[-1]["returns_home"] is True
    assert result.days[0]["overnight_town"]
    assert sum(day["distance_km"] for day in result.days) == pytest.approx(
        result.distance_km, abs=0.02
    )

