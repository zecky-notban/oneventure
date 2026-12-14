"""Decision-Tree-guided auto-itinerary recommendation.

The recommender is deliberately backend-only and explainable:

1. filter approved destinations by area / interests;
2. rank them with TF-IDF text similarity, community rating, category match
   and the fuel the Decision Tree predicts for the drive there and back;
3. build several candidate stop sets (content-first, fuel-thrifty, compact);
4. order each set with the shared route planner and let the fuel model choose
   the cheapest driving order;
5. price every option with the Decision Tree and the cheapest station price
   found along that option's actual route;
6. select the option with the best content value per peso of predicted fuel;
7. drop the weakest stop from an automatic plan until it fits the budget.

The Decision Tree is therefore part of generating the plan, not just a
standalone fuel widget: it ranks destinations, chooses the stop order, scores
the plan options, and prices the route-level fuel budget. ``fuel_estimation``
still supplies the labelled formula fallback when the artifact is missing, and
the response says which path ran.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from src import categories
from src.services.fuel_estimation import FuelPrediction, estimate_fuel
from src.services.fuel_pricing import (
    DISTRICT_PRICE_SOURCE,
    FuelStation,
    RoutePrice,
    district_price,
    select_route_price,
)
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

#: How strongly predicted fuel pulls a destination down the ranking. Small
#: enough that relevance still leads, large enough that a long detour loses to
#: a comparable destination closer to the traveler.
FUEL_RANK_WEIGHT = 0.10

#: Plan-option ordering weight: how much a fuel-thrifty variant discounts a
#: destination for the fuel its round trip would burn.
FUEL_THRIFTY_WEIGHT = 0.35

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
class RouteCost:
    """One ordered route, priced by the fuel model and its station corridor."""

    distance_km: float
    fuel: FuelPrediction
    price: RoutePrice
    fuel_cost_php: float
    entrance_cost_php: float
    meal_cost_php: float
    lodging_cost_php: float
    total_cost_php: float


@dataclass
class PlanOption:
    """One candidate stop set, already ordered and priced."""

    label: str
    selected: list[dict]
    ordered: list[dict]
    costing: RouteCost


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
    fuel_price: RoutePrice | None = None
    plan_method: str = ""
    plan_options_evaluated: int = 0
    plan_selected_reason: str = ""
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
                round(self.fuel_price.price_per_liter, 2)
                if self.fuel_price is not None
                else (
                    round(self.price_per_liter, 2)
                    if self.price_per_liter is not None
                    else None
                )
            ),
            # Where the per-litre figure came from: a station on the drive or
            # the district-wide fallback. The UI explains this, so a route price
            # is never mistaken for a district price.
            "fuel_price": (
                self.fuel_price.as_dict() if self.fuel_price is not None else None
            ),
            # How the plan itself was generated, not just how fuel was priced.
            "plan_method": self.plan_method,
            "plan_options_evaluated": self.plan_options_evaluated,
            "plan_selected_reason": self.plan_selected_reason,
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


def _round_trip_distance(candidate: dict, start: dict | None) -> float:
    if start is None:
        return 0.0
    return 2 * haversine_km(
        float(start["latitude"]),
        float(start["longitude"]),
        float(candidate["latitude"]),
        float(candidate["longitude"]),
    )


def _candidate_fuel(
    candidate: dict,
    *,
    start: dict | None,
    vehicle: dict | None,
    price_per_liter: float | None,
    fuel_stations: list[FuelStation] | None,
) -> tuple[float, float, RoutePrice, FuelPrediction | None]:
    """Distance, litres, route price, and prediction for one round trip."""
    distance = _round_trip_distance(candidate, start)
    prediction = None
    liters = 0.0
    if vehicle is not None:
        prediction = estimate_fuel(
            distance,
            float(vehicle["rated_efficiency"]),
            vehicle=vehicle,
        )
        liters = prediction.liters
    points = (
        [start, candidate, start] if start is not None else [candidate]
    )
    price = select_route_price(
        points,
        fuel_stations or [],
        fallback_price=float(price_per_liter or 0.0),
    )
    return distance, liters, price, prediction


def score_candidates(
    candidates: list[dict],
    *,
    interests: list[str],
    notes: str | None,
    area: str | None,
    vehicle: dict | None = None,
    start: dict | None = None,
    price_per_liter: float | None = None,
    fuel_stations: list[FuelStation] | None = None,
) -> list[dict]:
    """Rank candidates in place-safe copies, highest score first.

    When a vehicle and start point are known, the Decision Tree's predicted
    round-trip fuel becomes a ranking term, so a long detour has to earn its
    place on content. Route station prices are folded in too, which means two
    equally distant stops can still differ by the pump price along the way.
    """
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

    fuel = [
        _candidate_fuel(
            candidate,
            start=start,
            vehicle=vehicle,
            price_per_liter=price_per_liter,
            fuel_stations=fuel_stations,
        )
        for candidate in candidates
    ]
    fuel_costs = [liters * price.price_per_liter for _, liters, price, _ in fuel]
    peak_fuel_cost = max(fuel_costs, default=0.0)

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
        content_score = (
            0.50 * similarities[index]
            + 0.22 * (rating / 5.0)
            + 0.18 * match
            + area_bonus
        )
        # A neutral 0.10 when there is no start/vehicle keeps the score scale
        # stable; otherwise the cheapest-to-reach stop gets the full term.
        fuel_term = (
            FUEL_RANK_WEIGHT * (1.0 - fuel_costs[index] / peak_fuel_cost)
            if peak_fuel_cost > 0
            else FUEL_RANK_WEIGHT
        )
        distance, liters, price, prediction = fuel[index]
        row = dict(candidate)
        row["_content_score"] = round(content_score, 6)
        row["_score"] = round(content_score + fuel_term, 6)
        row["_match"] = match
        row["_fuel_distance_km"] = distance
        row["_fuel_liters"] = liters
        row["_fuel_price"] = price
        row["_fuel_prediction"] = prediction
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
    fuel_stations: list[FuelStation] | None = None,
) -> list[dict]:
    """Rank destinations for the picker without building an itinerary.

    Each row carries the reasons and the whole round-trip cost the Traveler
    needs to choose: distance from the start, entrance for the party, one meal
    each, the Decision Tree's fuel for the drive there and back, and the
    station price found along that round trip.
    """
    usable = [
        candidate
        for candidate in candidates
        if (candidate.get("category") or categories.OTHER) not in EXCLUDED_CATEGORIES
    ]
    scored = score_candidates(
        usable,
        interests=interests,
        notes=notes,
        area=area,
        vehicle=vehicle,
        start=start,
        price_per_liter=price_per_liter,
        fuel_stations=fuel_stations,
    )

    rows: list[dict] = []
    for candidate in scored:
        cost = stop_cost(candidate)
        distance = float(candidate.get("_fuel_distance_km") or 0.0)
        prediction = candidate.get("_fuel_prediction")
        price = candidate.get("_fuel_price") or district_price(price_per_liter)
        liters = float(candidate.get("_fuel_liters") or 0.0)
        fuel_cost = liters * price.price_per_liter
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
                "price_per_liter": round(price.price_per_liter, 2),
                "fuel_price": price.as_dict(),
                "fuel_cost_php": round(fuel_cost, 2),
                "estimated_trip_cost_php": round(
                    fuel_cost + entrance_total + meal_total, 2
                ),
                "score": round(float(candidate.get("_score") or 0.0), 4),
                "reason": reason,
                "method": prediction.method if prediction else None,
                "model_version": (
                    prediction.model_version if prediction else None
                ),
                "fallback_reason": (
                    prediction.fallback_reason if prediction else None
                ),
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
    fuel_stations: list[FuelStation] | None,
    days: int,
    travelers: int,
    lodging_per_night_php: float | None,
    start: dict | None,
) -> RouteCost:
    points = _points(ordered, start)
    distance = route_distance_km(points)
    prediction = estimate_fuel(
        distance,
        float(vehicle["rated_efficiency"]),
        vehicle=vehicle,
    )
    price = select_route_price(
        points,
        fuel_stations or [],
        fallback_price=price_per_liter,
    )
    fuel_cost = prediction.liters * price.price_per_liter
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
    return RouteCost(
        distance_km=distance,
        fuel=prediction,
        price=price,
        fuel_cost_php=fuel_cost,
        entrance_cost_php=entrance,
        meal_cost_php=meals,
        lodging_cost_php=lodging,
        total_cost_php=total,
    )


def _best_ordering(
    selected: list[dict],
    *,
    vehicle: dict,
    price_per_liter: float,
    fuel_stations: list[FuelStation] | None,
    days: int,
    travelers: int,
    lodging_per_night_php: float | None,
    start: dict | None,
) -> tuple[list[dict], RouteCost]:
    """Order a stop set, letting the fuel model choose the cheapest drive.

    The route planner's nearest-neighbour order is compared with the traveler's
    content order (and the reversed anchor order for longer lists). The option
    that burns the least predicted fuel wins, so the Decision Tree decides the
    driving order as well as the fuel bill.
    """
    orders = [optimize(selected, start), list(selected)]
    if len(selected) >= 3:
        orders.append(optimize(list(reversed(selected)), start))

    unique: dict[tuple[int, ...], list[dict]] = {}
    for order in orders:
        key = tuple(int(candidate.get("destination_id")) for candidate in order)
        unique.setdefault(key, order)

    best_order: list[dict] | None = None
    best_cost: RouteCost | None = None
    for order in unique.values():
        costing = _costs(
            order,
            vehicle=vehicle,
            price_per_liter=price_per_liter,
            fuel_stations=fuel_stations,
            days=days,
            travelers=travelers,
            lodging_per_night_php=lodging_per_night_php,
            start=start,
        )
        if best_cost is None or (
            costing.fuel.liters,
            costing.fuel_cost_php,
            costing.distance_km,
        ) < (
            best_cost.fuel.liters,
            best_cost.fuel_cost_php,
            best_cost.distance_km,
        ):
            best_order, best_cost = order, costing

    assert best_order is not None and best_cost is not None
    return best_order, best_cost


def _fit_plan(
    selection: list[dict],
    *,
    budget_php: float,
    vehicle: dict,
    price_per_liter: float,
    fuel_stations: list[FuelStation] | None,
    days: int,
    travelers: int,
    lodging_per_night_php: float | None,
    start: dict | None,
) -> tuple[list[dict], list[dict], RouteCost]:
    """Trim the weakest stop until an automatic plan fits the budget."""
    selected = list(selection)
    while True:
        ordered, costing = _best_ordering(
            selected,
            vehicle=vehicle,
            price_per_liter=price_per_liter,
            fuel_stations=fuel_stations,
            days=days,
            travelers=travelers,
            lodging_per_night_php=lodging_per_night_php,
            start=start,
        )
        if costing.total_cost_php <= budget_php or len(selected) <= MIN_STOPS:
            return selected, ordered, costing
        weakest = min(
            selected,
            key=lambda candidate: (
                float(candidate.get("_score") or 0.0),
                -float(candidate.get("_fuel_liters") or 0.0),
            ),
        )
        selected.remove(weakest)


def _selection_variants(
    scored: list[dict],
    *,
    limit: int,
    interests: list[str],
    start: dict | None,
    vehicle: dict,
) -> list[tuple[str, list[dict]]]:
    """Stop sets worth pricing with the Decision Tree.

    Content-first is the baseline the thesis describes. The fuel-thrifty
    variant discounts a stop for the fuel its round trip burns, and the compact
    variant keeps only relevant stops before ordering them by predicted fuel.
    Every variant still honours the interest rules and the food stop.
    """
    variants: list[tuple[str, list[dict]]] = [
        (
            "content-first",
            _diverse_selection(scored, max_stops=limit, interests=interests),
        )
    ]
    if start is None or vehicle is None:
        return variants

    peak_fuel = max(
        (float(candidate.get("_fuel_liters") or 0.0) for candidate in scored),
        default=0.0,
    )
    if peak_fuel <= 0:
        return variants

    thrifty = sorted(
        scored,
        key=lambda candidate: (
            float(candidate.get("_score") or 0.0)
            - FUEL_THRIFTY_WEIGHT
            * (float(candidate.get("_fuel_liters") or 0.0) / peak_fuel)
        ),
        reverse=True,
    )
    variants.append(
        (
            "fuel-thrifty",
            _diverse_selection(thrifty, max_stops=limit, interests=interests),
        )
    )

    top_score = max(
        (float(candidate.get("_score") or 0.0) for candidate in scored),
        default=0.0,
    )
    relevant = [
        candidate
        for candidate in scored
        if float(candidate.get("_score") or 0.0) >= 0.5 * top_score
    ]
    compact = sorted(
        relevant or scored,
        key=lambda candidate: (
            float(candidate.get("_fuel_liters") or 0.0),
            -float(candidate.get("_score") or 0.0),
        ),
    )
    variants.append(
        (
            "compact",
            _diverse_selection(compact, max_stops=limit, interests=interests),
        )
    )
    return variants


def _plan_rank(option: PlanOption, budget_php: float) -> tuple[float, float, float, float]:
    """Content value per peso of fuel the Decision Tree predicts.

    Content still leads, but a route that burns materially more fuel is worth
    less. The denominator uses the budget, so the penalty only becomes decisive
    when the trip is tight relative to what the traveler can spend.
    """
    content = sum(
        float(candidate.get("_content_score") or candidate.get("_score") or 0.0)
        for candidate in option.selected
    )
    fuel_share = option.costing.fuel_cost_php / max(1.0, budget_php)
    return (
        content / (1.0 + fuel_share),
        content,
        -option.costing.fuel_cost_php,
        -option.costing.distance_km,
    )


def _plan_method_label(prediction: FuelPrediction) -> str:
    if prediction.used_fallback:
        return "fuel-model plan search (Decision Tree unavailable)"
    return "decision-tree plan search"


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
    fuel_stations: list[FuelStation] | None = None,
) -> ItineraryResult:
    """Build the best feasible itinerary for one structured request.

    With ``selected_destination_ids`` the Traveler's own picks are priced and
    ordered; otherwise the recommender prices several Decision-Tree-scored
    stop sets and keeps the best one. Manual picks are never silently dropped
    — an over-budget result is returned with a warning instead.
    """
    usable = [
        candidate
        for candidate in candidates
        if (candidate.get("category") or categories.OTHER) not in EXCLUDED_CATEGORIES
    ]
    if len(usable) < MIN_STOPS:
        raise ValueError("At least two destinations are needed to recommend a trip.")

    scored = score_candidates(
        usable,
        interests=interests,
        notes=notes,
        area=area,
        vehicle=vehicle,
        start=start,
        price_per_liter=price_per_liter,
        fuel_stations=fuel_stations,
    )
    manual = selected_destination_ids is not None
    warnings: list[str] = []

    if manual:
        wanted = set(selected_destination_ids or [])
        selected = [
            candidate
            for candidate in scored
            if int(candidate.get("destination_id")) in wanted
        ]
        if len(selected) < 1:
            raise ValueError("None of the selected destinations are available.")
        ordered, costing = _best_ordering(
            selected,
            vehicle=vehicle,
            price_per_liter=price_per_liter,
            fuel_stations=fuel_stations,
            days=days,
            travelers=travelers,
            lodging_per_night_php=lodging_per_night_php,
            start=start,
        )
        plan_options_evaluated = 1
        plan_selected_reason = (
            "Priced the Traveler's own selection and let the fuel model choose "
            "the cheapest driving order."
        )
    else:
        limit = max_stops or min(MAX_STOPS, max(MIN_STOPS, days * 3))
        limit = max(MIN_STOPS, min(MAX_STOPS, limit))
        variants = _selection_variants(
            scored,
            limit=limit,
            interests=interests,
            start=start,
            vehicle=vehicle,
        )

        options: list[PlanOption] = []
        seen: set[tuple[int, ...]] = set()
        for label, selection in variants:
            selected, ordered, costing = _fit_plan(
                selection,
                budget_php=budget_php,
                vehicle=vehicle,
                price_per_liter=price_per_liter,
                fuel_stations=fuel_stations,
                days=days,
                travelers=travelers,
                lodging_per_night_php=lodging_per_night_php,
                start=start,
            )
            key = tuple(
                int(candidate.get("destination_id")) for candidate in ordered
            )
            if key in seen:
                continue
            seen.add(key)
            options.append(
                PlanOption(
                    label=label,
                    selected=selected,
                    ordered=ordered,
                    costing=costing,
                )
            )

        feasible = [
            option
            for option in options
            if option.costing.total_cost_php <= budget_php
        ]
        pool = feasible or options
        best = max(pool, key=lambda option: _plan_rank(option, budget_php))
        selected, ordered, costing = best.selected, best.ordered, best.costing
        plan_options_evaluated = len(options)
        if feasible:
            plan_selected_reason = (
                f"Priced {len(options)} route option"
                f"{'' if len(options) == 1 else 's'} with the fuel model and "
                f"chose the {best.label} plan with the best content value per "
                f"peso of predicted fuel."
            )
        else:
            plan_selected_reason = (
                f"Priced {len(options)} route option"
                f"{'' if len(options) == 1 else 's'} with the fuel model; none "
                f"fits the budget, so the lowest-cost {best.label} plan is "
                f"shown with a warning."
            )

    if costing.fuel.used_fallback:
        warnings.append(
            "Fuel uses the labelled formula fallback because the Decision Tree "
            "model is not available."
        )
    if fuel_stations and costing.price.source == DISTRICT_PRICE_SOURCE:
        warnings.append(
            "No station with a published "
            f"{vehicle.get('fuel_type') or 'fuel'} price sits on this route, so "
            "fuel uses the district-wide price."
        )
    if costing.total_cost_php > budget_php:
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
        distance_km=costing.distance_km,
        travel_time_min=travel_time_minutes(costing.distance_km),
        fuel=costing.fuel,
        fuel_cost_php=costing.fuel_cost_php,
        entrance_cost_php=costing.entrance_cost_php,
        meal_cost_php=costing.meal_cost_php,
        lodging_cost_php=costing.lodging_cost_php,
        total_cost_php=costing.total_cost_php,
        budget_php=budget_php,
        remaining_budget_php=budget_php - costing.total_cost_php,
        vehicle_id=vehicle.get("vehicle_id"),
        price_per_liter=costing.price.price_per_liter,
        fuel_price=costing.price,
        plan_method=_plan_method_label(costing.fuel),
        plan_options_evaluated=plan_options_evaluated,
        plan_selected_reason=plan_selected_reason,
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
