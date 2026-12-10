-- Vehicle types the district actually uses.
--
-- Thesis Table 11 listed four types (motorcycle, sedan, SUV, van), which forced
-- every pickup in Ilocos Sur to be filed as an SUV and every MPV (Avanza,
-- Innova, Xpander, Ertiga) to be filed as a van or SUV. Pickups are one of the
-- most common private vehicles in the district, so they get their own type, and
-- MPVs / AUVs stop being miscategorised.
--
-- Idempotent: any existing check constraint on vehicle_type is dropped first,
-- then the widened one is added.

DO $$
DECLARE
  existing record;
BEGIN
  FOR existing IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'vehicles'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%vehicle_type%'
  LOOP
    EXECUTE format('ALTER TABLE vehicles DROP CONSTRAINT %I', existing.conname);
  END LOOP;
END
$$;

ALTER TABLE vehicles
  ADD CONSTRAINT vehicles_vehicle_type_check
  CHECK (vehicle_type IN ('motorcycle', 'sedan', 'suv', 'mpv', 'van', 'pickup'));
