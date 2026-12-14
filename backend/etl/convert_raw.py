"""Convert oneVenture's raw vehicle data into thesis-ready CSVs.

The thesis needs four things per vehicle: name, fuel type, vehicle type, and
consumption (km/L). One row per model in ``data/processed/vehicles.csv``, and
a curated one-row-per-type/fuel seed in ``data/seed/vehicles_seed.csv`` that
loads into the ``vehicles`` table.

Run from ``backend/``::

    python etl/convert_raw.py
"""

from __future__ import annotations

import argparse
import csv
import statistics
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

MPG_TO_KM_PER_LITRE = 1.609344 / 3.785411784  # 1 US mpg = 0.425144 km/L

# EPA "Veh Class" -> thesis vehicle type. Pickup is out of scope: the thesis
# covers private/rented motorcycle, sedan, SUV, and van only.
VEHICLE_CLASS_MAP: dict[str, str] = {
    "small car": "sedan",
    "midsize car": "sedan",
    "large car": "sedan",
    "station wagon": "sedan",
    "small suv": "suv",
    "standard suv": "suv",
    "minivan": "van",
    "van": "van",
}

# Thesis scope is gasoline and diesel only (no EV/hybrid/hydrogen rows).
FUELS: dict[str, str] = {"Gasoline": "gasoline", "Diesel": "diesel"}

# No raw file in this project contains real motorcycle fuel economy (see the
# rejected moto-specs file), so the motorcycle uses a published value.
MOTORCYCLE_KM_PER_LITRE = 40.0
MOTORCYCLE_NAME = "Motorcycle (typical private 4-stroke)"
MOTORCYCLE_SOURCE = (
    "Literature: Clean Air Asia (2022) rates PH 2-wheelers at 2.5 L/100km "
    "(~40 km/L); Biona & Culaba (2007) measured 24.4 km/L for Metro Manila "
    "tricycles; UTM AEJ (2023) measured 31.8 km/L for 4-stroke tricycles."
)


# --- Raw parsing -----------------------------------------------------------


def load_epa_vehicles(xlsx_path: Path) -> list[dict[str, str]]:
    """Read the EPA Green Vehicle Guide sheet without openpyxl."""
    ns = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
    with zipfile.ZipFile(xlsx_path) as archive:
        shared: list[str] = []
        if "xl/sharedStrings.xml" in archive.namelist():
            root = ET.fromstring(archive.read("xl/sharedStrings.xml"))
            for item in root.findall("m:si", ns):
                shared.append(
                    "".join(t.text or "" for t in item.iter(f"{{{ns['m']}}}t"))
                )
        sheet = ET.fromstring(archive.read("xl/worksheets/sheet1.xml"))

    def cell_value(cell: ET.Element) -> str:
        value = cell.find("m:v", ns)
        if value is None:
            return ""
        if cell.get("t") == "s":
            return shared[int(value.text)]
        return value.text or ""

    rows: list[dict[str, str]] = []
    raw_rows = sheet.findall(".//m:sheetData/m:row", ns)
    header = [cell_value(c) for c in raw_rows[0].findall("m:c", ns)]
    for row in raw_rows[1:]:
        cells = [cell_value(c) for c in row.findall("m:c", ns)]
        record = dict(zip(header, cells))
        if record.get("Cmb MPG"):
            rows.append(record)
    return rows


def first_number(raw: str) -> float | None:
    """EPA writes hybrid MPG as '15/29'; take the value we can use."""
    try:
        return float(raw.split("/")[0])
    except (ValueError, AttributeError):
        return None


# --- Vehicle rows ----------------------------------------------------------


