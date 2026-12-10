"""Content-based auto-itinerary recommendation.

The recommender is deliberately backend-only and explainable:

1. filter approved destinations by area / interests;
2. rank them with TF-IDF text similarity, community rating and category match;
3. build a diverse stop list;
4. order it with the shared route planner;
5. price the trip with the Decision Tree fuel model plus destination costs;
6. drop the weakest stop until the total fits the budget.

It is a *recommender*, not a second predictive model: the Decision Tree is used
for the fuel part of the budget, while destination choice uses the same
content-based approach the thesis describes for a small catalogue.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from src import categories
from src.services.fuel_estimation import FuelPrediction, estimate_fuel
from src.services.route_planner import (
    haversine_km,
    optimize,
    route_distance_km,
    travel_time_minutes,
)

DEFAULT_MEAL_PER_DAY_PER_TRAVELER = 250.0
DEFAULT_LODGING_PER_NIGHT = 1200.0
DEFAULT_VISIT_MINUTES = 60
MAX_STOPS = 12
MIN_STOPS = 2

# Categories that should not become sightseeing stops.
EXCLUDED_CATEGORIES = {
    categories.HOTEL,
    categories.TRANSIENT,
    categories.GAS_STATION,
}

INTEREST_CATEGORIES: dict[str, set[str]] = {
    "historical": {
        categories.HISTORICAL_LANDMARK,
        categories.TOURIST_DESTINATION,
        categories.TOURIST_ATTRACTION,
        categories.RELIGIOUS_SITE,
    },
    "culture": {
        categories.HISTORICAL_LANDMARK,
        categories.TOURIST_DESTINATION,
        categories.TOURIST_ATTRACTION,
    },
    "beach": set(),
    "nature": {categories.PARK, categories.TOURIST_ATTRACTION},
    "food": set(categories.FOOD_CATEGORIES),
    "religious": {categories.RELIGIOUS_SITE},
    "museum": {categories.TOURIST_ATTRACTION, categories.HISTORICAL_LANDMARK},
}

INTEREST_KEYWORDS: dict[str, tuple[str, ...]] = {
    "historical": ("historical", "heritage", "ancestral", "colonial", "old", "ruins"),
    "culture": ("culture", "traditional", "pottery", "craft", "local"),
    "beach": ("beach", "shore", "sea", "ocean", "coast", "sand", "island"),
    "nature": ("nature", "waterfall", "falls", "mountain", "hike", "forest", "river"),
    "food": ("food", "eat", "restaurant", "cafe", "bagnet", "empanada", "meal"),
    "religious": ("church", "cathedral", "religious", "shrine"),
    "museum": ("museum", "gallery", "exhibit"),
}

CATEGORY_VISIT_MINUTES: dict[str, int] = {
    categories.RESTAURANT: 60,
    categories.CAFE: 35,
    categories.RELIGIOUS_SITE: 45,
    categories.HISTORICAL_LANDMARK: 60,
    categories.PARK: 75,
    categories.TOURIST_ATTRACTION: 90,
    categories.TOURIST_DESTINATION: 90,
}

CATEGORY_ENTRANCE_FEE: dict[str, float] = {
    categories.RESTAURANT: 0.0,
    categories.CAFE: 0.0,
    categories.PARK: 30.0,
    categories.TOURIST_ATTRACTION: 50.0,
    categories.TOURIST_DESTINATION: 50.0,
    categories.HISTORICAL_LANDMARK: 40.0,
    categories.RELIGIOUS_SITE: 0.0,
}

CATEGORY_MEAL_COST: dict[str, float] = {
    categories.RESTAURANT: 250.0,
    categories.CAFE: 180.0,
}


@dataclass
class StopCost:
    visit_minutes: int
    entrance_fee: float
    meal_cost: float


@dataclass
class ItineraryResult:
    stops: list[dict]
    days: list[dict]
    legs: list[dict]
    start: dict | None
    distance_km: float
    travel_time_min: int
    fuel: FuelPrediction
    fuel_cost_php: float
    entrance_cost_php: float
    meal_cost_php: float
    lodging_cost_php: float
    total_cost_php: float
    budget_php: float
    remaining_budget_php: float
    vehicle_id: int | None = None
    price_per_liter: float | None = None
    warnings: list[str] = field(default_factory=list)

    def as_dict(self) -> dict:
        return {
            "stops": self.stops,
            "days": self.days,
            "legs": self.legs,
            "start": self.start,
            "distance_km": round(self.distance_km, 2),
            "travel_time_min": self.travel_time_min,
            "predicted_fuel_l": round(self.fuel.liters, 4),
            "fuel_cost_php": round(self.fuel_cost_php, 2),
            "entrance_cost_php": round(self.entrance_cost_php, 2),
            "meal_cost_php": round(self.meal_cost_php, 2),
            "lodging_cost_php": round(self.lodging_cost_php, 2),
            "total_cost_php": round(self.total_cost_php, 2),
            "budget_php": round(self.budget_php, 2),
            "remaining_budget_php": round(self.remaining_budget_php, 2),
            "vehicle_id": self.vehicle_id,
            "price_per_liter": (
                round(self.price_per_liter, 2)
                if self.price_per_liter is not None
                else None
            ),
            "method": self.fuel.method,
            "model_version": self.fuel.model_version,
            "fallback_reason": self.fuel.fallback_reason,
            "warnings": self.warnings,
        }


def stop_cost(destination: dict) -> StopCost:
    """Per-stop estimate, using Admin values first and labelled defaults."""
    category = destination.get("category") or categories.OTHER
    visit = destination.get("estimated_visit_minutes")
    entrance = destination.get("entrance_fee_php")
    meal = destination.get("avg_meal_cost_php")
    return StopCost(
        visit_minutes=int(visit) if visit is not None else CATEGORY_VISIT_MINUTES.get(
            category, DEFAULT_VISIT_MINUTES
        ),
        entrance_fee=(
            float(entrance)
            if entrance is not None
            else CATEGORY_ENTRANCE_FEE.get(category, 0.0)
        ),
        meal_cost=(
            float(meal) if meal is not None else CATEGORY_MEAL_COST.get(category, 0.0)
        ),
    )


def _candidate_text(destination: dict) -> str:
    return " ".join(
        str(destination.get(key) or "")
        for key in ("name", "category", "town", "description")
    )


def _interest_match(destination: dict, interests: list[str]) -> float:
    if not interests:
        return 0.0
    category = destination.get("category") or ""
    haystack = _candidate_text(destination).lower()
    matches = 0
    for interest in interests:
        key = interest.strip().lower()
        if category in INTEREST_CATEGORIES.get(key, set()):
            matches += 1
            continue
        if any(word in haystack for word in INTEREST_KEYWORDS.get(key, ())):
            matches += 1
    return matches / max(1, len(interests))


def score_candidates(
    candidates: list[dict],
    *,
    interests: list[str],
    notes: str | None,
    area: str | None,
) -> list[dict]:
    """Rank candidates in place-safe copies, highest score first."""
    if not candidates:
        return []

    query_parts = [*interests]
    if notes and notes.strip():
        query_parts.append(notes.strip())
    query = " ".join(query_parts).strip()

    similarities = [0.0] * len(candidates)
    if query and len(candidates) > 1:
        try:
            from sklearn.feature_extraction.text import TfidfVectorizer
            from sklearn.metrics.pairwise import cosine_similarity

            vectorizer = TfidfVectorizer(stop_words="english")
            matrix = vectorizer.fit_transform(
                [_candidate_text(candidate) for candidate in candidates]
            )
            query_vector = vectorizer.transform([query])
            similarities = [
                float(value)
                for value in cosine_similarity(query_vector, matrix).flatten()
            ]
        except Exception:  # noqa: BLE001 - ranking must not break the endpoint
            similarities = [0.0] * len(candidates)

    scored = []
    area_text = (area or "").strip().lower()
    for index, candidate in enumerate(candidates):
        rating = float(candidate.get("rating") or 0.0)
        match = _interest_match(candidate, interests)
        area_bonus = (
            0.08
            if area_text and area_text in str(candidate.get("town") or "").lower()
            else 0.0
        )
        score = (
            0.55 * similarities[index]
            + 0.25 * (rating / 5.0)
            + 0.20 * match
            + area_bonus
        )
        row = dict(candidate)
        row["_score"] = round(score, 6)
        row["_match"] = match
        scored.append(row)

    scored.sort(key=lambda row: row["_score"], reverse=True)
    return scored


def candidate_recommendations(
    candidates: list[dict],
    *,
    interests: list[str],
    notes: str | None,
    area: str | None,
    travelers: int,
    vehicle: dict,
    price_per_liter: float,
    start: dict | None = None,
) -> list[dict]:
    """Rank destinations for the picker without building an itinerary.

    Each row carries the reasons and the whole round-trip cost the Traveler
    needs to choose: distance from the start, entrance for the party, one meal
    each, and the fuel for the drive there and back.
    """
    usable = [
        candidate
        for candidate in candidates
        if (candidate.get("category") or categories.OTHER) not in EXCLUDED_CATEGORIES
    ]
    scored = score_candidates(
        usable, interests=interests, notes=notes, area=area
    )

    rows: list[dict] = []
    for candidate in scored:
        cost = stop_cost(candidate)
        distance = 0.0
        if start is not None:
            distance = 2 * haversine_km(
                float(start["latitude"]),
                float(start["longitude"]),
                float(candidate["latitude"]),
                float(candidate["longitude"]),
            )
        prediction = estimate_fuel(
            distance,
            float(vehicle["rated_efficiency"]),
            vehicle=vehicle,
        )
        fuel_cost = prediction.liters * price_per_liter
        entrance_total = cost.entrance_fee * travelers
        meal_total = cost.meal_cost * travelers
        match = float(candidate.get("_match") or 0.0)
        if match >= 1:
            reason = f"Matches all {len(interests)} interests"
        elif match > 0:
            reason = "Matches one of your interests"
        elif float(candidate.get("rating") or 0) >= 4.5:
            reason = "Highly rated by travelers"
        else:
            reason = f"{candidate.get('category') or 'Destination'} in {candidate.get('town') or 'the district'}"

        rows.append(
            {
                "destination_id": candidate.get("destination_id"),
                "name": candidate.get("name"),
                "category": candidate.get("category"),
                "town": candidate.get("town"),
                "description": candidate.get("description"),
                "latitude": candidate.get("latitude"),
                "longitude": candidate.get("longitude"),
                "rating": float(candidate.get("rating") or 0.0),
                "estimated_visit_minutes": cost.visit_minutes,
                "entrance_fee_php": round(cost.entrance_fee, 2),
                "avg_meal_cost_php": round(cost.meal_cost, 2),
                "distance_km": round(distance, 2),
                "entrance_total_php": round(entrance_total, 2),
                "meal_total_php": round(meal_total, 2),
                "fuel_cost_php": round(fuel_cost, 2),
                "estimated_trip_cost_php": round(
                    fuel_cost + entrance_total + meal_total, 2
                ),
                "score": round(float(candidate.get("_score") or 0.0), 4),
                "reason": reason,
                "method": prediction.method,
                "model_version": prediction.model_version,
                "fallback_reason": prediction.fallback_reason,
            }
        )
    return rows


def _diverse_selection(scored: list[dict], *, max_stops: int, interests: list[str]) -> list[dict]:
    """Greedy selection with a per-category cap and a food stop when wanted."""
    selected: list[dict] = []
    per_category: dict[str, int] = {}
    cap = 2 if max_stops >= 5 else 1
    for candidate in scored:
        category = candidate.get("category") or categories.OTHER
        if per_category.get(category, 0) >= cap:
            continue
        selected.append(candidate)
        per_category[category] = per_category.get(category, 0) + 1
        if len(selected) >= max_stops:
            break

    if len(selected) < MIN_STOPS:
        for candidate in scored:
            if candidate not in selected:
                selected.append(candidate)
            if len(selected) >= MIN_STOPS:
                break

    wants_food = any(interest.lower() == "food" for interest in interests)
    if wants_food and not any(
        (candidate.get("category") or "") in categories.FOOD_CATEGORIES
        for candidate in selected
    ):
        food = next(
            (
                candidate
                for candidate in scored
                if (candidate.get("category") or "") in categories.FOOD_CATEGORIES
            ),
            None,
        )
        if food is not None:
            if len(selected) >= max_stops:
                selected.pop()
            selected.append(food)

    return selected


def _points(ordered: list[dict], start: dict | None) -> list[dict]:
    """Route points, including the drive home when a start is known.

    A trip is not over at the last stop: the Traveler still has to drive back.
    Counting the return leg keeps the fuel figure and the budget honest.
    """
    points = list(ordered)
    if start is not None:
        points = [start, *points, start]
    return points


def _costs(
    ordered: list[dict],
    *,
    vehicle: dict,
    price_per_liter: float,
    days: int,
    travelers: int,
    lodging_per_night_php: float | None,
    start: dict | None,
) -> tuple[float, FuelPrediction, float, float, float, float, float]:
    distance = route_distance_km(_points(ordered, start))
    prediction = estimate_fuel(
        distance,
        float(vehicle["rated_efficiency"]),
        vehicle=vehicle,
    )
    fuel_cost = prediction.liters * price_per_liter
    entrance = sum(stop_cost(stop).entrance_fee for stop in ordered) * travelers
    food_stops = [
        stop for stop in ordered if (stop.get("category") or "") in categories.FOOD_CATEGORIES
    ]
    # A selected food stop prices one meal for the party. A multi-day trip
    # still needs meals every day, so never let the explicit stops undercut
    # the labelled per-day allowance.
    meals = sum(stop_cost(stop).meal_cost for stop in food_stops) * travelers
    meals = max(meals, days * travelers * DEFAULT_MEAL_PER_DAY_PER_TRAVELER)
    lodging = 0.0
    if days > 1:
        nightly = (
            float(lodging_per_night_php)
            if lodging_per_night_php is not None
            else DEFAULT_LODGING_PER_NIGHT
        )
        lodging = nightly * (days - 1)
    total = fuel_cost + entrance + meals + lodging
    return distance, prediction, fuel_cost, entrance, meals, lodging, total


def recommend_itinerary(
    candidates: list[dict],
    *,
    interests: list[str],
    notes: str | None,
    area: str | None,
    days: int,
    travelers: int,
    budget_php: float,
    vehicle: dict,
    price_per_liter: float,
    start: dict | None = None,
    max_stops: int | None = None,
    lodging_per_night_php: float | None = None,
    selected_destination_ids: list[int] | None = None,
) -> ItineraryResult:
    """Build the best feasible itinerary for one structured request.

    With ``selected_destination_ids`` the Traveler's own picks are priced and
    ordered; otherwise the recommender chooses a diverse, budget-aware set.
    Manual picks are never silently dropped — an over-budget result is returned
    with a warning instead.
    """
    usable = [
        candidate
        for candidate in candidates
        if (candidate.get("category") or categories.OTHER) not in EXCLUDED_CATEGORIES
    ]
    if len(usable) < MIN_STOPS:
        raise ValueError("At least two destinations are needed to recommend a trip.")

    scored = score_candidates(
        usable, interests=interests, notes=notes, area=area
    )
    manual = selected_destination_ids is not None
    if manual:
        wanted = set(selected_destination_ids or [])
        selected = [
            candidate
            for candidate in scored
            if int(candidate.get("destination_id")) in wanted
        ]
        if len(selected) < 1:
            raise ValueError("None of the selected destinations are available.")
    else:
        limit = max_stops or min(MAX_STOPS, max(MIN_STOPS, days * 3))
        limit = max(MIN_STOPS, min(MAX_STOPS, limit))
        selected = _diverse_selection(
            scored, max_stops=limit, interests=interests
        )

    warnings: list[str] = []
    ordered = optimize(selected, start)
    (
        distance,
        prediction,
        fuel_cost,
        entrance,
        meals,
        lodging,
        total,
    ) = _costs(
        ordered,
        vehicle=vehicle,
        price_per_liter=price_per_liter,
        days=days,
        travelers=travelers,
        lodging_per_night_php=lodging_per_night_php,
        start=start,
    )

    # In automatic mode drop the weakest stop until the total fits, always
    # keeping at least two stops. A manual selection is left intact so the
    # Traveler sees the real cost of what they chose.
    while not manual and total > budget_php and len(selected) > MIN_STOPS:
        weakest = min(selected, key=lambda candidate: candidate.get("_score", 0.0))
        selected.remove(weakest)
        ordered = optimize(selected, start)
        (
            distance,
            prediction,
            fuel_cost,
            entrance,
            meals,
            lodging,
            total,
        ) = _costs(
            ordered,
            vehicle=vehicle,
            price_per_liter=price_per_liter,
            days=days,
            travelers=travelers,
            lodging_per_night_php=lodging_per_night_php,
            start=start,
        )

    if prediction.used_fallback:
        warnings.append(
            "Fuel uses the labelled formula fallback because the Decision Tree "
            "model is not available."
        )
    if total > budget_php:
        warnings.append(
            "The recommended route exceeds the budget. Increase the budget or "
            "remove a stop."
        )

    nightly = (
        float(lodging_per_night_php)
        if lodging_per_night_php is not None
        else DEFAULT_LODGING_PER_NIGHT
    )
    stops = []
    for index, destination in enumerate(ordered):
        cost = stop_cost(destination)
        day_index = min(days - 1, index * days // max(1, len(ordered)))
        stops.append(
            {
                "destination_id": destination.get("destination_id"),
                "name": destination.get("name"),
                "category": destination.get("category"),
                "town": destination.get("town"),
                "description": destination.get("description"),
                "latitude": destination.get("latitude"),
                "longitude": destination.get("longitude"),
                "stop_order": index + 1,
                "day": day_index + 1,
                "estimated_visit_minutes": cost.visit_minutes,
                "entrance_fee_php": round(cost.entrance_fee, 2),
                "avg_meal_cost_php": round(cost.meal_cost, 2),
                "score": round(float(destination.get("_score") or 0.0), 4),
            }
        )

    # Legs come from the same ordered points the fuel figure uses, so the
    # itinerary, distance, and budget can never disagree.
    points = _points(ordered, start)
    legs: list[dict] = []
    for first, second in zip(points, points[1:]):
        km = haversine_km(
            float(first["latitude"]),
            float(first["longitude"]),
            float(second["latitude"]),
            float(second["longitude"]),
        )
        legs.append(
            {
                "from": first.get("name") or "Starting point",
                "to": second.get("name") or "Starting point",
                "km": round(km, 2),
                "minutes": travel_time_minutes(km),
            }
        )

    day_groups = []
    for day in range(1, days + 1):
        day_stops = [stop for stop in stops if stop["day"] == day]
        # A leg belongs to the day of the stop it arrives at; the final drive
        # home belongs to the last day.
        day_legs = [
            leg
            for leg in legs
            if next(
                (
                    stop["day"]
                    for stop in stops
                    if stop["name"] == leg["to"]
                ),
                days,
            )
            == day
        ]
        overnight_town = day_stops[-1]["town"] if day_stops else None
        day_groups.append(
            {
                "day": day,
                "stops": day_stops,
                "legs": day_legs,
                "distance_km": round(
                    sum(float(leg["km"]) for leg in day_legs), 2
                ),
                "visit_minutes": sum(
                    int(stop["estimated_visit_minutes"]) for stop in day_stops
                ),
                "returns_home": day == days,
                "overnight_town": (
                    overnight_town if day < days else None
                ),
                "overnight_cost_php": (
                    round(nightly, 2) if day < days else 0.0
                ),
            }
        )

    return ItineraryResult(
        stops=stops,
        days=day_groups,
        legs=legs,
        start=start,
        distance_km=distance,
        travel_time_min=travel_time_minutes(distance),
        fuel=prediction,
        fuel_cost_php=fuel_cost,
        entrance_cost_php=entrance,
        meal_cost_php=meals,
        lodging_cost_php=lodging,
        total_cost_php=total,
        budget_php=budget_php,
        remaining_budget_php=budget_php - total,
        vehicle_id=vehicle.get("vehicle_id"),
        price_per_liter=price_per_liter,
        warnings=warnings,
    )


def category_defaults() -> dict:
    """Expose defaults so the UI/API can explain where a cost came from."""
    return {
        "visit_minutes": {
            **{category: DEFAULT_VISIT_MINUTES for category in categories.CATEGORIES},
            **CATEGORY_VISIT_MINUTES,
        },
        "entrance_fee_php": {
            **{category: 0.0 for category in categories.CATEGORIES},
            **CATEGORY_ENTRANCE_FEE,
        },
        "meal_cost_php": {
            **{category: 0.0 for category in categories.CATEGORIES},
            **CATEGORY_MEAL_COST,
        },
        "meal_per_day_per_traveler_php": DEFAULT_MEAL_PER_DAY_PER_TRAVELER,
        "lodging_per_night_php": DEFAULT_LODGING_PER_NIGHT,
    }
