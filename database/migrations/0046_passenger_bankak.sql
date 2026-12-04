-- Passenger payment choices are evidence only. The counter remains responsible for settled payments.
ALTER TABLE safeer.company_settings ALTER COLUMN hold_minutes SET DEFAULT 120;

CREATE OR REPLACE FUNCTION safeer.trip_hold_minutes(t safeer.trips) RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT least(coalesce(t.hold_minutes,(SELECT s.hold_minutes FROM safeer.company_settings s WHERE s.company_id=t.company_id),120),180)
$$;

ALTER TABLE safeer.company_payment_settings ADD COLUMN bankak_review boolean NOT NULL DEFAULT false;

CREATE TABLE safeer.passenger_payment_choices (
 company_id uuid NOT NULL, booking_id uuid NOT NULL,
 method text NOT NULL CHECK(method IN ('cash','bank_transfer')),
 reference text, content_type text CHECK(content_type IN ('image/jpeg','image/png','image/webp','application/pdf')),
 data bytea CHECK(octet_length(data) BETWEEN 1 AND 8388608),
 status text NOT NULL CHECK(status IN ('cash','submitted','approved','rejected')),
 submitted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 reviewed_by uuid REFERENCES safeer.users(id), reviewed_at timestamptz,
 PRIMARY KEY(company_id,booking_id),
 FOREIGN KEY(company_id,booking_id) REFERENCES safeer.bookings(company_id,id),
 CHECK ((method='cash' AND status='cash' AND reference IS NULL AND data IS NULL AND content_type IS NULL)
     OR (method='bank_transfer' AND status<>'cash' AND length(reference) BETWEEN 1 AND 100 AND data IS NOT NULL AND content_type IS NOT NULL))
);
CREATE UNIQUE INDEX passenger_payment_serial ON safeer.passenger_payment_choices(company_id,upper(reference))
 WHERE reference IS NOT NULL AND status<>'rejected';
ALTER TABLE safeer.passenger_payment_choices ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON safeer.passenger_payment_choices FROM PUBLIC;

CREATE FUNCTION safeer.public_payment_choice(p_code text,p_access text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('bankak',coalesce(s.bank_transfer,false) AND safeer.company_country(b.company_id)='SD',
     'status',f.status)
 FROM safeer.bookings b LEFT JOIN safeer.company_payment_settings s ON s.company_id=b.company_id
 LEFT JOIN safeer.passenger_payment_choices f ON (f.company_id,f.booking_id)=(b.company_id,b.id)
 WHERE b.reference=p_code AND b.access_hash=p_access
$$;

CREATE FUNCTION safeer.public_payment_submit(p_code text,p_access text,p_method text,p_reference text,p_type text,p_data bytea)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE b safeer.bookings%ROWTYPE; f safeer.passenger_payment_choices%ROWTYPE;
BEGIN
 SELECT * INTO b FROM safeer.bookings WHERE reference=p_code AND access_hash=p_access;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM safeer.trips WHERE company_id=b.company_id AND id=b.trip_id FOR NO KEY UPDATE;
 SELECT * INTO b FROM safeer.bookings WHERE id=b.id;
 IF b.status<>'held' OR b.expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'HOLD_CLOSED' USING ERRCODE='P0001'; END IF;
 SELECT * INTO f FROM safeer.passenger_payment_choices WHERE company_id=b.company_id AND booking_id=b.id;
 IF FOUND AND f.status IN ('submitted','approved') THEN
  IF f.method=p_method AND f.reference IS NOT DISTINCT FROM p_reference AND f.data IS NOT DISTINCT FROM p_data THEN RETURN true; END IF;
  RAISE EXCEPTION 'PROOF_ALREADY_SUBMITTED' USING ERRCODE='P0001';
 END IF;
 IF p_method='bank_transfer' AND (safeer.company_country(b.company_id)<>'SD' OR NOT EXISTS(
  SELECT 1 FROM safeer.company_payment_settings WHERE company_id=b.company_id AND bank_transfer)) THEN
  RAISE EXCEPTION 'METHOD_DISABLED' USING ERRCODE='P0001';
 END IF;
 INSERT INTO safeer.passenger_payment_choices(company_id,booking_id,method,reference,content_type,data,status)
 VALUES(b.company_id,b.id,p_method,p_reference,p_type,p_data,CASE p_method WHEN 'cash' THEN 'cash' ELSE 'submitted' END)
 ON CONFLICT(company_id,booking_id) DO UPDATE SET method=excluded.method,reference=excluded.reference,
    content_type=excluded.content_type,data=excluded.data,status=excluded.status,submitted_at=clock_timestamp(),reviewed_by=NULL,reviewed_at=NULL;
 RETURN true;
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'TRANSFER_REFERENCE_IN_USE' USING ERRCODE='P0001';
END $$;

CREATE FUNCTION safeer.staff_payment_choice(cid uuid,bid uuid,p_bytes boolean)
RETURNS TABLE(method text,reference text,status text,review_required boolean,content_type text,data bytea)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT (safeer.company_has(cid,'company.bookings.read') OR safeer.company_has(cid,'company.ticketing.operate')) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT f.method,f.reference,f.status,coalesce(s.bankak_review,false),f.content_type,CASE WHEN p_bytes THEN f.data END
 FROM safeer.passenger_payment_choices f LEFT JOIN safeer.company_payment_settings s ON s.company_id=f.company_id
 WHERE f.company_id=cid AND f.booking_id=bid;
END $$;

CREATE FUNCTION safeer.staff_payment_review(cid uuid,bid uuid,p_approve boolean) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor uuid:=safeer.company_actor();
BEGIN
 IF NOT safeer.company_has(cid,'company.profile.manage') THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM safeer.trips t JOIN safeer.bookings b ON (b.company_id,b.trip_id)=(t.company_id,t.id)
 WHERE b.company_id=cid AND b.id=bid FOR NO KEY UPDATE OF t;
 UPDATE safeer.passenger_payment_choices f SET status=CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
   reviewed_by=actor,reviewed_at=clock_timestamp() FROM safeer.bookings b
 WHERE (b.company_id,b.id)=(f.company_id,f.booking_id) AND b.status IN ('held','expired')
   AND f.company_id=cid AND f.booking_id=bid AND f.status='submitted';
 IF NOT FOUND THEN RETURN false; END IF;
 INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id)
 VALUES(gen_random_uuid(),cid,actor,CASE WHEN p_approve THEN 'bankak.approved' ELSE 'bankak.rejected' END,bid);
 RETURN true;
