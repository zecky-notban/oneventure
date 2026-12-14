"""Database management commands for oneVenture.

Run from ``backend/``::

    python -m db.manage smoke     # read-only connectivity + table counts
    python -m db.manage migrate   # apply db/migrations/*.sql (idempotent)
    python -m db.manage seed      # load data/seed/*.csv (idempotent)
    python -m db.manage demo-accounts  # refresh demo logins, retire old roles
"""

from __future__ import annotations

import argparse
import bcrypt
import csv
from pathlib import Path

from db.connection import connect

DB_DIR = Path(__file__).resolve().parent
BACKEND_DIR = DB_DIR.parent
SEED_DIR = BACKEND_DIR / "data" / "seed"

# Generic per-type placeholder rows (thesis Tables 11-12) that the per-model
# catalogs supersede. Seeding retires them whenever no saved trip uses them.
GENERIC_VEHICLE_NAMES = (
    "Sedan / Car",
    "SUV",
    "SUV (diesel)",
    "Van",
    "Motorcycle (typical private 4-stroke)",
)

# Demo accounts, matching the Flutter app's AuthService demo credentials
# (frontend/lib/data/auth_service.dart). The passwords are public demo values
# already printed on the login screen; they are bcrypt-hashed at seed time and
# never stored in plaintext anywhere.
DEMO_USERS = [
    {
        "name": "Juan Dela Cruz",
        "email": "juan@smartour.ph",
        "password": "bagnet123",
        "role": "Traveler",
    },
    {
        "name": "oneVenture Admin",
        "email": "admin@smartour.ph",
        "password": "admin123",
        "role": "Admin",
    },
    {
        # Municipal LGU Admin for Vigan City. Manages the seeded dummy
        # stations in that town, so the LGU shell has data on first login.
        "name": "Vigan City LGU",
        "email": "lgu@smartour.ph",
        "password": "lgu123",
        "role": "LGU Admin",
        "municipality": "Vigan City",
    },
    {
        # A second LGU Admin for Bantay: review queues are scoped by town, so
        # this account sees only Bantay submissions.
        "name": "Bantay LGU",
        "email": "lgu2@smartour.ph",
        "password": "lgu123",
        "role": "LGU Admin",
        "municipality": "Bantay",
    },
    {
        # Owns no place yet: sign in to add a restaurant/transient or request
        # to take over one of the seeded, still-unowned places.
        "name": "Ilocos Place Owners",
        "email": "place@smartour.ph",
        "password": "place123",
        "role": "Place Owner",
    },
]


def _hash_password(password: str) -> str:
    return bcrypt.hashpw(password.encode("utf-8"), bcrypt.gensalt(rounds=12)).decode()


def _seed_int(value: str | None) -> int | None:
    """CSV cell -> int, or None when blank/absent (optional seed column)."""
    text = (value or "").strip()
    return int(text) if text else None


def _table_exists(cur, table: str) -> bool:
    cur.execute(
        "SELECT 1 FROM information_schema.tables "
        "WHERE table_schema = 'public' AND table_name = %s",
        (table,),
    )
    return cur.fetchone() is not None


def _row_count(cur, table: str) -> int | None:
    """Row count, or None when the table does not exist yet."""
    if not _table_exists(cur, table):
        return None
    cur.execute(f"SELECT count(*) FROM {table}")
    return int(cur.fetchone()[0])


def smoke() -> None:
    with connect() as conn, conn.cursor() as cur:
        cur.execute("SELECT current_database(), version()")
        database, version = cur.fetchone()
        print(f"connected: database={database}")
        print(f"server: {version.split(',')[0]}")
        for table in (
            "users",
            "destinations",
            "station_fuel_prices",
            "place_menu_items",
            "place_rates",
            "place_claim_requests",
            "vehicles",
            "fuel_prices",
            "trips",
            "trip_destinations",
            "trip_records",
        ):
            count = _row_count(cur, table)
            print(f"  {table}: {'table missing' if count is None else count} rows")
    print("smoke test OK")


def migrate() -> None:
    migrations = sorted((DB_DIR / "migrations").glob("*.sql"))
    if not migrations:
        print("no migrations found")
        return
    with connect() as conn, conn.cursor() as cur:
        for path in migrations:
            sql = path.read_text(encoding="utf-8")
            cur.execute(sql)
            print(f"applied {path.name}")
    print("migrate OK")


