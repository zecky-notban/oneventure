"""API tests for the oneVenture backend.

Runs against the real (dev) database but every test's writes are rolled back,
so the database stays exactly as the seeder left it. Requires the schema +
seeds: ``python -m db.manage migrate && python -m db.manage seed``.
"""

import os
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from config import settings  # noqa: E402
from db.connection import connect  # noqa: E402
from src.database import get_conn  # noqa: E402
from src.services import otp  # noqa: E402
from src.security import hash_password  # noqa: E402
from src.services.ml_prediction import clear_model_cache  # noqa: E402


def _load_env() -> None:
    env_path = Path(__file__).resolve().parent.parent / ".env"
    if env_path.exists():
        from dotenv import load_dotenv

        load_dotenv(env_path, override=True)


_load_env()


@pytest.fixture()
def db_conn():
    _load_env()
    conn = connect()
    try:
        yield conn
    finally:
        conn.rollback()
        conn.close()


@pytest.fixture()
def client(db_conn):
    from app import app

    def _override():
        yield db_conn

    app.dependency_overrides[get_conn] = _override
    with TestClient(app) as test_client:
        yield test_client
    app.dependency_overrides.clear()


@pytest.fixture(autouse=True)
def _no_signup_otp(monkeypatch):
    """Old signup fixtures do not need a mailbox.

    The dedicated OTP test switches this back on and captures the sent code.
    Production reads REQUIRE_SIGNUP_OTP (default true).
    """
    monkeypatch.setattr(settings, "require_signup_otp", False)


@pytest.fixture(autouse=True)
def _temporary_uploads(tmp_path, monkeypatch):
    """Keep uploaded images and documents out of the real data directory."""
    monkeypatch.setattr(settings, "upload_dir", str(tmp_path / "uploads"))


@pytest.fixture(autouse=True)
def _hermetic_fuel_model(tmp_path, monkeypatch):
    """Pin every API test to the labelled formula fallback.

    These tests assert the formula contract (``fuel = distance / efficiency``,
    ``expense = fuel x price``). A trained artifact at the default
    ``models/`` path would otherwise change the answers underneath them, so
    the model env vars are pointed at a path that never exists. The Decision
    Tree path is covered by ``tests/test_ml_prediction.py`` with its own
    temporary artifact.
    """
    monkeypatch.setenv(
        "ONEVENTURE_FUEL_MODEL_PATH", str(tmp_path / "no-artifact.joblib")
    )
    monkeypatch.setenv(
        "ONEVENTURE_FUEL_MODEL_METADATA", str(tmp_path / "no-artifact.json")
    )
    clear_model_cache()
    yield
    clear_model_cache()


def _scalar(conn, sql, params=()):
    cur = conn.cursor()
    cur.execute(sql, params)
    return cur.fetchone()[0]


def _make_user(conn, name: str, email: str, password: str, role: str) -> int:
    cur = conn.cursor()
    # Delete-first so a leftover row from an earlier interrupted run cannot
    # fail the suite on the unique-email constraint.
    cur.execute("DELETE FROM users WHERE lower(email) = lower(%s)", (email,))
    cur.execute(
        """
        INSERT INTO users (name, email, password_hash, role)
        VALUES (%s, %s, %s, %s) RETURNING user_id
        """,
        (name, email, hash_password(password), role),
    )
    return cur.fetchone()[0]


def _login(client, email: str, password: str) -> dict:
    response = client.post("/auth/login", json={"email": email, "password": password})
    assert response.status_code == 200, response.text
    return response.json()


def _headers(token: str) -> dict:
    return {"Authorization": f"Bearer {token}"}


def _sedan(conn) -> tuple[int, float]:
    """A sedan catalog row plus its rated efficiency (km/L)."""
    cur = conn.cursor()
    cur.execute(
        """
        SELECT vehicle_id, rated_efficiency FROM vehicles
        WHERE vehicle_type = 'sedan' AND fuel_type = 'gasoline'
        ORDER BY vehicle_id LIMIT 1
        """
    )
    row = cur.fetchone()
    assert row is not None, "no sedan in the vehicle catalog"
    return row[0], float(row[1])


def _sedan_id(conn) -> int:
    return _sedan(conn)[0]


def _destination_id(conn, name: str) -> int:
    return _scalar(conn, "SELECT destination_id FROM destinations WHERE name = %s", (name,))


def _make_destination(
    conn,
    name: str,
    *,
    latitude: float,
    longitude: float,
    town: str = "Vigan City",
    category: str = "Tourist Destination",
) -> int:
    """Insert a manual destination for one test (rolled back afterwards).

    Tests create the rows they need rather than depending on how the dev
    database was seeded — the seed is optional, and the table can legitimately
    be empty on a fresh setup. No commit here: the API handler runs on the
    same connection, so the row is visible, and the fixture rollback removes it.
    """
    cur = conn.cursor()
    cur.execute(
        """
        INSERT INTO destinations
            (name, category, latitude, longitude, town,
             data_source, verification_status)
        VALUES (%s, %s, %s, %s, %s, 'manual', 'approved')
        RETURNING destination_id
        """,
        (name, category, latitude, longitude, town),
    )
    return cur.fetchone()[0]


def _pin_fuel_prices(conn, gasoline: float = 62.50, diesel: float = 58.20) -> None:
    """Pin fuel prices for a test so expense assertions are deterministic."""
    cur = conn.cursor()
    cur.execute("UPDATE fuel_prices SET price_per_liter = %s WHERE fuel_type = 'gasoline'", (gasoline,))
    cur.execute("UPDATE fuel_prices SET price_per_liter = %s WHERE fuel_type = 'diesel'", (diesel,))


def _pin_station_prices(conn, price: float = 62.50) -> None:
    """Pin every non-test gas station's gasoline price.

    Itineraries and trips price fuel at the cheapest station on the route, so a
    test that expects the district price must not have a cheaper OSM-imported
    station (the dev database has one at ₱23/L) sitting on its corridor. The
    fixture rolls the write back.
    """
    cur = conn.cursor()
    cur.execute(
        """
        UPDATE station_fuel_prices AS p
        SET price_per_liter = %s
        FROM destinations d
        WHERE p.destination_id = d.destination_id
          AND p.fuel_type = 'gasoline'
          AND d.name NOT LIKE %s
        """,
        (price, "Test %"),
    )


def _make_station(
    conn,
    name: str,
    *,
    latitude: float,
    longitude: float,
    prices: dict[str, float],
    town: str = "Vigan City",
) -> int:
    """Insert an approved gas station with per-product pump prices."""
    destination_id = _make_destination(
        conn,
        name,
        latitude=latitude,
        longitude=longitude,
        town=town,
        category="Gas Station",
    )
    cur = conn.cursor()
    for fuel_type, price in prices.items():
        cur.execute(
            """
            INSERT INTO station_fuel_prices
                (destination_id, fuel_type, price_per_liter)
            VALUES (%s, %s, %s)
            """,
            (destination_id, fuel_type, price),
        )
    return destination_id


# --- Health, reference data -------------------------------------------------


def test_health(client):
    response = client.get("/health")
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok"
    assert "decision-tree" in body["fuel_model"]
    assert "fallback" in body["fuel_model"]
    # No artifact is committed, so the health payload explains the cold start.
    assert "loaded" in body["model"]


def test_places_lists_and_supports_search(client, db_conn):
    _make_destination(db_conn, "Test Plaza Salcedo", latitude=17.5730, longitude=120.3860)
    _make_destination(db_conn, "Test Pinakbet Farm", latitude=17.5750, longitude=120.3870)

    response = client.get("/places")
    assert response.status_code == 200
    places = response.json()
    assert len(places) >= 2
    first = places[0]
    assert isinstance(first["id"], str)
    assert {"name", "label", "latitude", "longitude", "kind", "town"} <= set(first)

    search = client.get("/places", params={"search": "Pinakbet"})
    assert search.status_code == 200
    matches = search.json()
    # The seeded "Pinakbet Farm" may also match; the created row must be one
    # of the results regardless of how many other rows share the name.
    assert len(matches) >= 1
    assert "Test Pinakbet Farm" in {match["name"] for match in matches}


def test_destination_detail(client, db_conn):
    destination_id = _make_destination(
        db_conn, "Test Calle Crisologo", latitude=17.5747, longitude=120.3869
    )
    response = client.get(f"/destinations/{destination_id}")
    assert response.status_code == 200
    body = response.json()
    assert body["town"] == "Vigan City"
    assert body["latitude"] == pytest.approx(17.5747)


def test_vehicles_seed_listed(client):
    response = client.get("/vehicles")
    assert response.status_code == 200
    vehicles = response.json()
    assert len(vehicles) >= 5
    # The catalog is the Philippine-market one (data/seed/vehicles_ph_catalog.csv),
    # so the rows are real models rather than the old US-EPA list.
    vios = next(v for v in vehicles if v["vehicle_name"] == "Toyota Vios 1.3")
    assert vios["vehicle_type"] == "sedan"
    assert vios["fuel_type"] == "gasoline"
    assert vios["rated_efficiency"] == pytest.approx(14.0)
    # Sedans are offered in both fuel types (the Accent CRDi is the diesel one).
    assert any(
        v["vehicle_type"] == "sedan" and v["fuel_type"] == "diesel" for v in vehicles
    )


def test_fuel_prices_listed(client, db_conn):
    _pin_fuel_prices(db_conn)
    response = client.get("/fuel-prices")
    assert response.status_code == 200
    prices = {row["fuel_type"]: row["price_per_liter"] for row in response.json()}
    assert prices["gasoline"] == pytest.approx(62.50)
    assert prices["diesel"] == pytest.approx(58.20)


# --- Prediction -------------------------------------------------------------


