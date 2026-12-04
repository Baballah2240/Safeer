-- Trip updates already hold the company scheduling lock from trip_guard().
-- A draft time change must preserve the transfer window in either direction.
CREATE FUNCTION safeer.validate_connection_time_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF EXISTS (
  SELECT 1 FROM safeer.trip_connections c JOIN safeer.trips first_leg
   ON (first_leg.company_id,first_leg.id)=(c.company_id,c.first_trip_id)
  JOIN safeer.trips onward
   ON (onward.company_id,onward.id)=(c.company_id,c.next_trip_id)
  WHERE c.company_id=NEW.company_id AND NEW.id IN (c.first_trip_id,c.next_trip_id)
    AND first_leg.status<>'canceled' AND onward.status<>'canceled'
    AND onward.departure_at<first_leg.arrival_at+make_interval(mins=>c.minimum_minutes)
 ) THEN RAISE EXCEPTION 'INVALID_CONNECTION' USING ERRCODE='P0001'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER validate_connection_time_change AFTER UPDATE OF departure_at,arrival_at ON safeer.trips
 FOR EACH ROW WHEN ((OLD.departure_at,OLD.arrival_at) IS DISTINCT FROM (NEW.departure_at,NEW.arrival_at))
 EXECUTE FUNCTION safeer.validate_connection_time_change();
REVOKE ALL ON FUNCTION safeer.validate_connection_time_change() FROM PUBLIC;

CREATE OR REPLACE FUNCTION safeer.public_trip_connection(tid uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('meetingPoint',c.meeting_point,'borderCrossing',c.border_crossing,
   'transferMinutes',greatest(0,(extract(epoch FROM b.departure_at-a.arrival_at)/60)::int),
   'onwardCanceled',b.status='canceled',
   'ready',b.status='published' AND aa.bus_id IS NOT NULL AND ba.bus_id IS NOT NULL
       AND b.departure_at>=a.arrival_at+make_interval(mins=>c.minimum_minutes),
   'firstBus',aa.bus_code,'nextBus',CASE WHEN b.status='published' THEN ba.bus_code END,
   'fromNameEn',origin.city_name_en,'fromNameAr',origin.city_name_ar,'fromCountry',oc.country_code,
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
