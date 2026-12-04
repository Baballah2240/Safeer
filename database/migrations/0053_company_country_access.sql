CREATE TABLE safeer.company_country_access (
 company_id uuid NOT NULL REFERENCES safeer.companies(id),
 country_code text NOT NULL CHECK(country_code IN ('SD','EG','SS','SA','QA','KW','LY','TD','ET','ER','CF')),
 PRIMARY KEY(company_id,country_code)
);
ALTER TABLE safeer.company_country_access ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON safeer.company_country_access FROM PUBLIC;
CREATE POLICY company_country_access_read ON safeer.company_country_access FOR SELECT
 USING(safeer.company_can(company_id,'company.profile.read'));

-- Carry forward geography already in use so updates do not invalidate real tickets.
INSERT INTO safeer.company_country_access(company_id,country_code)
 SELECT DISTINCT stops.company_id,c.country_code::text
 FROM (SELECT company_id,city_id FROM safeer.route_stops
  UNION SELECT company_id,city_id FROM safeer.trip_stops
  UNION SELECT company_id,city_id FROM safeer.stations) stops
 JOIN safeer.cities c ON c.id=stops.city_id
 JOIN safeer.company_settings s ON s.company_id=stops.company_id
 WHERE c.country_code<>s.country_code AND c.country_code IN ('SD','EG','SS','SA','QA','KW','LY','TD','ET','ER','CF');

CREATE FUNCTION safeer.save_company_country_access(cid uuid,extra text[]) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE home text;
BEGIN
 IF NOT safeer.company_super() THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 SELECT country_code::text INTO STRICT home FROM safeer.company_settings WHERE company_id=cid FOR UPDATE;
 IF EXISTS(SELECT 1 FROM safeer.stations st JOIN safeer.cities c ON c.id=st.city_id
   WHERE st.company_id=cid AND st.active AND c.country_code::text<>home AND NOT(c.country_code::text=ANY(extra)))
 OR EXISTS(SELECT 1 FROM safeer.routes r JOIN safeer.route_stops s ON (s.company_id,s.route_id)=(r.company_id,r.id)
   JOIN safeer.cities c ON c.id=s.city_id WHERE r.company_id=cid AND r.active
   AND c.country_code::text<>home AND NOT(c.country_code::text=ANY(extra)))
 OR EXISTS(SELECT 1 FROM safeer.trips t JOIN safeer.trip_stops s ON (s.company_id,s.trip_id)=(t.company_id,t.id)
   JOIN safeer.cities c ON c.id=s.city_id WHERE t.company_id=cid AND t.status='published' AND t.arrival_at>clock_timestamp()
   AND c.country_code::text<>home AND NOT(c.country_code::text=ANY(extra)))
 THEN RAISE EXCEPTION 'COUNTRY_ACCESS_IN_USE' USING ERRCODE='P0001'; END IF;
 DELETE FROM safeer.company_country_access WHERE company_id=cid;
 INSERT INTO safeer.company_country_access(company_id,country_code)
 SELECT DISTINCT cid,code FROM unnest(extra) code WHERE code<>home;
END $$;

CREATE FUNCTION safeer.check_company_journey_countries(cid uuid,codes text[]) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF codes IS NULL THEN RETURN; END IF;
 -- Serialize new operations with country access changes for this company.
 PERFORM 1 FROM safeer.company_settings WHERE company_id=cid FOR SHARE;
 IF EXISTS(SELECT 1 FROM unnest(codes) code
   WHERE NOT EXISTS(SELECT 1 FROM safeer.company_settings s WHERE s.company_id=cid AND s.country_code::text=code)
     AND NOT EXISTS(SELECT 1 FROM safeer.company_country_access a WHERE a.company_id=cid AND a.country_code=code))
 THEN RAISE EXCEPTION 'COUNTRY_ACCESS_DENIED' USING ERRCODE='P0001'; END IF;
 IF cardinality(codes)>1 AND NOT(codes<@ARRAY['SD','EG'])
 THEN RAISE EXCEPTION 'COUNTRY_CORRIDOR_UNAVAILABLE' USING ERRCODE='P0001'; END IF;
