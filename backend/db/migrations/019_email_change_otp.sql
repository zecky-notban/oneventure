-- Allow an email-change code. A profile email change sends a code to the NEW
-- address and only saves the change after that code is verified.

ALTER TABLE email_otp_codes
  DROP CONSTRAINT IF EXISTS email_otp_codes_purpose_check;

ALTER TABLE email_otp_codes
  ADD CONSTRAINT email_otp_codes_purpose_check
  CHECK (purpose IN ('signup', 'reset', 'email_change'));