def test_predict_uses_the_shipped_decision_tree(client, db_conn, monkeypatch):
    """End-to-end: /predict must report the Decision Tree, not just the formula."""
    from src.services.fuel_estimation import DECISION_TREE_METHOD_LABEL
    from src.services.ml_prediction import (
        DEFAULT_METADATA_PATH,
        DEFAULT_MODEL_PATH,
    )

    if not DEFAULT_MODEL_PATH.exists() or not DEFAULT_METADATA_PATH.exists():
        pytest.skip("No trained artifact in this checkout.")

    # Undo this module's hermetic fallback pinning for this one test.
    monkeypatch.delenv("ONEVENTURE_FUEL_MODEL_PATH", raising=False)
    monkeypatch.delenv("ONEVENTURE_FUEL_MODEL_METADATA", raising=False)
    clear_model_cache()
    _pin_fuel_prices(db_conn)
    vehicle_id, _ = _sedan(db_conn)

    response = client.post(
        "/predict", json={"distance_km": 50, "vehicle_id": vehicle_id}
    )
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["method"] == DECISION_TREE_METHOD_LABEL
    assert body["fallback_reason"] is None
    assert body["model_version"]


def test_predict_baseline_matches_distance_over_efficiency(client, db_conn):
    _pin_fuel_prices(db_conn)
    vehicle_id, efficiency = _sedan(db_conn)
    response = client.post("/predict", json={"distance_km": 14, "vehicle_id": vehicle_id})
    assert response.status_code == 200
    body = response.json()
    expected_liters = 14 / efficiency
    assert body["predicted_fuel_l"] == pytest.approx(expected_liters, abs=1e-6)
    assert body["trip_expense"] == pytest.approx(expected_liters * 62.50, abs=1e-6)
    assert "formula" in body["method"]


def test_estimate_orders_stops_and_returns_totals(client, db_conn):
    vehicle_id, efficiency = _sedan(db_conn)
    ids = [
        _make_destination(db_conn, "Test Calle Crisologo", latitude=17.5747, longitude=120.3869),
        _make_destination(db_conn, "Test Bantay Bell Tower", latitude=17.5891, longitude=120.3897),
        _make_destination(db_conn, "Test Magsingal Museum", latitude=17.6280, longitude=120.3980),
    ]
    response = client.post(
        "/estimate",
        json={"vehicle_id": vehicle_id, "destination_ids": ids},
    )
    assert response.status_code == 200
    body = response.json()
    # First stop is the anchor; the rest are nearest-neighbour ordered.
    assert body["ordered_destination_ids"][0] == ids[0]
    assert sorted(body["ordered_destination_ids"]) == sorted(ids)
    assert body["distance_km"] > 0
    assert body["predicted_fuel_l"] == pytest.approx(
        body["distance_km"] / efficiency, abs=1e-6
    )
    assert [stop["stop_order"] for stop in body["stops"]] == [1, 2, 3]


def test_itinerary_defaults_expose_labelled_cost_sources(client):
    """The UI explains every fallback cost, so the defaults must be readable."""
    response = client.get("/itinerary/defaults")
    assert response.status_code == 200
    body = response.json()
    assert body["lodging_per_night_php"] > 0
    assert body["meal_per_day_per_traveler_php"] > 0
    assert "Historical Landmark" in body["entrance_fee_php"]
    assert "Restaurant" in body["meal_cost_php"]
    assert "Historical Landmark" in body["visit_minutes"]


def test_itinerary_candidates_rank_approved_destinations(client, db_conn):
    _pin_fuel_prices(db_conn)
    vehicle_id, _efficiency = _sedan(db_conn)
    ids = [
        _make_destination(
            db_conn,
            "Test Itinerary Calle",
            latitude=17.5747,
            longitude=120.3869,
            category="Historical Landmark",
        ),
        _make_destination(
            db_conn,
            "Test Itinerary Church",
            latitude=17.5891,
            longitude=120.3897,
            category="Church / Religious Site",
        ),
        _make_destination(
            db_conn,
            "Test Itinerary Restaurant",
            latitude=17.5755,
            longitude=120.3875,
            category="Restaurant",
        ),
    ]

    response = client.post(
        "/itinerary/candidates",
        json={
            "vehicle_id": vehicle_id,
            "budget_php": 12000,
            "travelers": 2,
            "days": 2,
            "interests": ["historical", "religious"],
            "start_lat": 17.5747,
            "start_lon": 120.3869,
            "start_name": "Vigan City Plaza",
        },
    )
    assert response.status_code == 200, response.text
    body = response.json()
    items = body["items"]
    assert items, "the picker must return ranked destinations"
    returned = {item["destination_id"] for item in items}
    assert set(ids) <= returned

    for item in items:
        assert {
            "destination_id",
            "name",
            "category",
            "town",
            "latitude",
            "longitude",
            "rating",
            "estimated_visit_minutes",
            "entrance_fee_php",
            "avg_meal_cost_php",
            "distance_km",
            "entrance_total_php",
            "meal_total_php",
            "fuel_cost_php",
            "estimated_trip_cost_php",
            "score",
            "reason",
            "method",
        } <= set(item)
        assert item["distance_km"] >= 0
        assert item["estimated_trip_cost_php"] >= item["fuel_cost_php"]
        # Every round trip says where its per-litre price came from.
        assert item["fuel_price"]["source"] in {"route-station", "district-price"}
        assert item["fuel_price"]["price_per_liter"] == pytest.approx(
            item["price_per_liter"]
        )

    scores = [item["score"] for item in items]
    assert scores == sorted(scores, reverse=True)
    assert body["defaults"]["lodging_per_night_php"] > 0


def test_itinerary_recommend_auto_fits_budget_and_returns_days(client, db_conn):
    _pin_fuel_prices(db_conn)
    vehicle_id, _efficiency = _sedan(db_conn)
    for index, (name, category) in enumerate(
        [
            ("Test Auto Calle", "Historical Landmark"),
            ("Test Auto Church", "Church / Religious Site"),
            ("Test Auto Park", "Park / Recreation"),
        ]
    ):
        _make_destination(
            db_conn,
            name,
            latitude=17.57 + index * 0.01,
            longitude=120.39 + index * 0.01,
            category=category,
        )

    response = client.post(
        "/itinerary/recommend",
        json={
            "vehicle_id": vehicle_id,
            "budget_php": 100000,
            "travelers": 2,
            "days": 2,
            "interests": ["historical"],
            "start_lat": 17.5747,
            "start_lon": 120.3869,
            "start_name": "Vigan City Plaza",
        },
    )
    assert response.status_code == 200, response.text
    body = response.json()

    assert body["stops"], "an auto plan must contain at least two stops"
    assert len(body["stops"]) >= 2
    assert len(body["days"]) == 2
    assert body["days"][0]["returns_home"] is False
    assert body["days"][-1]["returns_home"] is True
    assert body["days"][0]["overnight_cost_php"] > 0
    assert body["days"][-1]["overnight_cost_php"] == 0
    assert body["total_cost_php"] <= body["budget_php"]
    assert body["remaining_budget_php"] == pytest.approx(
        body["budget_php"] - body["total_cost_php"], abs=0.01
    )
    assert body["legs"], "the route must include road legs"
    assert body["method"].startswith(("formula", "decision_tree"))
    assert body["request"]["days"] == 2
    assert body["request"]["travelers"] == 2
    assert body["defaults"]["meal_per_day_per_traveler_php"] > 0

    # The plan itself is generated through the fuel model: the response says
    # how many options the Decision Tree priced and why this one won.
    assert body["plan_method"]
    assert body["plan_options_evaluated"] >= 1
    assert body["plan_selected_reason"]

    # Fuel is priced from location data, not just the district table.
    fuel_price = body["fuel_price"]
    assert fuel_price["source"] in {"route-station", "district-price"}
    assert fuel_price["price_per_liter"] == pytest.approx(body["price_per_liter"])
    assert body["fuel_cost_php"] == pytest.approx(
        body["predicted_fuel_l"] * body["price_per_liter"], rel=1e-3
    )
    if fuel_price["source"] == "route-station":
        assert fuel_price["station"]["name"]
        assert fuel_price["stations_considered"] >= 1
        assert fuel_price["corridor_min_php"] <= fuel_price["corridor_max_php"]


def test_itinerary_recommend_manual_picks_are_never_trimmed(client, db_conn):
    """An over-budget manual selection is returned with a warning, not cut."""
    _pin_fuel_prices(db_conn)
    vehicle_id, _efficiency = _sedan(db_conn)
    ids = [
        _make_destination(
            db_conn,
            "Test Manual Calle",
            latitude=17.5747,
            longitude=120.3869,
            category="Historical Landmark",
        ),
        _make_destination(
            db_conn,
            "Test Manual Church",
            latitude=17.5891,
            longitude=120.3897,
            category="Church / Religious Site",
        ),
    ]

    response = client.post(
        "/itinerary/recommend",
        json={
            "vehicle_id": vehicle_id,
            "budget_php": 1,
            "travelers": 2,
            "days": 1,
            "destination_ids": ids,
            "start_lat": 17.5747,
            "start_lon": 120.3869,
        },
    )
    assert response.status_code == 200, response.text
    body = response.json()

    returned = {stop["destination_id"] for stop in body["stops"]}
    assert returned == set(ids)
    assert body["total_cost_php"] > body["budget_php"]
    assert body["remaining_budget_php"] < 0
    assert any("exceeds the budget" in warning for warning in body["warnings"])
    assert body["request"]["destination_ids"] == ids