def _seed_vehicles(cur) -> tuple[int, int]:
    """Load the Philippine-market vehicle catalog and retire the legacy one.

    Source: ``data/seed/vehicles_ph_catalog.csv`` — the models actually sold and
    driven in the First Congressional District of Ilocos Sur, one row per model,
    with a ``basis``/``source`` column recording where each km/L figure comes
    from. (``data/processed/vehicles.csv`` stays as the raw US-EPA conversion
    kept for the thesis appendix; it is no longer what the app loads.)

    Also deletes legacy catalog rows the new catalog does not contain, so the
    Traveler's Select Vehicle list stops offering cars nobody drives here —
    except any row a saved trip or trip record still references, because those
    snapshots must keep resolving (never break saved data).
    """
    catalog_path = SEED_DIR / "vehicles_ph_catalog.csv"
    legacy_path = BACKEND_DIR / "data" / "processed" / "vehicles.csv"

    with catalog_path.open(newline="", encoding="utf-8") as handle:
        catalog = list(csv.DictReader(handle))

    inserted = 0
    for row in catalog:
        displacement = _seed_int(row.get("engine_displacement_cc"))
        model_year = _seed_int(row.get("model_year"))
        transmission = (row.get("transmission") or "").strip() or None
        cur.execute(
            """
            INSERT INTO vehicles
                (vehicle_name, fuel_type, vehicle_type, rated_efficiency,
                 engine_displacement_cc, model_year, transmission)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
            -- The catalog owns the body type (a model reclassified from SUV to
            -- MPV must move); the Admin owns the efficiency, so that is left
            -- alone once a row exists. Specs follow the same rule, except a
            -- NULL spec is filled from the catalog on re-seed.
            ON CONFLICT (vehicle_name, fuel_type) DO UPDATE
               SET vehicle_type = EXCLUDED.vehicle_type,
                   engine_displacement_cc = COALESCE(
                       vehicles.engine_displacement_cc,
                       EXCLUDED.engine_displacement_cc),
                   model_year = COALESCE(
                       vehicles.model_year, EXCLUDED.model_year),
                   transmission = COALESCE(
                       vehicles.transmission, EXCLUDED.transmission)
             WHERE vehicles.vehicle_type IS DISTINCT FROM EXCLUDED.vehicle_type
                OR (vehicles.engine_displacement_cc IS NULL
                    AND EXCLUDED.engine_displacement_cc IS NOT NULL)
                OR (vehicles.model_year IS NULL
                    AND EXCLUDED.model_year IS NOT NULL)
                OR (vehicles.transmission IS NULL
                    AND EXCLUDED.transmission IS NOT NULL)
            """,
            (
                row["vehicle_name"],
                row["fuel_type"],
                row["vehicle_type"],
                row["consumption_km_per_l"],
                displacement,
                model_year,
                transmission,
            ),
        )
        inserted += cur.rowcount

    # Legacy names that the Philippine catalog does not carry over, plus the
    # generic per-type placeholders it replaces.
    retire_names: set[str] = set(GENERIC_VEHICLE_NAMES)
    if legacy_path.exists():
        current = {row["vehicle_name"] for row in catalog}
        with legacy_path.open(newline="", encoding="utf-8") as handle:
            retire_names |= {
                row["vehicle_name"]
                for row in csv.DictReader(handle)
                if row["vehicle_name"] and row["vehicle_name"] not in current
            }
    retired_names = sorted(retire_names)

    retired = 0
    if retired_names:
        cur.execute(
            """
            DELETE FROM vehicles
            WHERE vehicle_name = ANY(%s)
              AND NOT EXISTS (SELECT 1 FROM trips WHERE trips.vehicle_id = vehicles.vehicle_id)
              AND NOT EXISTS (
                  SELECT 1 FROM trip_records WHERE trip_records.vehicle_id = vehicles.vehicle_id
              )
            """,
            (retired_names,),
        )
        retired = cur.rowcount
    return inserted, retired


