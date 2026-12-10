-- Idempotent trip creation.
--
-- The Traveler's phone can give up on a slow network while the server is
-- still writing the trip. When the app retries (or the traveler taps Save
-- again), the same client id must return the SAME trip instead of creating a
-- duplicate. The app has always sent ``client_trip_id``; until now the server
-- ignored it.

ALTER TABLE trips
  ADD COLUMN IF NOT EXISTS client_trip_id TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS trips_client_trip_id_unique_idx
  ON trips (user_id, client_trip_id)
  WHERE client_trip_id IS NOT NULL;