def test_itinerary_prices_fuel_at_the_cheapest_station_on_the_route(
    client, db_conn
):
    """Compliance item 6: pump prices vary by location and the plan uses them.

    Two stops sit along the national highway. A cheap station and a pricey
    station both sit on that drive; a far cheaper station sits well off it. The
    itinerary must price its fuel at the cheap on-route station, not the
    district table and not the off-route bargain.
    """
    _pin_fuel_prices(db_conn)
    vehicle_id, _efficiency = _sedan(db_conn)
    stop_a = _make_destination(
        db_conn,
        "Test Route Priced A",
        latitude=17.60,
        longitude=120.395,
        category="Tourist Attraction",
    )
    stop_b = _make_destination(
        db_conn,
        "Test Route Priced B",
        latitude=17.628,
        longitude=120.4032,
        category="Church / Religious Site",
    )
    _make_station(
        db_conn,
        "Test Cheap Route Station",
        latitude=17.59,
        longitude=120.393,
        prices={"gasoline": 40.0, "diesel": 38.0},
    )
    _make_station(
        db_conn,
        "Test Pricey Route Station",
        latitude=17.62,
        longitude=120.40,
        prices={"gasoline": 80.0},
    )
    _make_station(
        db_conn,
        "Test Off Route Cheap Station",
        latitude=17.30,
        longitude=120.30,
        prices={"gasoline": 10.0},
        town="San Vicente",
    )
    # The dev database may carry OSM-imported stations with their own prices
    # (one sits at ₱23/L in Vigan). Pin every non-test station to a known
    # price so this test owns its corridor; the fixture rolls the write back.
    cur = db_conn.cursor()
    cur.execute(
        """
        UPDATE station_fuel_prices AS p
        SET price_per_liter = 70.0
        FROM destinations d
        WHERE p.destination_id = d.destination_id
          AND p.fuel_type = 'gasoline'
          AND d.name NOT LIKE %s
        """,
        ("Test %",),
    )

    response = client.post(
        "/itinerary/recommend",
        json={
            "vehicle_id": vehicle_id,
            "budget_php": 100000,
            "travelers": 1,
            "days": 1,
            "destination_ids": [stop_a, stop_b],
            "start_lat": 17.5747,
            "start_lon": 120.3869,
            "start_name": "Vigan City Plaza",
        },
    )
    assert response.status_code == 200, response.text
    body = response.json()

    fuel_price = body["fuel_price"]
    assert fuel_price["source"] == "route-station"
    assert fuel_price["station"]["name"] == "Test Cheap Route Station"
    assert fuel_price["price_per_liter"] == pytest.approx(40.0)
    assert body["price_per_liter"] == pytest.approx(40.0)
    # The off-route bargain and the pricey on-route station were both seen
    # (seeded highway stations join them in the corridor).
    assert fuel_price["stations_considered"] >= 2
    assert fuel_price["corridor_min_php"] == pytest.approx(40.0)
    assert fuel_price["corridor_max_php"] == pytest.approx(80.0)
    # The whole fuel line is priced at that station's pump price.
    assert body["fuel_cost_php"] == pytest.approx(
        body["predicted_fuel_l"] * 40.0, rel=1e-3
    )
    assert fuel_price["district_price_php"] == pytest.approx(62.50)


def test_trip_create_is_idempotent_on_client_id(client, db_conn):
    """A retried create must return the original trip, never a duplicate.

    The app can give up on a slow network while the server is still writing;
    the automatic retry (or the traveler tapping Save again) replays the same
    client id.
    """
    _pin_fuel_prices(db_conn)
    _make_user(db_conn, "Traveler", "idem@test.ph", "secret1", "Traveler")
    headers = _headers(_login(client, "idem@test.ph", "secret1")["access_token"])
    vehicle_id, _efficiency = _sedan(db_conn)
    ids = [
        _make_destination(db_conn, "Test Idem A", latitude=17.5747, longitude=120.3869),
        _make_destination(db_conn, "Test Idem B", latitude=17.5891, longitude=120.3897),
    ]
    payload = {
        "vehicle_id": vehicle_id,
        "destination_ids": ids,
        "client_trip_id": "trip-1700000000000",
    }

    first = client.post("/trips", headers=headers, json=payload)
    assert first.status_code == 201, first.text
    first_id = first.json()["trip_id"]

    # The replay — whether from the app's automatic retry or a second tap —
    # must resolve to the same trip.
    second = client.post("/trips", headers=headers, json=payload)
    assert second.status_code == 201, second.text
    assert second.json()["trip_id"] == first_id

    listed = client.get("/trips", headers=headers)
    assert len(listed.json()) == 1


def test_trip_list_includes_fuel_snapshot_and_start(client, db_conn):
    """GET /trips must carry the snapshot fields the app rebuilds trips from.

    The summary list once omitted ``fuel_price_per_litre`` entirely, and the
    app crashed on startup with ``type 'Null' is not a subtype of type 'num'``
    as soon as a traveler had a saved trip.
    """
    _pin_fuel_prices(db_conn)
    _pin_station_prices(db_conn)
    _make_user(db_conn, "Traveler", "listshape@test.ph", "secret1", "Traveler")
    headers = _headers(_login(client, "listshape@test.ph", "secret1")["access_token"])
    vehicle_id, _efficiency = _sedan(db_conn)
    ids = [
        _make_destination(db_conn, "Test List Shape A", latitude=17.5747, longitude=120.3869),
        _make_destination(db_conn, "Test List Shape B", latitude=17.5891, longitude=120.3897),
    ]

    created = client.post(
        "/trips",
        headers=headers,
        json={
            "vehicle_id": vehicle_id,
            "destination_ids": ids,
            "start_lat": 17.5000,
            "start_lon": 120.3870,
            "start_name": "Caoayan",
        },
    )
    assert created.status_code == 201, created.text

    listed = client.get("/trips", headers=headers)
    assert listed.status_code == 200
    trips = listed.json()
    assert len(trips) == 1
    trip = trips[0]
    assert trip["fuel_price_per_litre"] == pytest.approx(62.50)
    assert trip["fuel_type"] == "gasoline"
    assert trip["start_lat"] == pytest.approx(17.5000)
    assert trip["start_lon"] == pytest.approx(120.3870)
    assert trip["start"]["latitude"] == pytest.approx(17.5000)
    # Every numeric the app casts must be present and non-null.
    for key in (
        "total_distance_km", "travel_time_min", "predicted_fuel_l",
        "trip_expense", "fuel_price_per_litre",
    ):
        assert trip[key] is not None, key


def test_estimate_starts_from_the_nearest_stop_to_the_start_point(client, db_conn):
    _pin_fuel_prices(db_conn)
    vehicle_id, efficiency = _sedan(db_conn)
    ids = [
        _make_destination(db_conn, "Test Magsingal Museum", latitude=17.6280, longitude=120.3980),
        _make_destination(db_conn, "Test Bantay Bell Tower", latitude=17.5891, longitude=120.3897),
        _make_destination(db_conn, "Test Calle Crisologo", latitude=17.5747, longitude=120.3869),
    ]
    # The traveler stands in Caoayan, south of every stop: Calle Crisologo is
    # the nearest, so the route must begin there even though it was picked
    # last. Every leg (start→A, A→B, B→C) is part of the distance.
    response = client.post(
        "/estimate",
        json={
            "vehicle_id": vehicle_id,
            "destination_ids": ids,
            "start_lat": 17.5000,
            "start_lon": 120.3870,
        },
    )
    assert response.status_code == 200
    body = response.json()
    assert body["ordered_destination_ids"][0] == ids[2]  # Calle Crisologo

    legs = (
        route_distance(
            17.5000, 120.3870, 17.5747, 120.3869,
        )
        + route_distance(17.5747, 120.3869, 17.5891, 120.3897)
        + route_distance(17.5891, 120.3897, 17.6280, 120.3980)
    )
    assert body["distance_km"] == pytest.approx(legs, abs=1e-6)
    assert body["predicted_fuel_l"] == pytest.approx(legs / efficiency, abs=1e-6)


def route_distance(lat1, lon1, lat2, lon2):
    from src.services import route_planner

    return route_planner.haversine_km(lat1, lon1, lat2, lon2)


# --- Auth -------------------------------------------------------------------


def test_signup_login_profile_and_password_change(client):
    signup = client.post(
        "/auth/signup",
        json={"name": "Maria Santos", "email": "maria@test.ph", "password": "secret1"},
    )
    assert signup.status_code == 201, signup.text
    token = signup.json()["access_token"]
    assert signup.json()["user"]["role"] == "Traveler"

    me = client.get("/auth/me", headers=_headers(token))
    assert me.status_code == 200
    assert me.json()["email"] == "maria@test.ph"

    duplicate = client.post(
        "/auth/signup",
        json={"name": "Maria Again", "email": "MARIA@test.ph", "password": "secret1"},
    )
    assert duplicate.status_code == 409

    changed = client.put(
        "/auth/password",
        headers=_headers(token),
        json={"current_password": "secret1", "new_password": "newpass1"},
    )
    assert changed.status_code == 200

    old_login = client.post(
        "/auth/login", json={"email": "maria@test.ph", "password": "secret1"}
    )
    assert old_login.status_code == 401
    new_login = client.post(
        "/auth/login", json={"email": "maria@test.ph", "password": "newpass1"}
    )
    assert new_login.status_code == 200


