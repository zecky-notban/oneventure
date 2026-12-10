-- OpenStreetMap POI discovery and admin review.
--
-- Imported POIs live in the existing `destinations` table rather than a second
-- place table. That keeps every itinerary, rating, trip stop and route query
-- working unchanged: an approved POI is simply another destination row.
--
-- Existing rows are curated by the team, so they default to `approved` and
-- `manual`. New Overpass imports are written as `pending` and stay invisible to
-- travelers until an Admin approves them.

ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS osm_type VARCHAR(16)
    CHECK (osm_type IN ('node', 'way', 'relation')),
  ADD COLUMN IF NOT EXISTS osm_id BIGINT,
  ADD COLUMN IF NOT EXISTS data_source VARCHAR(32) NOT NULL DEFAULT 'manual',
  ADD COLUMN IF NOT EXISTS imported_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS verification_status VARCHAR(16) NOT NULL DEFAULT 'approved'
    CHECK (verification_status IN ('pending', 'approved', 'rejected')),
  ADD COLUMN IF NOT EXISTS website VARCHAR(500),
  ADD COLUMN IF NOT EXISTS phone VARCHAR(80),
  ADD COLUMN IF NOT EXISTS osm_tags JSONB;

-- One row per OSM element. The partial index permits the many manual rows that
-- have no OSM identity while still making duplicate imports impossible.
CREATE UNIQUE INDEX IF NOT EXISTS destinations_osm_unique_idx
  ON destinations (osm_type, osm_id)
  WHERE osm_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS destinations_verification_idx
  ON destinations (verification_status);

CREATE INDEX IF NOT EXISTS destinations_category_idx
  ON destinations (category);

CREATE INDEX IF NOT EXISTS destinations_bbox_idx
  ON destinations (latitude, longitude);

-- Be explicit about the existing rows. The column default already does this,
-- but the UPDATE makes the intent auditable and repairs a partially migrated DB.
UPDATE destinations
   SET verification_status = 'approved'
 WHERE verification_status IS NULL;
