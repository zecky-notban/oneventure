"""Generate a **dummy** fuel-training dataset for debugging the Decision Tree.

The real training data is a public CSV the team still has to supply. Until it
arrives, this script synthesises plausible trip rows from the seed data the
app already uses:

* **Vehicles** come from ``data/seed/vehicles_ph_catalog.csv`` (the Philippine
  market catalog). Engine displacement is parsed from the model name
  (``Click 125i`` → 125 cc, ``Vios 1.3`` → 1300 cc); model year and
  transmission are assigned deterministically per row.
* **Destinations** come from ``data/seed/destinations_seed.csv``. Trips are
  random loops over those real district coordinates, so the distances look
  like the routes the app actually plans.

The fuel figure is the rated consumption adjusted by age, transmission and
per-trip traffic/load factors plus noise — enough structure for the tree to
learn something, clearly labelled as **dummy data**, never as a measurement.

Output: ``data/raw/fuel_training_dummy.csv`` (canonical column names the
trainer accepts directly). Replace it with the real dataset when available::

    cd backend
    .venv/bin/python -m ml.make_dummy_dataset          # write the dummy CSV
    .venv/bin/python -m ml.train_fuel_model --csv data/raw/fuel_training_dummy.csv
"""

from __future__ import annotations

import argparse
import csv
import math
import random
import re
import zlib
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parents[1]
SEED_DIR = BACKEND_DIR / "data" / "seed"
VEHICLES_CSV = SEED_DIR / "vehicles_ph_catalog.csv"
DESTINATIONS_CSV = SEED_DIR / "destinations_seed.csv"
DEFAULT_OUT = BACKEND_DIR / "data" / "raw" / "fuel_training_dummy.csv"

OUTPUT_COLUMNS = (
    "trip_index",
    "vehicle_name",
    "distance_km",
    "fuel_used_l",
    "rated_efficiency",
    "engine_displacement_cc",
    "model_year",
    "vehicle_type",
    "fuel_type",
    "transmission",
)

# Displacement fallbacks when the model name carries no figure.
DEFAULT_CC = {
    "motorcycle": 125,
    "sedan": 1500,
    "mpv": 1500,
    "suv": 2000,
    "van": 2500,
    "pickup": 2500,
}

SCOOTERS = ("Click", "Dio", "Beat", "Mio", "NMAX", "Aerox", "Skydrive")


def parse_displacement(name: str, vehicle_type: str) -> int:
    """Engine size from the model name: litres with a decimal point first,
    so ``L300 2.5`` is not fooled by the model number, then a bare cc figure
    (``Click 125i`` → 125)."""
    match = re.search(r"(\d+\.\d+)", name)
    if match:
        return int(float(match.group(1)) * 1000)
    for match in re.finditer(r"(\d{2,4})", name):
        value = int(match.group(1))
        if 100 <= value <= 999:
            return value
    return DEFAULT_CC.get(vehicle_type, 1500)


def dummy_specs(row: dict) -> dict:
    """Fill the spec columns the model needs when the catalog omits them."""
    name = row["vehicle_name"]
    vehicle_type = row["vehicle_type"]
    displacement = row.get("engine_displacement_cc", "").strip()
    year = row.get("model_year", "").strip()
    transmission = row.get("transmission", "").strip()
    # Stable per-name value: str hash() is salted per process, crc32 is not.
    stable = zlib.crc32(name.encode("utf-8"))
    if not displacement:
        displacement = parse_displacement(name, vehicle_type)
    if not year:
        # Deterministic spread so the tree sees old and new vehicles.
        year = 2016 + (stable % 8)
    if not transmission:
        if vehicle_type == "motorcycle":
            transmission = (
                "automatic" if any(s in name for s in SCOOTERS) else "manual"
            )
        else:
            transmission = "manual" if stable % 3 == 0 else "automatic"
    return {
        "engine_displacement_cc": int(displacement),
        "model_year": int(year),
        "transmission": transmission,
    }


def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    radius = 6371.0088
    phi1, phi2 = math.radians(lat1), math.radians(lat2)
    d_phi = math.radians(lat2 - lat1)
    d_lambda = math.radians(lon2 - lon1)
    h = (
        math.sin(d_phi / 2) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(d_lambda / 2) ** 2
    )
    return 2 * radius * math.asin(math.sqrt(h))


def load_destinations() -> list[dict]:
    with DESTINATIONS_CSV.open(newline="", encoding="utf-8") as handle:
        return [
            {
                "name": row["name"],
                "latitude": float(row["latitude"]),
                "longitude": float(row["longitude"]),
            }
            for row in csv.DictReader(handle)
        ]


def load_vehicles() -> list[dict]:
    with VEHICLES_CSV.open(newline="", encoding="utf-8") as handle:
        rows = []
        for row in csv.DictReader(handle):
            specs = dummy_specs(row)
            rows.append(
                {
                    "vehicle_name": row["vehicle_name"],
                    "rated_efficiency": float(row["consumption_km_per_l"]),
                    "vehicle_type": row["vehicle_type"],
                    "fuel_type": row["fuel_type"],
                    **specs,
                }
            )
        return rows


