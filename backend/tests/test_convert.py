"""Tests for the raw-data converter (backend/etl/convert_raw.py)."""

import csv
import zipfile

import pytest

from etl.convert_raw import (
    MPG_TO_KM_PER_LITRE,
    SEED_HEADER,
    VEHICLE_CLASS_MAP,
    build_vehicle_seed,
    first_number,
    load_epa_vehicles,
    motorcycle_row,
    summarize_moto_specs,
    vehicle_rows,
)


def epa_row(*overrides):
    """Build an EPA row; pass patches as dicts (EPA headers contain spaces)."""
    row = {
        "Model": "Test Model",
        "Trans": "Auto-8",
        "Drive": "2WD",
        "Veh Class": "midsize car",
        "Fuel": "Gasoline",
        "City MPG": "25",
        "Hwy MPG": "35",
        "Cmb MPG": "30",
    }
    for patch in overrides:
        row.update(patch)
    return row


def test_mpg_to_km_per_litre_factor():
    # 1 mile = 1.609344 km, 1 US gallon = 3.785411784 L.
    assert MPG_TO_KM_PER_LITRE == pytest.approx(0.425144, abs=1e-5)


def test_first_number_handles_hybrid_slashes():
    assert first_number("15/29") == 15.0
    assert first_number("22") == 22.0
    assert first_number("") is None
    assert first_number("n/a") is None


def test_class_map_covers_the_thesis_types():
    assert set(VEHICLE_CLASS_MAP.values()) == {"sedan", "suv", "van"}


def test_vehicle_rows_have_exactly_the_four_needed_columns():
    rows, _ = vehicle_rows([epa_row({"Model": "Corolla"})])
    assert rows == [
        {
            "vehicle_name": "Corolla",
            "fuel_type": "gasoline",
            "vehicle_type": "sedan",
            "consumption_km_per_l": f"{30 * 0.42514370752950613:.1f}",
        }
    ]


def test_vehicle_rows_average_trims_into_one_row_per_model():
    rows, skipped = vehicle_rows(
        [
            epa_row({"Model": "Civic", "Cmb MPG": "30"}),
            epa_row({"Model": "Civic", "Cmb MPG": "40", "Trans": "Manual 6-spd"}),
            # Same car re-listed for the other cert region: counts once.
            epa_row({"Model": "Civic", "Cmb MPG": "30"}),
        ]
    )
    assert len(rows) == 1
    assert rows[0]["vehicle_name"] == "Civic"
    assert rows[0]["consumption_km_per_l"] == f"{35 * MPG_TO_KM_PER_LITRE:.1f}"
    assert skipped["duplicate cert rows"] == 1


def test_vehicle_rows_exclude_out_of_scope_vehicles():
    rows, skipped = vehicle_rows(
        [
            epa_row({"Fuel": "Electricity"}),
            epa_row({"Fuel": "Gasoline/Electricity"}),
            epa_row({"Fuel": "Hydrogen"}),
            epa_row({"Veh Class": "pickup"}),
            epa_row({"Model": "Keep Me"}),
        ]
    )
    assert [r["vehicle_name"] for r in rows] == ["Keep Me"]
    assert skipped["fuel=Electricity"] == 1
    assert skipped["fuel=Gasoline/Electricity"] == 1
    assert skipped["fuel=Hydrogen"] == 1
    assert skipped["class=pickup"] == 1


def test_vehicle_rows_map_every_thesis_class_and_fuel():
    rows, _ = vehicle_rows(
        [
            epa_row({"Model": "Car", "Veh Class": "Small Car"}),
            epa_row(
                {
                    "Model": "Suburban",
                    "Veh Class": "standard SUV",
                    "Fuel": "Diesel",
                }
            ),
            epa_row({"Model": "Sienna", "Veh Class": "Minivan"}),
        ]
    )
    groups = {(r["vehicle_type"], r["fuel_type"]) for r in rows}
    assert groups == {("sedan", "gasoline"), ("suv", "diesel"), ("van", "gasoline")}


def test_motorcycle_row_uses_the_literature_value():
    row = motorcycle_row()
    assert row["vehicle_name"].startswith("Motorcycle")
    assert row["fuel_type"] == "gasoline"
    assert row["vehicle_type"] == "motorcycle"
    assert row["consumption_km_per_l"] == "40.0"


