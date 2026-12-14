"""Tests for the Decision Tree fuel model and its labelled fallback."""

from __future__ import annotations

import json

import numpy as np
import pandas as pd
import pytest

from src.services import fuel_estimation
from src.services.ml_prediction import clear_model_cache


def _synthetic_csv(path, rows: int = 80) -> None:
    rng = np.random.default_rng(42)
    efficiency = rng.uniform(6.0, 20.0, rows)
    displacement = rng.integers(900, 3000, rows)
    model_year = rng.integers(2000, 2025, rows)
    vehicle_type = rng.choice(["sedan", "suv", "van", "motorcycle"], rows)
    fuel_type = rng.choice(["gasoline", "diesel"], rows)
    transmission = rng.choice(["manual", "automatic", "cvt"], rows)
    # A clean, learnable rate: a car that travels more km/L burns fewer litres
    # per 100 km, with a little specification-driven variation.
    rate = (
        100.0 / efficiency
        + displacement / 12000.0
        + (model_year < 2010) * 0.4
        + rng.normal(0, 0.05, rows)
    )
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
    ).to_csv(path, index=False)


def _vehicle() -> dict:
    return {
        "vehicle_type": "sedan",
        "fuel_type": "gasoline",
        "engine_displacement_cc": 1500,
        "model_year": 2020,
        "transmission": "automatic",
    }


def test_training_writes_an_artifact_and_prediction_uses_it(tmp_path, monkeypatch):
    from ml.train_fuel_model import train

    csv_path = tmp_path / "fuel.csv"
    _synthetic_csv(csv_path)
    model_path = tmp_path / "tree.joblib"
    meta_path = tmp_path / "tree.metadata.json"

    metadata = train(
        csv_path,
        out_path=model_path,
        meta_path=meta_path,
        min_rows=20,
    )

    assert model_path.exists()
    assert meta_path.exists()
    assert metadata["model_type"] == "DecisionTreeRegressor"
    assert metadata["target"] == "fuel_l_per_100km"
    assert metadata["rows"] == 80
    assert "test" in metadata["metrics"]
    assert json.loads(meta_path.read_text())["model_version"] == metadata[
        "model_version"
    ]

    monkeypatch.setenv("ONEVENTURE_FUEL_MODEL_PATH", str(model_path))
    monkeypatch.setenv("ONEVENTURE_FUEL_MODEL_METADATA", str(meta_path))
    clear_model_cache()
    try:
        prediction = fuel_estimation.estimate_fuel(
            200.0, 12.0, vehicle=_vehicle()
        )
    finally:
        clear_model_cache()

    assert prediction.method == fuel_estimation.DECISION_TREE_METHOD_LABEL
    assert prediction.model_version == metadata["model_version"]
    assert prediction.fallback_reason is None
    # Rate × distance / 100 is always positive for clean training data.
    assert prediction.liters > 0


def test_missing_artifact_falls_back_to_the_labelled_formula(tmp_path, monkeypatch):
    monkeypatch.setenv(
        "ONEVENTURE_FUEL_MODEL_PATH", str(tmp_path / "missing.joblib")
    )
    monkeypatch.setenv(
        "ONEVENTURE_FUEL_MODEL_METADATA", str(tmp_path / "missing.json")
    )
    clear_model_cache()
    try:
        prediction = fuel_estimation.estimate_fuel(100.0, 10.0)
    finally:
        clear_model_cache()

    assert prediction.liters == pytest.approx(10.0)
    assert prediction.method == fuel_estimation.FORMULA_METHOD_LABEL
    assert prediction.model_version is None
    assert prediction.fallback_reason
    assert prediction.used_fallback


def test_formula_can_be_requested_without_a_fallback_reason():
    prediction = fuel_estimation.estimate_fuel(100.0, 10.0, method="formula")

    assert prediction.liters == pytest.approx(10.0)
    assert prediction.method == fuel_estimation.FORMULA_METHOD_LABEL
    assert prediction.fallback_reason is None
    assert not prediction.used_fallback


def test_fallback_can_be_disabled(tmp_path, monkeypatch):
    monkeypatch.setenv(
        "ONEVENTURE_FUEL_MODEL_PATH", str(tmp_path / "missing.joblib")
    )
    monkeypatch.setenv(
        "ONEVENTURE_FUEL_MODEL_METADATA", str(tmp_path / "missing.json")
    )
    clear_model_cache()
    try:
        with pytest.raises(Exception):
            fuel_estimation.estimate_fuel(
                100.0,
                10.0,
                allow_fallback=False,
            )
    finally:
        clear_model_cache()


def test_non_tree_artifact_is_rejected(tmp_path, monkeypatch):
    """A mislabelled artifact must not be served as the Decision Tree."""
    import joblib
    from sklearn.linear_model import LinearRegression
    from sklearn.pipeline import Pipeline

    from src.services.ml_prediction import ModelSchemaError, load_model

    model_path = tmp_path / "linear.joblib"
    meta_path = tmp_path / "linear.metadata.json"
    joblib.dump(Pipeline([("model", LinearRegression())]), model_path)
    meta_path.write_text(
        json.dumps(
            {
                "model_version": "linear-test",
                "numeric_features": ["rated_efficiency"],
                "categorical_features": [],
            }
        )
    )
    monkeypatch.setenv("ONEVENTURE_FUEL_MODEL_PATH", str(model_path))
    monkeypatch.setenv("ONEVENTURE_FUEL_MODEL_METADATA", str(meta_path))
    clear_model_cache()
    try:
        with pytest.raises(ModelSchemaError, match="DecisionTreeRegressor"):
            load_model()
    finally:
        clear_model_cache()


def test_shipped_artifact_is_a_decision_tree():
    """The artifact the running API loads really is a DecisionTreeRegressor."""
    from sklearn.tree import DecisionTreeRegressor

    from src.services.ml_prediction import (
        DEFAULT_MODEL_PATH,
        DEFAULT_METADATA_PATH,
        load_model,
    )

    if not DEFAULT_MODEL_PATH.exists() or not DEFAULT_METADATA_PATH.exists():
        pytest.skip("No trained artifact in this checkout.")
    clear_model_cache()
    try:
        loaded = load_model()
    finally:
        clear_model_cache()

    estimator = loaded.pipeline.steps[-1][1]
    assert isinstance(estimator, DecisionTreeRegressor)
    assert loaded.metadata["model_type"] == "DecisionTreeRegressor"
    assert estimator.tree_.node_count > 1


def test_dummy_dataset_rows_are_trainable():
    """The debugging generator must emit rows the trainer accepts.

    Guards the loop distance (a sub-kilometre loop turns CSV rounding into
    absurd per-100-km rates) and the physical plausibility of every rate.
    """
    from ml.make_dummy_dataset import MIN_TRIP_KM, generate

    rows = generate(trips_per_vehicle=4, seed=42, max_stops=3)
    assert rows, "the generator produced no rows"
    assert len(rows) == 60 * 4  # one block per catalog vehicle

    for row in rows:
        assert row["distance_km"] >= MIN_TRIP_KM
        assert row["fuel_used_l"] > 0
        rate = row["fuel_used_l"] / row["distance_km"] * 100
        # Motorcycle to large diesel SUV band, plus traffic headroom.
        assert 1.0 <= rate <= 15.0, (row["vehicle_name"], rate)
        assert row["rated_efficiency"] > 0
        assert row["engine_displacement_cc"] >= 50
        assert 1950 <= row["model_year"] <= 2100
        assert row["transmission"] in {"manual", "automatic", "cvt"}
