-- One-time codes sent by email for account creation and password reset.
--
-- Only a hash of the code is stored. A code expires after a short time, can be
-- used once, and stops working after a few wrong guesses. Old rows are kept
-- so the resend cooldown and the attempt limit can be checked without a cache.

CREATE TABLE IF NOT EXISTS email_otp_codes (
  otp_id       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  email        VARCHAR NOT NULL,
  purpose      VARCHAR(16) NOT NULL
               CHECK (purpose IN ('signup', 'reset')),
  code_hash    VARCHAR NOT NULL,
  expires_at   TIMESTAMPTZ NOT NULL,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  consumed_at  TIMESTAMPTZ NULL,
  attempts     INT NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS email_otp_lookup_idx
  ON email_otp_codes (lower(email), purpose, created_at DESC);

CREATE INDEX IF NOT EXISTS email_otp_expiry_idx
  ON email_otp_codes (expires_at);
