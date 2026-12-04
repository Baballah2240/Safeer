CREATE TABLE safeer.trip_location_owners (
 company_id uuid PRIMARY KEY REFERENCES safeer.companies(id),
 member_id uuid NOT NULL,
 FOREIGN KEY(company_id,member_id) REFERENCES safeer.company_users(company_id,id)
);
CREATE TABLE safeer.trip_locations (
 company_id uuid NOT NULL,trip_id uuid NOT NULL,
 latitude double precision NOT NULL CHECK(latitude BETWEEN -90 AND 90),
 longitude double precision NOT NULL CHECK(longitude BETWEEN -180 AND 180),
 observed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(company_id,trip_id),
 FOREIGN KEY(company_id,trip_id) REFERENCES safeer.trips(company_id,id)
);
ALTER TABLE safeer.trip_location_owners ENABLE ROW LEVEL SECURITY;
ALTER TABLE safeer.trip_locations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON safeer.trip_locations,safeer.trip_location_owners FROM PUBLIC;

CREATE FUNCTION safeer.set_trip_location_owner(cid uuid, member uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT safeer.company_super() THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 IF member IS NOT NULL AND NOT EXISTS(SELECT 1 FROM safeer.company_users m JOIN safeer.users u ON u.id=m.user_id
    WHERE m.company_id=cid AND m.id=member AND m.active AND u.active)
 THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 DELETE FROM safeer.trip_locations WHERE company_id=cid;
 IF member IS NULL THEN
  DELETE FROM safeer.trip_location_owners WHERE company_id=cid;
 ELSE
  INSERT INTO safeer.trip_location_owners VALUES(cid,member)
   ON CONFLICT(company_id) DO UPDATE SET member_id=EXCLUDED.member_id;
 END IF;
END $$;

CREATE FUNCTION safeer.driver_share_location(cid uuid,tid uuid,lat double precision,lon double precision) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT EXISTS(
   SELECT 1 FROM safeer.trips t JOIN safeer.trip_assignments a ON (a.company_id,a.trip_id)=(t.company_id,t.id)
   JOIN safeer.drivers d ON (d.company_id,d.id)=(a.company_id,a.driver_id)
   JOIN safeer.company_users m ON (m.company_id,m.id)=(d.company_id,d.member_id)
   JOIN safeer.trip_location_owners o ON o.company_id=t.company_id
   JOIN safeer.company_users owner ON (owner.company_id,owner.id)=(o.company_id,o.member_id)
   JOIN safeer.users u ON u.id=owner.user_id
   WHERE t.company_id=cid AND t.id=tid AND t.status='published' AND a.replaced_at IS NULL
     AND d.active AND m.active AND m.user_id=safeer.company_actor() AND owner.active AND u.active
     AND safeer.company_can(cid,'company.driver.operate')
     AND t.arrival_at>clock_timestamp()-interval '6 hours'
     AND EXISTS(SELECT 1 FROM safeer.journey_events j WHERE j.company_id=cid AND j.trip_id=tid AND j.event='departed')
     AND NOT EXISTS(SELECT 1 FROM safeer.journey_events j WHERE j.company_id=cid AND j.trip_id=tid AND j.event IN ('arrived','closed'))
 ) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 INSERT INTO safeer.trip_locations(company_id,trip_id,latitude,longitude) VALUES(cid,tid,lat,lon)
 ON CONFLICT(company_id,trip_id) DO UPDATE SET latitude=EXCLUDED.latitude,longitude=EXCLUDED.longitude,observed_at=EXCLUDED.observed_at
 WHERE safeer.trip_locations.observed_at<=clock_timestamp()-interval '10 seconds';
END $$;

CREATE FUNCTION safeer.owner_trip_location(cid uuid,tid uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce((SELECT jsonb_build_object('latitude',l.latitude,'longitude',l.longitude,'observedAt',l.observed_at)
   FROM safeer.trip_locations l JOIN safeer.trips t ON (t.company_id,t.id)=(l.company_id,l.trip_id)
   WHERE l.company_id=cid AND l.trip_id=tid AND t.status='published'
     AND l.observed_at>clock_timestamp()-interval '15 minutes'),'{}'::jsonb)
 FROM safeer.trip_location_owners o JOIN safeer.company_users m ON (m.company_id,m.id)=(o.company_id,o.member_id)
 JOIN safeer.companies c ON c.id=o.company_id AND c.status='approved'
 WHERE o.company_id=cid AND m.active AND m.user_id=safeer.company_actor() AND NOT safeer.company_super()
$$;

CREATE FUNCTION safeer.clear_trip_location() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF TG_TABLE_NAME='journey_events' THEN
  DELETE FROM safeer.trip_locations WHERE company_id=NEW.company_id AND trip_id=NEW.trip_id;
 ELSE
  DELETE FROM safeer.trip_locations WHERE company_id=NEW.company_id AND trip_id=NEW.id;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER clear_trip_location_on_arrival AFTER INSERT ON safeer.journey_events
 FOR EACH ROW WHEN (NEW.event IN ('arrived','closed')) EXECUTE FUNCTION safeer.clear_trip_location();
CREATE TRIGGER clear_trip_location_on_cancel AFTER UPDATE OF status ON safeer.trips
 FOR EACH ROW WHEN (NEW.status='canceled' AND OLD.status<>NEW.status) EXECUTE FUNCTION safeer.clear_trip_location();
REVOKE ALL ON FUNCTION safeer.set_trip_location_owner(uuid,uuid),safeer.driver_share_location(uuid,uuid,double precision,double precision),
 safeer.owner_trip_location(uuid,uuid),safeer.clear_trip_location() FROM PUBLIC;
CREATE INDEX trip_locations_observed_at ON safeer.trip_locations(observed_at);
CREATE FUNCTION safeer.erase_stale_trip_locations() RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 DELETE FROM safeer.trip_locations WHERE observed_at<clock_timestamp()-interval '15 minutes'
$$;
REVOKE ALL ON FUNCTION safeer.erase_stale_trip_locations() FROM PUBLIC;
