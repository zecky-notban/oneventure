-- oneVenture initial schema — thesis Tables 7-20 (Users, Destinations, Vehicles,
-- Fuel Prices, Trips, Trip Destinations, Trip Records) plus the app's extra
-- nullable columns. Idempotent: safe to re-run on an empty or seeded database.

CREATE TABLE IF NOT EXISTS users (
  user_id       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name          VARCHAR NOT NULL,
  email         VARCHAR NOT NULL,
  password_hash VARCHAR NOT NULL,
  role          VARCHAR NOT NULL CHECK (role IN ('Traveler', 'Admin')),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS users_email_lower_idx ON users (lower(email));

CREATE TABLE IF NOT EXISTS destinations (
  destination_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name           VARCHAR NOT NULL,
  category       VARCHAR NOT NULL,
  address        VARCHAR NULL,
  latitude       NUMERIC NOT NULL CHECK (latitude  BETWEEN -90 AND 90),
  longitude      NUMERIC NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  description    TEXT NULL,
  -- App extensions (not in thesis Table 9):
  town           VARCHAR NULL,
  rating         NUMERIC NULL CHECK (rating BETWEEN 0 AND 5),
  rating_count   INT NOT NULL DEFAULT 0,
  opening_hours  VARCHAR NULL,
  closed_days    VARCHAR NULL
);

CREATE TABLE IF NOT EXISTS vehicles (
  vehicle_id       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  vehicle_type     VARCHAR NOT NULL CHECK (vehicle_type IN ('motorcycle', 'sedan', 'suv', 'van')),
  fuel_type        VARCHAR NOT NULL CHECK (fuel_type IN ('gasoline', 'diesel')),
  rated_efficiency NUMERIC NOT NULL CHECK (rated_efficiency > 0),  -- km/L
  -- App extension: vehicle_name is not in thesis Table 11.
  vehicle_name     VARCHAR NULL,
  -- The app offers one vehicle per type/fuel (Select Vehicle).
  UNIQUE (vehicle_type, fuel_type)
);

CREATE TABLE IF NOT EXISTS fuel_prices (
  fuel_price_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  fuel_type       VARCHAR NOT NULL CHECK (fuel_type IN ('gasoline', 'diesel')),
  price_per_liter NUMERIC NOT NULL CHECK (price_per_liter >= 0),  -- PHP/L
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- One current price row per fuel type; the Admin updates price + updated_at.
  UNIQUE (fuel_type)
);

CREATE TABLE IF NOT EXISTS trips (
  trip_id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id           BIGINT NOT NULL REFERENCES users (user_id),
  vehicle_id        BIGINT NOT NULL REFERENCES vehicles (vehicle_id),
  fuel_price_id     BIGINT NOT NULL REFERENCES fuel_prices (fuel_price_id),
  total_distance_km NUMERIC NOT NULL CHECK (total_distance_km >= 0),
  travel_time_min   INT NOT NULL,
  predicted_fuel_l  NUMERIC NOT NULL,
  trip_expense      NUMERIC NOT NULL,                                -- PHP
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- App extensions + snapshots (not in thesis Table 15). Snapshots keep a
  -- saved trip's numbers stable when the Admin later updates reference data.
  name              VARCHAR NULL,
  status            VARCHAR NOT NULL DEFAULT 'planned'
                    CHECK (status IN ('planned', 'completed', 'cancelled')),
  fuel_type         VARCHAR NOT NULL CHECK (fuel_type IN ('gasoline', 'diesel')),
  fuel_price_per_litre NUMERIC NOT NULL,                             -- snapshot PHP/L
  rated_efficiency_snapshot NUMERIC NOT NULL                          -- snapshot km/L
);
CREATE INDEX IF NOT EXISTS trips_user_idx ON trips (user_id);

CREATE TABLE IF NOT EXISTS trip_destinations (
  trip_destination_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  trip_id             BIGINT NOT NULL REFERENCES trips (trip_id) ON DELETE CASCADE,
  destination_id      BIGINT NOT NULL REFERENCES destinations (destination_id),
  stop_order          INT NOT NULL,
  UNIQUE (trip_id, destination_id),
  UNIQUE (trip_id, stop_order)
);

CREATE TABLE IF NOT EXISTS trip_records (
  record_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  vehicle_id  BIGINT NOT NULL REFERENCES vehicles (vehicle_id),
  distance_km NUMERIC NOT NULL CHECK (distance_km >= 0),
  fuel_used_l NUMERIC NOT NULL CHECK (fuel_used_l >= 0),
  recorded_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS trip_records_vehicle_idx ON trip_records (vehicle_id);
