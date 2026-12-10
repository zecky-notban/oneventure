-- Vehicle specifications for the admin form and the ML dataset, plus the
-- automatic trip-segment recording tables.
--
-- `vehicles.rated_efficiency` is already NOT NULL with CHECK (> 0) from
-- migration 001, so a vehicle cannot exist without a fuel efficiency: that
-- requirement is enforced by the database, not only by the form.

ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS make VARCHAR NULL;
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS model VARCHAR NULL;
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS model_year INT NULL
  CHECK (model_year BETWEEN 1950 AND 2100);
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS engine_displacement_cc INT NULL
  CHECK (engine_displacement_cc BETWEEN 50 AND 20000);
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS transmission VARCHAR NULL
  CHECK (transmission IN ('manual', 'automatic', 'cvt', 'dct', 'other', 'unknown'));

-- One row per completed journey segment (start point -> one destination).
-- `client_segment_id` is the app's own UUID, so a retried save cannot create a
-- duplicate record and a lost response is safe to replay.
CREATE TABLE IF NOT EXISTS trip_segments (
  segment_id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  client_segment_id     UUID NOT NULL UNIQUE,
  user_id               BIGINT NOT NULL REFERENCES users (user_id) ON DELETE CASCADE,
  trip_id               BIGINT NULL REFERENCES trips (trip_id) ON DELETE SET NULL,
  vehicle_id            BIGINT NULL REFERENCES vehicles (vehicle_id),
  destination_id        BIGINT NULL REFERENCES destinations (destination_id) ON DELETE SET NULL,
  sequence_no           INT NOT NULL DEFAULT 1 CHECK (sequence_no >= 1),
  status                VARCHAR NOT NULL DEFAULT 'in_progress'
                        CHECK (status IN ('in_progress', 'completed', 'interrupted')),

  start_name            VARCHAR NULL,
  start_lat             NUMERIC NOT NULL CHECK (start_lat BETWEEN -90 AND 90),
  start_lon             NUMERIC NOT NULL CHECK (start_lon BETWEEN -180 AND 180),
  end_name              VARCHAR NULL,
  end_lat               NUMERIC NULL CHECK (end_lat BETWEEN -90 AND 90),
  end_lon               NUMERIC NULL CHECK (end_lon BETWEEN -180 AND 180),

  started_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  arrived_at            TIMESTAMPTZ NULL,
  duration_s            INT NULL CHECK (duration_s >= 0),
  gps_distance_km       NUMERIC NULL CHECK (gps_distance_km >= 0),
  planned_distance_km   NUMERIC NULL CHECK (planned_distance_km >= 0),
  avg_speed_kmh         NUMERIC NULL CHECK (avg_speed_kmh >= 0),

  -- Vehicle snapshot: the specs that produced the estimate are kept with the
  -- record so a later catalog edit cannot rewrite history.
  fuel_type             VARCHAR NULL,
  vehicle_efficiency    NUMERIC NULL CHECK (vehicle_efficiency IS NULL OR vehicle_efficiency > 0),
  engine_displacement_cc INT NULL,
  transmission          VARCHAR NULL,

  -- Always a formula-based estimate. Never a measurement, never an ML label.
  estimated_fuel_l      NUMERIC NULL CHECK (estimated_fuel_l IS NULL OR estimated_fuel_l >= 0),
  estimated_fuel_cost   NUMERIC NULL CHECK (estimated_fuel_cost IS NULL OR estimated_fuel_cost >= 0),
  fuel_price_per_litre  NUMERIC NULL CHECK (fuel_price_per_litre IS NULL OR fuel_price_per_litre >= 0),

  created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at            TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS trip_segments_user_idx ON trip_segments (user_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS trip_segments_trip_seq_idx
  ON trip_segments (trip_id, sequence_no) WHERE trip_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS trip_segment_points (
  point_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  segment_id   BIGINT NOT NULL REFERENCES trip_segments (segment_id) ON DELETE CASCADE,
  recorded_at  TIMESTAMPTZ NOT NULL,
  latitude     NUMERIC NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude    NUMERIC NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  speed_mps    NUMERIC NULL,
  accuracy_m   NUMERIC NULL CHECK (accuracy_m IS NULL OR accuracy_m >= 0)
);

CREATE INDEX IF NOT EXISTS trip_segment_points_idx
  ON trip_segment_points (segment_id, recorded_at);
