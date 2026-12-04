CREATE TABLE safeer.trip_connections (
 company_id uuid NOT NULL, first_trip_id uuid NOT NULL, next_trip_id uuid NOT NULL,
 meeting_point text NOT NULL CHECK(length(btrim(meeting_point)) BETWEEN 1 AND 180),
 minimum_minutes integer NOT NULL CHECK(minimum_minutes BETWEEN 15 AND 720),
 border_crossing text NOT NULL CHECK(length(btrim(border_crossing)) BETWEEN 1 AND 100),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(company_id,first_trip_id),
 FOREIGN KEY(company_id,first_trip_id) REFERENCES safeer.trips(company_id,id),
 FOREIGN KEY(company_id,next_trip_id) REFERENCES safeer.trips(company_id,id),
 CHECK(first_trip_id<>next_trip_id)
);
ALTER TABLE safeer.trip_connections ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON safeer.trip_connections FROM PUBLIC;

CREATE FUNCTION safeer.schedule_connection(cid uuid,fid uuid,nid uuid,p_meeting text,p_minimum int,p_crossing text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE a safeer.trips%ROWTYPE; b safeer.trips%ROWTYPE; x safeer.trip_stops%ROWTYPE; y safeer.trip_stops%ROWTYPE;
BEGIN
 IF NOT safeer.trip_manage(cid) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM safeer.trips WHERE company_id=cid AND id IN(fid,nid) ORDER BY id FOR NO KEY UPDATE;
 SELECT * INTO a FROM safeer.trips WHERE company_id=cid AND id=fid;
 SELECT * INTO b FROM safeer.trips WHERE company_id=cid AND id=nid;
 SELECT * INTO x FROM safeer.trip_stops WHERE company_id=cid AND trip_id=fid ORDER BY stop_index DESC LIMIT 1;
 SELECT * INTO y FROM safeer.trip_stops WHERE company_id=cid AND trip_id=nid AND stop_index=0;
 IF a.id IS NULL OR b.id IS NULL OR fid=nid OR a.status<>'draft' OR b.status='canceled'
    OR a.currency<>b.currency OR b.departure_at<a.arrival_at+make_interval(mins=>p_minimum)
    OR x.city_id IS NULL OR x.city_id IS DISTINCT FROM y.city_id
    OR (x.station_id IS NOT NULL AND y.station_id IS NOT NULL AND x.station_id<>y.station_id)
    OR EXISTS(SELECT 1 FROM safeer.trip_connections WHERE company_id=cid AND (first_trip_id=nid OR next_trip_id=fid))
 THEN RAISE EXCEPTION 'INVALID_CONNECTION' USING ERRCODE='P0001'; END IF;
 INSERT INTO safeer.trip_connections(company_id,first_trip_id,next_trip_id,meeting_point,minimum_minutes,border_crossing)
 VALUES(cid,fid,nid,p_meeting,p_minimum,p_crossing);
END $$;

CREATE FUNCTION safeer.public_trip_connection(tid uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('meetingPoint',c.meeting_point,'borderCrossing',c.border_crossing,
   'transferMinutes',greatest(0,(extract(epoch FROM b.departure_at-a.arrival_at)/60)::int),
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

-- A planned transfer cannot accidentally be sold as a ticket for only the first bus.
CREATE FUNCTION safeer.prevent_partial_connection_sale() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF EXISTS(SELECT 1 FROM safeer.trip_connections c WHERE c.company_id=NEW.company_id AND c.first_trip_id=NEW.trip_id)
 THEN RAISE EXCEPTION 'CONNECTION_BOOKING_NOT_OPEN' USING ERRCODE='P0001'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER no_partial_connection_sale BEFORE INSERT ON safeer.bookings
 FOR EACH ROW EXECUTE FUNCTION safeer.prevent_partial_connection_sale();

REVOKE ALL ON FUNCTION safeer.schedule_connection(uuid,uuid,uuid,text,int,text),
 safeer.public_trip_connection(uuid),safeer.prevent_partial_connection_sale() FROM PUBLIC;

CREATE FUNCTION safeer.public_connection_rows(p_from text,p_to text,p_date date,p_slug text)
RETURNS SETOF jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT safeer.trip_doc(a,0,a.stop_count-1)||jsonb_build_object('connection',picked.data,'seatsLeft',0)
 FROM safeer.trip_connections c
 JOIN safeer.trips a ON (a.company_id,a.id)=(c.company_id,c.first_trip_id)
 JOIN safeer.trips b ON (b.company_id,b.id)=(c.company_id,c.next_trip_id)
 JOIN safeer.companies co ON co.id=c.company_id
 JOIN safeer.trip_stops origin ON origin.trip_id=a.id AND origin.stop_index=0
 JOIN safeer.trip_stops destination ON destination.trip_id=b.id AND destination.stop_index=b.stop_count-1
 JOIN safeer.cities oc ON oc.id=origin.city_id
 JOIN safeer.cities dc ON dc.id=destination.city_id
 CROSS JOIN LATERAL (SELECT safeer.public_trip_connection(a.id) AS data) picked
 WHERE (p_from IS NULL OR oc.code=p_from) AND (p_to IS NULL OR dc.code=p_to)
   AND (p_date IS NULL OR (a.departure_at AT TIME ZONE a.timezone)::date=p_date)
   AND (p_slug IS NULL OR co.slug=p_slug) AND picked.data IS NOT NULL
 ORDER BY a.departure_at,a.id LIMIT 100
$$;
REVOKE ALL ON FUNCTION safeer.public_connection_rows(text,text,date,text) FROM PUBLIC;
