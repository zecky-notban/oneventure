"""Shared serialisation for destination rows.

The traveler-facing destination endpoints and map discovery both return the
same location shape. Keeping the column list and the dictionary builder here
means a new column (review status, website) cannot be exposed by one endpoint
and forgotten by the other.
"""

from __future__ import annotations

from src import categories

DESTINATION_COLUMN_NAMES = (
    "destination_id",
    "name",
    "category",
    "address",
    "latitude",
    "longitude",
    "description",
    "town",
    "rating",
    "rating_count",
    "opening_hours",
    "closed_days",
    "osm_type",
    "osm_id",
    "data_source",
    "imported_at",
    "verification_status",
    "website",
    "phone",
    "osm_tags",
    "estimated_visit_minutes",
    "entrance_fee_php",
    "avg_meal_cost_php",
    "lodging_cost_per_night_php",
    "fuel_price_php",
    "owner_user_id",
    "lgu_status",
    "lgu_remarks",
    "admin_remarks",
    "created_at",
)

#: Folds a station's per-product price rows into one JSON object so a single
#: destination query carries them all: ``{"gasoline": 62.3, "diesel": 60.7}``.
#: Empty for every non-station row. Referencing the outer table by name is safe
#: because every caller uses ``FROM destinations`` (no alias).
_STATION_PRICES_COLUMN = (
    "COALESCE(("
    "SELECT jsonb_object_agg(p.fuel_type, p.price_per_liter) "
    "FROM station_fuel_prices p "
    "WHERE p.destination_id = destinations.destination_id"
    "), '{}'::jsonb) AS station_prices"
)

#: Restaurant/cafe menu rows, folded into one JSON array ordered the way the
#: owner arranged them.
_MENU_COLUMN = (
    "COALESCE(("
    "SELECT jsonb_agg(jsonb_build_object("
    "'menu_item_id', m.menu_item_id, "
    "'name', m.name, "
    "'description', m.description, "
    "'price_php', m.price_php, "
    "'category', m.category, "
    "'sort_order', m.sort_order"
    ") ORDER BY m.sort_order, m.menu_item_id) "
    "FROM place_menu_items m "
    "WHERE m.destination_id = destinations.destination_id"
    "), '[]'::jsonb) AS menu"
)

#: Transient/lodging rate rows, same treatment as the menu.
_RATES_COLUMN = (
    "COALESCE(("
    "SELECT jsonb_agg(jsonb_build_object("
    "'place_rate_id', r.place_rate_id, "
    "'label', r.label, "
    "'capacity', r.capacity, "
    "'price_per_night_php', r.price_per_night_php, "
    "'price_per_person_php', r.price_per_person_php, "
    "'description', r.description, "
    "'sort_order', r.sort_order"
    ") ORDER BY r.sort_order, r.place_rate_id) "
    "FROM place_rates r "
    "WHERE r.destination_id = destinations.destination_id"
    "), '[]'::jsonb) AS rates"
)

#: Public listing images. Supporting documents are deliberately absent: they
#: are confidential and served only by the authorised document endpoint.
_IMAGES_COLUMN = (
    "COALESCE(("
    "SELECT jsonb_agg(jsonb_build_object("
    "'image_id', i.image_id, "
    "'url', '/media/images/' || i.image_id, "
    "'caption', i.caption, "
    "'display_order', i.display_order"
    ") ORDER BY i.display_order, i.image_id) "
    "FROM destination_images i "
    "WHERE i.destination_id = destinations.destination_id"
    "), '[]'::jsonb) AS images"
)

#: Kept as a single SQL fragment so every query selects the same columns.
DESTINATION_COLS = (
    ",\n    ".join(DESTINATION_COLUMN_NAMES)
    + ",\n    "
    + _STATION_PRICES_COLUMN
    + ",\n    "
    + _MENU_COLUMN
    + ",\n    "
    + _RATES_COLUMN
    + ",\n    "
    + _IMAGES_COLUMN
)

#: Number of columns in :data:`DESTINATION_COLS`. A nearby query appends one
#: distance column, so it can slice the row back to this width.
DESTINATION_COLUMN_COUNT = len(DESTINATION_COLUMN_NAMES) + 4


def destination_dict(row, my_rating: int | None = None) -> dict:
    destination_id, name, category = row[0], row[1], row[2]
    result = {
        # MapPlace identity is a string; prefix keeps it distinct in the app.
        "id": f"destination-{destination_id}",
        "destination_id": destination_id,
        "name": name,
        "label": name,
        "category": category,
        "address": row[3],
        "latitude": float(row[4]),
        "longitude": float(row[5]),
        "description": row[6],
        "town": row[7],
        "rating": float(row[8]) if row[8] is not None else None,
        "rating_count": row[9],
        "opening_hours": row[10],
        "closed_days": row[11],
        "osm_type": row[12],
        "osm_id": row[13],
        "data_source": row[14],
        "imported_at": row[15].isoformat() if row[15] else None,
        "verification_status": row[16],
        "website": row[17],
        "phone": row[18],
        "osm_tags": row[19],
        # Auto-itinerary cost/duration fields. NULL means "use the labelled
        # category default in the recommender", never "free".
        "estimated_visit_minutes": row[20],
        "entrance_fee_php": float(row[21]) if row[21] is not None else None,
        "avg_meal_cost_php": float(row[22]) if row[22] is not None else None,
        "lodging_cost_per_night_php": (
            float(row[23]) if row[23] is not None else None
        ),
        # Gas stations only; NULL elsewhere. Track compares pump prices along
        # the route, the estimates keep using the district fuel_prices table.
        "fuel_price_php": float(row[24]) if row[24] is not None else None,
        # LGU Admin / submitting account that manages this row.
        "owner_user_id": row[25],
        # First review stage: the municipal LGU Admin decision. The Admin
        # still gives the final `verification_status` approval.
        "lgu_status": row[26],
        # What a reviewer wrote when rejecting or requesting a correction.
        "lgu_remarks": row[27],
        "admin_remarks": row[28],
        "created_at": row[29].isoformat() if row[29] else None,
        # Per-product pump prices, e.g. {"gasoline": 62.3, "diesel": 60.7}.
        # Empty for every non-station and for stations that only carry the
        # legacy single price.
        "station_prices": {
            fuel_type: float(price)
            for fuel_type, price in (row[30] or {}).items()
        },
        # Restaurant/cafe menu and transient/lodging rates. Empty arrays for
        # every category that does not use them.
        "menu": row[31] or [],
        "rates": row[32] or [],
        # Public images only. Supporting documents stay on their protected
        # endpoint and never appear in a traveler-facing payload.
        "images": row[33] or [],
        "kind": "restaurant" if category in categories.FOOD_CATEGORIES else "custom",
    }
    if my_rating is not None:
        result["my_rating"] = my_rating
    return result


def fetch_destination(cur, destination_id: int) -> dict | None:
    cur.execute(
        f"SELECT {DESTINATION_COLS} FROM destinations WHERE destination_id = %s",
        (destination_id,),
    )
    row = cur.fetchone()
    return None if row is None else destination_dict(row)
