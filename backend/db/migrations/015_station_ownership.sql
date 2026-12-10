-- Self-service gas stations: a Station Owner account owns one or many stations
-- (destinations rows with category 'Gas Station') and publishes a price per
-- fuel product it sells.
--
-- The station stays in `destinations` so the map, Track corridor and planner
-- fuel-stop list keep working unchanged; ownership is just an extra nullable
-- column. Per-product prices live in `station_fuel_prices`, one row per
-- (station, fuel_type). The legacy `destinations.fuel_price_php` remains as a
-- single-price fallback for rows imported/seeded before this migration and for
-- clients that do not know about the new table.

-- 1. Third account type. Admins keep their own shell; Station Owners get a
--    self-service shell where they manage only the stations they own.
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_role_check;
ALTER TABLE users
  ADD CONSTRAINT users_role_check
  -- Superset of the roles added later, so re-running migrations never rejects
  -- an existing LGU Admin or Place Owner row.
  CHECK (role IN ('Traveler', 'Admin', 'Station Owner', 'Place Owner', 'LGU Admin'));

-- 2. One owner -> many stations. NULL means the row belongs to the catalog at
--    large (Admin-curated stations), not to a self-service account.
ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS owner_user_id BIGINT NULL
    REFERENCES users (user_id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS destinations_owner_idx
  ON destinations (owner_user_id);

-- 3. Prices per product. Deleting a station removes its price rows; deleting
--    the owner account detaches the station instead of destroying it.
CREATE TABLE IF NOT EXISTS station_fuel_prices (
  station_fuel_price_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  destination_id  BIGINT NOT NULL
                  REFERENCES destinations (destination_id) ON DELETE CASCADE,
  fuel_type       VARCHAR NOT NULL
                  CHECK (fuel_type IN
                         ('gasoline', 'premium_gasoline', 'diesel', 'kerosene')),
  price_per_liter NUMERIC NOT NULL CHECK (price_per_liter >= 0),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (destination_id, fuel_type)
);
