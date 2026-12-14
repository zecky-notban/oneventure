"""Tests for the backend auto-itinerary recommender.

These exercise the pure planning logic with in-memory candidates, so they do
not need the database. The Decision Tree tests train a tiny real artifact in a
temporary directory; the rest stay on the labelled formula fallback.
"""

from __future__ import annotations

import pytest

from src import categories
from src.services import fuel_estimation
from src.services.fuel_pricing import (
    DISTRICT_PRICE_SOURCE,
    ROUTE_STATION_SOURCE,
    FuelStation,
)
from src.services.itinerary_recommender import (
    DEFAULT_LODGING_PER_NIGHT,
    DEFAULT_MEAL_PER_DAY_PER_TRAVELER,
    candidate_recommendations,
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
        "ONEVENTURE_FUEL_MODEL_PATH", str(tmp_path / "no-artifact.joblib")
    )
    monkeypatch.setenv(
        "ONEVENTURE_FUEL_MODEL_METADATA", str(tmp_path / "no-artifact.json")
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
    # The same two picks are priced with and without a known start, so the
    # only difference is the drive home — which must be counted.
    picks = [1, 2]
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
        selected_destination_ids=picks,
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
        selected_destination_ids=picks,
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



# --- Decision-Tree-guided plan generation (compliance item 1) ---------------


def _plan_search_candidates() -> list[dict]:
    """A catalogue where content and fuel disagree.

    The far museum has the best rating, so a content-only ranking would send
    the traveler 110 km round trip. The near stops are plainly rated, so a
    fuel-aware ranking can keep the trip local when the budget is tight.
    """
    far = _candidate(
        22,
        "Far Museum",
        categories.TOURIST_ATTRACTION,
        rating=5.0,
        town="Paoay",
        latitude=18.06,
        longitude=120.52,
    )
    near_garden = _candidate(
        21,
        "Near Garden",
        categories.PARK,
        rating=2.0,
        latitude=17.58,
        longitude=120.39,
    )
    near_chapel = _candidate(
        23,
        "Near Chapel",
        categories.RELIGIOUS_SITE,
        rating=2.0,
        latitude=17.581,
        longitude=120.391,
    )
    near_shrine = _candidate(
        24,
        "Near Shrine",
        categories.TOURIST_DESTINATION,
        rating=2.0,
        latitude=17.582,
        longitude=120.392,
    )
    # The far stop is listed first: without the fuel term, list order would
    # decide the content tie-break in its favour.
    return [far, near_garden, near_chapel, near_shrine]


def test_the_fuel_term_ranks_a_closer_stop_above_an_equally_rated_far_one():
    """Equal content, unequal fuel: the Decision Tree's prediction decides."""
    # Content alone (0.22 for the far 5.0-rated museum vs 0.132 for each 3.0-rated
    # near stop) would rank the far museum first. The fuel term adds ~0.10 for a
    # stop the tree says is cheap to reach, which flips the ranking.
    far = _candidate(
        22,
        "Far Museum",
        categories.TOURIST_ATTRACTION,
        rating=5.0,
        town="Paoay",
        latitude=18.06,
        longitude=120.52,
    )
    near_garden = _candidate(
        21, "Near Garden", categories.PARK, rating=3.0,
        latitude=17.58, longitude=120.39,
    )
    near_chapel = _candidate(
        23, "Near Chapel", categories.RELIGIOUS_SITE, rating=3.0,
        latitude=17.581, longitude=120.391,
    )
    result = recommend_itinerary(
        [far, near_garden, near_chapel],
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

    # The far museum stays home; the two cheap-to-reach stops make the plan.
    assert {stop["destination_id"] for stop in result.stops} == {21, 23}
    assert result.distance_km < 10.0


def test_tight_budget_lets_the_decision_tree_choose_a_cheaper_plan():
    """The fuel model's pricing, not just the ranking, picks the plan."""
    result = recommend_itinerary(
        _plan_search_candidates(),
        interests=[],
        notes=None,
        area=None,
        days=1,
        travelers=1,
        budget_php=700.0,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
    )

    # Both priced options fit after trimming; the fuel model's cost per option
    # is what separates them, so the near plan wins on value per peso.
    assert result.total_cost_php <= result.budget_php
    assert {stop["destination_id"] for stop in result.stops} == {21, 23, 24}
    assert result.plan_options_evaluated == 2
    assert "fuel" in result.plan_selected_reason.lower()


def test_generous_budget_keeps_the_higher_content_plan():
    """Content still leads when fuel is cheap relative to the budget."""
    result = recommend_itinerary(
        _plan_search_candidates(),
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

    assert {stop["destination_id"] for stop in result.stops} == {21, 22, 23}
    assert result.plan_options_evaluated == 2


def test_the_plan_search_reports_what_it_priced():
    result = recommend_itinerary(
        _plan_search_candidates(),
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

    assert result.plan_options_evaluated >= 2
    assert result.plan_selected_reason
    # These tests run on the labelled fallback, so the plan is honest about it.
    assert result.plan_method == (
        "fuel-model plan search (Decision Tree unavailable)"
    )
    assert result.warnings


def test_the_decision_tree_drives_the_plan_when_the_artifact_exists(
    tmp_path, monkeypatch
):
    """End-to-end at service level: a real tree trains, loads, and plans."""
    import json

    import numpy as np
    import pandas as pd

    from ml.train_fuel_model import train

    rng = np.random.default_rng(7)
    rows = 80
    efficiency = rng.uniform(6.0, 20.0, rows)
    displacement = rng.integers(900, 3000, rows)
    model_year = rng.integers(2000, 2025, rows)
    vehicle_type = rng.choice(["sedan", "suv", "van", "motorcycle"], rows)
    fuel_type = rng.choice(["gasoline", "diesel"], rows)
    transmission = rng.choice(["manual", "automatic", "cvt"], rows)
    rate = (
        100.0 / efficiency
        + displacement / 12000.0
        + (model_year < 2010) * 0.4
        + rng.normal(0, 0.05, rows)
    )
    csv_path = tmp_path / "fuel.csv"
    pd.DataFrame(
        {
            "rated_efficiency": efficiency,
            "engine_displacement_cc": displacement,
            "model_year": model_year,
            "vehicle_type": vehicle_type,
            "fuel_type": fuel_type,
            "transmission": transmission,
            "fuel_l_per_100km": rate,
        }
    ).to_csv(csv_path, index=False)

    model_path = tmp_path / "tree.joblib"
    meta_path = tmp_path / "tree.metadata.json"
    metadata = train(csv_path, out_path=model_path, meta_path=meta_path, min_rows=20)

    monkeypatch.setenv("ONEVENTURE_FUEL_MODEL_PATH", str(model_path))
    monkeypatch.setenv("ONEVENTURE_FUEL_MODEL_METADATA", str(meta_path))
    clear_model_cache()
    try:
        result = recommend_itinerary(
            _plan_search_candidates(),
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
    finally:
        clear_model_cache()

    assert result.fuel.method == fuel_estimation.DECISION_TREE_METHOD_LABEL
    assert result.fuel.fallback_reason is None
    assert result.fuel.model_version == metadata["model_version"]
    assert result.plan_method == "decision-tree plan search"
    assert result.fuel_cost_php == pytest.approx(
        result.fuel.liters * result.price_per_liter, rel=1e-9
    )


# --- Route-aware fuel pricing (compliance item 6) ---------------------------


def _station(
    destination_id: int,
    name: str,
    latitude: float,
    longitude: float,
    price_per_liter: float,
) -> FuelStation:
    return FuelStation(
        destination_id=destination_id,
        name=name,
        town="Ilocos Sur",
        latitude=latitude,
        longitude=longitude,
        fuel_type="gasoline",
        price_per_liter=price_per_liter,
    )


def test_fuel_is_priced_at_the_cheapest_station_along_the_route():
    route_stops = [
        _candidate(31, "Highway Stop A", categories.TOURIST_ATTRACTION,
                   latitude=17.60, longitude=120.395),
        _candidate(32, "Highway Stop B", categories.RELIGIOUS_SITE,
                   latitude=17.628, longitude=120.4032),
    ]
    stations = [
        _station(41, "Test Cheap Station", 17.59, 120.393, 40.0),
        _station(42, "Test Pricey Station", 17.62, 120.40, 80.0),
        # Far cheaper, but nowhere near the drive: it must not be chosen.
        _station(43, "Test Far Cheap Station", 17.30, 120.30, 10.0),
    ]

    result = recommend_itinerary(
        route_stops,
        interests=[],
        notes=None,
        area=None,
        days=1,
        travelers=1,
        budget_php=100000,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
        selected_destination_ids=[31, 32],
        fuel_stations=stations,
    )

    assert result.fuel_price is not None
    assert result.fuel_price.source == ROUTE_STATION_SOURCE
    assert result.fuel_price.station is not None
    assert result.fuel_price.station.name == "Test Cheap Station"
    assert result.price_per_liter == pytest.approx(40.0)
    assert result.fuel_price.stations_considered == 2
    assert result.fuel_price.corridor_min_php == pytest.approx(40.0)
    assert result.fuel_price.corridor_max_php == pytest.approx(80.0)
    assert result.fuel_cost_php == pytest.approx(
        result.fuel.liters * 40.0, rel=1e-9
    )
    # The district price is reported alongside so the saving is visible.
    assert result.fuel_price.district_price_php == pytest.approx(PRICE)


def test_fuel_falls_back_to_the_district_price_without_a_route_station():
    route_stops = [
        _candidate(31, "Highway Stop A", categories.TOURIST_ATTRACTION,
                   latitude=17.60, longitude=120.395),
        _candidate(32, "Highway Stop B", categories.RELIGIOUS_SITE,
                   latitude=17.628, longitude=120.4032),
    ]
    stations = [_station(43, "Test Far Cheap Station", 17.30, 120.30, 10.0)]

    result = recommend_itinerary(
        route_stops,
        interests=[],
        notes=None,
        area=None,
        days=1,
        travelers=1,
        budget_php=100000,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
        selected_destination_ids=[31, 32],
        fuel_stations=stations,
    )

    assert result.fuel_price is not None
    assert result.fuel_price.source == DISTRICT_PRICE_SOURCE
    assert result.fuel_price.station is None
    assert result.price_per_liter == pytest.approx(PRICE)
    assert any("district-wide price" in warning for warning in result.warnings)


def test_candidate_rows_carry_their_route_fuel_price():
    rows = candidate_recommendations(
        _candidates(),
        interests=["historical"],
        notes=None,
        area=None,
        travelers=2,
        vehicle=VEHICLE,
        price_per_liter=PRICE,
        start=START,
        fuel_stations=[
            _station(41, "Test Cheap Station", 17.585, 120.392, 40.0),
        ],
    )

    assert rows
    for row in rows:
        assert row["fuel_price"]["source"] in (ROUTE_STATION_SOURCE, DISTRICT_PRICE_SOURCE)
        assert row["fuel_cost_php"] >= 0
        assert row["estimated_trip_cost_php"] == pytest.approx(
            row["fuel_cost_php"] + row["entrance_total_php"] + row["meal_total_php"]
        )
    # The near historical stop drives past the cheap station; the far one does
    # not, so their round-trip fuel prices can differ even at the same litres.
    near = next(row for row in rows if row["destination_id"] == 1)
    assert near["fuel_price"]["station"]["name"] == "Test Cheap Station"
    assert near["price_per_liter"] == pytest.approx(40.0)
