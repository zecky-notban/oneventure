-- Per-station pump price, used by the Track screen's fuel-stop comparison.
--
-- Only gas stations carry a value; NULL means "the district fuel price from
-- fuel_prices applies", which is what every estimate uses. The Admin sets the
-- price per station like any other destination field.
ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS fuel_price_php NUMERIC NULL
    CHECK (fuel_price_php IS NULL OR fuel_price_php >= 0);