def loop_distance(destinations: list[dict], stops: list[dict]) -> float:
    """Return-trip distance over the chosen stops, in kilometres."""
    start = destinations[0]
    points = [start, *stops, start]
    return sum(
        haversine_km(
            first["latitude"],
            first["longitude"],
            second["latitude"],
            second["longitude"],
        )
        for first, second in zip(points, points[1:])
    )


def simulate_trip(
    vehicle: dict, distance_km: float, rng: random.Random
) -> float:
    """Fuel used for the trip, in litres.

    The true rate is a learnable function of the model's feature columns —
    rated efficiency, engine size, age, transmission, fuel type — so the
    Decision Tree has real structure to find. Traffic, load, and noise stay
    small (a few percent) so unlearnable variance does not drown the signal.
    """
    base_rate = 100.0 / vehicle["rated_efficiency"]  # L/100km
    # Bigger engines burn more per 100 km even at the same rated figure.
    displacement_factor = 1.0 + 0.06 * (
        vehicle["engine_displacement_cc"] / 1000.0 - 1.0
    )
    age_factor = 1.06 if vehicle["model_year"] < 2018 else 1.0
    transmission_factor = {
        "manual": 1.0,
        "automatic": 1.04,
        "cvt": 0.98,
    }.get(vehicle["transmission"], 1.0)
    fuel_factor = 0.97 if vehicle["fuel_type"] == "diesel" else 1.0
    traffic = rng.uniform(0.96, 1.08)  # city crawl vs free-flowing highway
    load = rng.uniform(0.98, 1.05)  # passengers and cargo
    noise = rng.gauss(0.0, 0.02)
    rate = (
        base_rate
        * displacement_factor
        * age_factor
        * transmission_factor
        * fuel_factor
        * traffic
        * load
    )
    rate *= 1.0 + noise
    return max(0.05, rate * distance_km / 100.0)


#: Shortest plausible recorded trip. Several seed destinations sit within a
#: few hundred metres of each other, and a sub-kilometre loop would turn the
#: CSV's rounding into absurd per-100-km rates.
MIN_TRIP_KM = 3.0


def generate(
    *,
    trips_per_vehicle: int,
    seed: int,
    max_stops: int,
) -> list[dict]:
    rng = random.Random(seed)
    destinations = load_destinations()
    vehicles = load_vehicles()
    rows: list[dict] = []
    trip_index = 0
    for vehicle in vehicles:
        for _ in range(trips_per_vehicle):
            distance = 0.0
            stops: list[dict] = []
            # Resample until the loop is a drive worth recording.
            for _attempt in range(20):
                stop_count = rng.randint(1, max_stops)
                stops = rng.sample(destinations[1:], stop_count)
                distance = loop_distance(destinations, stops)
                if distance >= MIN_TRIP_KM:
                    break
            if distance < MIN_TRIP_KM:
                continue
            # Some trips drive well beyond the stop-to-stop loop: detours,
            # exploring, a second pass through a cluster.
            distance = round(
                distance * rng.choice([1.0, 1.0, 1.0, 1.5, 2.0]), 2
            )
            fuel_used = simulate_trip(vehicle, distance, rng)
            rows.append(
                {
                    "trip_index": trip_index,
                    "vehicle_name": vehicle["vehicle_name"],
                    "distance_km": round(distance, 2),
                    "fuel_used_l": round(fuel_used, 4),
                    "rated_efficiency": vehicle["rated_efficiency"],
                    "engine_displacement_cc": vehicle[
                        "engine_displacement_cc"
                    ],
                    "model_year": vehicle["model_year"],
                    "vehicle_type": vehicle["vehicle_type"],
                    "fuel_type": vehicle["fuel_type"],
                    "transmission": vehicle["transmission"],
                }
            )
            trip_index += 1
    return rows


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out",
        type=Path,
        default=DEFAULT_OUT,
        help=f"Output CSV (default: {DEFAULT_OUT})",
    )
    parser.add_argument(
        "--trips-per-vehicle",
        type=int,
        default=40,
        help="Simulated trips per catalog vehicle (default: 40)",
    )
    parser.add_argument(
        "--max-stops",
        type=int,
        default=5,
        help="Maximum destinations per simulated trip (default: 5)",
    )
    parser.add_argument(
        "--seed",
        type=int,
        default=42,
        help="Random seed so regenerating reproduces the same rows",
    )
    args = parser.parse_args()

    rows = generate(
        trips_per_vehicle=args.trips_per_vehicle,
        seed=args.seed,
        max_stops=args.max_stops,
    )
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=OUTPUT_COLUMNS)
        writer.writeheader()
        writer.writerows(rows)

    print(
        f"DUMMY dataset: {len(rows)} simulated trips from "
        f"{len(load_vehicles())} catalog vehicles x "
        f"{len(load_destinations())} seed destinations -> {args.out}"
    )
    print(
        "This is synthetic debugging data. Replace it with the real public "
        "dataset CSV and retrain before drawing any conclusion from the model."
    )


if __name__ == "__main__":
    main()