def test_changing_email_needs_otp_to_the_new_address(client, monkeypatch):
    signup = client.post(
        "/auth/signup",
        json={
            "name": "Email Change",
            "email": "emailchange@test.ph",
            "password": "secret1",
        },
    )
    assert signup.status_code == 201, signup.text
    headers = _headers(signup.json()["access_token"])
    sent: dict = {}
    monkeypatch.setattr(
        otp,
        "send_otp_email",
        lambda email, code, purpose: sent.update(
            {"email": email, "code": code, "purpose": purpose}
        ),
    )

    requested = client.post(
        "/auth/email/code",
        headers=headers,
        json={"email": "emailchange.new@test.ph"},
    )
    assert requested.status_code == 200, requested.text
    assert sent["email"] == "emailchange.new@test.ph"
    assert sent["purpose"] == otp.PURPOSE_EMAIL_CHANGE

    # The new address is not saved without the code sent to it.
    without_code = client.put(
        "/auth/me",
        headers=headers,
        json={"name": "Email Change", "email": "emailchange.new@test.ph"},
    )
    assert without_code.status_code == 422
    wrong_code = client.put(
        "/auth/me",
        headers=headers,
        json={
            "name": "Email Change",
            "email": "emailchange.new@test.ph",
            "code": "000000",
        },
    )
    assert wrong_code.status_code == 422

    changed = client.put(
        "/auth/me",
        headers=headers,
        json={
            "name": "Email Change",
            "email": "emailchange.new@test.ph",
            "code": sent["code"],
        },
    )
    assert changed.status_code == 200, changed.text
    assert changed.json()["user"]["email"] == "emailchange.new@test.ph"

    # A name-only save does not ask for another code.
    renamed = client.put(
        "/auth/me",
        headers=headers,
        json={"name": "Email Change Two", "email": "emailchange.new@test.ph"},
    )
    assert renamed.status_code == 200


def test_signup_needs_the_emailed_otp(client, monkeypatch):
    monkeypatch.setattr(settings, "require_signup_otp", True)
    sent: dict[str, str] = {}
    monkeypatch.setattr(
        otp,
        "send_otp_email",
        lambda email, code, purpose: sent.update({purpose: code}),
    )

    requested = client.post(
        "/auth/signup/code", json={"email": "otp@test.ph"}
    )
    assert requested.status_code == 200, requested.text
    assert sent["signup"].isdigit()
    assert len(sent["signup"]) == 6

    payload = {
        "name": "OTP Traveler",
        "email": "otp@test.ph",
        "password": "secret1",
    }
    assert client.post("/auth/signup", json=payload).status_code == 422
    assert (
        client.post(
            "/auth/signup", json={**payload, "code": "000000"}
        ).status_code
        == 422
    )

    accepted = client.post(
        "/auth/signup", json={**payload, "code": sent["signup"]}
    )
    assert accepted.status_code == 201, accepted.text
    assert accepted.json()["user"]["email"] == "otp@test.ph"

    # Replaying the consumed code cannot create a second account, and the
    # email is now taken.
    assert (
        client.post(
            "/auth/signup/code", json={"email": "otp@test.ph"}
        ).status_code
        == 409
    )


def test_password_reset_with_an_emailed_otp(client, db_conn, monkeypatch):
    _make_user(db_conn, "Reset User", "reset-otp@test.ph", "secret1", "Traveler")
    sent: dict[str, str] = {}
    monkeypatch.setattr(
        otp,
        "send_otp_email",
        lambda email, code, purpose: sent.update({purpose: code}),
    )

    forgot = client.post(
        "/auth/password/forgot", json={"email": "reset-otp@test.ph"}
    )
    assert forgot.status_code == 200, forgot.text
    assert len(sent["reset"]) == 6

    wrong = client.post(
        "/auth/password/reset",
        json={
            "email": "reset-otp@test.ph",
            "code": "000000",
            "new_password": "newpass1",
        },
    )
    assert wrong.status_code == 422

    changed = client.post(
        "/auth/password/reset",
        json={
            "email": "reset-otp@test.ph",
            "code": sent["reset"],
            "new_password": "newpass1",
        },
    )
    assert changed.status_code == 200, changed.text
    assert (
        client.post(
            "/auth/login",
            json={"email": "reset-otp@test.ph", "password": "secret1"},
        ).status_code
        == 401
    )
    assert (
        client.post(
            "/auth/login",
            json={"email": "reset-otp@test.ph", "password": "newpass1"},
        ).status_code
        == 200
    )


def test_forgot_password_hides_unknown_email(client, monkeypatch):
    called = False

    def fake_send(email, code, purpose):
        nonlocal called
        called = True

    monkeypatch.setattr(otp, "send_otp_email", fake_send)
    response = client.post(
        "/auth/password/forgot", json={"email": "missing@test.ph"}
    )
    assert response.status_code == 200
    assert called is False


def test_login_rejects_wrong_password(client, db_conn):
    _make_user(db_conn, "Juan", "juan@test.ph", "bagnet123", "Traveler")
    response = client.post(
        "/auth/login", json={"email": "juan@test.ph", "password": "wrong"}
    )
    assert response.status_code == 401


def test_me_requires_token(client):
    assert client.get("/auth/me").status_code == 401


def test_seeded_demo_accounts_login(client):
    """The two accounts the login screen advertises (seeded into the DB)."""
    traveler = client.post(
        "/auth/login",
        json={"email": "juan@smartour.ph", "password": "bagnet123"},
    )
    assert traveler.status_code == 200
    assert traveler.json()["user"]["role"] == "Traveler"

    admin = client.post(
        "/auth/login",
        json={"email": "admin@smartour.ph", "password": "admin123"},
    )
    assert admin.status_code == 200
    assert admin.json()["user"]["role"] == "Admin"

    # The seeded Admin really can manage reference data.
    assert (
        client.put(
            "/fuel-prices/diesel",
            headers=_headers(admin.json()["access_token"]),
            json={"price_per_liter": 58.20},
        ).status_code
        == 200
    )


# --- Roles and admin CRUD ---------------------------------------------------


def test_traveler_cannot_manage_reference_data(client, db_conn):
    _make_user(db_conn, "Traveler", "tvl@test.ph", "secret1", "Traveler")
    token = _login(client, "tvl@test.ph", "secret1")["access_token"]

    assert (
        client.post(
            "/vehicles",
            headers=_headers(token),
            json={"vehicle_type": "van", "fuel_type": "gasoline", "rated_efficiency": 9.9},
        ).status_code
        == 403
    )
    assert (
        client.put(
            "/fuel-prices/gasoline",
            headers=_headers(token),
            json={"price_per_liter": 100},
        ).status_code
        == 403
    )
    assert (
        client.get("/trip-records", headers=_headers(token)).status_code == 403
    )


def test_admin_vehicle_crud(client, db_conn):
    _make_user(db_conn, "Admin", "adm@test.ph", "admin123", "Admin")
    headers = _headers(_login(client, "adm@test.ph", "admin123")["access_token"])

    created = client.post(
        "/vehicles",
        headers=headers,
        json={"vehicle_type": "van", "fuel_type": "gasoline",
              "rated_efficiency": 9.9, "vehicle_name": "Van (gasoline)"},
    )
    assert created.status_code == 201, created.text
    vehicle_id = created.json()["vehicle_id"]

    updated = client.put(
        f"/vehicles/{vehicle_id}",
        headers=headers,
        json={"vehicle_type": "van", "fuel_type": "gasoline",
              "rated_efficiency": 10.2, "vehicle_name": "Van (gasoline)"},
    )
    assert updated.status_code == 200
    assert updated.json()["rated_efficiency"] == pytest.approx(10.2)

    deleted = client.delete(f"/vehicles/{vehicle_id}", headers=headers)
    assert deleted.status_code == 204
    assert client.get(f"/vehicles/{vehicle_id}").status_code == 405  # GET absent


def test_admin_updates_fuel_price(client, db_conn):
    _make_user(db_conn, "Admin", "adm2@test.ph", "admin123", "Admin")
    headers = _headers(_login(client, "adm2@test.ph", "admin123")["access_token"])

    response = client.put(
        "/fuel-prices/gasoline", headers=headers, json={"price_per_liter": 64.10}
    )
    assert response.status_code == 200
    assert response.json()["price_per_liter"] == pytest.approx(64.10)

    # Restore the placeholder so other assertions stay valid.
    client.put("/fuel-prices/gasoline", headers=headers, json={"price_per_liter": 62.50})


def test_admin_destination_crud(client, db_conn):
    _make_user(db_conn, "Admin", "adm3@test.ph", "admin123", "Admin")
    headers = _headers(_login(client, "adm3@test.ph", "admin123")["access_token"])

    created = client.post(
        "/destinations",
        headers=headers,
        json={
            "name": "Test Shrine",
            "category": "Tourist Destination",
            "latitude": 17.6,
            "longitude": 120.4,
            "town": "Vigan City",
        },
    )
    assert created.status_code == 201, created.text
    destination_id = created.json()["destination_id"]

    renamed = client.put(
        f"/destinations/{destination_id}",
        headers=headers,
        json={
            "name": "Test Shrine Renamed",
            "category": "Tourist Destination",
            "latitude": 17.6,
            "longitude": 120.4,
        },
    )
    assert renamed.status_code == 200
    assert renamed.json()["name"] == "Test Shrine Renamed"

    assert client.delete(f"/destinations/{destination_id}", headers=headers).status_code == 204


def test_gas_station_pump_price_round_trips(client, db_conn):
    """Per-station pump prices reach the app for Track's fuel-stop strip."""
    _make_user(db_conn, "Admin", "adm5@test.ph", "admin123", "Admin")
    headers = _headers(_login(client, "adm5@test.ph", "admin123")["access_token"])

    created = client.post(
        "/destinations",
        headers=headers,
        json={
            "name": "Test Highway Station",
            "category": "Gas Station",
            "latitude": 17.6,
            "longitude": 120.4,
            "town": "Bantay",
            "fuel_price_php": 62.30,
        },
    )
    assert created.status_code == 201, created.text
    body = created.json()
    assert body["fuel_price_php"] == pytest.approx(62.30)
    destination_id = body["destination_id"]

    # Travelers read it back through the public detail endpoint.
    detail = client.get(f"/destinations/{destination_id}")
    assert detail.status_code == 200
    assert detail.json()["fuel_price_php"] == pytest.approx(62.30)

    # A non-station row has no pump price, and clearing it round-trips too.
    cleared = client.put(
        f"/destinations/{destination_id}",
        headers=headers,
        json={"name": "Test Highway Station", "category": "Gas Station",
              "latitude": 17.6, "longitude": 120.4},
    )
    assert cleared.status_code == 200
    assert cleared.json()["fuel_price_php"] is None
    assert client.delete(f"/destinations/{destination_id}", headers=headers).status_code == 204


