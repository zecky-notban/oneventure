-- Cost and duration fields used by the auto-itinerary recommender.
--
-- Every field is optional: existing rows keep working and the recommender
-- applies labelled category defaults when a value is NULL. Admin edits are the
-- source of truth for known prices.
ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS estimated_visit_minutes INT NULL
    CHECK (estimated_visit_minutes IS NULL OR estimated_visit_minutes BETWEEN 5 AND 1440);

ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS entrance_fee_php NUMERIC NULL
    CHECK (entrance_fee_php IS NULL OR entrance_fee_php >= 0);

ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS avg_meal_cost_php NUMERIC NULL
    CHECK (avg_meal_cost_php IS NULL OR avg_meal_cost_php >= 0);

ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS lodging_cost_per_night_php NUMERIC NULL
    CHECK (lodging_cost_per_night_php IS NULL OR lodging_cost_per_night_php >= 0);