def vehicle_rows(
    epa_rows: list[dict[str, str]],
    *,
    mpg_to_km_l: float = MPG_TO_KM_PER_LITRE,
    vehicle_class_map: dict[str, str] | None = None,
    fuels: dict[str, str] | None = None,
) -> tuple[list[dict[str, str]], dict[str, int]]:
    """Turn EPA rows into the four-column thesis table.

    One row per unique (model, fuel, class); trims (transmission/drive variants
    and CA vs Federal certification copies) are averaged into that row.
    """
    class_map = vehicle_class_map or VEHICLE_CLASS_MAP
    class_map = {key.strip().lower(): value for key, value in class_map.items()}
    fuel_map = fuels or FUELS

    groups: dict[tuple[str, str, str], list[float]] = {}
    skipped: dict[str, int] = {}
    seen: set[tuple[str, ...]] = set()

    for row in epa_rows:
        fuel = fuel_map.get(row.get("Fuel", "").strip())
        if fuel is None:
            key = f"fuel={row.get('Fuel', '?')}"
            skipped[key] = skipped.get(key, 0) + 1
            continue
        vehicle_type = class_map.get(row.get("Veh Class", "").strip().lower())
        if vehicle_type is None:
            key = f"class={row.get('Veh Class', '?')}"
            skipped[key] = skipped.get(key, 0) + 1
            continue

        # CA/Federal certification pairs repeat the same vehicle; keep one.
        identity = (
            row.get("Model", ""),
            row.get("Fuel", ""),
            row.get("Veh Class", ""),
            row.get("Trans", ""),
            row.get("Drive", ""),
            row.get("Cmb MPG", ""),
        )
        if identity in seen:
            skipped["duplicate cert rows"] = skipped.get("duplicate cert rows", 0) + 1
            continue
        seen.add(identity)

        combined = first_number(row.get("Cmb MPG", ""))
        if combined is None:
            skipped["unreadable MPG"] = skipped.get("unreadable MPG", 0) + 1
            continue
        groups.setdefault((row["Model"], fuel, vehicle_type), []).append(combined)

    out = [
        {
            "vehicle_name": name,
            "fuel_type": fuel,
            "vehicle_type": vehicle_type,
            "consumption_km_per_l": f"{statistics.fmean(values) * mpg_to_km_l:.1f}",
        }
        for (name, fuel, vehicle_type), values in sorted(
            groups.items(), key=lambda item: (item[0][2], item[0][1], item[0][0])
        )
    ]
    return out, skipped


def motorcycle_row() -> dict[str, str]:
    """The motorcycle row, from the published literature value."""
    return {
        "vehicle_name": MOTORCYCLE_NAME,
        "fuel_type": "gasoline",
        "vehicle_type": "motorcycle",
        "consumption_km_per_l": f"{MOTORCYCLE_KM_PER_LITRE:.1f}",
    }


# --- Curated seed (what the app and the LR model actually consume) ----------

SEED_HEADER = [
    "vehicle_type",
    "fuel_type",
    "rated_efficiency",
    "vehicle_name",
    "basis",
    "source",
    "notes",
]


def build_vehicle_seed(
    model_rows: list[dict[str, str]],
) -> list[dict[str, str]]:
    """Curated ``vehicles`` seed matching the thesis schema.

    The thesis stores one ``rated_efficiency`` per (vehicle_type, fuel_type)
    that the Admin maintains (Tables 11–12), so the seed keeps one row per
    type/fuel the app offers, each with its provenance. Values follow the
    thesis samples where they exist and measured EPA data where available:

      motorcycle/gasoline 40.00  thesis sample + literature
      sedan/gasoline     14.00   thesis sample (EPA US 2027 avg is ~10.6)
      suv/gasoline       10.00   admin reference (EPA avg ~9.5)
      suv/diesel         mean of the measured diesel SUVs (~9.6–9.8)
      van/diesel          8.00   admin reference (no diesel-van source data)
    """
    diesel_suv = [
        float(row["consumption_km_per_l"])
        for row in model_rows
        if row["vehicle_type"] == "suv" and row["fuel_type"] == "diesel"
    ]

    rows = [
        {
            "vehicle_type": "motorcycle",
            "fuel_type": "gasoline",
            "rated_efficiency": f"{MOTORCYCLE_KM_PER_LITRE:.2f}",
            "vehicle_name": MOTORCYCLE_NAME,
            "basis": "thesis sample + literature",
            "source": MOTORCYCLE_SOURCE,
            "notes": "Matches thesis Table 12 (Motorcycle/Gasoline/40.00).",
        },
        {
            "vehicle_type": "sedan",
            "fuel_type": "gasoline",
            "rated_efficiency": "14.00",
            "vehicle_name": "Sedan / Car",
            "basis": "thesis sample + admin reference",
            "source": "Thesis Table 12 (Sedan/Gasoline/14.00).",
            "notes": "EPA MY2027 sedan average is ~10.6 km/L; value kept "
            "consistent with the app's current seed.",
        },
        {
            "vehicle_type": "suv",
            "fuel_type": "gasoline",
            "rated_efficiency": "10.00",
            "vehicle_name": "SUV",
            "basis": "admin reference",
            "source": "EPA MY2027 SUV average is ~9.5 km/L.",
            "notes": "Admin-maintained; close to the measured average.",
        },
    ]

    if diesel_suv:
        rows.append(
            {
                "vehicle_type": "suv",
                "fuel_type": "diesel",
                "rated_efficiency": f"{statistics.fmean(diesel_suv):.2f}",
                "vehicle_name": "SUV (diesel)",
                "basis": "measured",
                "source": "EPA MY2027 diesel SUVs (Suburban/Tahoe/Yukon).",
                "notes": "Only diesel class present in the source data.",
            }
        )

    rows.append(
        {
            "vehicle_type": "van",
            "fuel_type": "diesel",
            "rated_efficiency": "8.00",
            "vehicle_name": "Van",
            "basis": "admin reference",
            "source": "No diesel-van rows exist in EPA MY2027.",
            "notes": "Admin-maintained; matches the app's current seed.",
        }
    )
    return rows


