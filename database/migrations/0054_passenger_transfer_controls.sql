CREATE TABLE safeer.passenger_transfer_destinations (
 company_id uuid NOT NULL REFERENCES safeer.companies(id),
 revision integer NOT NULL,
 cash boolean NOT NULL,
 bank text, holder text, account text, qr text,
 PRIMARY KEY(company_id,revision),
 CHECK (cash OR bank IS NOT NULL),
 CHECK ((bank IS NULL)=(holder IS NULL) AND (bank IS NULL)=(account IS NULL)),
 CHECK (qr IS NULL OR (bank IS NOT NULL AND length(qr)<=170000))
);
CREATE TABLE safeer.passenger_transfer_reviewers (
 company_id uuid NOT NULL, member_id uuid NOT NULL,
 PRIMARY KEY(company_id,member_id),
 FOREIGN KEY(company_id,member_id) REFERENCES safeer.company_users(company_id,id)
);
CREATE TABLE safeer.passenger_transfer_owners (
 company_id uuid PRIMARY KEY REFERENCES safeer.companies(id),
 user_id uuid NOT NULL REFERENCES safeer.users(id)
);
ALTER TABLE safeer.passenger_transfer_destinations ENABLE ROW LEVEL SECURITY;
ALTER TABLE safeer.passenger_transfer_reviewers ENABLE ROW LEVEL SECURITY;
ALTER TABLE safeer.passenger_transfer_owners ENABLE ROW LEVEL SECURITY;
INSERT INTO safeer.passenger_transfer_owners
 SELECT DISTINCT ON (company_id) company_id,actor_id FROM safeer.company_audit
 WHERE action='company.created' AND target_id=company_id ORDER BY company_id,occurred_at,id;
CREATE FUNCTION safeer.passenger_transfer_capture_owner() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF safeer.company_actor() IS NOT NULL THEN
  INSERT INTO safeer.passenger_transfer_owners VALUES(NEW.id,safeer.company_actor());
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER passenger_transfer_capture_owner AFTER INSERT ON safeer.companies FOR EACH ROW
 EXECUTE FUNCTION safeer.passenger_transfer_capture_owner();
ALTER TABLE safeer.passenger_payment_choices ADD COLUMN destination_revision integer,
 ADD COLUMN rejection_reason varchar(300),
 ADD COLUMN submission_id uuid NOT NULL DEFAULT gen_random_uuid(),
 ADD FOREIGN KEY(company_id,destination_revision) REFERENCES safeer.passenger_transfer_destinations(company_id,revision);

CREATE FUNCTION safeer.passenger_transfer_owner(cid uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM safeer.passenger_transfer_owners o JOIN safeer.company_users m
  ON m.company_id=o.company_id AND m.user_id=o.user_id
  WHERE o.company_id=cid AND m.active AND o.user_id=safeer.company_actor())
$$;

CREATE FUNCTION safeer.passenger_transfer_can_review(cid uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM safeer.companies c WHERE c.id=cid AND c.status='approved')
 AND (safeer.passenger_transfer_owner(cid) OR EXISTS(
  SELECT 1 FROM safeer.passenger_transfer_reviewers r JOIN safeer.company_users m ON (m.company_id,m.id)=(r.company_id,r.member_id)
  WHERE r.company_id=cid AND m.active AND m.user_id=safeer.company_actor()))
$$;

