"""Opt-in database checks (run against the dev Supabase project).

Skipped unless ONEVENTURE_DB_TESTS=1 is set, so the normal test run never needs
the network. Enable with::

    ONEVENTURE_DB_TESTS=1 python -m pytest tests/test_db.py -q
"""

import os
from pathlib import Path

import pytest

from db.connection import connect

pytestmark = pytest.mark.skipif(
    os.environ.get("ONEVENTURE_DB_TESTS") != "1",
    reason="set ONEVENTURE_DB_TESTS=1 to run database checks",
)

TABLES = [
    "users",
    "destinations",
    "vehicles",
    "fuel_prices",
    "trips",
    "trip_destinations",
    "trip_records",
]


def _load_env() -> None:
    env_path = Path(__file__).resolve().parent.parent / ".env"
    if env_path.exists():
        from dotenv import load_dotenv

        load_dotenv(env_path, override=True)


def test_connection_and_schema():
    _load_env()
    with connect() as conn, conn.cursor() as cur:
        cur.execute(
            """
            SELECT table_name FROM information_schema.tables
            WHERE table_schema = 'public'
            """
        )
        present = {row[0] for row in cur.fetchall()}
        missing = [t for t in TABLES if t not in present]
        assert not missing, f"missing tables: {missing}"


def test_vehicle_seed_loaded():
    _load_env()
    with connect() as conn, conn.cursor() as cur:
        cur.execute("SELECT vehicle_type, fuel_type, rated_efficiency FROM vehicles")
        rows = {(t, f): float(eff) for t, f, eff in cur.fetchall()}

    assert ("motorcycle", "gasoline") in rows
    assert ("sedan", "gasoline") in rows
    assert rows[("motorcycle", "gasoline")] == pytest.approx(40.0)
    assert all(eff > 0 for eff in rows.values())


def test_destination_and_fuel_seed_loaded():
    _load_env()
    with connect() as conn, conn.cursor() as cur:
        cur.execute("SELECT count(*) FROM destinations")
        destinations = int(cur.fetchone()[0])
        cur.execute("SELECT count(*) FROM fuel_prices")
        fuel_prices = int(cur.fetchone()[0])

    assert destinations >= 16
    assert fuel_prices >= 2
