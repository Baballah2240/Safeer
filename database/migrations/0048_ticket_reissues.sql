-- Reissue unboarded passes when the assigned bus changes. The trip lock used by
-- assignment and boarding serializes replacement with scans.
CREATE TABLE safeer.ticket_reissues (
 company_id uuid NOT NULL,
 ticket_id uuid NOT NULL,
 assignment_id uuid NOT NULL REFERENCES safeer.trip_assignments(id),
 reissued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(company_id,ticket_id,assignment_id),
 FOREIGN KEY(company_id,ticket_id) REFERENCES safeer.tickets(company_id,id)
);
ALTER TABLE safeer.ticket_reissues ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON safeer.ticket_reissues FROM PUBLIC;
CREATE TRIGGER ticket_reissues_immutable BEFORE UPDATE OR DELETE ON safeer.ticket_reissues
 FOR EACH ROW EXECUTE FUNCTION safeer.boarding_immutable();

CREATE FUNCTION safeer.guard_ticket_credential() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 IF TG_OP='UPDATE' AND pg_trigger_depth()=2 AND NEW.company_id=OLD.company_id
   AND NEW.ticket_id=OLD.ticket_id AND NEW.value<>OLD.value THEN RETURN NEW; END IF;
 RAISE EXCEPTION 'Immutable journey history' USING ERRCODE='42501';
END $$;
DROP TRIGGER credentials_immutable ON safeer.ticket_credentials;
CREATE TRIGGER credentials_immutable BEFORE UPDATE OR DELETE ON safeer.ticket_credentials
 FOR EACH ROW EXECUTE FUNCTION safeer.guard_ticket_credential();

CREATE FUNCTION safeer.reissue_tickets_after_bus_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE old_bus uuid;
BEGIN
 SELECT bus_id INTO old_bus FROM safeer.trip_assignments
 WHERE company_id=NEW.company_id AND trip_id=NEW.trip_id AND replaced_at IS NOT NULL
 ORDER BY replaced_at DESC,id DESC LIMIT 1;
 IF old_bus IS NULL OR old_bus=NEW.bus_id THEN RETURN NEW; END IF;

 WITH reissued AS (
  UPDATE safeer.ticket_credentials q SET value=DEFAULT
  FROM safeer.tickets k JOIN safeer.bookings b ON (b.company_id,b.id)=(k.company_id,k.booking_id)
  WHERE (q.company_id,q.ticket_id)=(k.company_id,k.id)
    AND b.company_id=NEW.company_id AND b.trip_id=NEW.trip_id AND b.status='confirmed' AND k.status='valid'
    AND NOT EXISTS(SELECT 1 FROM safeer.boarding_records r WHERE (r.company_id,r.ticket_id)=(k.company_id,k.id))
  RETURNING q.company_id,q.ticket_id
 )
 INSERT INTO safeer.ticket_reissues(company_id,ticket_id,assignment_id)
 SELECT company_id,ticket_id,NEW.id FROM reissued;
 RETURN NEW;
END $$;
CREATE TRIGGER reissue_tickets_after_bus_change AFTER INSERT ON safeer.trip_assignments
 FOR EACH ROW EXECUTE FUNCTION safeer.reissue_tickets_after_bus_change();
REVOKE ALL ON FUNCTION safeer.guard_ticket_credential(),safeer.reissue_tickets_after_bus_change() FROM PUBLIC;
