-- Snapshot which fuel model produced a saved estimate.
--
-- `prediction_method` is the human-readable method label and `model_version`
-- is the Decision Tree artifact version (NULL for the formula fallback). This
-- keeps historical trips explainable after the model is retrained.
ALTER TABLE trips
  ADD COLUMN IF NOT EXISTS prediction_method VARCHAR NULL;
ALTER TABLE trips
  ADD COLUMN IF NOT EXISTS model_version VARCHAR NULL;

ALTER TABLE trip_segments
  ADD COLUMN IF NOT EXISTS prediction_method VARCHAR NULL;
ALTER TABLE trip_segments
  ADD COLUMN IF NOT EXISTS model_version VARCHAR NULL;
