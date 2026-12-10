-- Itinerary Planning: optional starting location for a trip.
-- Stored as coordinates + label (not an FK) so the Traveler can also start
-- from their current GPS position rather than only from catalogued places.

ALTER TABLE trips ADD COLUMN IF NOT EXISTS start_lat NUMERIC NULL;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS start_lon NUMERIC NULL;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS start_name VARCHAR NULL;
