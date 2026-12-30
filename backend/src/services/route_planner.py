"""Route helpers: distance, nearest-neighbour ordering, and travel time."""

from __future__ import annotations

import math

EARTH_RADIUS_KM = 6371.0088

AVERAGE_SPEED_KMH = 40.0


def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    lat1, lat2 = math.radians(lat1), math.radians(lat2)
    d_lat = lat2 - lat1
    d_lon = math.radians(lon2 - lon1)
    h = (
        math.sin(d_lat / 2) ** 2
        + math.cos(lat1) * math.cos(lat2) * math.sin(d_lon / 2) ** 2
    )
    return 2 * EARTH_RADIUS_KM * math.asin(min(1.0, math.sqrt(h)))


def optimize(stops: list[dict], start: dict | None = None) -> list[dict]:
    """Nearest-neighbour ordering; without ``start`` the first pick stays the anchor."""
    if len(stops) <= 2:
        return list(stops)
    remaining = list(stops)
    if start is not None:
        best = min(
            remaining,
            key=lambda stop: haversine_km(
                start["latitude"], start["longitude"],
                stop["latitude"], stop["longitude"],
            ),
        )
        remaining.remove(best)
        ordered = [best]
    else:
        ordered = [remaining.pop(0)]
    while remaining:
        last = ordered[-1]
        best = min(
            remaining,
            key=lambda stop: haversine_km(
                last["latitude"], last["longitude"],
                stop["latitude"], stop["longitude"],
            ),
        )
        remaining.remove(best)
        ordered.append(best)
    return ordered


def route_distance_km(points: list[dict]) -> float:
    """Total distance across consecutive points (lat/lon dicts)."""
    total = 0.0
    for i in range(1, len(points)):
        total += haversine_km(
            points[i - 1]["latitude"], points[i - 1]["longitude"],
            points[i]["latitude"], points[i]["longitude"],
        )
    return total


def travel_time_minutes(distance_km: float) -> int:
    if distance_km <= 0:
        return 0
    return max(1, round(distance_km / AVERAGE_SPEED_KMH * 60))
