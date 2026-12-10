-- Remove the unused trip-length ("days") field.
ALTER TABLE trips DROP COLUMN IF EXISTS days;