END $$;

CREATE FUNCTION safeer.staff_bankak_reference(cid uuid,bid uuid) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE f record;
BEGIN
 IF NOT safeer.company_has(cid,'company.ticketing.operate') THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM safeer.trips t JOIN safeer.bookings b ON (b.company_id,b.trip_id)=(t.company_id,t.id)
 WHERE b.company_id=cid AND b.id=bid FOR NO KEY UPDATE OF t;
 SELECT * INTO f FROM safeer.staff_payment_choice(cid,bid,false);
 IF NOT FOUND OR f.status NOT IN ('submitted','approved') THEN RETURN NULL; END IF;
 IF f.review_required AND f.status<>'approved' THEN RAISE EXCEPTION 'BANKAK_REVIEW_REQUIRED' USING ERRCODE='P0001'; END IF;
 RETURN f.reference;
END $$;

CREATE FUNCTION safeer.bankak_review_policy(cid uuid,p_required boolean DEFAULT NULL) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF p_required IS NOT NULL THEN
  IF NOT safeer.company_can(cid,'company.profile.manage') THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
  UPDATE safeer.company_payment_settings SET bankak_review=p_required WHERE company_id=cid;
 ELSIF NOT (safeer.company_has(cid,'company.profile.manage') OR safeer.company_has(cid,'company.ticketing.operate')) THEN
  RETURN false;
 END IF;
 RETURN coalesce((SELECT bankak_review FROM safeer.company_payment_settings WHERE company_id=cid),false);
END $$;

REVOKE ALL ON FUNCTION safeer.public_payment_choice(text,text),safeer.public_payment_submit(text,text,text,text,text,bytea),
 safeer.staff_payment_choice(uuid,uuid,boolean),safeer.staff_payment_review(uuid,uuid,boolean),safeer.staff_bankak_reference(uuid,uuid),
 safeer.bankak_review_policy(uuid,boolean) FROM PUBLIC;

CREATE INDEX company_audit_platform_time ON safeer.company_audit(occurred_at DESC,id DESC);
CREATE FUNCTION safeer.platform_audit_history()
RETURNS TABLE(id uuid,"actorId" uuid,"actorName" text,action text,"targetId" uuid,"occurredAt" timestamptz,"companyNameEn" text,"companyNameAr" text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT safeer.company_super() THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 RETURN QUERY WITH recent AS (
  (SELECT a.id,a.actor_id,a.action,a.target_id,a.occurred_at,NULL::uuid AS company_id FROM safeer.identity_audit a ORDER BY a.occurred_at DESC,a.id DESC LIMIT 100)
  UNION ALL
  (SELECT a.id,a.actor_id,a.action,a.target_id,a.occurred_at,a.company_id FROM safeer.company_audit a ORDER BY a.occurred_at DESC,a.id DESC LIMIT 100)
 ) SELECT a.id,a.actor_id,u.display_name::text,a.action::text,a.target_id,a.occurred_at,c.name_en::text,c.name_ar::text
 FROM recent a LEFT JOIN safeer.users u ON u.id=a.actor_id
 LEFT JOIN safeer.companies c ON c.id=a.company_id ORDER BY a.occurred_at DESC,a.id DESC LIMIT 100;
END $$;
REVOKE ALL ON FUNCTION safeer.platform_audit_history() FROM PUBLIC;