def test_vehicle_seed_matches_the_thesis_schema():
    model_rows, _ = vehicle_rows(
        [
            epa_row({"Model": "Suburban", "Veh Class": "standard SUV", "Fuel": "Diesel", "Cmb MPG": "23"}),
            epa_row({"Model": "Tahoe", "Veh Class": "standard SUV", "Fuel": "Diesel", "Cmb MPG": "22"}),
        ]
    )
    seed = build_vehicle_seed(model_rows)

    assert all(set(row) == set(SEED_HEADER) for row in seed)
    groups = [(r["vehicle_type"], r["fuel_type"]) for r in seed]
    # One rated_efficiency per type/fuel the app offers, plus the measured
    # diesel SUV.
    assert groups == [
        ("motorcycle", "gasoline"),
        ("sedan", "gasoline"),
        ("suv", "gasoline"),
        ("suv", "diesel"),
        ("van", "diesel"),
    ]


def test_vehicle_seed_values_have_provenance():
    model_rows, _ = vehicle_rows(
        [
            epa_row({"Model": "Suburban", "Veh Class": "standard SUV", "Fuel": "Diesel", "Cmb MPG": "23"}),
            epa_row({"Model": "Tahoe", "Veh Class": "standard SUV", "Fuel": "Diesel", "Cmb MPG": "22"}),
        ]
    )
    seed = build_vehicle_seed(model_rows)
    by_key = {(r["vehicle_type"], r["fuel_type"]): r for r in seed}

    # Thesis samples and admin references, two decimals like Table 12.
    assert by_key[("motorcycle", "gasoline")]["rated_efficiency"] == "40.00"
    assert by_key[("sedan", "gasoline")]["rated_efficiency"] == "14.00"
    assert by_key[("suv", "gasoline")]["rated_efficiency"] == "10.00"
    assert by_key[("van", "diesel")]["rated_efficiency"] == "8.00"

    # Diesel SUV is the mean of the measured models. Per-model values are
    # stored at 1 decimal (9.8, 9.4), so the mean is 9.60.
    suv_diesel = by_key[("suv", "diesel")]
    assert suv_diesel["basis"] == "measured"
    assert suv_diesel["rated_efficiency"] == "9.60"
    assert float(suv_diesel["rated_efficiency"]) == pytest.approx(9.6, abs=0.001)
    assert all(float(r["rated_efficiency"]) > 0 for r in seed)
    assert all(r["source"].strip() for r in seed)


def test_vehicle_seed_skips_diesel_suv_without_measured_data():
    seed = build_vehicle_seed([])  # no model rows -> no diesel SUV row
    groups = [(r["vehicle_type"], r["fuel_type"]) for r in seed]
    assert ("suv", "diesel") not in groups
    assert len(seed) == 4


def test_summarize_moto_specs_rejects_relabelled_cars(tmp_path):
    path = tmp_path / "moto.csv"
    path.write_text(
        "vid,displacement_l,body_style\n"
        "m1,3.5,Sedan\n"  # car wearing the motorcycle label
        "m2,1.5,Hatchback\n"  # car
        "m3,0.15,Underbone\n"  # a real motorcycle-sized engine
        "m4,,\n",  # no engine data -> cannot trust it
        encoding="utf-8",
    )
    total, usable = summarize_moto_specs(path)
    assert total == 4
    assert usable == 1


def test_load_epa_vehicles_reads_a_minimal_xlsx(tmp_path):
    # Build a tiny xlsx with shared strings, mirroring the EPA layout.
    shared = [
        "Model", "Fuel", "Veh Class", "Cmb MPG", "City MPG", "Hwy MPG",
        "Trans", "Drive", "Test Car", "Gasoline", "midsize car", "30",
        "25", "35", "Auto-8", "2WD",
    ]
    strings_xml = (
        '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        + "".join(f"<si><t>{s}</t></si>" for s in shared)
        + "</sst>"
    )
    sheet_xml = (
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        "<sheetData>"
        '<row r="1">'
        + "".join(f'<c r="{chr(65 + i)}1" t="s"><v>{i}</v></c>' for i in range(8))
        + "</row>"
        '<row r="2">'
        + "".join(f'<c r="{chr(65 + i)}2" t="s"><v>{8 + i}</v></c>' for i in range(8))
        + "</row>"
        "</sheetData></worksheet>"
    )
    path = tmp_path / "epa.xlsx"
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("xl/sharedStrings.xml", strings_xml)
        archive.writestr("xl/worksheets/sheet1.xml", sheet_xml)

    rows = load_epa_vehicles(path)
    assert rows == [
        {
            "Model": "Test Car",
            "Fuel": "Gasoline",
            "Veh Class": "midsize car",
            "Cmb MPG": "30",
            "City MPG": "25",
            "Hwy MPG": "35",
            "Trans": "Auto-8",
            "Drive": "2WD",
        }
    ]
