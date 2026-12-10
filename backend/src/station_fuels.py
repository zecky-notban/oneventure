"""Fuel products a gas station can price.

The traveler-side estimate only ever needs gasoline and diesel (the two fuels
vehicles in the catalog run on). A station, however, sells more than that, so
this catalogue is deliberately broader: the LGU Admin ticks the products
they carry and enters a price for each. Anything not in this mapping is
rejected at the API boundary, which keeps the stored data predictable while
still leaving room to add a product with a migration-sized change.
"""

from __future__ import annotations

#: Canonical slug -> human label. Order is the order the app renders.
STATION_FUEL_TYPES: dict[str, str] = {
    "gasoline": "Gasoline (Regular)",
    "premium_gasoline": "Premium Gasoline",
    "diesel": "Diesel",
    "kerosene": "Kerosene",
}

#: The slugs the traveler's vehicle can use for fuel estimates.
VEHICLE_FUEL_TYPES = ("gasoline", "diesel")
