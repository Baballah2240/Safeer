-- A location from the previous assignment must not be shown for its replacement.
CREATE FUNCTION safeer.clear_reassigned_trip_location() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 DELETE FROM safeer.trip_locations WHERE company_id=NEW.company_id AND trip_id=NEW.trip_id;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION safeer.clear_reassigned_trip_location() FROM PUBLIC;
CREATE TRIGGER clear_reassigned_trip_location AFTER UPDATE OF replaced_at ON safeer.trip_assignments
 FOR EACH ROW WHEN (OLD.replaced_at IS NULL AND NEW.replaced_at IS NOT NULL)
 EXECUTE FUNCTION safeer.clear_reassigned_trip_location();
-- A position belongs to the active assignment and must be discarded when driver access ends.
CREATE FUNCTION safeer.clear_revoked_trip_location() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 DELETE FROM safeer.trip_locations l
 USING safeer.trip_assignments a,safeer.drivers d
 WHERE (a.company_id,a.trip_id)=(l.company_id,l.trip_id)
   AND (d.company_id,d.id)=(a.company_id,a.driver_id)
   AND a.replaced_at IS NULL AND (d.company_id,d.member_id)=(NEW.company_id,NEW.id);
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION safeer.clear_revoked_trip_location() FROM PUBLIC;
CREATE TRIGGER clear_revoked_trip_location AFTER UPDATE OF active ON safeer.company_users
 FOR EACH ROW WHEN (OLD.active AND NOT NEW.active)
 EXECUTE FUNCTION safeer.clear_revoked_trip_location();