END $$;

CREATE FUNCTION safeer.check_company_route_country() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE codes text[];
BEGIN
 SELECT array_agg(DISTINCT c.country_code::text) INTO codes FROM safeer.cities c
 WHERE c.id=NEW.city_id OR EXISTS(
   SELECT 1 FROM safeer.route_stops s WHERE s.company_id=NEW.company_id AND s.route_id=NEW.route_id
   AND s.stop_index<>NEW.stop_index AND s.city_id=c.id);
 PERFORM safeer.check_company_journey_countries(NEW.company_id,codes);
 RETURN NEW;
END $$;
CREATE TRIGGER check_company_route_country BEFORE INSERT OR UPDATE OF city_id ON safeer.route_stops
 FOR EACH ROW EXECUTE FUNCTION safeer.check_company_route_country();

CREATE FUNCTION safeer.check_company_trip_countries() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE codes text[];
BEGIN
 IF TG_OP='INSERT' THEN
  SELECT array_agg(DISTINCT c.country_code::text) INTO codes
   FROM safeer.route_stops s JOIN safeer.cities c ON c.id=s.city_id
   WHERE s.company_id=NEW.company_id AND s.route_id=NEW.route_id;
 ELSIF OLD.status='draft' AND NEW.status='published' THEN
  SELECT array_agg(DISTINCT c.country_code::text) INTO codes
   FROM safeer.trip_stops s JOIN safeer.cities c ON c.id=s.city_id
   WHERE s.company_id=NEW.company_id AND s.trip_id=NEW.id;
 END IF;
 PERFORM safeer.check_company_journey_countries(NEW.company_id,codes);
 RETURN NEW;
END $$;
CREATE TRIGGER check_company_trip_countries BEFORE INSERT OR UPDATE OF status ON safeer.trips
 FOR EACH ROW EXECUTE FUNCTION safeer.check_company_trip_countries();

CREATE FUNCTION safeer.check_connection_countries() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE codes text[];
BEGIN
 SELECT array_agg(DISTINCT c.country_code::text) INTO codes
 FROM safeer.trip_stops s JOIN safeer.cities c ON c.id=s.city_id
 WHERE s.company_id=NEW.company_id AND s.trip_id IN (NEW.first_trip_id,NEW.next_trip_id);
 PERFORM safeer.check_company_journey_countries(NEW.company_id,codes);
 RETURN NEW;
END $$;
CREATE TRIGGER check_connection_countries BEFORE INSERT ON safeer.trip_connections
 FOR EACH ROW EXECUTE FUNCTION safeer.check_connection_countries();

CREATE FUNCTION safeer.guard_company_home_country() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF session_user<>current_user AND NOT safeer.company_super()
 THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER guard_company_home_country BEFORE UPDATE OF country_code ON safeer.company_settings
 FOR EACH ROW WHEN (OLD.country_code<>NEW.country_code) EXECUTE FUNCTION safeer.guard_company_home_country();

REVOKE ALL ON FUNCTION safeer.save_company_country_access(uuid,text[]),safeer.check_company_journey_countries(uuid,text[]),
 safeer.check_company_route_country(),safeer.check_company_trip_countries(),safeer.check_connection_countries(),
 safeer.guard_company_home_country() FROM PUBLIC;

CREATE FUNCTION safeer.check_company_station_country() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE codes text[];
BEGIN
 IF NEW.active AND NEW.city_id IS NOT NULL THEN
  SELECT ARRAY[country_code::text] INTO codes FROM safeer.cities WHERE id=NEW.city_id;
  PERFORM safeer.check_company_journey_countries(NEW.company_id,codes);
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER check_company_station_country BEFORE INSERT OR UPDATE OF city_id,active ON safeer.stations
 FOR EACH ROW EXECUTE FUNCTION safeer.check_company_station_country();