def _seed_fuel_prices(cur) -> int:
    path = SEED_DIR / "fuel_prices_seed.csv"
    inserted = 0
    with path.open(newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle):
            # ON CONFLICT DO NOTHING: never overwrite a price the Admin set.
            cur.execute(
                """
                INSERT INTO fuel_prices (fuel_type, price_per_liter)
                VALUES (%s, %s)
                ON CONFLICT (fuel_type) DO NOTHING
                """,
                (row["fuel_type"], row["price_per_liter"]),
            )
            inserted += cur.rowcount
    return inserted


def _seed_destinations(cur, force: bool) -> int:
    path = SEED_DIR / "destinations_seed.csv"
    existing = _row_count(cur, "destinations") or 0
    if force:
        cur.execute("DELETE FROM destinations")
    # Optional cost columns (destination_costs migration). The seed carries
    # labelled dummy values so the recommender's budget has something to show;
    # the Admin's own values are never overwritten.
    cost_columns = (
        "estimated_visit_minutes",
        "entrance_fee_php",
        "avg_meal_cost_php",
        "lodging_cost_per_night_php",
        "fuel_price_php",
    )
    inserted = 0
    updated = 0
    with path.open(newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle):
            costs = tuple(
                float(row[column]) if row.get(column, "").strip() else None
                for column in cost_columns
            )
            if not force and existing:
                # Additive seed: create the curated row when it is missing
                # and fill only NULL cost fields on the row that already
                # exists. Nothing else is touched.
                cur.execute(
                    """
                    UPDATE destinations SET
                        estimated_visit_minutes = COALESCE(
                            destinations.estimated_visit_minutes, %s),
                        entrance_fee_php = COALESCE(
                            destinations.entrance_fee_php, %s),
                        avg_meal_cost_php = COALESCE(
                            destinations.avg_meal_cost_php, %s),
                        lodging_cost_per_night_php = COALESCE(
                            destinations.lodging_cost_per_night_php, %s),
                        fuel_price_php = COALESCE(
                            destinations.fuel_price_php, %s)
                    WHERE lower(name) = lower(%s)
                    """,
                    (*costs, row["name"]),
                )
                if cur.rowcount:
                    updated += cur.rowcount
                    continue
            cur.execute(
                """
                INSERT INTO destinations
                    (name, category, address, latitude, longitude, description,
                     town, rating, rating_count, opening_hours, closed_days,
                     estimated_visit_minutes, entrance_fee_php,
                     avg_meal_cost_php, lodging_cost_per_night_php,
                     fuel_price_php)
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s,
                        %s, %s)
                """,
                (
                    row["name"],
                    row["category"],
                    row["address"] or None,
                    row["latitude"],
                    row["longitude"],
                    row["description"] or None,
                    row["town"] or None,
                    row["rating"] or None,
                    int(row["rating_count"] or 0),
                    row["opening_hours"] or None,
                    row["closed_days"] or None,
                    *costs,
                ),
            )
            inserted += 1
    if updated:
        print(f"  destinations: {updated} existing rows had NULL costs filled")
    return inserted


def _seed_users(cur) -> int:
    inserted = 0
    for user in DEMO_USERS:
        cur.execute(
            """
            INSERT INTO users (name, email, password_hash, role, municipality)
            VALUES (%s, %s, %s, %s, %s)
            ON CONFLICT (lower(email)) DO UPDATE SET
                name = EXCLUDED.name,
                password_hash = EXCLUDED.password_hash,
                role = EXCLUDED.role,
                municipality = EXCLUDED.municipality
            """,
            (
                user["name"],
                user["email"],
                _hash_password(user["password"]),
                user["role"],
                user.get("municipality"),
            ),
        )
        inserted += cur.rowcount
    return inserted


#: Demo accounts from the retired Station Owner role. They were replaced by the
#: municipal LGU Admins above, but old databases still carry them (sometimes
#: owning every seeded station). Seeding retires them safely.
LEGACY_LGU_EMAILS = ("station@smartour.ph", "station2@smartour.ph")

#: The LGU Admin that inherits the retired accounts' stations.
LGU_ADMIN_EMAIL = "lgu@smartour.ph"