# --- Trips ------------------------------------------------------------------


def test_trip_requires_login(client):
    assert client.get("/trips").status_code == 401


def test_saved_trip_prices_fuel_at_the_station_on_its_route(client, db_conn):
    """A saved plan keeps the route-station price the plan was built with.

    The itinerary and the trip snapshot must never disagree: both price the
    drive at the cheapest station published along it, falling back to the
    district row when no station is on the corridor.
    """
    _pin_fuel_prices(db_conn)
    # Every other station is expensive; the test station undercuts them.
    _pin_station_prices(db_conn, price=70.0)
    _make_user(db_conn, "Traveler", "routetrip@test.ph", "secret1", "Traveler")
    headers = _headers(_login(client, "routetrip@test.ph", "secret1")["access_token"])
    vehicle_id, _efficiency = _sedan(db_conn)
    _make_station(
        db_conn,
        "Test Cheap Trip Station",
        latitude=17.59,
        longitude=120.393,
        prices={"gasoline": 40.0},
    )
    ids = [
        _make_destination(db_conn, "Test Trip Stop A", latitude=17.60, longitude=120.395),
        _make_destination(db_conn, "Test Trip Stop B", latitude=17.628, longitude=120.4032,
                          category="Church / Religious Site"),
    ]

    created = client.post(
        "/trips",
        headers=headers,
        json={
            "vehicle_id": vehicle_id,
            "destination_ids": ids,
            "start_lat": 17.5747,
            "start_lon": 120.3869,
            "start_name": "Vigan City Plaza",
        },
    )
    assert created.status_code == 201, created.text
    trip = created.json()

    assert trip["fuel_price_per_litre"] == pytest.approx(40.0)
    assert trip["trip_expense"] == pytest.approx(
        trip["predicted_fuel_l"] * 40.0, rel=1e-6
    )


def test_admin_overview_counts(client, db_conn):
    # The dashboard is admin-only: anonymous callers and travelers are out.
    assert client.get("/admin/overview").status_code == 401
    _make_user(db_conn, "Traveler", "ovw-traveler@test.ph", "secret1", "Traveler")
    traveler = _headers(_login(client, "ovw-traveler@test.ph", "secret1")["access_token"])
    assert client.get("/admin/overview", headers=traveler).status_code == 403

    _make_user(db_conn, "Admin", "ovw-admin@test.ph", "admin123", "Admin")
    headers = _headers(_login(client, "ovw-admin@test.ph", "admin123")["access_token"])
    response = client.get("/admin/overview", headers=headers)
    assert response.status_code == 200, response.text
    body = response.json()

    assert {"approved", "pending", "rejected", "total"} <= set(body["places"])
    assert body["places"]["approved"] >= 1  # the row created below counts
    assert {"travelers", "admins", "total"} <= set(body["users"])
    assert body["users"]["travelers"] >= 1
    assert body["users"]["admins"] >= 1
    assert body["vehicles"] >= 1
    assert body["fuel_types"] >= 1

    _make_destination(
        db_conn, "Test Overview Shrine", latitude=17.6, longitude=120.4
    )
    after = client.get("/admin/overview", headers=headers).json()
    assert after["places"]["approved"] == body["places"]["approved"] + 1


def test_trip_lifecycle_with_snapshots(client, db_conn):
    _pin_fuel_prices(db_conn)
    _pin_station_prices(db_conn)
    _make_user(db_conn, "Traveler", "trip@test.ph", "secret1", "Traveler")
    headers = _headers(_login(client, "trip@test.ph", "secret1")["access_token"])
    vehicle_id, efficiency = _sedan(db_conn)
    ids = [
        _make_destination(db_conn, "Test Calle Crisologo", latitude=17.5747, longitude=120.3869),
        _make_destination(db_conn, "Test Bantay Bell Tower", latitude=17.5891, longitude=120.3897),
    ]

    created = client.post(
        "/trips",
        headers=headers,
        json={"vehicle_id": vehicle_id, "destination_ids": ids},
    )
    assert created.status_code == 201, created.text
    trip = created.json()
    assert trip["status"] == "planned"
    assert trip["predicted_fuel_l"] == pytest.approx(
        trip["total_distance_km"] / efficiency, abs=1e-6
    )
    # Snapshots present (thesis: saved trips keep their own estimate basis).
    assert trip["fuel_price_per_litre"] == pytest.approx(62.50)
    assert trip["rated_efficiency_snapshot"] == pytest.approx(efficiency)
    assert [stop["stop_order"] for stop in trip["stops"]] == [1, 2]

    listed = client.get("/trips", headers=headers)
    assert listed.status_code == 200
    assert listed.json()[0]["trip_id"] == trip["trip_id"]

    completed = client.put(
        f"/trips/{trip['trip_id']}", headers=headers, json={"status": "completed"}
    )
    assert completed.status_code == 200
    assert completed.json()["status"] == "completed"

    removed = client.put(
        f"/trips/{trip['trip_id']}",
        headers=headers,
        json={"destination_ids": ids[:1]},
    )
    assert removed.status_code == 200
    assert removed.json()["total_distance_km"] == pytest.approx(0.0)
    assert len(removed.json()["stops"]) == 1

    assert client.delete(f"/trips/{trip['trip_id']}", headers=headers).status_code == 204
    assert client.get(f"/trips/{trip['trip_id']}", headers=headers).status_code == 404


def test_trip_records_feed_the_future_model(client, db_conn):
    _make_user(db_conn, "Admin", "adm4@test.ph", "admin123", "Admin")
    admin_headers = _headers(_login(client, "adm4@test.ph", "admin123")["access_token"])
    _make_user(db_conn, "Traveler", "rec@test.ph", "secret1", "Traveler")
    traveler_headers = _headers(_login(client, "rec@test.ph", "secret1")["access_token"])
    vehicle_id = _sedan_id(db_conn)

    created = client.post(
        "/trip-records",
        headers=traveler_headers,
        json={"vehicle_id": vehicle_id, "distance_km": 15.2, "fuel_used_l": 1.1},
    )
    assert created.status_code == 201, created.text

    assert (
        client.get("/trip-records", headers=traveler_headers).status_code == 403
    )
    records = client.get("/trip-records", headers=admin_headers)
    assert records.status_code == 200
    assert any(row["distance_km"] == pytest.approx(15.2) for row in records.json())


# --- LGU Admin accounts -----------------------------------------------------


def test_admin_creates_lgu_account_and_station_lifecycle(
    client, db_conn, monkeypatch
):
    """The Admin makes the LGU account, emails it, and it manages stations."""
    sent: dict = {}
    monkeypatch.setattr(
        otp, "send_lgu_account_email", lambda **kwargs: sent.update(kwargs)
    )
    _make_user(db_conn, "Admin", "lgumaker@test.ph", "admin123", "Admin")
    admin_headers = _headers(
        _login(client, "lgumaker@test.ph", "admin123")["access_token"]
    )

    made = client.post(
        "/admin/lgu-admins",
        headers=admin_headers,
        json={
            "name": "Vigan City LGU",
            "email": "owner@test.ph",
            "municipality": "Vigan City",
        },
    )
    assert made.status_code == 201, made.text
    body = made.json()
    assert body["user"]["role"] == "LGU Admin"
    assert body["user"]["municipality"] == "Vigan City"
    assert body["email_sent"] is True
    assert sent["email"] == "owner@test.ph"
    assert sent["temporary_password"] == body["temporary_password"]
    assert len(body["temporary_password"]) == 12
    owner_id = body["user"]["user_id"]
    headers = _headers(
        _login(client, "owner@test.ph", body["temporary_password"])[
            "access_token"
        ]
    )

    created = client.post(
        "/stations",
        headers=headers,
        json={
            "name": "Owner Test Fuel",
            "latitude": 17.57,
            "longitude": 120.38,
            "town": "Vigan City",
            "address": "National Highway",
        },
    )
    assert created.status_code == 201, created.text
    station = created.json()
    station_id = station["destination_id"]
    assert station["category"] == "Gas Station"
    assert station["owner_user_id"] == owner_id
    # The LGU added it, so the municipal stage is done; the super admin still
    # has to accept it before travelers can see it.
    assert station["lgu_status"] == "approved"
    assert station["verification_status"] == "pending"
    assert station["station_prices"] == {}

    priced = client.put(
        f"/stations/{station_id}/prices",
        headers=headers,
        json={
            "prices": [
                {"fuel_type": "gasoline", "price_per_liter": 61.50},
                {"fuel_type": "diesel", "price_per_liter": 58.00},
                {"fuel_type": "kerosene", "price_per_liter": 70.00},
            ]
        },
    )
    assert priced.status_code == 200, priced.text
    body = priced.json()
    assert body["station_prices"] == {
        "gasoline": pytest.approx(61.50),
        "diesel": pytest.approx(58.00),
        "kerosene": pytest.approx(70.00),
    }
    # Legacy single price mirrors gasoline for older clients.
    assert body["fuel_price_php"] == pytest.approx(61.50)

    mine = client.get("/stations/mine", headers=headers)
    assert mine.status_code == 200
    assert [row["destination_id"] for row in mine.json()] == [station_id]

    # It stays invisible to travelers until the super admin approves it.
    public_ids = {
        row["destination_id"] for row in client.get("/destinations").json()
    }
    assert station_id not in public_ids

    _make_user(db_conn, "Admin", "stationreview@test.ph", "admin123", "Admin")
    admin_headers = _headers(
        _login(client, "stationreview@test.ph", "admin123")["access_token"]
    )
    pending = client.get("/admin/submissions", headers=admin_headers).json()
    assert station_id in {row["destination_id"] for row in pending["items"]}
    accepted = client.put(
        f"/admin/submissions/{station_id}",
        headers=admin_headers,
        json={"status": "approved"},
    )
    assert accepted.status_code == 200, accepted.text

    # Now the station is public and carries its per-product prices.
    public = {
        row["destination_id"]: row
        for row in client.get("/destinations").json()
        if row["category"] == "Gas Station"
    }
    assert public[station_id]["station_prices"]["diesel"] == pytest.approx(58.00)

    renamed = client.put(
        f"/stations/{station_id}",
        headers=headers,
        json={
            "name": "Owner Test Fuel Renamed",
            "latitude": 17.58,
            "longitude": 120.39,
            "town": "Bantay",
        },
    )
    assert renamed.status_code == 200
    assert renamed.json()["name"] == "Owner Test Fuel Renamed"

    assert (
        client.delete(f"/stations/{station_id}", headers=headers).status_code == 204
    )
    assert (
        client.get(f"/stations/{station_id}", headers=headers).status_code == 404
    )


