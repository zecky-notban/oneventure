"""Decision Tree fuel prediction.

The trained model is a scikit-learn ``DecisionTreeRegressor`` wrapped in a
``Pipeline``.  It predicts a *fuel rate* (litres per 100 km) from the vehicle's
rated efficiency and specifications; the caller multiplies that rate by the
route distance.  Predicting a rate instead of raw litres keeps the model from
having to extrapolate a distance trend it has never seen.

The artifact and its metadata are deliberately separate files:

* ``models/fuel_decision_tree.joblib`` — the fitted pipeline;
* ``models/fuel_decision_tree.metadata.json`` — feature schema, training
  metrics, row count, sklearn version and model version.

Until the artifact exists the service raises :class:`ModelNotTrainedError`.
``fuel_estimation.estimate_fuel`` turns that into the labelled formula
fallback, so the API keeps working while the dataset is being prepared.
"""

from __future__ import annotations

import json
import os
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path
from typing import Any

BACKEND_DIR = Path(__file__).resolve().parents[2]
DEFAULT_MODEL_PATH = BACKEND_DIR / "models" / "fuel_decision_tree.joblib"
DEFAULT_METADATA_PATH = BACKEND_DIR / "models" / "fuel_decision_tree.metadata.json"

NUMERIC_FEATURES = (
    "rated_efficiency",
    "engine_displacement_cc",
    "model_year",
)
CATEGORICAL_FEATURES = (
    "vehicle_type",
    "fuel_type",
    "transmission",
)


class ModelNotTrainedError(RuntimeError):
    """Raised when no Decision Tree artifact is available."""


class ModelSchemaError(RuntimeError):
    """Raised when an artifact does not match the current feature schema."""


@dataclass(frozen=True)
class LoadedModel:
    pipeline: Any
    metadata: dict
    version: str
    path: Path


def model_path() -> Path:
    return Path(os.environ.get("ONEVENTURE_FUEL_MODEL_PATH", DEFAULT_MODEL_PATH))


def metadata_path() -> Path:
    return Path(os.environ.get("ONEVENTURE_FUEL_MODEL_METADATA", DEFAULT_METADATA_PATH))


@lru_cache(maxsize=1)
def load_model() -> LoadedModel:
    """Load and validate the fitted pipeline once per process."""
    path = model_path()
    meta_path = metadata_path()
    if not path.exists():
        raise ModelNotTrainedError(
            "No Decision Tree model is trained yet. Run "
            "`python -m ml.train_fuel_model --csv <dataset.csv>` from backend/."
        )
    if not meta_path.exists():
        raise ModelNotTrainedError(
            f"Model metadata is missing: {meta_path}. Retrain the model."
        )

    try:
        import joblib
    except ImportError as error:  # pragma: no cover - dependency guard
        raise ModelNotTrainedError(
            "scikit-learn/joblib are not installed. Install backend requirements."
        ) from error

    metadata = json.loads(meta_path.read_text(encoding="utf-8"))
    numeric = tuple(metadata.get("numeric_features", ()))
    categorical = tuple(metadata.get("categorical_features", ()))
    expected = numeric + categorical
    if not expected:
        raise ModelSchemaError("Model metadata has no feature columns.")

    pipeline = joblib.load(path)
    _require_decision_tree(pipeline, path)
    version = str(metadata.get("model_version") or path.stem)
    return LoadedModel(
        pipeline=pipeline,
        metadata=metadata,
        version=version,
        path=path,
    )


def _require_decision_tree(pipeline: Any, path: Path) -> None:
    """Refuse to serve an artifact that is not a Decision Tree.

    The metadata only *labels* the model; it cannot prove what the joblib file
    actually contains. The Decision Tree is the core feature of oneVenture, so an
    accidentally retrained or swapped linear model must fail loudly instead of
    being reported as a tree.
    """
    try:
        from sklearn.tree import DecisionTreeRegressor
    except ImportError as error:  # pragma: no cover - dependency guard
        raise ModelNotTrainedError(
            "scikit-learn is not installed. Install backend requirements."
        ) from error

    steps = getattr(pipeline, "steps", None)
    estimator = steps[-1][1] if steps else pipeline
    if not isinstance(estimator, DecisionTreeRegressor):
        raise ModelSchemaError(
            f"Model artifact {path.name} ends in {type(estimator).__name__}, "
            "not DecisionTreeRegressor. Retrain it with "
            "`python -m ml.train_fuel_model`."
        )


def clear_model_cache() -> None:
    """Test hook: forget a previously loaded artifact."""
    load_model.cache_clear()


def _feature_frame(
    *,
    distance_km: float,
    efficiency_km_per_l: float,
    vehicle: dict | None,
    metadata: dict,
):
    """Build one model-ready row in the schema the artifact was trained on."""
    import pandas as pd

    vehicle = vehicle or {}
    values = {
        "distance_km": distance_km,
        "rated_efficiency": efficiency_km_per_l,
        "engine_displacement_cc": vehicle.get("engine_displacement_cc"),
        "model_year": vehicle.get("model_year"),
        "vehicle_type": vehicle.get("vehicle_type"),
        "fuel_type": vehicle.get("fuel_type"),
        "transmission": vehicle.get("transmission"),
    }
    columns = tuple(metadata.get("numeric_features", ())) + tuple(
        metadata.get("categorical_features", ())
    )
    return pd.DataFrame([{column: values.get(column) for column in columns}])


def predict_liters(
    *,
    distance_km: float,
    efficiency_km_per_l: float,
    vehicle: dict | None = None,
) -> float:
    """Predict fuel consumption in litres using the trained Decision Tree."""
    if distance_km < 0:
        raise ValueError("Distance must not be negative.")
    if efficiency_km_per_l <= 0:
        raise ValueError("Vehicle efficiency must be greater than 0 km/L.")
    if distance_km == 0:
        return 0.0

    loaded = load_model()
    frame = _feature_frame(
        distance_km=distance_km,
        efficiency_km_per_l=efficiency_km_per_l,
        vehicle=vehicle,
        metadata=loaded.metadata,
    )
    rate = float(loaded.pipeline.predict(frame)[0])
    # A tree can only output non-negative rates for clean training data, but a
    # negative leaf would make a nonsense estimate. Clamp rather than crash.
    rate = max(0.0, rate)
    return rate * distance_km / 100.0


def model_info() -> dict:
    """Small, safe description for /health and prediction responses."""
    try:
        loaded = load_model()
    except Exception as error:  # noqa: BLE001 - /health must stay up
        # Missing/corrupt/mismatched artifacts are all reported here instead of
        # taking the health check (and the UI that reads it) down.
        return {"loaded": False, "reason": str(error) or error.__class__.__name__}
    return {
        "loaded": True,
        "version": loaded.version,
        "target": loaded.metadata.get("target", "fuel_l_per_100km"),
        "rows": loaded.metadata.get("rows"),
        "metrics": loaded.metadata.get("metrics", {}),
    }
