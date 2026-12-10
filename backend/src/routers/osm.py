"""Map discovery: approved places inside the visible map area.

The traveler map asks for the rows in its viewport instead of loading the
whole district, and can also ask for places near a point. Only approved
destinations are returned, so a place still in review never leaks into
Explore or the planner.

There is no import workflow any more: the team curates the catalogue by hand,
and OSM-sourced rows are no longer staged for review.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, Query

from src.database import get_conn
from src.district import clamp_bbox
from src.services.destination_view import (
    DESTINATION_COLS,
    DESTINATION_COLUMN_COUNT,
    destination_dict,
)

router = APIRouter(tags=["discovery"])

#: Columns returned by ``DESTINATION_COLS``; used to slice a nearby row that
#: carries one extra distance column.
_DESTINATION_COLUMN_COUNT = DESTINATION_COLUMN_COUNT

_NEARBY_EXPR = """
    (6371.0088 * 2 * asin(least(1.0, sqrt(
        power(sin(radians(latitude::double precision - %s) / 2), 2)
        + cos(radians(%s)) * cos(radians(latitude::double precision))
          * power(sin(radians(longitude::double precision - %s) / 2), 2)
    ))))
"""


def _search_conditions(
    conditions: list[str],
    params: list,
    *,
    search: str | None,
    category: str | None,
) -> None:
    if search and search.strip():
        term = f"%{search.strip()}%"
        conditions.append(
            "(name ILIKE %s OR category ILIKE %s OR town ILIKE %s OR address ILIKE %s)"
        )
        params += [term, term, term, term]
    if category:
        conditions.append("category = %s")
        params.append(category)


@router.get("/osm/pois")
def discover_pois(
    search: str | None = Query(default=None, max_length=120),
    category: str | None = Query(default=None),
    south: float | None = Query(default=None, ge=-90, le=90),
    west: float | None = Query(default=None, ge=-180, le=180),
    north: float | None = Query(default=None, ge=-90, le=90),
    east: float | None = Query(default=None, ge=-180, le=180),
    lat: float | None = Query(default=None, ge=-90, le=90),
    lon: float | None = Query(default=None, ge=-180, le=180),
    radius_km: float = Query(default=5.0, gt=0, le=50),
    limit: int = Query(default=200, ge=1, le=500),
    offset: int = Query(default=0, ge=0),
    conn=Depends(get_conn),
) -> dict:
    """Approved locations for the visible map area, a search, or nearby."""
    conditions = ["verification_status = 'approved'"]
    params: list = []
    _search_conditions(conditions, params, search=search, category=category)

    bbox = clamp_bbox(south, west, north, east) if any(
        value is not None for value in (south, west, north, east)
    ) else None
    if bbox is not None:
        conditions.append("latitude BETWEEN %s AND %s")
        params += [bbox[0], bbox[2]]
        conditions.append("longitude BETWEEN %s AND %s")
        params += [bbox[1], bbox[3]]

    nearby = lat is not None and lon is not None
    select_columns = DESTINATION_COLS
    select_params: list = []
    order_by = "name"
    if nearby:
        conditions.append(f"{_NEARBY_EXPR} <= %s")
        params += [lat, lat, lon, radius_km]
        select_columns += f", {_NEARBY_EXPR} AS distance_km"
        select_params = [lat, lat, lon]
        order_by = "distance_km"

    where = " WHERE " + " AND ".join(conditions)
    cur = conn.cursor()
    cur.execute(f"SELECT COUNT(*) FROM destinations{where}", params)
    total = int(cur.fetchone()[0])
    cur.execute(
        f"SELECT {select_columns} FROM destinations{where} "
        f"ORDER BY {order_by} LIMIT %s OFFSET %s",
        select_params + params + [limit, offset],
    )
    items: list[dict] = []
    for row in cur.fetchall():
        if nearby:
            item = destination_dict(row[:_DESTINATION_COLUMN_COUNT])
            item["distance_km"] = round(float(row[_DESTINATION_COLUMN_COUNT]), 3)
        else:
            item = destination_dict(row)
        items.append(item)

    next_offset = offset + len(items)
    return {
        "items": items,
        "total": total,
        "has_more": next_offset < total,
        "next_offset": next_offset if next_offset < total else None,
        "bbox": (
            {"south": bbox[0], "west": bbox[1], "north": bbox[2], "east": bbox[3]}
            if bbox is not None
            else None
        ),
        "near": (
            {"latitude": lat, "longitude": lon, "radius_km": radius_km}
            if nearby
            else None
        ),
    }
