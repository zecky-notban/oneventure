-- Traveler confirmation of a segment's fuel figure.
--
-- `estimated_fuel_l` stays the formula output (distance / efficiency) and is
-- never overwritten. `confirmed_fuel_l` holds the value the Traveler vouched
-- for: the accepted estimate when the status is 'confirmed', or their own
-- entry when it is 'corrected'. That value is self-reported, not a physical
-- measurement. `arrival_accuracy_m` is the GPS accuracy at arrival.

ALTER TABLE trip_segments
  ADD COLUMN IF NOT EXISTS fuel_confirmation_status VARCHAR NOT NULL
    DEFAULT 'pending'
    CHECK (fuel_confirmation_status IN ('pending', 'confirmed', 'corrected'));

ALTER TABLE trip_segments
  ADD COLUMN IF NOT EXISTS confirmed_fuel_l NUMERIC NULL
    CHECK (confirmed_fuel_l IS NULL OR confirmed_fuel_l > 0);

ALTER TABLE trip_segments
  ADD COLUMN IF NOT EXISTS confirmed_at TIMESTAMPTZ NULL;

ALTER TABLE trip_segments
  ADD COLUMN IF NOT EXISTS arrival_accuracy_m NUMERIC NULL
    CHECK (arrival_accuracy_m IS NULL OR arrival_accuracy_m >= 0);

CREATE INDEX IF NOT EXISTS trip_segments_confirmation_idx
  ON trip_segments (fuel_confirmation_status, created_at DESC);
