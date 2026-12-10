-- Ownership claims now go through the same two stages as new listings:
-- the municipal LGU Admin accepts the supporting proof first, then the
-- super admin gives the final approval that transfers ownership.
--
-- `status` stays the final decision (pending/approved/rejected). The new
-- `lgu_status` tracks the municipal stage so a claim cannot skip it.

ALTER TABLE place_claim_requests
  ADD COLUMN IF NOT EXISTS lgu_status VARCHAR(16) NOT NULL DEFAULT 'pending'
    CHECK (lgu_status IN ('pending', 'approved', 'rejected'));
ALTER TABLE place_claim_requests
  ADD COLUMN IF NOT EXISTS lgu_reviewed_at TIMESTAMPTZ NULL;
ALTER TABLE place_claim_requests
  ADD COLUMN IF NOT EXISTS lgu_reviewed_by_user_id BIGINT NULL
    REFERENCES users (user_id) ON DELETE SET NULL;
ALTER TABLE place_claim_requests
  ADD COLUMN IF NOT EXISTS lgu_remarks TEXT NULL;

-- Claims already decided before the municipal stage existed were handled
-- end-to-end, so treat them as accepted at both stages. Pending claims now
-- wait for their LGU Admin first.
UPDATE place_claim_requests
   SET lgu_status = status
 WHERE status IN ('approved', 'rejected')
   AND lgu_status = 'pending';

CREATE INDEX IF NOT EXISTS place_claim_lgu_status_idx
  ON place_claim_requests (lgu_status);