REVOKE ALL ON FUNCTION safeer.check_company_station_country() FROM PUBLIC;

CREATE OR REPLACE FUNCTION safeer.public_trip_connection(tid uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('meetingPoint',c.meeting_point,'borderCrossing',c.border_crossing,
   'transferMinutes',greatest(0,(extract(epoch FROM b.departure_at-a.arrival_at)/60)::int),
   'onwardCanceled',b.status='canceled',
   'ready',b.status='published' AND aa.bus_id IS NOT NULL AND ba.bus_id IS NOT NULL
       AND b.departure_at>=a.arrival_at+make_interval(mins=>c.minimum_minutes),
   'firstBus',aa.bus_code,'nextBus',CASE WHEN b.status='published' THEN ba.bus_code END,
   'fromNameEn',origin.city_name_en,'fromNameAr',origin.city_name_ar,'fromCountry',oc.country_code,
   'transferCountry',(SELECT i.country_code FROM safeer.cities i WHERE i.id=interchange.city_id),
   'transferNameEn',interchange.city_name_en,'transferNameAr',interchange.city_name_ar,
   'toNameEn',destination.city_name_en,'toNameAr',destination.city_name_ar,'toCountry',dc.country_code,
   'departureAt',a.departure_at,'arrivalAt',b.arrival_at,'handoverAt',b.departure_at,
   'originTimezone',a.timezone,'destinationTimezone',b.timezone)
 FROM safeer.trip_connections c
 JOIN safeer.trips a ON (a.company_id,a.id)=(c.company_id,c.first_trip_id)
 JOIN safeer.trips b ON (b.company_id,b.id)=(c.company_id,c.next_trip_id)
 JOIN safeer.companies co ON co.id=c.company_id AND co.status='approved'
 JOIN safeer.company_public_profiles profile ON profile.company_id=co.id AND profile.listed
 JOIN safeer.trip_stops origin ON origin.trip_id=a.id AND origin.stop_index=0
 JOIN safeer.trip_stops interchange ON interchange.trip_id=a.id AND interchange.stop_index=a.stop_count-1
 JOIN safeer.trip_stops destination ON destination.trip_id=b.id AND destination.stop_index=b.stop_count-1
 JOIN safeer.cities oc ON oc.id=origin.city_id JOIN safeer.cities dc ON dc.id=destination.city_id
 LEFT JOIN safeer.trip_assignments aa ON aa.trip_id=a.id AND aa.replaced_at IS NULL
 LEFT JOIN safeer.trip_assignments ba ON ba.trip_id=b.id AND ba.replaced_at IS NULL
 WHERE a.id=tid AND a.status='published' AND a.departure_at>clock_timestamp()
$$;

-- Changing the shared catalog cannot move an active station, route or live trip to another country.
CREATE FUNCTION safeer.guard_used_city_country() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF EXISTS(SELECT 1 FROM safeer.stations WHERE city_id=NEW.id AND active)
 OR EXISTS(SELECT 1 FROM safeer.route_stops s JOIN safeer.routes r
    ON (r.company_id,r.id)=(s.company_id,s.route_id) WHERE s.city_id=NEW.id AND r.active)
 OR EXISTS(SELECT 1 FROM safeer.trip_stops s JOIN safeer.trips t
    ON (t.company_id,t.id)=(s.company_id,s.trip_id) WHERE s.city_id=NEW.id
    AND t.status='published' AND t.arrival_at>clock_timestamp())
 THEN RAISE EXCEPTION 'RESOURCE_IN_USE' USING ERRCODE='P0001'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER guard_used_city_country BEFORE UPDATE OF country_code ON safeer.cities
 FOR EACH ROW WHEN (OLD.country_code<>NEW.country_code) EXECUTE FUNCTION safeer.guard_used_city_country();
REVOKE ALL ON FUNCTION safeer.guard_used_city_country() FROM PUBLIC;