CREATE FUNCTION safeer.passenger_transfer_owner_member(cid uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT m.id FROM safeer.passenger_transfer_owners o JOIN safeer.company_users m ON m.company_id=o.company_id AND m.user_id=o.user_id
 WHERE o.company_id=cid AND (safeer.company_super() OR safeer.passenger_transfer_owner(cid))
$$;
CREATE FUNCTION safeer.passenger_transfer_assign_owner(cid uuid,mid uuid,expected uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE target uuid;
BEGIN
 IF NOT safeer.company_super() THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM safeer.companies WHERE id=cid AND status IN ('pending','approved') FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 IF safeer.passenger_transfer_owner_member(cid) IS DISTINCT FROM expected THEN RAISE EXCEPTION 'STALE_VERSION'; END IF;
 SELECT m.user_id INTO target FROM safeer.company_users m JOIN safeer.users u ON u.id=m.user_id
 WHERE m.company_id=cid AND m.id=mid AND m.active AND u.active FOR SHARE OF m,u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 IF mid=expected THEN RETURN; END IF;
 INSERT INTO safeer.passenger_transfer_owners AS o VALUES(cid,target)
 ON CONFLICT(company_id) DO UPDATE SET user_id=excluded.user_id;
 INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id)
 VALUES(gen_random_uuid(),cid,safeer.company_actor(),'transfer.owner_assigned',mid);
END $$;
CREATE FUNCTION safeer.passenger_transfer_settings(cid uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE d safeer.passenger_transfer_destinations;
BEGIN
 IF NOT safeer.passenger_transfer_owner(cid) THEN RETURN NULL; END IF;
 SELECT * INTO d FROM safeer.passenger_transfer_destinations WHERE company_id=cid ORDER BY revision DESC LIMIT 1;
 RETURN jsonb_build_object('revision',coalesce(d.revision,0),'cash',coalesce(d.cash,true),'bank',d.bank,'holder',d.holder,
  'account',d.account,'hasQr',d.qr IS NOT NULL,'reviewers',coalesce((SELECT jsonb_agg(member_id) FROM safeer.passenger_transfer_reviewers WHERE company_id=cid),'[]'));
END $$;

ALTER TABLE safeer.notification_events DROP CONSTRAINT notification_events_code_check;
ALTER TABLE safeer.notification_events ADD CONSTRAINT notification_events_code_check CHECK(code IN ('company.registered','company.status','marketplace.changed','trip.canceled','journey.incident','cash.difference','luggage.exception','contract.issued','contract.accepted','invoice.issued','invoice.paid','payment.proof','shipment.exception','booking.refunded','transfer.destination_published'));
CREATE OR REPLACE FUNCTION safeer.notification_visible(n safeer.notification_events) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF safeer.company_actor() IS NULL OR n.created_at<statement_timestamp()-interval '90 days' THEN RETURN false; END IF;
 IF n.code='transfer.destination_published' THEN RETURN safeer.passenger_transfer_owner(n.company_id); END IF;
 IF safeer.company_super() THEN RETURN true; END IF;
 -- D82/D87: contracts and invoices reach the company's profile managers (company_can: approved companies only).
 IF n.code IN ('contract.issued','contract.accepted','invoice.issued','invoice.paid') THEN RETURN safeer.company_can(n.company_id,'company.profile.manage'); END IF;
 IF NOT EXISTS(SELECT 1 FROM safeer.companies WHERE id=n.company_id AND status='approved') THEN RETURN false; END IF;
 CASE n.code
 WHEN 'trip.canceled' THEN RETURN safeer.company_can(n.company_id,'company.trips.read') OR safeer.journey_allowed(n.company_id,n.source_id);
 WHEN 'journey.incident' THEN RETURN safeer.company_can(n.company_id,'company.journeys.manage');
 WHEN 'cash.difference' THEN RETURN EXISTS(SELECT 1 FROM safeer.cash_sessions s WHERE s.company_id=n.company_id AND s.id=n.source_id AND safeer.company_can(n.company_id,'company.finance.read',s.branch_id,s.station_id));
 WHEN 'luggage.exception' THEN RETURN safeer.company_can(n.company_id,'company.luggage.resolve');
 -- D98: finance readers of the session's station check transfers and see refunds.
 WHEN 'payment.proof' THEN RETURN EXISTS(SELECT 1 FROM safeer.payments p JOIN safeer.cash_sessions s ON s.company_id=p.company_id AND s.id=p.session_id WHERE p.company_id=n.company_id AND p.id=n.source_id AND safeer.company_can(n.company_id,'company.finance.read',s.branch_id,s.station_id));
 WHEN 'booking.refunded' THEN RETURN EXISTS(SELECT 1 FROM safeer.refunds r JOIN safeer.cash_sessions s ON s.company_id=r.company_id AND s.id=r.session_id WHERE r.company_id=n.company_id AND r.id=n.source_id AND safeer.company_can(n.company_id,'company.finance.read',s.branch_id,s.station_id));
 WHEN 'shipment.exception' THEN RETURN safeer.company_can(n.company_id,'company.shipments.resolve');
 ELSE RETURN false;
 END CASE;
END $$;

CREATE FUNCTION safeer.passenger_transfer_publish(cid uuid,v integer,cash boolean,bank text,holder text,account text,qr text,keep_qr boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE d safeer.passenger_transfer_destinations;
BEGIN
 PERFORM 1 FROM safeer.companies WHERE id=cid AND status IN ('pending','approved') FOR NO KEY UPDATE;
 IF NOT FOUND OR NOT safeer.passenger_transfer_owner(cid) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 SELECT * INTO d FROM safeer.passenger_transfer_destinations WHERE company_id=cid ORDER BY revision DESC LIMIT 1;
 IF coalesce(d.revision,0)<>v THEN RAISE EXCEPTION 'STALE_VERSION'; END IF;
 IF NOT cash AND NOT EXISTS(SELECT 1 FROM safeer.company_payment_settings WHERE company_id=cid AND bank_transfer)
 THEN RAISE EXCEPTION 'METHOD_DISABLED'; END IF;
 IF keep_qr AND bank IS NOT NULL AND d.qr IS NOT NULL AND (d.bank,d.holder,d.account) IS DISTINCT FROM (bank,holder,account) THEN
  RAISE EXCEPTION 'REPLACE_TRANSFER_QR';
 END IF;
 INSERT INTO safeer.passenger_transfer_destinations VALUES(cid,v+1,cash,bank,holder,account,
  CASE WHEN keep_qr AND bank IS NOT NULL THEN d.qr ELSE qr END);
 INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id)
 VALUES(gen_random_uuid(),cid,safeer.company_actor(),'transfer.destination_published',cid);
 INSERT INTO safeer.notification_events(company_id,code,source_id,revision)
 VALUES(cid,'transfer.destination_published',cid,v+1);
 RETURN safeer.passenger_transfer_settings(cid);
END $$;

CREATE FUNCTION safeer.passenger_transfer_delegate(cid uuid,mid uuid,enabled boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM 1 FROM safeer.companies WHERE id=cid AND status IN ('pending','approved') FOR NO KEY UPDATE;
 IF NOT FOUND OR NOT safeer.passenger_transfer_owner(cid) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 IF enabled THEN
  IF NOT EXISTS(SELECT 1 FROM safeer.company_users m JOIN safeer.users u ON u.id=m.user_id WHERE m.company_id=cid AND m.id=mid AND m.active AND u.active)
  THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
  INSERT INTO safeer.passenger_transfer_reviewers VALUES(cid,mid) ON CONFLICT DO NOTHING;
 ELSE
  DELETE FROM safeer.passenger_transfer_reviewers WHERE company_id=cid AND member_id=mid;
 END IF;
 IF FOUND THEN
  INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id)
  VALUES(gen_random_uuid(),cid,safeer.company_actor(),CASE WHEN enabled THEN 'transfer.reviewer_granted' ELSE 'transfer.reviewer_revoked' END,mid);
 END IF;
 RETURN safeer.passenger_transfer_settings(cid);
END $$;

CREATE OR REPLACE FUNCTION safeer.public_payment_choice(p_code text,p_access text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('bankak',coalesce(s.bank_transfer,false) AND d.bank IS NOT NULL,
  'cash',coalesce(d.cash,true),'status',f.status,'rejectionReason',f.rejection_reason,
  'destination',CASE WHEN d.bank IS NOT NULL THEN jsonb_build_object('revision',d.revision,'bank',d.bank,'holder',d.holder,'account',d.account,'qr',d.qr) END)
 || CASE WHEN b.status='confirmed' AND f.status IN ('cash','approved') THEN jsonb_build_object('receipt',(
  SELECT r.receipt_number FROM safeer.payments p JOIN safeer.receipts r ON (r.company_id,r.payment_id)=(p.company_id,p.id)
  WHERE p.company_id=b.company_id AND p.booking_id=b.id)) ELSE '{}'::jsonb END
 FROM safeer.bookings b LEFT JOIN safeer.company_payment_settings s ON s.company_id=b.company_id
 LEFT JOIN safeer.passenger_payment_choices f ON (f.company_id,f.booking_id)=(b.company_id,b.id)
 LEFT JOIN LATERAL (SELECT * FROM safeer.passenger_transfer_destinations WHERE company_id=b.company_id ORDER BY revision DESC LIMIT 1) d ON true
 WHERE b.reference=p_code AND b.access_hash=p_access
$$;

CREATE FUNCTION safeer.passenger_transfer_review(cid uuid,bid uuid,p_submission uuid,p_approve boolean,p_reason text,p_key text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor uuid:=safeer.company_actor(); b safeer.bookings; f safeer.passenger_payment_choices;
BEGIN
 PERFORM 1 FROM safeer.companies WHERE id=cid FOR SHARE;
 IF NOT safeer.passenger_transfer_can_review(cid) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 SELECT * INTO b FROM safeer.bookings WHERE company_id=cid AND id=bid;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM safeer.trips WHERE company_id=cid AND id=b.trip_id FOR NO KEY UPDATE;
 SELECT * INTO b FROM safeer.bookings WHERE company_id=cid AND id=bid;
 SELECT * INTO f FROM safeer.passenger_payment_choices WHERE company_id=cid AND booking_id=bid FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 IF f.submission_id<>p_submission THEN RAISE EXCEPTION 'STALE_VERSION'; END IF;
 IF (p_approve AND f.status='approved') OR (NOT p_approve AND f.status='rejected' AND f.rejection_reason=p_reason) THEN RETURN true; END IF;
 IF f.status<>'submitted' THEN RAISE EXCEPTION 'PROOF_ALREADY_SUBMITTED'; END IF;
 IF p_approve AND (b.status<>'held' OR b.expires_at<=clock_timestamp()) THEN RAISE EXCEPTION 'HOLD_CLOSED'; END IF;
 IF NOT p_approve AND (p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 300) THEN RAISE EXCEPTION 'Invalid reason' USING ERRCODE='23514'; END IF;
 UPDATE safeer.passenger_payment_choices SET status=CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
  rejection_reason=p_reason,reviewed_at=clock_timestamp(),reviewed_by=actor WHERE company_id=cid AND booking_id=bid;
 IF p_approve THEN
  PERFORM safeer.counter_pay(cid,bid,actor,'bank_transfer',f.reference,p_key,p_key,NULL);
 END IF;
 INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id)
 VALUES(gen_random_uuid(),cid,actor,CASE WHEN p_approve THEN 'bankak.approved' ELSE 'bankak.rejected' END,bid);
 RETURN true;
END $$;

CREATE FUNCTION safeer.passenger_transfer_queue(cid uuid,p_after uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT safeer.passenger_transfer_can_review(cid) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 RETURN (SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY id),'[]') FROM (
 SELECT b.id,b.reference,b.currency,b.amount_minor AS "amountMinor",f.reference AS "transferReference",
  f.submission_id AS "submission",b.status='held' AND b.expires_at>statement_timestamp() AS "canApprove",
  d.bank,d.holder,d.account,f.destination_revision IS DISTINCT FROM
   (SELECT max(revision) FROM safeer.passenger_transfer_destinations WHERE company_id=cid) AS "destinationChanged"
 FROM safeer.passenger_payment_choices f JOIN safeer.bookings b ON (b.company_id,b.id)=(f.company_id,f.booking_id)
 LEFT JOIN safeer.passenger_transfer_destinations d ON (d.company_id,d.revision)=(f.company_id,f.destination_revision)
 WHERE f.company_id=cid AND f.status='submitted' AND (p_after IS NULL OR b.id>p_after) ORDER BY b.id LIMIT 50) q);
END $$;

REVOKE ALL ON FUNCTION safeer.passenger_transfer_capture_owner(),safeer.passenger_transfer_owner(uuid),safeer.passenger_transfer_can_review(uuid),
 safeer.passenger_transfer_settings(uuid),safeer.passenger_transfer_publish(uuid,integer,boolean,text,text,text,text,boolean),
 safeer.passenger_transfer_delegate(uuid,uuid,boolean),safeer.passenger_transfer_queue(uuid,uuid),
 safeer.passenger_transfer_review(uuid,uuid,uuid,boolean,text,text),safeer.passenger_transfer_owner_member(uuid),safeer.passenger_transfer_assign_owner(uuid,uuid,uuid) FROM PUBLIC;

CREATE FUNCTION safeer.public_payment_submit(p_code text,p_access text,p_method text,p_reference text,p_type text,p_data bytea,p_revision integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE b safeer.bookings%ROWTYPE; f safeer.passenger_payment_choices%ROWTYPE; d safeer.passenger_transfer_destinations;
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
 SELECT * INTO d FROM safeer.passenger_transfer_destinations WHERE company_id=b.company_id ORDER BY revision DESC LIMIT 1;
 IF p_method='cash' AND d.cash IS FALSE THEN RAISE EXCEPTION 'METHOD_DISABLED'; END IF;
 IF p_method='bank_transfer' THEN
  IF d.bank IS NULL OR NOT EXISTS(SELECT 1 FROM safeer.company_payment_settings WHERE company_id=b.company_id AND bank_transfer) THEN
   RAISE EXCEPTION 'METHOD_DISABLED';
  END IF;
  IF p_revision IS DISTINCT FROM d.revision THEN RAISE EXCEPTION 'STALE_VERSION'; END IF;
 END IF;
 INSERT INTO safeer.passenger_payment_choices(company_id,booking_id,method,reference,content_type,data,status,destination_revision)
 VALUES(b.company_id,b.id,p_method,p_reference,p_type,p_data,CASE p_method WHEN 'cash' THEN 'cash' ELSE 'submitted' END,CASE WHEN p_method='bank_transfer' THEN d.revision END)
 ON CONFLICT(company_id,booking_id) DO UPDATE SET method=excluded.method,reference=excluded.reference,
    content_type=excluded.content_type,data=excluded.data,status=excluded.status,submitted_at=clock_timestamp(),reviewed_by=NULL,reviewed_at=NULL,submission_id=gen_random_uuid(),destination_revision=excluded.destination_revision,rejection_reason=NULL;
 RETURN true;
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'TRANSFER_REFERENCE_IN_USE' USING ERRCODE='P0001';
END $$;

CREATE OR REPLACE FUNCTION safeer.staff_payment_choice(cid uuid,bid uuid,p_bytes boolean)
RETURNS TABLE(method text,reference text,status text,review_required boolean,content_type text,data bytea)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF p_bytes AND NOT safeer.passenger_transfer_can_review(cid) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 IF NOT (safeer.passenger_transfer_can_review(cid) OR safeer.company_has(cid,'company.bookings.read') OR safeer.company_has(cid,'company.ticketing.operate')) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT f.method,f.reference,f.status,(f.destination_revision IS NOT NULL OR coalesce(s.bankak_review,false)),f.content_type,CASE WHEN p_bytes THEN f.data END
 FROM safeer.passenger_payment_choices f LEFT JOIN safeer.company_payment_settings s ON s.company_id=f.company_id
 WHERE f.company_id=cid AND f.booking_id=bid;
END $$;


CREATE FUNCTION safeer.passenger_transfer_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE f safeer.passenger_payment_choices; d safeer.passenger_transfer_destinations;
BEGIN
 IF NEW.method NOT IN ('cash','bank_transfer','mobile_wallet') THEN RETURN NEW; END IF;
 SELECT * INTO f FROM safeer.passenger_payment_choices WHERE company_id=NEW.company_id AND booking_id=NEW.booking_id FOR UPDATE;
 IF f.destination_revision IS NOT NULL AND f.status IN ('submitted','approved') AND
  (NEW.method<>'bank_transfer' OR f.status<>'approved' OR NEW.method_reference IS DISTINCT FROM f.reference)
 THEN RAISE EXCEPTION 'BANKAK_REVIEW_REQUIRED'; END IF;
 IF NEW.method='cash' AND EXISTS(SELECT 1 FROM safeer.booking_events WHERE company_id=NEW.company_id AND booking_id=NEW.booking_id
  AND event='held' AND actor_kind='passenger') THEN
  SELECT * INTO d FROM safeer.passenger_transfer_destinations WHERE company_id=NEW.company_id ORDER BY revision DESC LIMIT 1;
  IF d.cash IS FALSE THEN RAISE EXCEPTION 'METHOD_DISABLED'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER passenger_transfer_guard BEFORE INSERT ON safeer.payments FOR EACH ROW EXECUTE FUNCTION safeer.passenger_transfer_guard();
REVOKE ALL ON FUNCTION safeer.public_payment_submit(text,text,text,text,text,bytea,integer),safeer.passenger_transfer_guard() FROM PUBLIC;
