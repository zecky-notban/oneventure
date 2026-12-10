-- Place Owner accounts: a business account that manages non-gas places
-- (restaurants, cafes, transient/lodging, tourist spots) either by creating
-- them or by claiming an existing unowned place with Admin approval.
--
-- Ownership reuses `destinations.owner_user_id` from migration 015, so a
-- claimed place becomes the same kind of self-service row a Station Owner
-- already manages. Restaurants publish a menu, transient/lodging places
-- publish per-room/per-person rates, and every claim is auditable.

-- 1. Fourth account type. Gas stations stay with Station Owners.
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_role_check;
ALTER TABLE users
  ADD CONSTRAINT users_role_check
  CHECK (role IN ('Traveler', 'Admin', 'Station Owner', 'Place Owner', 'LGU Admin'));

-- 2. Restaurant/cafe menu. Replaced wholesale by the owner's form.
CREATE TABLE IF NOT EXISTS place_menu_items (
  menu_item_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  destination_id BIGINT NOT NULL
                 REFERENCES destinations (destination_id) ON DELETE CASCADE,
  name           VARCHAR NOT NULL,
  description    TEXT NULL,
  price_php      NUMERIC NOT NULL CHECK (price_php >= 0),
  category       VARCHAR NULL,           -- Main, Drink, Dessert...
  sort_order     INT NOT NULL DEFAULT 0,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS place_menu_destination_idx
  ON place_menu_items (destination_id);

-- 3. Transient/lodging rate options: "Solo", "For two", "Family room"...
--    price_per_person_php is optional so an owner can publish either a
--    per-room or a per-head figure (or both).
CREATE TABLE IF NOT EXISTS place_rates (
  place_rate_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  destination_id       BIGINT NOT NULL
                       REFERENCES destinations (destination_id) ON DELETE CASCADE,
  label                VARCHAR NOT NULL,
  capacity             INT NOT NULL CHECK (capacity >= 1),
  price_per_night_php  NUMERIC NOT NULL CHECK (price_per_night_php >= 0),
  price_per_person_php NUMERIC NULL CHECK (price_per_person_php >= 0),
  description          TEXT NULL,
  sort_order           INT NOT NULL DEFAULT 0,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS place_rates_destination_idx
  ON place_rates (destination_id);

-- 4. Claim requests for existing, still-unowned places. An Admin approves
--    or rejects; approval transfers `owner_user_id` to the requester.
CREATE TABLE IF NOT EXISTS place_claim_requests (
  request_id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  destination_id        BIGINT NOT NULL
                        REFERENCES destinations (destination_id) ON DELETE CASCADE,
  requester_user_id     BIGINT NOT NULL
                        REFERENCES users (user_id) ON DELETE CASCADE,
  status                VARCHAR NOT NULL DEFAULT 'pending'
                        CHECK (status IN ('pending', 'approved', 'rejected')),
  message               TEXT NULL,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  reviewed_at           TIMESTAMPTZ NULL,
  reviewed_by_user_id   BIGINT NULL
                        REFERENCES users (user_id) ON DELETE SET NULL
);
CREATE INDEX IF NOT EXISTS place_claim_requester_idx
  ON place_claim_requests (requester_user_id);
CREATE INDEX IF NOT EXISTS place_claim_destination_idx
  ON place_claim_requests (destination_id);

-- One open request per owner per place is enough; a rejected request may be
-- re-opened later.
CREATE UNIQUE INDEX IF NOT EXISTS place_claim_pending_idx
  ON place_claim_requests (destination_id, requester_user_id)
  WHERE status = 'pending';
