-- Listing media, confidential supporting documents, review remarks and
-- in-app notifications.
--
-- Listing images are public: travelers see them on approved places. Supporting
-- documents are confidential: they are stored in their own tables and are only
-- served through an authorised endpoint, never through the public listing API.
-- Everything is one-to-many; no comma-separated paths or JSON blobs.

-- 1. Submission date. The initial schema had no created_at on destinations;
--    the reviewer detail view needs to show when a place was submitted.
ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT now();

-- 2. Review remarks. The LGU stage and the final Admin stage keep their own
--    note so an owner can read exactly why a submission came back.
ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS lgu_remarks TEXT NULL;
ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS admin_remarks TEXT NULL;

ALTER TABLE place_claim_requests
  ADD COLUMN IF NOT EXISTS review_remarks TEXT NULL;

-- 3. Public listing images. One row per image, ordered by the owner.
CREATE TABLE IF NOT EXISTS destination_images (
  image_id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  destination_id      BIGINT NOT NULL
                      REFERENCES destinations (destination_id) ON DELETE CASCADE,
  storage_path        VARCHAR NOT NULL UNIQUE,
  file_name           VARCHAR NOT NULL,
  mime_type           VARCHAR NOT NULL,
  size_bytes          BIGINT NOT NULL CHECK (size_bytes > 0),
  caption             VARCHAR NULL,
  display_order       INT NOT NULL DEFAULT 0,
  uploaded_by_user_id BIGINT NULL
                      REFERENCES users (user_id) ON DELETE SET NULL,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS destination_images_destination_idx
  ON destination_images (destination_id, display_order, image_id);

-- 4. Confidential supporting documents for a listing (BIR, business permit,
--    mayor's permit, DTI/SEC, and any other government-issued paper).
CREATE TABLE IF NOT EXISTS destination_documents (
  document_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  destination_id      BIGINT NOT NULL
                      REFERENCES destinations (destination_id) ON DELETE CASCADE,
  document_type       VARCHAR NOT NULL,
  file_name           VARCHAR NOT NULL,
  storage_path        VARCHAR NOT NULL UNIQUE,
  mime_type           VARCHAR NOT NULL,
  size_bytes          BIGINT NOT NULL CHECK (size_bytes > 0),
  uploaded_by_user_id BIGINT NULL
                      REFERENCES users (user_id) ON DELETE SET NULL,
  uploaded_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS destination_documents_destination_idx
  ON destination_documents (destination_id, uploaded_at);

-- 5. Supporting documents attached to an ownership claim.
CREATE TABLE IF NOT EXISTS place_claim_documents (
  document_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  request_id     BIGINT NOT NULL
                 REFERENCES place_claim_requests (request_id) ON DELETE CASCADE,
  document_type  VARCHAR NOT NULL,
  file_name      VARCHAR NOT NULL,
  storage_path   VARCHAR NOT NULL UNIQUE,
  mime_type      VARCHAR NOT NULL,
  size_bytes     BIGINT NOT NULL CHECK (size_bytes > 0),
  uploaded_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS place_claim_documents_request_idx
  ON place_claim_documents (request_id, uploaded_at);

-- 6. In-app notifications for the account that owns or claims a listing.
CREATE TABLE IF NOT EXISTS notifications (
  notification_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  recipient_id        BIGINT NOT NULL
                      REFERENCES users (user_id) ON DELETE CASCADE,
  title               VARCHAR NOT NULL,
  message             TEXT NOT NULL,
  notification_type   VARCHAR NOT NULL,
  related_entity_id   BIGINT NULL,
  is_read             BOOLEAN NOT NULL DEFAULT false,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS notifications_recipient_idx
  ON notifications (recipient_id, is_read, created_at DESC);

-- One notification per review action per listing: a repeated approval cannot
-- duplicate the owner's inbox.
CREATE UNIQUE INDEX IF NOT EXISTS notifications_action_unique_idx
  ON notifications (recipient_id, notification_type, related_entity_id)
  WHERE related_entity_id IS NOT NULL;
