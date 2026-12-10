-- Per-user ratings for destinations. The aggregate on destinations is recomputed
-- from this table so ratings are shared across accounts and devices.
CREATE TABLE IF NOT EXISTS destination_ratings (
  user_id       BIGINT NOT NULL REFERENCES users (user_id) ON DELETE CASCADE,
  destination_id BIGINT NOT NULL REFERENCES destinations (destination_id) ON DELETE CASCADE,
  stars         INT NOT NULL CHECK (stars BETWEEN 1 AND 5),
  rated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, destination_id)
);
CREATE INDEX IF NOT EXISTS destination_ratings_destination_idx
  ON destination_ratings (destination_id);