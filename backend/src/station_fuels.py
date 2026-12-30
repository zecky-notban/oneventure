"""Fuel products a gas station can price; unknown slugs are rejected at the API."""

from __future__ import annotations

# Slug -> human label, in the order the app renders.
STATION_FUEL_TYPES: dict[str, str] = {
    "gasoline": "Gasoline (Regular)",
    "premium_gasoline": "Premium Gasoline",
    "diesel": "Diesel",
    "kerosene": "Kerosene",
}

VEHICLE_FUEL_TYPES = ("gasoline", "diesel")
