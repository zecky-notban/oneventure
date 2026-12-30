"""Shared column list and serialisation for destination rows."""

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

# Correlated subqueries reference unaliased ``destinations``; all callers keep that name.
_STATION_PRICES_COLUMN = (
    "COALESCE(("
    "SELECT jsonb_object_agg(p.fuel_type, p.price_per_liter) "
    "FROM station_fuel_prices p "
    "WHERE p.destination_id = destinations.destination_id"
    "), '{}'::jsonb) AS station_prices"
)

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

# Public images only; confidential documents go through the authorised endpoint.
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

# Nearby queries append a distance column and slice back to this width.
DESTINATION_COLUMN_COUNT = len(DESTINATION_COLUMN_NAMES) + 4


def destination_dict(row, my_rating: int | None = None) -> dict:
    destination_id, name, category = row[0], row[1], row[2]
    result = {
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
        # NULL means use the labelled category default, never "free".
        "estimated_visit_minutes": row[20],
        "entrance_fee_php": float(row[21]) if row[21] is not None else None,
        "avg_meal_cost_php": float(row[22]) if row[22] is not None else None,
        "lodging_cost_per_night_php": (
            float(row[23]) if row[23] is not None else None
        ),
        # Gas-station pump price only; Track uses per-product station_prices.
        "fuel_price_php": float(row[24]) if row[24] is not None else None,
        "owner_user_id": row[25],
        "lgu_status": row[26],
        "lgu_remarks": row[27],
        "admin_remarks": row[28],
        "created_at": row[29].isoformat() if row[29] else None,
        "station_prices": {
            fuel_type: float(price)
            for fuel_type, price in (row[30] or {}).items()
        },
        "menu": row[31] or [],
        "rates": row[32] or [],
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
