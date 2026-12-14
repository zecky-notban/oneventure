"""Automatic trip-segment recording and vehicle-spec validation."""

from __future__ import annotations

import uuid
from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient

from db.connection import connect
from src.database import get_conn
from src.security import hash_password
from src.services.ml_prediction import clear_model_cache


@pytest.fixture(autouse=True)
def _hermetic_fuel_model(tmp_path, monkeypatch):
    """Pin segment tests to the labelled formula fallback.

    ``estimated_fuel_l`` is asserted against ``gps_distance / efficiency``; a
    trained artifact at the default ``models/`` path would change the answer.
    The Decision Tree path is covered by ``tests/test_ml_prediction.py``.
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


@pytest.fixture()
def db_conn():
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


def _make_user(conn, role: str = "Traveler") -> tuple[str, str]:
    email = f"{uuid.uuid4().hex[:10]}@test.ph"
    password = "secret123"
    cur = conn.cursor()
    cur.execute(
        "INSERT INTO users (name, email, password_hash, role) VALUES (%s, %s, %s, %s)",
        ("Test", email, hash_password(password), role),
    )
    return email, password


def _login(client, email: str, password: str) -> dict:
    response = client.post("/auth/login", json={"email": email, "password": password})
    assert response.status_code == 200, response.text
    return {"Authorization": f"Bearer {response.json()['access_token']}"}


def _vehicle(conn) -> tuple[int, float]:
    cur = conn.cursor()
    cur.execute(
        """
        SELECT vehicle_id, rated_efficiency FROM vehicles
        WHERE vehicle_type = 'sedan' AND fuel_type = 'gasoline'
        ORDER BY vehicle_id LIMIT 1
        """
    )
    row = cur.fetchone()
    assert row is not None
    return row[0], float(row[1])


def _price(conn, fuel_type: str = "gasoline") -> float:
    cur = conn.cursor()
    cur.execute("SELECT price_per_liter FROM fuel_prices WHERE fuel_type = %s", (fuel_type,))
    return float(cur.fetchone()[0])


def _point(lat: float, lon: float, seconds: int = 0, speed: float = 8.0) -> dict:
    when = datetime.now(timezone.utc) + timedelta(seconds=seconds)
    return {
        "recorded_at": when.isoformat(),
        "latitude": lat,
        "longitude": lon,
        "speed_mps": speed,
        "accuracy_m": 6.0,
    }


def _start(client, headers, vehicle_id: int, **overrides) -> dict:
    body = {
        "client_segment_id": str(uuid.uuid4()),
        "vehicle_id": vehicle_id,
        "sequence_no": 1,
        "start_name": "Current location",
        "start_lat": 17.5747,
        "start_lon": 120.3869,
        "end_name": "Bantay Bell Tower",
        "end_lat": 17.5891,
        "end_lon": 120.3897,
    }
    body.update(overrides)
    response = client.post("/trip-segments", json=body, headers=headers)
    assert response.status_code == 200, response.text
    return response.json()


def _completed(client, headers, vehicle_id: int, **overrides) -> dict:
    segment = _start(client, headers, vehicle_id, **overrides)
    points = [
        _point(17.5747, 120.3869, 0),
        _point(17.5800, 120.3880, 120),
        _point(17.5891, 120.3897, 300),
    ]
    client.post(
        f"/trip-segments/{segment['segment_id']}/points",
        json={"points": points},
        headers=headers,
    )
    finished = client.post(
        f"/trip-segments/{segment['segment_id']}/finish",
        json={
            "status": "completed",
            "arrived_at": (datetime.now(timezone.utc) + timedelta(seconds=420)).isoformat(),
            "end_lat": 17.5891,
            "end_lon": 120.3897,
            "accuracy_m": 8.5,
        },
        headers=headers,
    )
    assert finished.status_code == 200, finished.text
    return finished.json()


def _confirm(client, headers, segment_id: int, status=None, liters=None, feedback=None):
    body = {}
    if status is not None:
        body["status"] = status
    if liters is not None:
        body["confirmed_fuel_l"] = liters
    if feedback is not None:
        body["feedback"] = feedback
    return client.post(
        f"/trip-segments/{segment_id}/fuel-confirmation",
        json=body,
        headers=headers,
    )


def test_a_segment_records_gps_distance_duration_and_estimate(client, db_conn):
    email, password = _make_user(db_conn)
    headers = _login(client, email, password)
    vehicle_id, efficiency = _vehicle(db_conn)
    price = _price(db_conn)

    segment = _start(client, headers, vehicle_id)
    assert segment["status"] == "in_progress"
    assert segment["vehicle_efficiency"] == pytest.approx(efficiency)

    points = [
        _point(17.5747, 120.3869, 0),
        _point(17.5800, 120.3880, 120),
        _point(17.5891, 120.3897, 300),
    ]
    response = client.post(
        f"/trip-segments/{segment['segment_id']}/points",
        json={"points": points},
        headers=headers,
    )
    assert response.status_code == 200
    assert response.json()["accepted"] == 3

    finished = client.post(
        f"/trip-segments/{segment['segment_id']}/finish",
        json={
            "status": "completed",
            "arrived_at": (datetime.now(timezone.utc) + timedelta(seconds=420)).isoformat(),
            "end_lat": 17.5891,
            "end_lon": 120.3897,
        },
        headers=headers,
    )
    assert finished.status_code == 200, finished.text
    body = finished.json()
    assert body["status"] == "completed"
    assert body["gps_distance_km"] > 1.0
    assert body["duration_s"] >= 400
    assert body["avg_speed_kmh"] > 0
    # Formula estimate, never a measurement.
    assert body["estimated"] is True
    assert body["estimated_fuel_l"] == pytest.approx(
        body["gps_distance_km"] / efficiency, rel=1e-3
    )
    assert body["estimated_fuel_cost"] == pytest.approx(
        body["estimated_fuel_l"] * price, rel=1e-2
    )
    assert body["fuel_confirmation_status"] == "pending"
    assert body["confirmed_fuel_l"] is None


def test_confirming_an_estimate_keeps_the_formula_value(client, db_conn):
    email, password = _make_user(db_conn)
    headers = _login(client, email, password)
    vehicle_id, _ = _vehicle(db_conn)
    segment = _completed(client, headers, vehicle_id)

    response = _confirm(client, headers, segment["segment_id"], "confirmed")
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["fuel_confirmation_status"] == "confirmed"
    assert body["confirmed_fuel_l"] == pytest.approx(segment["estimated_fuel_l"])
    # The original estimate is preserved, never replaced.
    assert body["estimated_fuel_l"] == pytest.approx(segment["estimated_fuel_l"])
    assert body["confirmed_at"] is not None
    assert body["arrival_accuracy_m"] == pytest.approx(8.5)
    assert body["fuel_confirmed_as"] == "accepted_estimate"


def test_a_correction_is_stored_separately_from_the_estimate(client, db_conn):
    email, password = _make_user(db_conn)
    headers = _login(client, email, password)
    vehicle_id, _ = _vehicle(db_conn)
    segment = _completed(client, headers, vehicle_id)
    corrected = round(segment["estimated_fuel_l"] * 1.2, 2)

    response = _confirm(
        client, headers, segment["segment_id"], "corrected", corrected
    )
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["fuel_confirmation_status"] == "corrected"
    assert body["confirmed_fuel_l"] == pytest.approx(corrected)
    assert body["estimated_fuel_l"] == pytest.approx(segment["estimated_fuel_l"])
    assert body["fuel_confirmed_as"] == "user_corrected"


def test_rating_too_much_stores_direction_without_a_litre_label(client, db_conn):
    email, password = _make_user(db_conn)
    headers = _login(client, email, password)
    vehicle_id, _ = _vehicle(db_conn)
    segment = _completed(client, headers, vehicle_id)

    response = _confirm(client, headers, segment["segment_id"], feedback="too_much")
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["fuel_confirmation_status"] == "rated"
    assert body["fuel_feedback"] == "too_much"
    # A direction is not a litres figure: no label is invented.
    assert body["confirmed_fuel_l"] is None
    assert body["fuel_confirmed_as"] is None
    assert body["estimated_fuel_l"] == pytest.approx(segment["estimated_fuel_l"])

    replay = _confirm(
        client, headers, segment["segment_id"], feedback="too_much"
    )
    assert replay.status_code == 200
    changed = _confirm(
        client, headers, segment["segment_id"], feedback="too_low"
    )
    assert changed.status_code == 409


def test_a_close_rating_accepts_the_estimate(client, db_conn):
    email, password = _make_user(db_conn)
    headers = _login(client, email, password)
    vehicle_id, _ = _vehicle(db_conn)
    segment = _completed(client, headers, vehicle_id)

    response = _confirm(client, headers, segment["segment_id"], feedback="close")
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["fuel_confirmation_status"] == "confirmed"
    assert body["fuel_feedback"] == "close"
    assert body["confirmed_fuel_l"] == pytest.approx(segment["estimated_fuel_l"])
    assert body["fuel_confirmed_as"] == "accepted_estimate"


def test_invalid_corrections_are_rejected(client, db_conn):
    email, password = _make_user(db_conn)
    headers = _login(client, email, password)
    vehicle_id, _ = _vehicle(db_conn)
    segment = _completed(client, headers, vehicle_id)

    for bad in (0, -2, 1000):
        response = _confirm(
            client, headers, segment["segment_id"], "corrected", bad
        )
        assert response.status_code == 422, bad

    missing = _confirm(client, headers, segment["segment_id"], "corrected")
    assert missing.status_code == 422

    unchanged = client.get("/trip-segments", headers=headers).json()[0]
    assert unchanged["fuel_confirmation_status"] == "pending"


def test_a_confirmed_segment_cannot_be_rewritten(client, db_conn):
    email, password = _make_user(db_conn)
    headers = _login(client, email, password)
    vehicle_id, _ = _vehicle(db_conn)
    segment = _completed(client, headers, vehicle_id)

    first = _confirm(client, headers, segment["segment_id"], "confirmed")
    replay = _confirm(client, headers, segment["segment_id"], "confirmed")
    assert first.status_code == 200 and replay.status_code == 200
    assert replay.json()["confirmed_fuel_l"] == first.json()["confirmed_fuel_l"]

    changed = _confirm(
        client, headers, segment["segment_id"], "corrected", 1.5
    )
    assert changed.status_code == 409


def test_fuel_cannot_be_confirmed_before_arrival(client, db_conn):
    email, password = _make_user(db_conn)
    headers = _login(client, email, password)
    vehicle_id, _ = _vehicle(db_conn)
    segment = _start(client, headers, vehicle_id)

    response = _confirm(client, headers, segment["segment_id"], "confirmed")
    assert response.status_code == 409


def test_dataset_marks_confirmed_labels_and_their_kind(client, db_conn):
    admin_email, admin_password = _make_user(db_conn, role="Admin")
    admin = _login(client, admin_email, admin_password)
    traveler_email, traveler_password = _make_user(db_conn)
    traveler = _login(client, traveler_email, traveler_password)
    vehicle_id, _ = _vehicle(db_conn)

    confirmed = _completed(client, traveler, vehicle_id)
    corrected = _completed(
        client, traveler, vehicle_id, client_segment_id=str(uuid.uuid4())
    )
    rated = _completed(
        client, traveler, vehicle_id, client_segment_id=str(uuid.uuid4())
    )
    _confirm(client, traveler, confirmed["segment_id"], "confirmed")
    _confirm(
        client,
        traveler,
        corrected["segment_id"],
        "corrected",
        round(corrected["estimated_fuel_l"] * 0.9, 2),
    )
    _confirm(client, traveler, rated["segment_id"], feedback="too_low")

    dataset = client.get("/trip-dataset", headers=admin).json()
    rows = {row["segment_id"]: row for row in dataset["rows"]}
    assert dataset["target"] == "confirmed_fuel_l"
    assert dataset["target_kind"] == "self_reported"
    assert dataset["target_available"] is True
    assert rows[confirmed["segment_id"]]["label_kind"] == "accepted_estimate"
    assert rows[corrected["segment_id"]]["label_kind"] == "user_corrected"
    assert rows[confirmed["segment_id"]]["usable_as_training_row"] is True
    # A rating keeps its direction but is not a numeric training label.
    assert rows[rated["segment_id"]]["fuel_feedback"] == "too_low"
    assert rows[rated["segment_id"]]["label_fuel_l"] is None
    assert rows[rated["segment_id"]]["usable_as_training_row"] is False
    assert rows[rated["segment_id"]]["usable_as_rating_row"] is True
    # The formula feature is untouched by the confirmation.
    assert rows[confirmed["segment_id"]]["estimated_fuel_l"] == pytest.approx(
        confirmed["estimated_fuel_l"]
    )
    assert "fuel_unconfirmed" not in rows[confirmed["segment_id"]]["quality_flags"]


def test_finishing_twice_keeps_one_record(client, db_conn):
    email, password = _make_user(db_conn)
    headers = _login(client, email, password)
    vehicle_id, _ = _vehicle(db_conn)
    segment = _start(client, headers, vehicle_id)
    client.post(
        f"/trip-segments/{segment['segment_id']}/points",
        json={"points": [_point(17.5747, 120.3869), _point(17.5800, 120.3880, 60)]},
        headers=headers,
    )
    first = client.post(
        f"/trip-segments/{segment['segment_id']}/finish",
        json={"status": "completed"},
        headers=headers,
    )
    second = client.post(
        f"/trip-segments/{segment['segment_id']}/finish",
        json={"status": "completed"},
        headers=headers,
    )
    assert first.status_code == 200 and second.status_code == 200
    assert first.json()["segment_id"] == second.json()["segment_id"]

    listed = client.get("/trip-segments", headers=headers).json()
    assert len(listed) == 1


def test_a_replayed_start_returns_the_same_segment(client, db_conn):
    email, password = _make_user(db_conn)
    headers = _login(client, email, password)
    vehicle_id, _ = _vehicle(db_conn)
    client_id = str(uuid.uuid4())

    first = _start(client, headers, vehicle_id, client_segment_id=client_id)
    second = _start(client, headers, vehicle_id, client_segment_id=client_id)

    assert first["segment_id"] == second["segment_id"]
    assert len(client.get("/trip-segments", headers=headers).json()) == 1


def test_another_user_cannot_touch_a_segment(client, db_conn):
    owner_email, owner_password = _make_user(db_conn)
    owner = _login(client, owner_email, owner_password)
    vehicle_id, _ = _vehicle(db_conn)
    segment = _start(client, owner, vehicle_id)

    other_email, other_password = _make_user(db_conn)
    other = _login(client, other_email, other_password)

    assert client.get("/trip-segments", headers=other).json() == []
    assert client.post(
        f"/trip-segments/{segment['segment_id']}/points",
        json={"points": [_point(17.58, 120.39)]},
        headers=other,
    ).status_code == 404
    assert client.post(
        f"/trip-segments/{segment['segment_id']}/finish",
        json={"status": "completed"},
        headers=other,
    ).status_code == 404
    assert _confirm(client, other, segment["segment_id"], "confirmed").status_code == 404


def test_interrupted_segments_are_not_completed_records(client, db_conn):
    admin_email, admin_password = _make_user(db_conn, role="Admin")
    admin = _login(client, admin_email, admin_password)
    traveler_email, traveler_password = _make_user(db_conn)
    traveler = _login(client, traveler_email, traveler_password)
    vehicle_id, _ = _vehicle(db_conn)

    segment = _start(client, traveler, vehicle_id)
    finished = client.post(
        f"/trip-segments/{segment['segment_id']}/finish",
        json={"status": "interrupted"},
        headers=traveler,
    )
    assert finished.json()["status"] == "interrupted"

    dataset = client.get("/trip-dataset", headers=admin)
    assert dataset.status_code == 200
    rows = dataset.json()["rows"]
    assert all(row["segment_id"] != segment["segment_id"] for row in rows)
    assert dataset.json()["target_kind"] == "self_reported"


def test_fuel_efficiency_is_mandatory_for_new_vehicles(client, db_conn):
    admin_email, admin_password = _make_user(db_conn, role="Admin")
    admin = _login(client, admin_email, admin_password)
    base = {"vehicle_type": "pickup", "fuel_type": "diesel", "vehicle_name": "Test Truck"}

    for missing in ({}, {"rated_efficiency": 0}, {"rated_efficiency": -3}):
        response = client.post("/vehicles", json={**base, **missing}, headers=admin)
        assert response.status_code == 422, missing

    created = client.post(
        "/vehicles",
        json={
            **base,
            "rated_efficiency": 12.5,
            "make": "Toyota",
            "model": "Hilux",
            "model_year": 2022,
            "engine_displacement_cc": 2400,
            "transmission": "manual",
        },
        headers=admin,
    )
    assert created.status_code == 201, created.text
    body = created.json()
    assert body["rated_efficiency"] == pytest.approx(12.5)
    assert body["make"] == "Toyota"
    assert body["model_year"] == 2022
    assert body["engine_displacement_cc"] == 2400
    assert body["transmission"] == "manual"


def test_optional_vehicle_specs_may_be_omitted(client, db_conn):
    admin_email, admin_password = _make_user(db_conn, role="Admin")
    admin = _login(client, admin_email, admin_password)

    created = client.post(
        "/vehicles",
        json={
            "vehicle_type": "van",
            "fuel_type": "diesel",
            "vehicle_name": "Test Van",
            "rated_efficiency": 9.5,
        },
        headers=admin,
    )
    assert created.status_code == 201, created.text
    body = created.json()
    assert body["make"] is None
    assert body["engine_displacement_cc"] is None
    assert body["transmission"] is None