def summarize_moto_specs(csv_path: Path) -> tuple[int, int]:
    """Validate the scraped "motorcycle" file: (rows, usable).

    Real motorcycle engines are well under 1 L; every row in this file is
    1.5 L or larger with car body styles, so all of them are rejected.
    """
    with csv_path.open(newline="", encoding="utf-8") as handle:
        rows = list(csv.DictReader(handle))
    usable = 0
    for row in rows:
        displacement = first_number(row.get("displacement_l", "") or "")
        body = (row.get("body_style") or "").strip().lower()
        looks_like_car = displacement is None or displacement >= 1.0 or body in {
            "sedan",
            "hatchback",
            "coupe",
            "suv",
            "wagon",
        }
        if not looks_like_car:
            usable += 1
    return len(rows), usable





# --- Output ----------------------------------------------------------------

VEHICLE_HEADER = [
    "vehicle_name",
    "fuel_type",
    "vehicle_type",
    "consumption_km_per_l",
]

def write_csv(path: Path, header: list[str], rows: list[dict[str, str]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=header)
        writer.writeheader()
        writer.writerows(rows)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--raw-dir", type=Path, default=Path("data/raw"))
    parser.add_argument("--out-dir", type=Path, default=Path("data/processed"))
    parser.add_argument("--seed-dir", type=Path, default=Path("data/seed"))
    args = parser.parse_args(argv)

    raw, out = args.raw_dir, args.out_dir
    print("== oneVenture raw-data conversion ==")

    epa_rows = load_epa_vehicles(raw / "all_alpha_27.xlsx")
    vehicles, skipped = vehicle_rows(epa_rows)
    vehicles.append(motorcycle_row())
    print(f"EPA xlsx: {len(epa_rows)} rows read")
    for reason, count in sorted(skipped.items()):
        print(f"  excluded {count:4d} rows: {reason}")
    print(f"  kept {len(vehicles) - 1} vehicles (one row per model, trims averaged)")
    print(f"  added 1 literature row for the motorcycle")

    auto_path = raw / "auto-specs-sample.csv"
    with auto_path.open(newline="", encoding="utf-8") as handle:
        auto_total = sum(1 for _ in csv.DictReader(handle))
    print(
        f"auto-specs-sample.csv: {auto_total} rows read, excluded entirely "
        "(incomplete MPG; the EPA guide is more complete and authoritative)"
    )
    moto_total, moto_usable = summarize_moto_specs(raw / "moto-specs-sample.csv")
    print(
        f"moto-specs-sample.csv: {moto_total} rows read, "
        f"{moto_total - moto_usable} are mislabeled cars -> rejected; "
        f"{moto_usable} usable"
    )

    vehicle_path = out / "vehicles.csv"
    write_csv(vehicle_path, VEHICLE_HEADER, vehicles)

    # Curated app/DB seed: one rated_efficiency per type/fuel (thesis Tables
    # 11-12), with provenance per row.
    seed = build_vehicle_seed(vehicles)
    seed_path = args.seed_dir / "vehicles_seed.csv"
    write_csv(seed_path, SEED_HEADER, seed)

    print(f"\nwrote {vehicle_path}")
    print(f"wrote {seed_path} ({len(seed)} rows)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
