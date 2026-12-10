-- Place owners save a listing as a private draft before they attach the
-- required supporting documents. The original status checks only knew the
-- review states, so allow "draft" at both stages.

ALTER TABLE destinations
  DROP CONSTRAINT IF EXISTS destinations_lgu_status_check;
ALTER TABLE destinations
  ADD CONSTRAINT destinations_lgu_status_check
  CHECK (lgu_status IN ('draft', 'pending', 'approved', 'rejected'));

ALTER TABLE destinations
  DROP CONSTRAINT IF EXISTS destinations_verification_status_check;
ALTER TABLE destinations
  ADD CONSTRAINT destinations_verification_status_check
  CHECK (verification_status IN ('draft', 'pending', 'approved', 'rejected'));