def test_station_endpoints_reject_wrong_role_and_foreign_station(client, db_conn):
    _make_user(db_conn, "Traveler", "notowner@test.ph", "secret1", "Traveler")
    traveler_headers = _headers(_login(client, "notowner@test.ph", "secret1")["access_token"])
    assert (
        client.post(
            "/stations",
            headers=traveler_headers,
            json={"name": "Nope Fuel", "latitude": 17.57, "longitude": 120.38},
        ).status_code
        == 403
    )
    assert client.get("/stations/mine", headers=traveler_headers).status_code == 403

    _make_user(db_conn, "Owner A", "ownera@test.ph", "secret1", "LGU Admin")
    _make_user(db_conn, "Owner B", "ownerb@test.ph", "secret1", "LGU Admin")
    headers_a = _headers(_login(client, "ownera@test.ph", "secret1")["access_token"])
    headers_b = _headers(_login(client, "ownerb@test.ph", "secret1")["access_token"])

    station = client.post(
        "/stations",
        headers=headers_a,
        json={
            "name": "Owner A Fuel",
            "town": "Vigan City",
            "latitude": 17.57,
            "longitude": 120.38,
        },
    ).json()

    assert client.get(f"/stations/{station['destination_id']}", headers=headers_b).status_code == 403
    assert (
        client.put(
            f"/stations/{station['destination_id']}",
            headers=headers_b,
            # In-district coordinates: this request is refused for OWNERSHIP,
            # not for its body (an out-of-district pin would 422 first — see
            # test_writes_reject_coordinates_outside_the_district).
            json={"name": "Hijacked", "latitude": 17.57, "longitude": 120.38},
        ).status_code
        == 403
    )
    assert (
        client.put(
            f"/stations/{station['destination_id']}/prices",
            headers=headers_b,
            json={"prices": []},
        ).status_code
        == 403
    )

    # Invalid product names and duplicates are refused before any write.
    assert (
        client.put(
            f"/stations/{station['destination_id']}/prices",
            headers=headers_a,
            json={"prices": [{"fuel_type": "rocket_fuel", "price_per_liter": 1}]},
        ).status_code
        == 422
    )
    assert (
        client.put(
            f"/stations/{station['destination_id']}/prices",
            headers=headers_a,
            json={
                "prices": [
                    {"fuel_type": "gasoline", "price_per_liter": 60},
                    {"fuel_type": "gasoline", "price_per_liter": 61},
                ]
            },
        ).status_code
        == 422
    )


def test_admin_can_price_a_station_they_do_not_own(client, db_conn):
    _make_user(db_conn, "Admin", "admstation@test.ph", "admin123", "Admin")
    admin_headers = _headers(_login(client, "admstation@test.ph", "admin123")["access_token"])
    station_id = _make_destination(
        db_conn,
        "Admin Priced Fuel",
        latitude=17.57,
        longitude=120.38,
        category="Gas Station",
    )
    response = client.put(
        f"/stations/{station_id}/prices",
        headers=admin_headers,
        json={"prices": [{"fuel_type": "diesel", "price_per_liter": 57.25}]},
    )
    assert response.status_code == 200, response.text
    assert response.json()["station_prices"] == {"diesel": pytest.approx(57.25)}
    # No gasoline row: the legacy fallback takes the first product.
    assert response.json()["fuel_price_php"] == pytest.approx(57.25)


def test_public_signup_cannot_make_an_lgu_admin(client):
    response = client.post(
        "/auth/signup",
        json={
            "name": "Self Made LGU",
            "email": "selflgu@test.ph",
            "password": "secret1",
            "account_type": "lgu_admin",
            "municipality": "Vigan City",
        },
    )
    assert response.status_code == 403
    assert "oneVenture Admin" in response.json()["detail"]


def test_signup_rejects_unknown_account_type(client):
    response = client.post(
        "/auth/signup",
        json={
            "name": "Bad Role",
            "email": "badrole@test.ph",
            "password": "secret1",
            "account_type": "admin",
        },
    )
    assert response.status_code == 422


# --- Place Owner accounts ---------------------------------------------------


def _place_signup(client, email: str = "place@test.ph") -> tuple[dict, int]:
    response = client.post(
        "/auth/signup",
        json={
            "name": "Place Owner",
            "email": email,
            "password": "secret1",
            "account_type": "place_owner",
        },
    )
    assert response.status_code == 201, response.text
    assert response.json()["user"]["role"] == "Place Owner"
    return _headers(response.json()["access_token"]), response.json()["user"]["user_id"]


_PDF_BYTES = b"%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF\n"


def _upload_document(
    client,
    headers: dict,
    place_id: int,
    document_type: str = "Business permit",
):
    response = client.post(
        f"/places/{place_id}/documents",
        headers=headers,
        data={"document_type": document_type},
        files={"file": ("permit.pdf", _PDF_BYTES, "application/pdf")},
    )
    assert response.status_code == 201, response.text
    return response.json()


def _submit_place(client, headers: dict, place_id: int) -> dict:
    """Attach one document and send a draft to the LGU queue."""
    _upload_document(client, headers, place_id)
    response = client.post(f"/places/{place_id}/submit", headers=headers)
    assert response.status_code == 200, response.text
    return response.json()


def _request_claim(client, headers: dict, place_id: int, message: str = ""):
    return client.post(
        f"/places/{place_id}/claim",
        headers=headers,
        data={
            "message": message,
            "document_types_json": '["Business permit"]',
        },
        files=[("files", ("permit.pdf", _PDF_BYTES, "application/pdf"))],
    )


def _approve_submission(client, db_conn, destination_id: int, town: str) -> None:
    """Take a submitted place through the LGU stage and the final Admin stage."""
    lgu_email = f"lgu-{destination_id}@test.ph"
    _make_user(db_conn, "LGU", lgu_email, "secret1", "LGU Admin")
    cur = db_conn.cursor()
    cur.execute(
        "UPDATE users SET municipality = %s WHERE lower(email) = lower(%s)",
        (town, lgu_email),
    )
    lgu_headers = _headers(_login(client, lgu_email, "secret1")["access_token"])
    lgu = client.put(
        f"/lgu/submissions/{destination_id}",
        headers=lgu_headers,
        json={"status": "approved"},
    )
    assert lgu.status_code == 200, lgu.text
    # The LGU stage does not publish the place yet.
    assert lgu.json()["lgu_status"] == "approved"
    assert lgu.json()["verification_status"] == "pending"

    admin_email = f"review-{destination_id}@test.ph"
    _make_user(db_conn, "Admin", admin_email, "admin123", "Admin")
    admin_headers = _headers(_login(client, admin_email, "admin123")["access_token"])
    final = client.put(
        f"/admin/submissions/{destination_id}",
        headers=admin_headers,
        json={"status": "approved"},
    )
    assert final.status_code == 200, final.text
    assert final.json()["verification_status"] == "approved"


