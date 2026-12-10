"""Map discovery: ``GET /osm/pois``.

The traveler map pages through approved places for its viewport. The Admin
import workflow is gone, so these tests insert catalogue rows directly and let
the usual fixture roll them back.
"""

from __future__ import annotations

from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from db.connection import connect
from src.database import get_conn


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


def _insert(
    cur,
    name: str,
    category: str,
    latitude: float,
    longitude: float,
    town: str = "Vigan City",
    status: str = "approved",
) -> int:
    cur.execute(
        """
        INSERT INTO destinations
            (name, category, latitude, longitude, town, data_source,
             verification_status)
        VALUES (%s, %s, %s, %s, %s, 'manual', %s)
        RETURNING destination_id
        """,
        (name, category, latitude, longitude, town, status),
    )
    return int(cur.fetchone()[0])


def test_only_approved_places_are_discovered(client, db_conn):
    cur = db_conn.cursor()
    approved = _insert(cur, "Discovery Approved Cafe", "Cafe", 17.5752, 120.3871)
    pending = _insert(
        cur, "Discovery Pending Cafe", "Cafe", 17.5753, 120.3872, status="pending"
    )
    rejected = _insert(
        cur, "Discovery Rejected Cafe", "Cafe", 17.5754, 120.3873, status="rejected"
    )

    response = client.get("/osm/pois", params={"search": "Discovery", "limit": 50})
    assert response.status_code == 200
    ids = {item["destination_id"] for item in response.json()["items"]}
    assert approved in ids
    assert pending not in ids
    assert rejected not in ids


def test_discovery_filters_by_category_search_bbox_and_distance(client, db_conn):
    cur = db_conn.cursor()
    cafe = _insert(cur, "Discovery Bbox Cafe", "Cafe", 17.5752, 120.3871)
    _insert(cur, "Discovery Bbox Church", "Church / Religious Site", 17.5760, 120.3880)

    cafes = client.get(
        "/osm/pois",
        params={"search": "Discovery Bbox", "category": "Cafe", "limit": 50},
    )
    assert cafes.status_code == 200
    items = cafes.json()["items"]
    assert [item["destination_id"] for item in items] == [cafe]
    assert all(item["category"] == "Cafe" for item in items)

    nearby = client.get(
        "/osm/pois",
        params={
            "search": "Discovery Bbox",
            "lat": 17.5752,
            "lon": 120.3871,
            "radius_km": 1,
            "limit": 50,
        },
    )
    assert nearby.status_code == 200
    names = {item["name"] for item in nearby.json()["items"]}
    assert "Discovery Bbox Cafe" in names
    assert all("distance_km" in item for item in nearby.json()["items"])

    bbox = client.get(
        "/osm/pois",
        params={
            "search": "Discovery Bbox",
            "south": 17.0,
            "west": 120.0,
            "north": 17.6,
            "east": 120.4,
            "limit": 50,
        },
    )
    assert bbox.status_code == 200
    body = bbox.json()
    assert body["bbox"] is not None
    assert {item["name"] for item in body["items"]} >= {"Discovery Bbox Cafe"}


def test_discovery_pagination_reports_has_more(client, db_conn):
    cur = db_conn.cursor()
    _insert(cur, "Discovery Page One", "Cafe", 17.5752, 120.3871)
    _insert(cur, "Discovery Page Two", "Cafe", 17.5753, 120.3872)

    first = client.get(
        "/osm/pois", params={"search": "Discovery Page", "limit": 1}
    ).json()
    assert len(first["items"]) == 1
    assert first["total"] == 2
    assert first["has_more"] is True
    assert first["next_offset"] == 1

    second = client.get(
        "/osm/pois",
        params={"search": "Discovery Page", "limit": 1, "offset": 1},
    ).json()
    assert len(second["items"]) == 1
    assert second["has_more"] is False
    assert second["next_offset"] is None
    assert second["items"][0]["destination_id"] != first["items"][0]["destination_id"]
