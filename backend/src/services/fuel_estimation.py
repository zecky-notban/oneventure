"""Fuel estimation: Decision Tree first, labelled formula fallback.

The Decision Tree is the authoritative model (``ml_prediction.py``).  Until its
artifact exists, or if it cannot be loaded, :func:`estimate_fuel` returns the
transparent formula estimate and records why.  Callers should use the returned
``method``/``model_version`` metadata rather than assuming which path ran.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

# Bounds for a Traveler's own fuel entry. A segment cannot plausibly burn more
# than 2 L/km (plus a few litres of headroom) or travel more than 100 km on a
# litre of fuel, so anything outside that is treated as a typo.
MAX_PLAUSIBLE_L_PER_KM = 2.0
MAX_PLAUSIBLE_KM_PER_L = 100.0
REPORTED_HEADROOM_L = 5.0
MAX_REPORTED_L = 500.0

FORMULA_METHOD_LABEL = "formula-based (distance / rated efficiency)"
DECISION_TREE_METHOD_LABEL = "decision-tree regressor (scikit-learn)"


@dataclass(frozen=True)
class FuelPrediction:
    """The estimate plus provenance, so every response can explain itself."""

    liters: float
    method: str
    model_version: str | None = None
    fallback_reason: str | None = None

    @property
    def used_fallback(self) -> bool:
        return self.fallback_reason is not None


def formula_liters(distance_km: float, efficiency_km_per_l: float) -> float:
    """Formula-based consumption: distance / efficiency."""
    if efficiency_km_per_l <= 0:
        raise ValueError("Vehicle efficiency must be greater than 0 km/L.")
    return distance_km / efficiency_km_per_l


def fuel_cost(liters: float, price_per_liter: float) -> float:
    """Formula-based cost: consumption x price per liter."""
    return liters * price_per_liter


def liters_per_km(efficiency_km_per_l: float) -> float:
    """Consumption per kilometre (L/km) for the selected vehicle."""
    if efficiency_km_per_l <= 0:
        raise ValueError("Vehicle efficiency must be greater than 0 km/L.")
    return 1.0 / efficiency_km_per_l


def estimate_fuel(
    distance_km: float,
    efficiency_km_per_l: float,
    *,
    vehicle: dict | None = None,
    method: str = "decision_tree",
    allow_fallback: bool = True,
) -> FuelPrediction:
    """Estimate fuel with the Decision Tree, falling back to the formula.

    ``method="formula"`` forces the formula (used by tests and by an explicit
    cold-start request).  ``method="decision_tree"`` is the production default.
    """
    if method == "formula":
        return FuelPrediction(
            liters=formula_liters(distance_km, efficiency_km_per_l),
            method=FORMULA_METHOD_LABEL,
        )

    try:
        from src.services.ml_prediction import load_model, predict_liters

        loaded = load_model()
        liters = predict_liters(
            distance_km=distance_km,
            efficiency_km_per_l=efficiency_km_per_l,
            vehicle=vehicle,
        )
        return FuelPrediction(
            liters=liters,
            method=DECISION_TREE_METHOD_LABEL,
            model_version=loaded.version,
        )
    except Exception as error:  # noqa: BLE001 - fallback must not break the API
        # ModelNotTrainedError / ModelSchemaError are expected cold-start
        # states. Any other model failure is also surfaced as a fallback
        # reason instead of taking the whole endpoint down.
        if not allow_fallback:
            raise
        reason = str(error) or error.__class__.__name__
        return FuelPrediction(
            liters=formula_liters(distance_km, efficiency_km_per_l),
            method=FORMULA_METHOD_LABEL,
            fallback_reason=reason,
        )


def estimate_liters(
    distance_km: float,
    efficiency_km_per_l: float,
    *,
    vehicle: dict | None = None,
    method: str = "decision_tree",
    allow_fallback: bool = True,
) -> float:
    """Backwards-compatible litres-only wrapper around :func:`estimate_fuel`."""
    return estimate_fuel(
        distance_km,
        efficiency_km_per_l,
        vehicle=vehicle,
        method=method,
        allow_fallback=allow_fallback,
    ).liters


def validate_reported_liters(
    liters: float | None,
    distance_km: float | None,
) -> float:
    """Bounds-check a Traveler-entered fuel figure and return it rounded.

    This is a sanity check on a self-reported number, not a measurement check:
    it rejects zero, negative, non-finite and physically impossible entries so
    a typo cannot become a training label.
    """
    if liters is None or not math.isfinite(liters) or liters <= 0:
        raise ValueError("Enter the fuel used in litres (greater than 0).")
    if liters > MAX_REPORTED_L:
        raise ValueError("That fuel figure is too large to be a single segment.")
    if distance_km is not None and distance_km > 0:
        if liters > distance_km * MAX_PLAUSIBLE_L_PER_KM + REPORTED_HEADROOM_L:
            raise ValueError(
                f"{liters:.2f} L is impossible for {distance_km:.1f} km driven."
            )
        if liters < distance_km / MAX_PLAUSIBLE_KM_PER_L:
            raise ValueError(
                f"{liters:.2f} L is too low for {distance_km:.1f} km driven."
            )
    return round(liters, 3)


# Kept for older imports. New code should use FuelPrediction.method.
ESTIMATION_METHOD_LABEL = FORMULA_METHOD_LABEL