def test_place_owner_signup_and_place_lifecycle(client, db_conn):
    headers, owner_id = _place_signup(client)

    restaurant = client.post(
        "/places",
        headers=headers,
        json={
            "name": "Owner Test Kitchen",
            "category": "Restaurant",
            "latitude": 17.5747,
            "longitude": 120.3869,
            "town": "Vigan City",
        },
    )
    assert restaurant.status_code == 201, restaurant.text
    restaurant_id = restaurant.json()["destination_id"]
    assert restaurant.json()["owner_user_id"] == owner_id
    # A new place starts as a private draft until documents are attached.
    assert restaurant.json()["lgu_status"] == "draft"
    assert restaurant.json()["verification_status"] == "draft"
    assert restaurant.json()["menu"] == []
    assert (
        client.post(f"/places/{restaurant_id}/submit", headers=headers).status_code
        == 422
    )
    submitted = _submit_place(client, headers, restaurant_id)
    assert submitted["lgu_status"] == "pending"
    assert submitted["verification_status"] == "pending"
    documents = client.get(f"/places/{restaurant_id}/documents", headers=headers)
    assert documents.status_code == 200
    assert len(documents.json()) == 1

    menu = client.put(
        f"/places/{restaurant_id}/menu",
        headers=headers,
        json={
            "items": [
                {"name": "Bagnet", "price_php": 250, "category": "Main", "sort_order": 1},
                {"name": "Juice", "price_php": 80, "category": "Drink", "sort_order": 2},
            ]
        },
    )
    assert menu.status_code == 200, menu.text
    assert [item["name"] for item in menu.json()["menu"]] == ["Bagnet", "Juice"]
    assert menu.json()["avg_meal_cost_php"] == pytest.approx(165.0)

    transient = client.post(
        "/places",
        headers=headers,
        json={
            "name": "Owner Test Transient",
            "category": "Transient / Lodging",
            "latitude": 17.58,
            "longitude": 120.39,
            "town": "Bantay",
        },
    )
    assert transient.status_code == 201, transient.text
    transient_id = transient.json()["destination_id"]
    _submit_place(client, headers, transient_id)

    rates = client.put(
        f"/places/{transient_id}/rates",
        headers=headers,
        json={
            "rates": [
                {
                    "label": "Solo",
                    "capacity": 1,
                    "price_per_night_php": 700,
                    "price_per_person_php": 700,
                    "sort_order": 1,
                },
                {
                    "label": "For two",
                    "capacity": 2,
                    "price_per_night_php": 1100,
                    "price_per_person_php": 550,
                    "sort_order": 2,
                },
            ]
        },
    )
    assert rates.status_code == 200, rates.text
    assert [rate["label"] for rate in rates.json()["rates"]] == ["Solo", "For two"]
    # The cheapest room is the nightly estimate the budget uses.
    assert rates.json()["lodging_cost_per_night_php"] == pytest.approx(700.0)

    mine = client.get("/places/mine", headers=headers)
    assert mine.status_code == 200
    assert {row["destination_id"] for row in mine.json()} == {
        restaurant_id,
        transient_id,
    }

    # Neither place is visible to travelers yet.
    assert restaurant_id not in {
        row["destination_id"] for row in client.get("/destinations").json()
    }

    _approve_submission(client, db_conn, restaurant_id, "Vigan City")
    _approve_submission(client, db_conn, transient_id, "Bantay")

    public = {row["destination_id"]: row for row in client.get("/destinations").json()}
    assert len(public[restaurant_id]["menu"]) == 2
    assert len(public[transient_id]["rates"]) == 2

    renamed = client.put(
        f"/places/{restaurant_id}",
        headers=headers,
        json={
            "name": "Owner Test Kitchen Renamed",
            "category": "Restaurant",
            "latitude": 17.5747,
            "longitude": 120.3869,
            "town": "Vigan City",
        },
    )
    assert renamed.status_code == 200
    assert renamed.json()["name"] == "Owner Test Kitchen Renamed"

    # Clearing a menu is allowed (an empty list replaces the old one).
    cleared = client.put(
        f"/places/{restaurant_id}/menu", headers=headers, json={"items": []}
    )
    assert cleared.status_code == 200
    assert cleared.json()["menu"] == []

    assert client.delete(f"/places/{restaurant_id}", headers=headers).status_code == 204
    assert client.delete(f"/places/{transient_id}", headers=headers).status_code == 204


def _make_lgu_headers(client, db_conn, email: str, municipality: str) -> dict:
    _make_user(db_conn, "LGU", email, "secret1", "LGU Admin")
    cur = db_conn.cursor()
    cur.execute(
        "UPDATE users SET municipality = %s WHERE lower(email) = lower(%s)",
        (municipality, email),
    )
    return _headers(_login(client, email, "secret1")["access_token"])


def test_place_claim_needs_lgu_then_admin_approval(client, db_conn):
    headers, owner_id = _place_signup(client, "claimer@test.ph")
    target_id = _make_destination(
        db_conn,
        "Claim Target Cafe",
        latitude=17.5747,
        longitude=120.3869,
        category="Cafe",
    )

    claimable = client.get("/places/claimable", headers=headers)
    assert claimable.status_code == 200
    assert target_id in {row["destination_id"] for row in claimable.json()}

    claim = _request_claim(client, headers, target_id, "I operate this cafe.")
    assert claim.status_code == 201, claim.text
    request_id = claim.json()["request_id"]
    assert claim.json()["status"] == "pending"
    assert claim.json()["lgu_status"] == "pending"
    assert claim.json()["document_count"] == 1

    # Before approval the requester still does not own the place.
    assert client.get(f"/places/{target_id}", headers=headers).status_code == 403
    # A second open claim for the same place is refused.
    assert _request_claim(client, headers, target_id).status_code == 409

    _make_user(db_conn, "Admin", "placeadmin@test.ph", "admin123", "Admin")
    admin_headers = _headers(
        _login(client, "placeadmin@test.ph", "admin123")["access_token"]
    )
    # The super admin neither sees nor decides a claim before the LGU.
    admin_queue = client.get("/places/claims", headers=admin_headers)
    assert admin_queue.status_code == 200
    assert all(row["request_id"] != request_id for row in admin_queue.json())
    skipped = client.put(
        f"/places/claims/{request_id}",
        headers=admin_headers,
        json={"status": "approved"},
    )
    assert skipped.status_code == 409
    assert "LGU" in skipped.json()["detail"]

    # The municipal LGU reviews its town's queue and accepts the proof.
    lgu_headers = _make_lgu_headers(
        client, db_conn, "placelgu@test.ph", "Vigan City"
    )
    lgu_queue = client.get("/places/claims", headers=lgu_headers)
    assert any(row["request_id"] == request_id for row in lgu_queue.json())
    accepted = client.put(
        f"/places/claims/{request_id}",
        headers=lgu_headers,
        json={"status": "approved"},
    )
    assert accepted.status_code == 200, accepted.text
    assert accepted.json()["lgu_status"] == "approved"
    assert accepted.json()["status"] == "pending"
    # Acceptance alone does not transfer ownership.
    assert client.get(f"/places/{target_id}", headers=headers).status_code == 403

    # Now it reaches the super admin, whose approval transfers the place.
    pending = client.get("/places/claims", headers=admin_headers)
    assert any(row["request_id"] == request_id for row in pending.json())
    approved = client.put(
        f"/places/claims/{request_id}",
        headers=admin_headers,
        json={"status": "approved"},
    )
    assert approved.status_code == 200, approved.text
    assert approved.json()["status"] == "approved"

    inbox = client.get("/notifications", headers=headers).json()
    assert any(
        row["notification_type"] == "claim_lgu_approved"
        and row["related_entity_id"] == target_id
        for row in inbox
    )
    assert any(
        row["notification_type"] == "claim_approved"
        and row["related_entity_id"] == target_id
        for row in inbox
    )

    assert client.get(f"/places/{target_id}", headers=headers).json()["owner_user_id"] == owner_id
    assert target_id in {
        row["destination_id"] for row in client.get("/places/mine", headers=headers).json()
    }
    assert target_id not in {
        row["destination_id"]
        for row in client.get("/places/claimable", headers=headers).json()
    }
    # A reviewed claim cannot be approved twice.
    assert (
        client.put(
            f"/places/claims/{request_id}",
            headers=admin_headers,
            json={"status": "approved"},
        ).status_code
        == 409
    )


def test_place_claim_lgu_rejection_keeps_ownership_unassigned(client, db_conn):
    headers, _owner_id = _place_signup(client, "rejectme@test.ph")
    target_id = _make_destination(
        db_conn,
        "Rejected Claim Diner",
        latitude=17.5747,
        longitude=120.3869,
        category="Restaurant",
    )
    claim = _request_claim(client, headers, target_id)
    request_id = claim.json()["request_id"]

    lgu_headers = _make_lgu_headers(
        client, db_conn, "placerejectlgu@test.ph", "Vigan City"
    )
    rejected = client.put(
        f"/places/claims/{request_id}",
        headers=lgu_headers,
        json={"status": "rejected", "remarks": "Permit does not match."},
    )
    assert rejected.status_code == 200
    assert rejected.json()["status"] == "rejected"
    assert rejected.json()["lgu_status"] == "rejected"
    inbox = client.get("/notifications", headers=headers).json()
    rejection = next(
        row for row in inbox if row["notification_type"] == "claim_rejected"
    )
    assert "Permit does not match." in rejection["message"]
    assert client.get(f"/places/{target_id}", headers=headers).status_code == 403
    assert target_id in {
        row["destination_id"]
        for row in client.get("/places/claimable", headers=headers).json()
    }
    # A terminal municipal rejection cannot be reconsidered by the super admin.
    _make_user(db_conn, "Admin", "placereject@test.ph", "admin123", "Admin")
    admin_headers = _headers(
        _login(client, "placereject@test.ph", "admin123")["access_token"]
    )
    assert (
        client.put(
            f"/places/claims/{request_id}",
            headers=admin_headers,
            json={"status": "approved"},
        ).status_code
        == 409
    )


_PNG_BYTES = b"\x89PNG\r\n\x1a\n" + b"\x00" * 32


