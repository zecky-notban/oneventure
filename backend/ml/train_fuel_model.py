"""Train the oneVenture Decision Tree fuel model.

The model predicts a fuel *rate* (litres per 100 km) from vehicle efficiency and
specifications.  Route distance is applied later by the API, so a tree never has
to extrapolate a distance trend outside its training range.

Example::

    cd backend
    .venv/bin/python -m ml.train_fuel_model --csv data/raw/fuel_training.csv

The command writes ``models/fuel_decision_tree.joblib`` and
``models/fuel_decision_tree.metadata.json``.  It refuses to overwrite the
artifact when the CSV has too few usable rows, so a broken export cannot take
the prediction endpoint down.
"""

from __future__ import annotations

import argparse
import json
import math
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable

import numpy as np
import pandas as pd
from sklearn.compose import ColumnTransformer
from sklearn.impute import SimpleImputer
from sklearn.metrics import mean_absolute_error, mean_squared_error, r2_score
from sklearn.model_selection import KFold, cross_val_score, train_test_split
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import OneHotEncoder
from sklearn.tree import DecisionTreeRegressor

BACKEND_DIR = Path(__file__).resolve().parents[1]
DEFAULT_OUT = BACKEND_DIR / "models" / "fuel_decision_tree.joblib"
DEFAULT_META = BACKEND_DIR / "models" / "fuel_decision_tree.metadata.json"

TARGET = "fuel_l_per_100km"
NUMERIC_FEATURES = ("rated_efficiency", "engine_displacement_cc", "model_year")
CATEGORICAL_FEATURES = ("vehicle_type", "fuel_type", "transmission")

# Column aliases accepted from public datasets. The first match wins.
ALIASES: dict[str, tuple[str, ...]] = {
    "distance_km": ("distance_km", "distance", "trip_distance_km", "km"),
    "fuel_used_l": (
        "fuel_used_l", "fuel_used", "fuel_l", "fuel_consumed_l", "litres",
        "liters", "fuel_consumption_l",
    ),
    "fuel_l_per_100km": (
        "fuel_l_per_100km", "consumption_l_per_100km", "l_per_100km",
        "fuel_consumption_l_per_100km", "fuel_consumption",
    ),
    "rated_efficiency": (
        "rated_efficiency", "efficiency_km_per_l", "km_per_l",
        "consumption_km_per_l", "rated_km_per_l",
    ),
    "engine_displacement_cc": (
        "engine_displacement_cc", "engine_displacement", "displacement_cc",
        "engine_cc", "displacement",
    ),
    "model_year": ("model_year", "year"),
    "vehicle_type": ("vehicle_type", "body_type", "class", "vehicle_class"),
    "fuel_type": ("fuel_type", "fuel"),
    "transmission": ("transmission", "transmission_type", "gearbox"),
}


def _first_present(frame: pd.DataFrame, names: Iterable[str]) -> str | None:
    lowered = {column.lower().strip(): column for column in frame.columns}
    for name in names:
        match = lowered.get(name)
        if match is not None:
            return match
    return None


def _canonicalise(frame: pd.DataFrame) -> pd.DataFrame:
    """Rename recognised columns to the canonical names used by the model."""
    renamed: dict[str, str] = {}
    for canonical, aliases in ALIASES.items():
        source = _first_present(frame, aliases)
        if source is not None and source not in renamed:
            renamed[source] = canonical
    return frame.rename(columns=renamed)


def _numeric(series: pd.Series) -> pd.Series:
    return pd.to_numeric(series, errors="coerce")


def _prepare(frame: pd.DataFrame) -> tuple[pd.DataFrame, list[str], list[str], dict]:
    """Return cleaned rows, numeric features, categorical features and report."""
    frame = _canonicalise(frame)
    report: dict = {"input_rows": int(len(frame))}

    if "fuel_l_per_100km" in frame:
        target = _numeric(frame["fuel_l_per_100km"])
    elif "fuel_used_l" in frame and "distance_km" in frame:
        distance = _numeric(frame["distance_km"])
        used = _numeric(frame["fuel_used_l"])
        target = used / distance.replace(0, np.nan) * 100.0
    else:
        raise SystemExit(
            "CSV needs either `fuel_l_per_100km` or both `distance_km` and "
            "`fuel_used_l`."
        )

    data = frame.copy()
    data[TARGET] = target
    before = len(data)
    data = data[data[TARGET].notna() & (data[TARGET] > 0) & (data[TARGET] <= 100)]
    report["dropped_missing_or_invalid_target"] = int(before - len(data))

    if "rated_efficiency" in data:
        data["rated_efficiency"] = _numeric(data["rated_efficiency"])
        data.loc[
            (data["rated_efficiency"] <= 0) | (data["rated_efficiency"] > 100),
            "rated_efficiency",
        ] = np.nan
    if "engine_displacement_cc" in data:
        data["engine_displacement_cc"] = _numeric(data["engine_displacement_cc"])
        data.loc[
            (data["engine_displacement_cc"] < 50)
            | (data["engine_displacement_cc"] > 20000),
            "engine_displacement_cc",
        ] = np.nan
    if "model_year" in data:
        data["model_year"] = _numeric(data["model_year"])
        data.loc[
            (data["model_year"] < 1950) | (data["model_year"] > 2100),
            "model_year",
        ] = np.nan

    numeric = [column for column in NUMERIC_FEATURES if column in data]
    categorical = [column for column in CATEGORICAL_FEATURES if column in data]
    if not numeric and not categorical:
        raise SystemExit(
            "CSV has no usable feature columns. Include at least one of: "
            f"{', '.join(NUMERIC_FEATURES + CATEGORICAL_FEATURES)}."
        )

    for column in categorical:
        data[column] = data[column].astype("string").str.strip().str.lower()
        data.loc[data[column].isin(["", "nan", "none"]), column] = pd.NA

    # Keep a row if at least one feature is present.
    feature_frame = data[numeric + categorical]
    data = data[feature_frame.notna().any(axis=1)]
    report["usable_rows"] = int(len(data))
    report["numeric_features"] = numeric
    report["categorical_features"] = categorical
    return data, numeric, categorical, report


