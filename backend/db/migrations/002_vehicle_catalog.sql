-- Vehicle catalog: rated efficiencies come from the EPA-derived processed
-- dataset (one row per vehicle model), so the Traveler picks their actual
-- vehicle instead of a generic per-type row. Per-type uniqueness no longer
-- applies; model + fuel is unique instead.

ALTER TABLE vehicles DROP CONSTRAINT IF EXISTS vehicles_vehicle_type_fuel_type_key;

CREATE UNIQUE INDEX IF NOT EXISTS vehicles_model_fuel_idx
    ON vehicles (vehicle_name, fuel_type);