def _reconcile_lgu_accounts(
    cur,
    target_email: str = LGU_ADMIN_EMAIL,
    legacy_emails: tuple[str, ...] = LEGACY_LGU_EMAILS,
) -> tuple[int, int]:
    """Move retired Station Owner stations to the LGU Admin and delete them.

    The demo accounts changed role names over time. A database seeded by an
    older version can still have ``station@smartour.ph`` / ``station2@...``
    owning the dummy stations, which leaves the documented LGU logins missing
    or without data. This is idempotent: on a current database it does nothing.

    Returns ``(reassigned, removed)``. A legacy account with saved trips is kept
    (the trip history must not lose its owner), but its stations are still
    reassigned.
    """
    cur.execute(
        "SELECT user_id FROM users WHERE lower(email) = lower(%s)",
        (target_email,),
    )
    row = cur.fetchone()
    if row is None:
        return 0, 0
    owner_id = row[0]

    legacy = [email.lower() for email in legacy_emails]
    cur.execute(
        """
        UPDATE destinations SET owner_user_id = %s
        WHERE owner_user_id IN (
            SELECT user_id FROM users WHERE lower(email) = ANY(%s)
        )
        """,
        (owner_id, legacy),
    )
    reassigned = cur.rowcount

    cur.execute(
        """
        DELETE FROM users
        WHERE lower(email) = ANY(%s)
          AND user_id NOT IN (SELECT user_id FROM trips)
        """,
        (legacy,),
    )
    removed = cur.rowcount
    return reassigned, removed


def _seed_station_prices(cur) -> int:
    """Give the seeded dummy stations per-product prices.

    The legacy ``fuel_price_php`` column stays the single fallback, but the
    self-service model prices each product separately. For the demo stations
    the base price is split into a plausible gasoline/premium/diesel set; the
    LGU Admin replaces these from the municipal shell. ``owner_user_id`` is
    only filled when NULL, so an owner is never reassigned.
    """
    cur.execute(
        "SELECT user_id FROM users WHERE lower(email) = 'lgu@smartour.ph'"
    )
    row = cur.fetchone()
    owner_id = row[0] if row else None

    cur.execute(
        """
        SELECT destination_id, fuel_price_php
        FROM destinations
        WHERE category = 'Gas Station'
        """
    )
    stations = cur.fetchall()

    inserted = 0
    for destination_id, base in stations:
        if owner_id is not None:
            cur.execute(
                """
                UPDATE destinations SET owner_user_id = %s
                WHERE destination_id = %s AND owner_user_id IS NULL
                """,
                (owner_id, destination_id),
            )
        if base is None:
            continue
        cur.execute(
            "SELECT 1 FROM station_fuel_prices WHERE destination_id = %s LIMIT 1",
            (destination_id,),
        )
        if cur.fetchone():
            continue
        prices = {
            "gasoline": round(float(base), 2),
            "premium_gasoline": round(float(base) + 2.40, 2),
            "diesel": round(float(base) - 1.60, 2),
        }
        for fuel_type, price in prices.items():
            cur.execute(
                """
                INSERT INTO station_fuel_prices
                    (destination_id, fuel_type, price_per_liter)
                VALUES (%s, %s, %s)
                ON CONFLICT (destination_id, fuel_type) DO NOTHING
                """,
                (destination_id, fuel_type, price),
            )
            inserted += cur.rowcount
    return inserted


