"""The geographic scope of oneVenture.

The First Congressional District of Ilocos Sur: north to Sinait, south to the
Caoayan boundary, and west to the coastal strip. These numbers match the Flutter
app's ``DistrictBounds`` and the bounds the offline map asset is built with.

Keeping the bounds in one place means every discovery request is held to the
same area. A place outside this box is not part of the thesis scope, no matter
how interesting it is.
"""

from __future__ import annotations

#: (south, west, north, east) — SQL and the map client both speak this order.
DISTRICT_BOUNDS = (17.4950, 120.3400, 17.8900, 120.5280)

SOUTH, WEST, NORTH, EAST = DISTRICT_BOUNDS


def clamp_bbox(
    south: float | None = None,
    west: float | None = None,
    north: float | None = None,
    east: float | None = None,
) -> tuple[float, float, float, float]:
    """Clamp a requested box to the district.

    Discovery is intentionally a district feature, not a province-wide search.
    A client that asks for a wider box gets the intersection with the district
    instead of an error, so a slightly over-wide viewport still works. A box
    with no overlap falls back to the whole district.
    """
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
    """Raise ``ValueError`` when a point is outside the district.

    Used by the write endpoints' request models (destinations, stations,
    places) so no client — the Flutter app or anything else — can store a pin
    the map can never frame again. Routers never call this directly; the
    Pydantic model validators do, so the caller gets a normal 422.
    """
    if not contains(latitude, longitude):
        raise ValueError(
            "Coordinates are outside the First District of Ilocos Sur "
            f"(lat {SOUTH}..{NORTH}, lon {WEST}..{EAST})."
        )
