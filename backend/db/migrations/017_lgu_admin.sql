-- Municipal LGU Admin and two-stage place review.
--
-- The self-service "Station Owner" role is removed. A gas station now belongs
-- to the LGU Admin of the municipality where it stands, and every new place or
-- station is reviewed twice before travelers can see it:
--
--   1. the LGU Admin of the municipal (users.municipality) approves it;
--   2. the Admin / super admin gives the final approval.
--
-- Existing catalog rows are already trusted, so they default to an approved
-- LGU stage. New submissions write 'pending' explicitly in the routers.

ALTER TABLE users
  ADD COLUMN IF NOT EXISTS municipality VARCHAR(120);

ALTER TABLE users DROP CONSTRAINT IF EXISTS users_role_check;
UPDATE users SET role = 'LGU Admin' WHERE role = 'Station Owner';
ALTER TABLE users
  ADD CONSTRAINT users_role_check
  CHECK (role IN ('Traveler', 'Admin', 'LGU Admin', 'Place Owner'));

-- A migrated Station Owner already manages stations in one town; that town is
-- the municipality they can review for.
UPDATE users u
   SET municipality = s.town
  FROM (
        SELECT owner_user_id, min(town) AS town
          FROM destinations
         WHERE owner_user_id IS NOT NULL
           AND town IS NOT NULL
           AND trim(town) <> ''
         GROUP BY owner_user_id
       ) s
 WHERE u.user_id = s.owner_user_id
   AND u.municipality IS NULL;

ALTER TABLE destinations
  ADD COLUMN IF NOT EXISTS lgu_status VARCHAR(16) NOT NULL DEFAULT 'approved'
    CHECK (lgu_status IN ('pending', 'approved', 'rejected'));

CREATE INDEX IF NOT EXISTS destinations_lgu_status_idx
  ON destinations (lgu_status);

CREATE INDEX IF NOT EXISTS destinations_town_lower_idx
  ON destinations (lower(town));
