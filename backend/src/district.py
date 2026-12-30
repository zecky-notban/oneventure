"""Geographic scope: the First Congressional District of Ilocos Sur.

Matches Flutter's ``DistrictBounds`` and the offline map asset bounds.
"""

from __future__ import annotations

# (south, west, north, east) — SQL and the map client both use this order.
DISTRICT_BOUNDS = (17.4950, 120.3400, 17.8900, 120.5280)

SOUTH, WEST, NORTH, EAST = DISTRICT_BOUNDS


def clamp_bbox(
    south: float | None = None,
    west: float | None = None,
    north: float | None = None,
    east: float | None = None,
) -> tuple[float, float, float, float]:
    """Intersect a requested box with the district; no overlap returns the whole district."""
    s = SOUTH if south is None else max(SOUTH, min(NORTH, south))
    w = WEST if west is None else max(WEST, min(EAST, west))
    n = NORTH if north is None else max(SOUTH, min(NORTH, north))
    e = EAST if east is None else max(WEST, min(EAST, east))
    if s >= n or w >= e:
        return DISTRICT_BOUNDS
    return (s, w, n, e)


def contains(latitude: float, longitude: float) -> bool:
    """True when a coordinate is inside the district."""
    return SOUTH <= latitude <= NORTH and WEST <= longitude <= EAST


def ensure_inside(latitude: float, longitude: float) -> None:
    """Raise ``ValueError`` outside the district; called by Pydantic validators for a 422."""
    if not contains(latitude, longitude):
        raise ValueError(
            "Coordinates are outside the First District of Ilocos Sur "
            f"(lat {SOUTH}..{NORTH}, lon {WEST}..{EAST})."
        )
