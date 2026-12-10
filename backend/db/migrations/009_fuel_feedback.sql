-- Three-way rating of a segment's fuel estimate.
--
-- The arrival prompt asks one question: was the formula estimate too low,
-- close, or too much? `close` accepts the estimate as the label. The other two
-- store the direction alone (`rated`) instead of inventing a litres figure, so
-- `confirmed_fuel_l` stays NULL and no self-reported number is fabricated.

ALTER TABLE trip_segments
  ADD COLUMN IF NOT EXISTS fuel_feedback VARCHAR NULL
    CHECK (fuel_feedback IN ('too_low', 'close', 'too_much'));

ALTER TABLE trip_segments
  DROP CONSTRAINT IF EXISTS trip_segments_fuel_confirmation_status_check;

ALTER TABLE trip_segments
  ADD CONSTRAINT trip_segments_fuel_confirmation_status_check
    CHECK (fuel_confirmation_status IN ('pending', 'confirmed', 'corrected', 'rated'));