def _pipeline(
    numeric: list[str],
    categorical: list[str],
    *,
    max_depth: int | None,
    min_samples_leaf: int,
) -> Pipeline:
    transformers = []
    if numeric:
        transformers.append(
            ("num", Pipeline([("imputer", SimpleImputer(strategy="median"))]), numeric)
        )
    if categorical:
        transformers.append(
            (
                "cat",
                Pipeline(
                    [
                        ("imputer", SimpleImputer(strategy="most_frequent")),
                        (
                            "onehot",
                            OneHotEncoder(handle_unknown="ignore", sparse_output=False),
                        ),
                    ]
                ),
                categorical,
            )
        )
    return Pipeline(
        [
            ("columns", ColumnTransformer(transformers)),
            (
                "tree",
                DecisionTreeRegressor(
                    max_depth=max_depth,
                    min_samples_leaf=min_samples_leaf,
                    random_state=42,
                ),
            ),
        ]
    )


def _metrics(actual: np.ndarray, predicted: np.ndarray) -> dict:
    return {
        "mae_l_per_100km": float(mean_absolute_error(actual, predicted)),
        "rmse_l_per_100km": float(math.sqrt(mean_squared_error(actual, predicted))),
        "r2": float(r2_score(actual, predicted)),
    }


def train(
    csv_path: Path,
    *,
    out_path: Path = DEFAULT_OUT,
    meta_path: Path = DEFAULT_META,
    max_depth: int | None = None,
    min_samples_leaf: int = 3,
    min_rows: int = 20,
    test_size: float = 0.2,
) -> dict:
    if not csv_path.exists():
        raise SystemExit(f"Dataset not found: {csv_path}")

    frame = pd.read_csv(csv_path)
    data, numeric, categorical, report = _prepare(frame)
    if len(data) < min_rows:
        raise SystemExit(
            f"Only {len(data)} usable rows; at least {min_rows} are required. "
            "The existing model was left untouched."
        )

    features = numeric + categorical
    X = data[features]
    y = data[TARGET].astype(float)

    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=test_size, random_state=42
    )
    model = _pipeline(
        numeric,
        categorical,
        max_depth=max_depth,
        min_samples_leaf=min_samples_leaf,
    )
    model.fit(X_train, y_train)
    predicted = model.predict(X_test)
    test_metrics = _metrics(y_test.to_numpy(), np.asarray(predicted, dtype=float))

    cv = KFold(n_splits=5, shuffle=True, random_state=42)
    cv_scores = cross_val_score(
        _pipeline(
            numeric,
            categorical,
            max_depth=max_depth,
            min_samples_leaf=min_samples_leaf,
        ),
        X,
        y,
        cv=cv,
        scoring="neg_mean_absolute_error",
    )
    metrics = {
        "test": test_metrics,
        "cv_mae_l_per_100km_mean": float(-cv_scores.mean()),
        "cv_mae_l_per_100km_std": float(cv_scores.std()),
    }

    # The formula baseline is only comparable when the rated efficiency is
    # present and is not the same column as the target.
    if "rated_efficiency" in numeric:
        baseline = 100.0 / X_test["rated_efficiency"].astype(float)
        valid = baseline.notna()
        if valid.any():
            metrics["formula_baseline"] = _metrics(
                y_test.to_numpy()[valid.to_numpy()],
                baseline[valid].to_numpy(),
            )

    model.fit(X, y)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    meta_path.parent.mkdir(parents=True, exist_ok=True)

    import joblib

    joblib.dump(model, out_path)
    version = datetime.now(timezone.utc).strftime("dt-%Y%m%dT%H%M%SZ")
    metadata = {
        "model_version": version,
        "model_type": "DecisionTreeRegressor",
        "target": TARGET,
        "target_unit": "L/100km",
        "numeric_features": numeric,
        "categorical_features": categorical,
        "rows": int(len(data)),
        "train_rows": int(len(X_train)),
        "test_rows": int(len(X_test)),
        "test_size": test_size,
        "max_depth": max_depth,
        "min_samples_leaf": min_samples_leaf,
        "metrics": metrics,
        "dataset": str(csv_path),
        "trained_at": datetime.now(timezone.utc).isoformat(),
        "sklearn_version": __import__("sklearn").__version__,
        "report": report,
    }
    meta_path.write_text(json.dumps(metadata, indent=2), encoding="utf-8")
    return metadata


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--csv", required=True, type=Path, help="Training CSV")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--meta", type=Path, default=DEFAULT_META)
    parser.add_argument("--max-depth", type=int, default=None)
    parser.add_argument("--min-samples-leaf", type=int, default=3)
    parser.add_argument("--min-rows", type=int, default=20)
    parser.add_argument("--test-size", type=float, default=0.2)
    args = parser.parse_args()

    metadata = train(
        args.csv,
        out_path=args.out,
        meta_path=args.meta,
        max_depth=args.max_depth,
        min_samples_leaf=args.min_samples_leaf,
        min_rows=args.min_rows,
        test_size=args.test_size,
    )
    print(json.dumps(metadata["metrics"], indent=2))
    print(f"Saved model: {args.out}")
    print(f"Saved metadata: {args.meta}")


if __name__ == "__main__":
    main()