def test_place_media_are_private_and_review_notifies_the_owner(client, db_conn):
    """Multiple public images, confidential documents, and owner notifications."""
    headers, _owner_id = _place_signup(client, "mediaowner@test.ph")
    place = client.post(
        "/places",
        headers=headers,
        json={
            "name": "Media Test Diner",
            "category": "Restaurant",
            "town": "Vigan City",
            "latitude": 17.5747,
            "longitude": 120.3869,
        },
    ).json()
    place_id = place["destination_id"]

    for index in range(2):
        image = client.post(
            f"/places/{place_id}/images",
            headers=headers,
            data={"caption": f"Photo {index + 1}", "display_order": index},
            files={"file": (f"photo{index}.png", _PNG_BYTES, "image/png")},
        )
        assert image.status_code == 201, image.text

    detail = client.get(f"/places/{place_id}", headers=headers).json()
    assert [row["caption"] for row in detail["images"]] == ["Photo 1", "Photo 2"]
    assert detail["created_at"] is not None

    # A text file is not an accepted document, and a PDF is not an image.
    assert (
        client.post(
            f"/places/{place_id}/documents",
            headers=headers,
            data={"document_type": "Business permit"},
            files={"file": ("notes.txt", b"not a permit", "text/plain")},
        ).status_code
        == 422
    )
    assert (
        client.post(
            f"/places/{place_id}/images",
            headers=headers,
            files={"file": ("fake.pdf", _PDF_BYTES, "application/pdf")},
        ).status_code
        == 422
    )

    first = _upload_document(client, headers, place_id, "BIR registration")
    second = client.post(
        f"/places/{place_id}/documents",
        headers=headers,
        data={"document_type": "Mayor's permit"},
        files={"file": ("permit.png", _PNG_BYTES, "image/png")},
    )
    assert second.status_code == 201, second.text

    # No document path leaks into the listing payload.
    assert "documents" not in detail

    outsider, _ = _place_signup(client, "mediaoutsider@test.ph")
    assert (
        client.get(f"/places/{place_id}/documents", headers=outsider).status_code
        == 403
    )
    assert (
        client.get(f"/media/documents/{first['document_id']}", headers=outsider).status_code
        == 403
    )

    _make_user(db_conn, "Traveler", "mediatraveler@test.ph", "secret1", "Traveler")
    traveler = _headers(
        _login(client, "mediatraveler@test.ph", "secret1")["access_token"]
    )
    assert (
        client.get(f"/places/{place_id}/documents", headers=traveler).status_code
        == 403
    )
    assert (
        client.get(f"/media/documents/{first['document_id']}", headers=traveler).status_code
        == 403
    )
    assert (
        client.get(f"/media/documents/{first['document_id']}").status_code == 401
    )
    # A pending listing's image is private too.
    assert client.get(detail["images"][0]["url"]).status_code == 404

    submitted = client.post(f"/places/{place_id}/submit", headers=headers)
    assert submitted.status_code == 200, submitted.text
    _approve_submission(client, db_conn, place_id, "Vigan City")

    public = client.get("/destinations").json()
    row = next(item for item in public if item["destination_id"] == place_id)
    assert len(row["images"]) == 2
    assert "documents" not in row
    assert client.get(row["images"][0]["url"]).status_code == 200
    assert (
        client.get(f"/media/documents/{first['document_id']}").status_code == 401
    )

    inbox = client.get("/notifications", headers=headers).json()
    types = {item["notification_type"] for item in inbox}
    assert {"lgu_approved", "admin_approved"} <= types
    assert all(item["listing_name"] == "Media Test Diner" for item in inbox)
    assert client.get("/notifications/unread-count", headers=headers).json()["unread"] == 2

    marked = client.put(
        f"/notifications/{inbox[0]['notification_id']}/read", headers=headers
    )
    assert marked.status_code == 200
    assert client.get("/notifications/unread-count", headers=headers).json()["unread"] == 1
    assert client.put("/notifications/read-all", headers=headers).status_code == 200
    assert client.get("/notifications/unread-count", headers=headers).json()["unread"] == 0

    # An unrelated account cannot read or mark the owner's inbox entries.
    assert (
        client.put(
            f"/notifications/{inbox[0]['notification_id']}/read", headers=outsider
        ).status_code
        == 404
    )
    assert client.get("/notifications", headers=outsider).json() == []


def test_submission_rejection_needs_remarks_and_notifies_the_owner(client, db_conn):
    headers, _ = _place_signup(client, "rejectowner@test.ph")
    place = client.post(
        "/places",
        headers=headers,
        json={
            "name": "Rejected Test Cafe",
            "category": "Cafe",
            "town": "Vigan City",
            "latitude": 17.5747,
            "longitude": 120.3869,
        },
    ).json()
    place_id = place["destination_id"]
    _submit_place(client, headers, place_id)

    _make_user(db_conn, "LGU", "rejectlgu@test.ph", "secret1", "LGU Admin")
    db_conn.cursor().execute(
        "UPDATE users SET municipality = 'Vigan City' "
        "WHERE lower(email) = 'rejectlgu@test.ph'"
    )
    lgu = _headers(_login(client, "rejectlgu@test.ph", "secret1")["access_token"])

    assert (
        client.put(
            f"/lgu/submissions/{place_id}",
            headers=lgu,
            json={"status": "rejected"},
        ).status_code
        == 422
    )
    rejected = client.put(
        f"/lgu/submissions/{place_id}",
        headers=lgu,
        json={"status": "rejected", "remarks": "Upload a readable permit."},
    )
    assert rejected.status_code == 200, rejected.text
    assert rejected.json()["lgu_remarks"] == "Upload a readable permit."

    inbox = client.get("/notifications", headers=headers).json()
    notice = next(row for row in inbox if row["notification_type"] == "rejected")
    assert "Upload a readable permit." in notice["message"]
    assert notice["listing_name"] == "Rejected Test Cafe"
    assert client.get("/notifications/unread-count", headers=headers).json()["unread"] == 1


def test_place_endpoints_reject_wrong_role_and_wrong_category(client, db_conn):
    _make_user(db_conn, "Traveler", "notplace@test.ph", "secret1", "Traveler")
    traveler_headers = _headers(
        _login(client, "notplace@test.ph", "secret1")["access_token"]
    )
    assert client.get("/places/mine", headers=traveler_headers).status_code == 403
    assert (
        client.post(
            "/places",
            headers=traveler_headers,
            json={
                "name": "Nope Kitchen",
                "category": "Restaurant",
                "latitude": 17.57,
                "longitude": 120.38,
            },
        ).status_code
        == 403
    )

    headers, _ = _place_signup(client, "catcheck@test.ph")
    assert (
        client.post(
            "/places",
            headers=headers,
            json={
                "name": "Nope Fuel",
                "category": "Gas Station",
                "latitude": 17.57,
                "longitude": 120.38,
            },
        ).status_code
        == 422
    )

    transient = client.post(
        "/places",
        headers=headers,
        json={
            "name": "Menu On A Room",
            "category": "Transient / Lodging",
            "town": "Vigan City",
            "latitude": 17.57,
            "longitude": 120.38,
        },
    ).json()
    assert (
        client.put(
            f"/places/{transient['destination_id']}/menu",
            headers=headers,
            json={"items": [{"name": "Nope", "price_php": 10}]},
        ).status_code
        == 422
    )

    restaurant = client.post(
        "/places",
        headers=headers,
        json={
            "name": "Rates On A Diner",
            "category": "Restaurant",
            "town": "Vigan City",
            "latitude": 17.57,
            "longitude": 120.38,
        },
    ).json()
    assert (
        client.put(
            f"/places/{restaurant['destination_id']}/rates",
            headers=headers,
            json={
                "rates": [
                    {"label": "Solo", "capacity": 1, "price_per_night_php": 500}
                ]
            },
        ).status_code
        == 422
    )


# --- District coordinate guard -----------------------------------------------


def test_writes_reject_coordinates_outside_the_district(client, db_conn):
    """The map can only frame the First District, so no write may store a pin
    outside it — the same rule the Flutter map picker enforces client-side."""
    admin = client.post(
        "/auth/login",
        json={"email": "admin@smartour.ph", "password": "admin123"},
    )
    assert admin.status_code == 200
    admin_headers = _headers(admin.json()["access_token"])
    outside = {"latitude": 18.06, "longitude": 120.52}  # Ilocos Norte

    assert (
        client.post(
            "/destinations",
            headers=admin_headers,
            json={"name": "Off Map", "category": "Park / Recreation", **outside},
        ).status_code
        == 422
    )

    placed = client.post(
        "/destinations",
        headers=admin_headers,
        json={
            "name": "On Map",
            "category": "Park / Recreation",
            "latitude": 17.57,
            "longitude": 120.38,
        },
    )
    assert placed.status_code == 201, placed.text
    assert (
        client.put(
            f"/destinations/{placed.json()['destination_id']}",
            headers=admin_headers,
            json={"name": "Moved Off Map", "category": "Park / Recreation", **outside},
        ).status_code
        == 422
    )

    owner_headers, _ = _place_signup(client, "offmap@test.ph")
    assert (
        client.post(
            "/places",
            headers=owner_headers,
            json={
                "name": "Owner Off Map",
                "category": "Restaurant",
                **outside,
            },
        ).status_code
        == 422
    )

    _make_user(db_conn, "LGU Co", "offmapstation@test.ph", "secret1", "LGU Admin")
    db_conn.cursor().execute(
        "UPDATE users SET municipality = 'Vigan City' "
        "WHERE lower(email) = 'offmapstation@test.ph'"
    )
    station_headers = _headers(
        _login(client, "offmapstation@test.ph", "secret1")["access_token"]
    )
    assert (
        client.post(
            "/stations",
            headers=station_headers,
            json={"name": "Off Map Fuel", "town": "Vigan City", **outside},
        ).status_code
        == 422
    )

    # The guard is about the box, not the exact numbers: the west sea and the
    # northern boundary are refused too, while the whole district passes.
    assert (
        client.post(
            "/stations",
            headers=station_headers,
            json={"name": "At Sea", "town": "Vigan City", "latitude": 17.6, "longitude": 120.2},
        ).status_code
        == 422
    )
    assert (
        client.post(
            "/stations",
            headers=station_headers,
            json={
                "name": "North Tip",
                "town": "Vigan City",
                "latitude": 17.8899,
                "longitude": 120.5279,
            },
        ).status_code
        == 201
    )


def test_otp_provider_failure_is_explained_and_the_code_is_retired(
    client, monkeypatch
):
    """A refused email must say why, and must not leave a code behind.

    The user never received anything, so an immediate retry has to work
    instead of hitting the resend cooldown for a code they do not have.
    """
    monkeypatch.setattr(settings, "require_signup_otp", True)

    def refuse(email, code, purpose):
        raise otp.EmailDeliveryFailed(
            "Could not send the email over SMTP (smtp.test.ph:587): "
            "connection refused"
        )

    monkeypatch.setattr(otp, "send_otp_email", refuse)
    failed = client.post(
        "/auth/signup/code", json={"email": "providerfail@test.ph"}
    )
    assert failed.status_code == 503
    assert "smtp.test.ph" in failed.json()["detail"]

    sent: dict[str, str] = {}
    monkeypatch.setattr(
        otp,
        "send_otp_email",
        lambda email, code, purpose: sent.update({purpose: code}),
    )
    retry = client.post(
        "/auth/signup/code", json={"email": "providerfail@test.ph"}
    )
    assert retry.status_code == 200, retry.text
    assert len(sent["signup"]) == 6