def _seed_restaurant_menus(cur) -> int:
    """Give the seeded restaurants a small demo menu.

    A menu is what makes the Place Owner's restaurant form meaningful and what
    the traveler detail screen renders. These are **dummy** dishes and prices;
    the real owner replaces them from the Place shell. Existing menus are never
    overwritten, so an owner's edits survive a re-seed.
    """
    menus: dict[str, list[tuple[str, str, float, str]]] = {
        "Cafe Leona": [
            ("Bagnet with KBL", "Crispy bagnet with tomatoes and fish paste", 280, "Main"),
            ("Vigan Longganisa", "Garlicky local sausage with rice", 180, "Main"),
            ("Empanada", "Crispy rice-flour turnover", 80, "Snack"),
            ("Iced Coffee", "House-brewed, served cold", 90, "Drink"),
        ],
        "Irene": [
            ("Special Empanada", "Egg, longganisa, and vegetables", 70, "Snack"),
            ("Bagnet Empanada", "Empanada stuffed with crispy bagnet", 120, "Snack"),
            ("Longganisa Empanada", "Empanada with Vigan longganisa", 95, "Snack"),
        ],
        "Bagnet 8065": [
            ("Bagnet Platter", "Crispy bagnet for sharing", 320, "Main"),
            ("Pinakbet", "Local vegetables in fish paste", 160, "Main"),
            ("Garlic Rice", "Steamed rice with toasted garlic", 60, "Side"),
        ],
        "Longganisa Row": [
            ("Longganisa Meal", "Vigan longganisa, egg, and rice", 120, "Main"),
            ("Longganisa Pack", "Take-home garlicky longganisa", 150, "Takeout"),
        ],
        "Pinakbet Farm": [
            ("Pinakbet", "Farm vegetables in fish paste", 180, "Main"),
            ("Dinengdeng", "Ilocano vegetable soup", 150, "Main"),
            ("Rice", "Steamed rice", 30, "Side"),
        ],
    }
    generic = [
        ("House special", "The kitchen's daily special", 220, "Main"),
        ("Local plate", "A rice meal with a local favourite", 150, "Main"),
        ("Drink", "House drink", 70, "Drink"),
    ]

    cur.execute(
        "SELECT destination_id, name FROM destinations "
        "WHERE category IN ('Restaurant', 'Cafe')"
    )
    inserted = 0
    for destination_id, name in cur.fetchall():
        cur.execute(
            "SELECT 1 FROM place_menu_items WHERE destination_id = %s LIMIT 1",
            (destination_id,),
        )
        if cur.fetchone():
            continue
        items = generic
        for key, value in menus.items():
            if key.lower() in (name or "").lower():
                items = value
                break
        for order, (item_name, description, price, group) in enumerate(items, 1):
            cur.execute(
                """
                INSERT INTO place_menu_items
                    (destination_id, name, description, price_php, category,
                     sort_order)
                VALUES (%s, %s, %s, %s, %s, %s)
                """,
                (destination_id, item_name, description, price, group, order),
            )
            inserted += cur.rowcount
    return inserted


def seed(force_destinations: bool = False) -> None:
    with connect() as conn, conn.cursor() as cur:
        inserted, retired = _seed_vehicles(cur)
        print(f"vehicles: {inserted} rows inserted, {retired} legacy rows retired")
        print(f"fuel_prices: {_seed_fuel_prices(cur)} rows inserted")
        print(f"destinations: {_seed_destinations(cur, force_destinations)} rows inserted")
        print(f"users: {_seed_users(cur)} demo rows synced")
        reassigned, removed = _reconcile_lgu_accounts(cur)
        print(
            "demo accounts: "
            f"{reassigned} stations reassigned, {removed} legacy rows retired"
        )
        print(
            "station_fuel_prices: "
            f"{_seed_station_prices(cur)} rows inserted"
        )
        print(
            "place_menu_items: "
            f"{_seed_restaurant_menus(cur)} rows inserted"
        )
    print("seed OK (re-running is safe; existing rows are never overwritten)")


def demo_accounts() -> None:
    """Create/refresh the documented demo logins without re-seeding the rest.

    Useful after a role rename: it updates the demo passwords and roles in
    place, hands the retired Station Owner stations to the LGU Admin, and
    removes those legacy accounts when no saved trip references them.
    """
    with connect() as conn, conn.cursor() as cur:
        print(f"users: {_seed_users(cur)} demo rows synced")
        reassigned, removed = _reconcile_lgu_accounts(cur)
        print(
            "demo accounts: "
            f"{reassigned} stations reassigned, {removed} legacy rows retired"
        )
        print(
            "station_fuel_prices: "
            f"{_seed_station_prices(cur)} rows inserted"
        )
    print("demo accounts OK")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("smoke")
    sub.add_parser("migrate")
    sub.add_parser("demo-accounts")
    seed_parser = sub.add_parser("seed")
    seed_parser.add_argument(
        "--force-destinations",
        action="store_true",
        help="replace the destination seed even if rows already exist",
    )
    args = parser.parse_args()

    if args.command == "smoke":
        smoke()
    elif args.command == "migrate":
        migrate()
    elif args.command == "demo-accounts":
        demo_accounts()
    elif args.command == "seed":
        seed(force_destinations=args.force_destinations)


if __name__ == "__main__":
    main()
