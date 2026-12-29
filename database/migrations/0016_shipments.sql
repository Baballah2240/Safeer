-- Section 16: company parcel shipments. Passenger luggage remains a separate workflow.
INSERT INTO safeer.permissions(code,module) VALUES
 ('company.shipments.read','company'),('company.shipments.manage','company'),
 ('company.shipments.drive','company'),('company.shipments.refund','company');
ALTER TABLE safeer.companies ADD COLUMN business_type varchar(12) NOT NULL DEFAULT 'passenger'
 CHECK(business_type IN ('passenger','shipping'));

-- Shipping-only tenants cannot exercise passenger-operation grants, including platform/support bypasses.
CREATE OR REPLACE FUNCTION safeer.company_can(cid uuid,perm text,bid uuid DEFAULT NULL,sid uuid DEFAULT NULL) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT (safeer.company_super() AND NOT EXISTS(SELECT 1 FROM safeer.companies co WHERE co.id=cid AND co.business_type='shipping' AND
   (perm LIKE 'company.routes.%' OR perm LIKE 'company.fleet.%' OR perm LIKE 'company.drivers.%' OR perm LIKE 'company.trips.%' OR perm LIKE 'company.bookings.%' OR perm LIKE 'company.luggage.%' OR perm IN ('company.driver.operate','company.journeys.manage','company.payments.late')))) OR (
 EXISTS(SELECT 1 FROM safeer.companies co WHERE co.id=cid AND co.status='approved' AND
   (co.business_type='passenger' OR NOT (perm LIKE 'company.routes.%' OR perm LIKE 'company.fleet.%' OR perm LIKE 'company.drivers.%' OR perm LIKE 'company.trips.%' OR perm LIKE 'company.bookings.%' OR perm LIKE 'company.luggage.%' OR perm IN ('company.driver.operate','company.journeys.manage','company.payments.late'))) AND (
  EXISTS(SELECT 1 FROM safeer.company_users m JOIN safeer.company_user_roles a ON (a.company_id,a.member_id)=(m.company_id,m.id)
   JOIN safeer.company_roles r ON (r.company_id,r.id)=(a.company_id,a.role_id)
   JOIN safeer.company_role_permissions p ON (p.company_id,p.role_id)=(r.company_id,r.id)
   WHERE m.company_id=cid AND m.user_id=safeer.company_actor() AND m.active AND r.active AND p.permission_code=perm
   AND (a.branch_id IS NULL OR EXISTS(SELECT 1 FROM safeer.branches b WHERE b.company_id=cid AND b.id=a.branch_id AND b.active))
   AND (a.station_id IS NULL OR EXISTS(SELECT 1 FROM safeer.stations s WHERE s.company_id=cid AND s.id=a.station_id AND s.active))
   AND (a.scope='company' OR (a.scope='branch' AND a.branch_id=bid) OR (a.scope='station' AND a.station_id=sid AND a.branch_id=bid)
    OR (a.scope='station' AND perm='company.resources.read' AND sid IS NULL AND a.branch_id=bid)))
  OR EXISTS(SELECT 1 FROM safeer.support_access_grants g JOIN safeer.support_access_grant_permissions p ON (p.company_id,p.grant_id)=(g.company_id,g.id)
   JOIN safeer.platform_user_roles a ON a.user_id=g.support_user_id JOIN safeer.roles r ON r.id=a.role_id
   WHERE g.company_id=cid AND g.support_user_id=safeer.company_actor() AND g.revoked_at IS NULL AND g.expires_at>clock_timestamp()
    AND r.code='platform_support_administrator' AND r.active AND p.permission_code=perm)))
$$;

-- Only global templates are updated. Existing company role copies are unchanged.
INSERT INTO safeer.role_permissions(role_id,permission_code)
 SELECT r.id,p.code FROM safeer.roles r CROSS JOIN safeer.permissions p
 WHERE r.code='company_administrator' AND p.code IN ('company.shipments.read','company.shipments.manage','company.shipments.drive','company.shipments.refund')
 ON CONFLICT DO NOTHING;
INSERT INTO safeer.role_permissions(role_id,permission_code)
 SELECT r.id,p.code FROM safeer.roles r CROSS JOIN safeer.permissions p
 WHERE r.code IN ('branch_manager','station_manager') AND p.code IN ('company.shipments.read','company.shipments.manage','company.shipments.drive','company.shipments.refund')
 ON CONFLICT DO NOTHING;
INSERT INTO safeer.role_permissions(role_id,permission_code)
 SELECT r.id,'company.shipments.read' FROM safeer.roles r WHERE r.code='ticketing_employee' ON CONFLICT DO NOTHING;
INSERT INTO safeer.roles(id,code,display_name,scope,builtin) VALUES(gen_random_uuid(),'shipment_driver','Shipment driver','company',true) ON CONFLICT(code) DO NOTHING;
INSERT INTO safeer.role_permissions(role_id,permission_code)
 SELECT r.id,p.code FROM safeer.roles r CROSS JOIN safeer.permissions p
 WHERE r.code='shipment_driver' AND p.code IN ('company.shipments.read','company.shipments.drive') ON CONFLICT DO NOTHING;
UPDATE safeer.roles SET version=version+1 WHERE code IN ('company_administrator','branch_manager','station_manager','ticketing_employee','shipment_driver');

CREATE TABLE safeer.company_shipment_settings(
 company_id uuid PRIMARY KEY REFERENCES safeer.companies(id),enabled boolean NOT NULL DEFAULT false,
 price_minor integer CHECK(price_minor BETWEEN 1 AND 100000000),currency varchar(3) CHECK(currency ~ '^[A-Z]{3}$'),
 version integer NOT NULL DEFAULT 1 CHECK(version>0),updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((enabled AND price_minor IS NOT NULL AND currency IS NOT NULL) OR (NOT enabled AND price_minor IS NULL AND currency IS NULL))
);

CREATE TABLE safeer.shipments(
 id uuid PRIMARY KEY,company_id uuid NOT NULL REFERENCES safeer.companies(id),
 reference varchar(16) NOT NULL,access_hash char(64) NOT NULL,request_hash char(64) NOT NULL,
 origin_station_id uuid NOT NULL,destination_station_id uuid NOT NULL,
 delivery_method varchar(12) NOT NULL CHECK(delivery_method IN ('pickup','doorstep','staff')),
 sender_name varchar(100) NOT NULL,sender_mobile varchar(16) NOT NULL,
 receiver_name varchar(100) NOT NULL,receiver_mobile varchar(16) NOT NULL,delivery_address varchar(300),
 item_count smallint NOT NULL CHECK(item_count BETWEEN 1 AND 20),
 description varchar(300) NOT NULL CHECK(length(btrim(description)) BETWEEN 1 AND 300),weight_grams integer NOT NULL CHECK(weight_grams BETWEEN 1 AND 500000),
 price_per_item_minor integer NOT NULL CHECK(price_per_item_minor>0),amount_minor integer NOT NULL CHECK(amount_minor>0),currency varchar(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 status varchar(18) NOT NULL DEFAULT 'requested' CHECK(status IN ('requested','accepted','in_transit','at_destination','out_for_delivery','delivered','cancelled')),
 driver_user_id uuid REFERENCES safeer.users(id),created_at timestamptz NOT NULL DEFAULT clock_timestamp(),accepted_at timestamptz,
 transport_started_at timestamptz,delivered_at timestamptz,cancelled_at timestamptz,version integer NOT NULL DEFAULT 1 CHECK(version>0),
 UNIQUE(company_id,id),UNIQUE(company_id,reference),UNIQUE(access_hash),UNIQUE(company_id,request_hash),
 CHECK(amount_minor=price_per_item_minor*item_count),
 CHECK((delivery_method='doorstep')=(delivery_address IS NOT NULL)),
 CHECK((status='requested' AND accepted_at IS NULL) OR status<>'requested'),
 CHECK((transport_started_at IS NULL)=(status IN ('requested','accepted','cancelled'))),
 CHECK((delivered_at IS NOT NULL)=(status='delivered')),
 CHECK((cancelled_at IS NOT NULL)=(status='cancelled')),
 FOREIGN KEY(company_id,origin_station_id) REFERENCES safeer.stations(company_id,id),
 FOREIGN KEY(company_id,destination_station_id) REFERENCES safeer.stations(company_id,id),
 FOREIGN KEY(company_id,driver_user_id) REFERENCES safeer.company_users(company_id,user_id)
);
CREATE INDEX shipments_recent ON safeer.shipments(company_id,created_at DESC,id);
CREATE INDEX shipments_dispatch ON safeer.shipments(company_id,status,origin_station_id,destination_station_id);
CREATE INDEX shipments_driver ON safeer.shipments(company_id,driver_user_id,status) WHERE driver_user_id IS NOT NULL;

CREATE TABLE safeer.shipment_events(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),company_id uuid NOT NULL,shipment_id uuid NOT NULL,
 event varchar(24) NOT NULL CHECK(event IN ('requested','accepted','assigned','in_transit','at_destination','out_for_delivery','delivered','cancelled','refunded','erased')),
 actor_id uuid REFERENCES safeer.users(id),station_id uuid,reason varchar(300),created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(company_id,shipment_id) REFERENCES safeer.shipments(company_id,id),
 FOREIGN KEY(company_id,station_id) REFERENCES safeer.stations(company_id,id)
);
CREATE INDEX shipment_events_history ON safeer.shipment_events(company_id,shipment_id,created_at,id);

CREATE TABLE safeer.shipment_payments(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),company_id uuid NOT NULL,shipment_id uuid NOT NULL,session_id uuid NOT NULL,
 method varchar(14) NOT NULL CHECK(method IN ('cash','bank_transfer','mobile_wallet')),method_reference varchar(100),
 amount_minor integer NOT NULL CHECK(amount_minor>0),currency varchar(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 taken_by uuid NOT NULL REFERENCES safeer.users(id),created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 key_hash char(64) NOT NULL,request_hash char(64) NOT NULL,
 CHECK(method='cash' OR method_reference IS NOT NULL),UNIQUE(company_id,id),UNIQUE(company_id,shipment_id),UNIQUE(company_id,key_hash),
 FOREIGN KEY(company_id,shipment_id) REFERENCES safeer.shipments(company_id,id),
 FOREIGN KEY(company_id,session_id) REFERENCES safeer.cash_sessions(company_id,id)
);
CREATE INDEX shipment_payments_session ON safeer.shipment_payments(company_id,session_id);

CREATE TABLE safeer.shipment_receipts(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),company_id uuid NOT NULL,payment_id uuid NOT NULL,
 receipt_number varchar(16) NOT NULL,issued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(company_id,payment_id),UNIQUE(company_id,receipt_number),
 FOREIGN KEY(company_id,payment_id) REFERENCES safeer.shipment_payments(company_id,id)
);

CREATE TABLE safeer.shipment_refunds(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),company_id uuid NOT NULL,shipment_id uuid NOT NULL,payment_id uuid NOT NULL,session_id uuid NOT NULL,
 refund_number varchar(16) NOT NULL,method varchar(14) NOT NULL CHECK(method IN ('cash','bank_transfer','mobile_wallet')),
 method_reference varchar(100),amount_minor integer NOT NULL CHECK(amount_minor>0),currency varchar(3) NOT NULL,
 refunded_by uuid NOT NULL REFERENCES safeer.users(id),created_at timestamptz NOT NULL DEFAULT clock_timestamp(),reason varchar(300) NOT NULL,
 key_hash char(64) NOT NULL,request_hash char(64) NOT NULL,
 CHECK(method='cash' OR method_reference IS NOT NULL),UNIQUE(company_id,payment_id),UNIQUE(company_id,refund_number),UNIQUE(company_id,key_hash),
 FOREIGN KEY(company_id,shipment_id) REFERENCES safeer.shipments(company_id,id),
 FOREIGN KEY(company_id,payment_id) REFERENCES safeer.shipment_payments(company_id,id),
 FOREIGN KEY(company_id,session_id) REFERENCES safeer.cash_sessions(company_id,id)
);
CREATE INDEX shipment_refunds_session ON safeer.shipment_refunds(company_id,session_id);

DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['company_shipment_settings','shipments','shipment_events','shipment_payments','shipment_receipts','shipment_refunds'] LOOP
  EXECUTE format('ALTER TABLE safeer.%I ENABLE ROW LEVEL SECURITY',t);
  EXECUTE format('REVOKE ALL ON safeer.%I FROM PUBLIC',t);
 END LOOP;
END $$;

ALTER TABLE safeer.document_sequences DROP CONSTRAINT document_sequences_document_type_check;
ALTER TABLE safeer.document_sequences ADD CONSTRAINT document_sequences_document_type_check CHECK(document_type IN ('ticket','receipt','refund','luggage','tag','ship_receipt','ship_refund'));

CREATE FUNCTION safeer.shipment_public_options() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('companies',coalesce(jsonb_agg(jsonb_build_object('id',x.id,'slug',x.slug,'nameEn',x.name_en,'nameAr',x.name_ar,'priceMinor',x.price_minor,'currency',x.currency,'stations',x.stations) ORDER BY x.name_en,x.id),'[]'::jsonb))
 FROM (SELECT c.id,c.slug,c.name_en,c.name_ar,s.price_minor,s.currency,
   (SELECT coalesce(jsonb_agg(jsonb_build_object('id',st.id,'nameEn',st.name_en,'nameAr',st.name_ar,'cityId',st.city_id) ORDER BY st.name_en,st.id),'[]'::jsonb)
   FROM safeer.stations st
   WHERE st.company_id=c.id AND st.active) AS stations
  FROM safeer.companies c JOIN safeer.company_shipment_settings s ON s.company_id=c.id
  WHERE c.status='approved' AND c.business_type='shipping' AND s.enabled) x
$$;

REVOKE ALL ON FUNCTION safeer.shipment_public_options() FROM PUBLIC;

CREATE FUNCTION safeer.shipment_public_row(cid uuid,sid uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('reference',s.reference,'status',s.status,'deliveryMethod',s.delivery_method,
  'originStation',o.name_en,'originStationAr',o.name_ar,'destinationStation',d.name_en,'destinationStationAr',d.name_ar,
  'itemCount',s.item_count,'priceMinor',s.price_per_item_minor,'amountMinor',s.amount_minor,'currency',s.currency,
  'createdAt',s.created_at,'acceptedAt',s.accepted_at,'transportStartedAt',s.transport_started_at,'deliveredAt',s.delivered_at,
  'events',coalesce((SELECT jsonb_agg(jsonb_build_object('event',e.event,'at',e.created_at) ORDER BY e.created_at,e.id) FROM safeer.shipment_events e WHERE e.company_id=cid AND e.shipment_id=sid),'[]'::jsonb))
 FROM safeer.shipments s JOIN safeer.stations o ON (o.company_id,o.id)=(s.company_id,s.origin_station_id)
 JOIN safeer.stations d ON (d.company_id,d.id)=(s.company_id,s.destination_station_id) WHERE s.company_id=cid AND s.id=sid
$$;
CREATE FUNCTION safeer.shipment_staff_row(cid uuid,sid uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT safeer.shipment_public_row(cid,sid)||jsonb_build_object('id',s.id,'senderName',s.sender_name,'senderMobile',s.sender_mobile,
  'receiverName',s.receiver_name,'receiverMobile',s.receiver_mobile,'deliveryAddress',s.delivery_address,
  'description',s.description,'weightGrams',s.weight_grams,'version',s.version,'driverUserId',s.driver_user_id,
  'payment',(SELECT jsonb_build_object('method',p.method,'amountMinor',p.amount_minor,'currency',p.currency,'receiptNumber',r.receipt_number,'at',p.created_at)
   FROM safeer.shipment_payments p JOIN safeer.shipment_receipts r ON (r.company_id,r.payment_id)=(p.company_id,p.id) WHERE p.company_id=cid AND p.shipment_id=sid),
  'refund',(SELECT jsonb_build_object('number',f.refund_number,'amountMinor',f.amount_minor,'currency',f.currency,'reason',f.reason,'at',f.created_at) FROM safeer.shipment_refunds f WHERE f.company_id=cid AND f.shipment_id=sid))
 FROM safeer.shipments s WHERE s.company_id=cid AND s.id=sid
$$;

CREATE FUNCTION safeer.shipment_settings(cid uuid) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE x safeer.company_shipment_settings%ROWTYPE;
BEGIN
 IF NOT safeer.company_can(cid,'company.shipments.read') THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 SELECT * INTO x FROM safeer.company_shipment_settings WHERE company_id=cid;
 RETURN jsonb_build_object('enabled',coalesce(x.enabled,false),'priceMinor',x.price_minor,'currency',x.currency,'version',coalesce(x.version,0),
  'canManage',safeer.company_can(cid,'company.shipments.manage'));
END $$;

CREATE FUNCTION safeer.shipment_public_create(cid uuid,origin uuid,destination uuid,method text,sender text,sender_phone text,receiver text,receiver_phone text,address text,items integer,description text,weight integer,ref text,access char(64),request char(64)) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE co safeer.companies%ROWTYPE; cfg safeer.company_shipment_settings%ROWTYPE; s safeer.shipments%ROWTYPE; result jsonb;
BEGIN
 IF method NOT IN ('pickup','doorstep','staff') OR items NOT BETWEEN 1 AND 20 OR length(btrim(sender)) NOT BETWEEN 2 AND 100 OR length(btrim(receiver)) NOT BETWEEN 2 AND 100 OR sender_phone !~ '^\+[1-9][0-9]{7,14}$' OR receiver_phone !~ '^\+[1-9][0-9]{7,14}$' OR length(btrim(description)) NOT BETWEEN 1 AND 300 OR weight NOT BETWEEN 1 AND 500000 OR (method='doorstep' AND length(btrim(address)) NOT BETWEEN 5 AND 300) OR (method<>'doorstep' AND address IS NOT NULL) OR ref !~ '^SH-[2-9A-HJ-NP-Z]{8}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='P0001'; END IF;
 SELECT * INTO s FROM safeer.shipments WHERE company_id=cid AND request_hash=request;
 IF FOUND THEN RETURN jsonb_build_object('id',s.id,'reference',s.reference,'status',s.status,'priceMinor',s.price_per_item_minor,'amountMinor',s.amount_minor,'currency',s.currency); END IF;
 SELECT * INTO co FROM safeer.companies WHERE id=cid AND status='approved';
 SELECT * INTO cfg FROM safeer.company_shipment_settings WHERE company_id=cid AND enabled;
 IF co.id IS NULL OR co.business_type<>'shipping' OR cfg.company_id IS NULL OR origin=destination OR NOT EXISTS(SELECT 1 FROM safeer.stations WHERE company_id=cid AND id=origin AND active) OR NOT EXISTS(SELECT 1 FROM safeer.stations WHERE company_id=cid AND id=destination AND active) THEN RAISE EXCEPTION 'SHIPMENT_UNAVAILABLE' USING ERRCODE='P0001'; END IF;
 INSERT INTO safeer.shipments(id,company_id,reference,access_hash,request_hash,origin_station_id,destination_station_id,delivery_method,sender_name,sender_mobile,receiver_name,receiver_mobile,delivery_address,item_count,description,weight_grams,price_per_item_minor,amount_minor,currency)
 VALUES(gen_random_uuid(),cid,ref,access,request,origin,destination,method,btrim(sender),sender_phone,btrim(receiver),receiver_phone,address,items,btrim(description),weight,cfg.price_minor,cfg.price_minor*items,cfg.currency) RETURNING * INTO s;
 INSERT INTO safeer.shipment_events(company_id,shipment_id,event) VALUES(cid,s.id,'requested');
 result:=jsonb_build_object('id',s.id,'reference',s.reference,'status',s.status,'priceMinor',s.price_per_item_minor,'amountMinor',s.amount_minor,'currency',s.currency);
 RETURN result;
END $$;

CREATE FUNCTION safeer.shipment_public_read(ref text,access char(64)) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s safeer.shipments%ROWTYPE;
BEGIN
 SELECT * INTO s FROM safeer.shipments WHERE reference=ref AND access_hash=access;
 IF NOT FOUND THEN RETURN NULL; END IF;
 RETURN safeer.shipment_public_row(s.company_id,s.id);
END $$;

CREATE FUNCTION safeer.shipment_public_cancel(ref text,access char(64)) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s safeer.shipments%ROWTYPE;
BEGIN
 SELECT * INTO s FROM safeer.shipments WHERE reference=ref AND access_hash=access FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF s.status='cancelled' THEN RETURN safeer.shipment_public_row(s.company_id,s.id); END IF;
 IF s.status<>'requested' OR s.transport_started_at IS NOT NULL THEN RAISE EXCEPTION 'SHIPMENT_CANNOT_CANCEL' USING ERRCODE='P0001'; END IF;
 UPDATE safeer.shipments SET status='cancelled',cancelled_at=clock_timestamp(),version=version+1 WHERE company_id=s.company_id AND id=s.id RETURNING * INTO s;
 INSERT INTO safeer.shipment_events(company_id,shipment_id,event) VALUES(s.company_id,s.id,'cancelled');
 RETURN safeer.shipment_public_row(s.company_id,s.id);
END $$;

CREATE FUNCTION safeer.shipment_staff_list(cid uuid,q text) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF NOT safeer.company_can(cid,'company.shipments.read') THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 IF q IS NOT NULL AND q !~ '^SH-[2-9A-HJ-NP-Z]{8}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='P0001'; END IF;
 SELECT jsonb_build_object('items',coalesce(jsonb_agg(safeer.shipment_staff_row(cid,x.id) ORDER BY x.created_at DESC,x.id),'[]'::jsonb),
  'canManage',safeer.company_can(cid,'company.shipments.manage'),'canRefund',safeer.company_can(cid,'company.shipments.refund')) INTO result
 FROM (SELECT s.* FROM safeer.shipments s JOIN safeer.stations st ON (st.company_id,st.id)=(s.company_id,s.origin_station_id)
  WHERE s.company_id=cid AND (q IS NULL OR s.reference=q) AND safeer.company_can(cid,'company.shipments.read',st.branch_id,st.id)
  ORDER BY s.created_at DESC,s.id LIMIT 200) x;
 RETURN result;
END $$;

CREATE FUNCTION safeer.shipment_staff_detail(cid uuid,sid uuid) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s safeer.shipments%ROWTYPE; st safeer.stations%ROWTYPE;
BEGIN
 IF NOT safeer.company_can(cid,'company.shipments.read') THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 SELECT * INTO s FROM safeer.shipments WHERE company_id=cid AND id=sid;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO st FROM safeer.stations WHERE company_id=cid AND id=s.origin_station_id;
 IF NOT safeer.company_can(cid,'company.shipments.read',st.branch_id,st.id) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 RETURN safeer.shipment_staff_row(cid,sid)||jsonb_build_object('canManage',safeer.company_can(cid,'company.shipments.manage',st.branch_id,st.id),
  'canRefund',safeer.company_can(cid,'company.shipments.refund',st.branch_id,st.id));
END $$;

CREATE FUNCTION safeer.shipment_settings_save(cid uuid,actor uuid,p_enabled boolean,p_price integer,p_currency text,p_version integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE x safeer.company_shipment_settings%ROWTYPE;
BEGIN
 IF actor IS DISTINCT FROM safeer.company_actor() OR NOT safeer.company_can(cid,'company.shipments.manage') OR p_version IS NULL OR p_version<0 OR (p_enabled AND (p_price IS NULL OR p_price<1 OR p_currency !~ '^[A-Z]{3}$')) OR (NOT p_enabled AND (p_price IS NOT NULL OR p_currency IS NOT NULL)) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='P0001'; END IF;
 INSERT INTO safeer.company_shipment_settings(company_id,enabled,price_minor,currency,version)
 VALUES(cid,p_enabled,p_price,p_currency,1) ON CONFLICT(company_id) DO UPDATE SET enabled=EXCLUDED.enabled,price_minor=EXCLUDED.price_minor,currency=EXCLUDED.currency,version=safeer.company_shipment_settings.version+1,updated_at=clock_timestamp()
 WHERE safeer.company_shipment_settings.version=p_version RETURNING * INTO x;
 IF NOT FOUND THEN RAISE EXCEPTION 'STALE_VERSION' USING ERRCODE='P0001'; END IF;
 INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id) VALUES(gen_random_uuid(),cid,actor,'shipment.settings_changed',cid);
 RETURN jsonb_build_object('enabled',x.enabled,'priceMinor',x.price_minor,'currency',x.currency,'version',x.version,'canManage',true);
END $$;

CREATE FUNCTION safeer.shipment_accept(cid uuid,sid uuid,method text,method_reference text,p_key char(64),p_request char(64)) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor uuid:=safeer.company_actor(); s safeer.shipments%ROWTYPE; sess safeer.cash_sessions%ROWTYPE; cfg safeer.company_payment_settings%ROWTYPE; pay safeer.shipment_payments%ROWTYPE; pid uuid:=gen_random_uuid(); receipt text; st safeer.stations%ROWTYPE;
BEGIN
 IF NOT safeer.company_can(cid,'company.shipments.manage') OR NOT safeer.company_has(cid,'company.ticketing.operate') THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 SELECT * INTO pay FROM safeer.shipment_payments WHERE company_id=cid AND key_hash=p_key;
 IF FOUND THEN IF pay.request_hash<>p_request OR pay.shipment_id<>sid THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT' USING ERRCODE='P0001'; END IF; RETURN safeer.shipment_staff_row(cid,sid); END IF;
 SELECT * INTO s FROM safeer.shipments WHERE company_id=cid AND id=sid FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO st FROM safeer.stations WHERE company_id=cid AND id=s.origin_station_id;
 IF NOT safeer.company_can(cid,'company.shipments.manage',st.branch_id,st.id) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 IF s.status<>'requested' THEN RAISE EXCEPTION 'SHIPMENT_STATE' USING ERRCODE='P0001'; END IF;
 SELECT * INTO sess FROM safeer.cash_sessions WHERE company_id=cid AND opened_by=actor AND closed_at IS NULL;
 IF NOT FOUND OR sess.station_id<>s.origin_station_id THEN RAISE EXCEPTION 'NO_OPEN_SESSION' USING ERRCODE='P0001'; END IF;
 IF NOT safeer.company_can(cid,'company.ticketing.operate',sess.branch_id,sess.station_id) OR sess.currency<>s.currency THEN RAISE EXCEPTION 'CURRENCY_MISMATCH' USING ERRCODE='P0001'; END IF;
 SELECT * INTO cfg FROM safeer.company_payment_settings WHERE company_id=cid;
 IF method NOT IN ('cash','bank_transfer','mobile_wallet') OR (method='bank_transfer' AND NOT coalesce(cfg.bank_transfer,false)) OR (method='mobile_wallet' AND NOT coalesce(cfg.mobile_wallet,false)) THEN RAISE EXCEPTION 'METHOD_DISABLED' USING ERRCODE='P0001'; END IF;
 IF (method='cash' AND method_reference IS NOT NULL) OR (method<>'cash' AND (method_reference IS NULL OR length(btrim(method_reference)) NOT BETWEEN 1 AND 100)) THEN RAISE EXCEPTION 'REFERENCE_REQUIRED' USING ERRCODE='P0001'; END IF;
 PERFORM 1 FROM safeer.cash_sessions WHERE company_id=cid AND id=sess.id AND closed_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'NO_OPEN_SESSION' USING ERRCODE='P0001'; END IF;
 INSERT INTO safeer.shipment_payments(id,company_id,shipment_id,session_id,method,method_reference,amount_minor,currency,taken_by,key_hash,request_hash)
 VALUES(pid,cid,sid,sess.id,method,method_reference,s.amount_minor,s.currency,actor,p_key,p_request);
 receipt:=safeer.next_document(cid,'ship_receipt','SHP');
 INSERT INTO safeer.shipment_receipts(company_id,payment_id,receipt_number) VALUES(cid,pid,receipt);
 UPDATE safeer.shipments SET status='accepted',accepted_at=clock_timestamp(),version=version+1 WHERE company_id=cid AND id=sid RETURNING * INTO s;
 INSERT INTO safeer.shipment_events(company_id,shipment_id,event,actor_id,station_id) VALUES(cid,sid,'accepted',actor,sess.station_id);
 INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id,branch_id,station_id) VALUES(gen_random_uuid(),cid,actor,'shipment.accepted',sid,sess.branch_id,sess.station_id);
 RETURN safeer.shipment_staff_row(cid,sid);
END $$;

CREATE FUNCTION safeer.shipment_counter_create(cid uuid,origin uuid,destination uuid,method text,sender text,sender_phone text,receiver text,receiver_phone text,address text,items integer,description text,weight integer,pay_method text,pay_reference text,counter_key char(64),payment_key char(64),access char(64),request char(64),ref text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor uuid:=safeer.company_actor(); cfg safeer.company_shipment_settings%ROWTYPE; s safeer.shipments%ROWTYPE; receipt jsonb;
BEGIN
 SELECT * INTO s FROM safeer.shipments WHERE company_id=cid AND request_hash=request;
 IF FOUND THEN
  IF s.access_hash<>access THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT' USING ERRCODE='P0001'; END IF;
  RETURN safeer.shipment_staff_row(cid,s.id);
 END IF;
 SELECT * INTO cfg FROM safeer.company_shipment_settings WHERE company_id=cid AND enabled;
 IF NOT EXISTS(SELECT 1 FROM safeer.companies WHERE id=cid AND status='approved' AND business_type='shipping') THEN RAISE EXCEPTION 'SHIPMENT_UNAVAILABLE' USING ERRCODE='P0001'; END IF;
 IF cfg.company_id IS NULL OR origin=destination OR NOT EXISTS(SELECT 1 FROM safeer.stations WHERE company_id=cid AND id=origin AND active) OR NOT EXISTS(SELECT 1 FROM safeer.stations WHERE company_id=cid AND id=destination AND active) THEN RAISE EXCEPTION 'SHIPMENT_UNAVAILABLE' USING ERRCODE='P0001'; END IF;
 INSERT INTO safeer.shipments(id,company_id,reference,access_hash,request_hash,origin_station_id,destination_station_id,delivery_method,sender_name,sender_mobile,receiver_name,receiver_mobile,delivery_address,item_count,description,weight_grams,price_per_item_minor,amount_minor,currency)
 VALUES(gen_random_uuid(),cid,ref,access,request,origin,destination,method,btrim(sender),sender_phone,btrim(receiver),receiver_phone,address,items,btrim(description),weight,cfg.price_minor,cfg.price_minor*items,cfg.currency) RETURNING * INTO s;
 INSERT INTO safeer.shipment_events(company_id,shipment_id,event,actor_id,station_id) VALUES(cid,s.id,'requested',actor,origin);
 receipt:=safeer.shipment_accept(cid,s.id,pay_method,pay_reference,payment_key,request);
 RETURN receipt;
END $$;

CREATE FUNCTION safeer.shipment_move(cid uuid,sid uuid,next_status text,why text,proof text,p_version integer,as_driver boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s safeer.shipments%ROWTYPE; actor uuid:=safeer.company_actor(); origin safeer.stations%ROWTYPE; dest safeer.stations%ROWTYPE; expected text;
BEGIN
 SELECT * INTO s FROM safeer.shipments WHERE company_id=cid AND id=sid FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO origin FROM safeer.stations WHERE company_id=cid AND id=s.origin_station_id;
 SELECT * INTO dest FROM safeer.stations WHERE company_id=cid AND id=s.destination_station_id;
 IF as_driver THEN
  IF s.driver_user_id IS DISTINCT FROM actor OR NOT EXISTS(SELECT 1 FROM safeer.company_users m JOIN safeer.company_user_roles a ON (a.company_id,a.member_id)=(m.company_id,m.id) JOIN safeer.company_role_permissions p ON (p.company_id,p.role_id)=(a.company_id,a.role_id) JOIN safeer.company_roles r ON (r.company_id,r.id)=(a.company_id,a.role_id) WHERE m.company_id=cid AND m.user_id=actor AND m.active AND a.scope='company' AND r.active AND p.permission_code='company.shipments.drive') THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 ELSE
  IF NOT safeer.company_can(cid,'company.shipments.manage',origin.branch_id,origin.id) AND NOT safeer.company_can(cid,'company.shipments.manage',dest.branch_id,dest.id) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 END IF;
 IF s.version<>p_version THEN RAISE EXCEPTION 'STALE_VERSION' USING ERRCODE='P0001'; END IF;
 IF (s.status='accepted' AND next_status='in_transit' AND s.driver_user_id IS NOT NULL)
 OR (s.status='in_transit' AND next_status='at_destination')
 OR (s.status='at_destination' AND ((next_status='out_for_delivery' AND s.delivery_method='doorstep') OR (next_status='delivered' AND s.delivery_method IN ('pickup','staff'))))
 OR (s.status='out_for_delivery' AND next_status='delivered' AND s.delivery_method='doorstep') THEN NULL;
 ELSE RAISE EXCEPTION 'SHIPMENT_STATE' USING ERRCODE='P0001'; END IF;
 IF next_status='delivered' AND (proof IS NULL OR proof<>s.receiver_mobile) THEN RAISE EXCEPTION 'SHIPMENT_RECIPIENT_NOT_VERIFIED' USING ERRCODE='P0001'; END IF;
 UPDATE safeer.shipments SET status=next_status,transport_started_at=CASE WHEN next_status='in_transit' THEN clock_timestamp() ELSE transport_started_at END,
  delivered_at=CASE WHEN next_status='delivered' THEN clock_timestamp() ELSE delivered_at END,version=version+1 WHERE company_id=cid AND id=sid RETURNING * INTO s;
 INSERT INTO safeer.shipment_events(company_id,shipment_id,event,actor_id,station_id,reason) VALUES(cid,sid,next_status,actor,CASE WHEN next_status IN ('at_destination','delivered') THEN dest.id ELSE origin.id END,why);
 INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id,branch_id,station_id)
 VALUES(gen_random_uuid(),cid,actor,'shipment.'||next_status,sid,CASE WHEN next_status IN ('at_destination','delivered') THEN dest.branch_id ELSE origin.branch_id END,CASE WHEN next_status IN ('at_destination','delivered') THEN dest.id ELSE origin.id END);
 RETURN safeer.shipment_staff_row(cid,sid);
END $$;

CREATE FUNCTION safeer.shipment_transition(cid uuid,sid uuid,next_status text,why text,proof text,p_version integer) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT safeer.shipment_move(cid,sid,next_status,why,proof,p_version,false)
$$;
CREATE FUNCTION safeer.shipment_driver_transition(sid uuid,next_status text,why text,proof text,p_version integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE cid uuid;
BEGIN SELECT company_id INTO cid FROM safeer.shipments WHERE id=sid; IF cid IS NULL THEN RETURN NULL; END IF; RETURN safeer.shipment_move(cid,sid,next_status,why,proof,p_version,true); END $$;

CREATE FUNCTION safeer.shipment_driver_row(cid uuid,sid uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT safeer.shipment_public_row(cid,sid)||jsonb_build_object('id',s.id,'receiverName',s.receiver_name,'receiverMobile',s.receiver_mobile,
  'deliveryAddress',s.delivery_address,'description',s.description,'weightGrams',s.weight_grams,'version',s.version)
 FROM safeer.shipments s WHERE s.company_id=cid AND s.id=sid
$$;
CREATE FUNCTION safeer.shipment_driver_list() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor uuid:=safeer.company_actor(); result jsonb;
BEGIN
 SELECT jsonb_build_object('items',coalesce(jsonb_agg(safeer.shipment_driver_row(s.company_id,s.id) ORDER BY s.created_at,s.id),'[]'::jsonb)) INTO result
 FROM safeer.shipments s WHERE s.driver_user_id=actor AND s.status IN ('accepted','in_transit','at_destination','out_for_delivery')
 AND EXISTS(SELECT 1 FROM safeer.company_users m JOIN safeer.company_user_roles a ON (a.company_id,a.member_id)=(m.company_id,m.id) JOIN safeer.company_role_permissions p ON (p.company_id,p.role_id)=(a.company_id,a.role_id) JOIN safeer.company_roles r ON (r.company_id,r.id)=(a.company_id,a.role_id) WHERE m.company_id=s.company_id AND m.user_id=actor AND m.active AND a.scope='company' AND r.active AND p.permission_code='company.shipments.drive');
 RETURN result;
END $$;

CREATE FUNCTION safeer.shipment_refund(cid uuid,sid uuid,method_reference text,p_key char(64),p_request char(64),why text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor uuid:=safeer.company_actor(); s safeer.shipments%ROWTYPE; origin safeer.stations%ROWTYPE; sess safeer.cash_sessions%ROWTYPE; p safeer.shipment_payments%ROWTYPE; f safeer.shipment_refunds%ROWTYPE; doc text;
BEGIN
 IF NOT safeer.company_can(cid,'company.shipments.refund') OR NOT safeer.company_has(cid,'company.ticketing.operate') THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 SELECT * INTO f FROM safeer.shipment_refunds WHERE company_id=cid AND key_hash=p_key;
 IF FOUND THEN IF f.request_hash<>p_request OR f.shipment_id<>sid THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT' USING ERRCODE='P0001'; END IF; RETURN safeer.shipment_staff_row(cid,sid); END IF;
 SELECT * INTO s FROM safeer.shipments WHERE company_id=cid AND id=sid FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO origin FROM safeer.stations WHERE company_id=cid AND id=s.origin_station_id;
 IF NOT safeer.company_can(cid,'company.shipments.refund',origin.branch_id,origin.id) OR s.status<>'accepted' OR s.transport_started_at IS NOT NULL OR length(btrim(why)) NOT BETWEEN 1 AND 300 THEN RAISE EXCEPTION 'SHIPMENT_REFUND_CLOSED' USING ERRCODE='P0001'; END IF;
 SELECT * INTO p FROM safeer.shipment_payments WHERE company_id=cid AND shipment_id=sid;
 SELECT * INTO sess FROM safeer.cash_sessions WHERE company_id=cid AND opened_by=actor AND closed_at IS NULL;
 IF p.id IS NULL THEN RAISE EXCEPTION 'NOT_PAID' USING ERRCODE='P0001'; END IF;
 IF NOT FOUND OR sess.station_id<>s.origin_station_id OR sess.currency<>p.currency THEN RAISE EXCEPTION 'NO_OPEN_SESSION' USING ERRCODE='P0001'; END IF;
 IF NOT safeer.company_can(cid,'company.ticketing.operate',sess.branch_id,sess.station_id) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 IF (p.method='cash' AND method_reference IS NOT NULL) OR (p.method<>'cash' AND (method_reference IS NULL OR length(btrim(method_reference)) NOT BETWEEN 1 AND 100)) THEN RAISE EXCEPTION 'REFERENCE_REQUIRED' USING ERRCODE='P0001'; END IF;
 PERFORM 1 FROM safeer.cash_sessions WHERE company_id=cid AND id=sess.id AND closed_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'NO_OPEN_SESSION' USING ERRCODE='P0001'; END IF;
 doc:=safeer.next_document(cid,'ship_refund','SHR');
 INSERT INTO safeer.shipment_refunds(company_id,shipment_id,payment_id,session_id,refund_number,method,method_reference,amount_minor,currency,refunded_by,reason,key_hash,request_hash)
 VALUES(cid,sid,p.id,sess.id,doc,p.method,CASE WHEN p.method='cash' THEN NULL ELSE method_reference END,p.amount_minor,p.currency,actor,btrim(why),p_key,p_request);
 UPDATE safeer.shipments SET status='cancelled',cancelled_at=clock_timestamp(),version=version+1 WHERE company_id=cid AND id=sid RETURNING * INTO s;
 INSERT INTO safeer.shipment_events(company_id,shipment_id,event,actor_id,station_id,reason) VALUES(cid,sid,'refunded',actor,sess.station_id,btrim(why));
 INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id,branch_id,station_id) VALUES(gen_random_uuid(),cid,actor,'shipment.refunded',sid,sess.branch_id,sess.station_id);
 RETURN safeer.shipment_staff_row(cid,sid);
END $$;

ALTER TABLE safeer.shipments ADD COLUMN details_erased_at timestamptz;
ALTER TABLE safeer.shipments ALTER COLUMN sender_name DROP NOT NULL,ALTER COLUMN sender_mobile DROP NOT NULL,ALTER COLUMN receiver_name DROP NOT NULL,ALTER COLUMN receiver_mobile DROP NOT NULL,ALTER COLUMN description DROP NOT NULL;
ALTER TABLE safeer.shipment_refunds ALTER COLUMN reason DROP NOT NULL;
ALTER TABLE safeer.shipments ADD CONSTRAINT shipments_erasure_check CHECK((details_erased_at IS NULL AND sender_name IS NOT NULL AND sender_mobile IS NOT NULL AND receiver_name IS NOT NULL AND receiver_mobile IS NOT NULL AND description IS NOT NULL) OR (details_erased_at IS NOT NULL AND sender_name IS NULL AND sender_mobile IS NULL AND receiver_name IS NULL AND receiver_mobile IS NULL AND description IS NULL AND delivery_address IS NULL));

CREATE FUNCTION safeer.erase_due_shipments() RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s record; n integer:=0;
BEGIN
 FOR s IN SELECT company_id,id FROM safeer.shipments WHERE details_erased_at IS NULL AND ((status='delivered' AND delivered_at<=clock_timestamp()-interval '90 days') OR (status='cancelled' AND cancelled_at<=clock_timestamp()-interval '90 days')) ORDER BY created_at LIMIT 500 FOR UPDATE SKIP LOCKED LOOP
  UPDATE safeer.shipments SET sender_name=NULL,sender_mobile=NULL,receiver_name=NULL,receiver_mobile=NULL,delivery_address=NULL,description=NULL,details_erased_at=clock_timestamp() WHERE company_id=s.company_id AND id=s.id;
  UPDATE safeer.shipment_events SET reason=NULL WHERE company_id=s.company_id AND shipment_id=s.id;
  UPDATE safeer.shipment_refunds SET reason=NULL WHERE company_id=s.company_id AND shipment_id=s.id;
  INSERT INTO safeer.shipment_events(company_id,shipment_id,event) VALUES(s.company_id,s.id,'erased'); n:=n+1;
 END LOOP;
 RETURN n;
END $$;


CREATE FUNCTION safeer.shipment_assign(cid uuid,sid uuid,driver uuid,p_version integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s safeer.shipments%ROWTYPE; st safeer.stations%ROWTYPE; actor uuid:=safeer.company_actor();
BEGIN
 SELECT * INTO s FROM safeer.shipments WHERE company_id=cid AND id=sid FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO st FROM safeer.stations WHERE company_id=cid AND id=s.origin_station_id;
 IF NOT safeer.company_can(cid,'company.shipments.manage',st.branch_id,st.id) OR s.status<>'accepted' OR s.version<>p_version THEN RAISE EXCEPTION 'SHIPMENT_STATE' USING ERRCODE='P0001'; END IF;
 IF NOT EXISTS(SELECT 1 FROM safeer.company_users m JOIN safeer.company_user_roles a ON (a.company_id,a.member_id)=(m.company_id,m.id) JOIN safeer.company_role_permissions p ON (p.company_id,p.role_id)=(a.company_id,a.role_id) JOIN safeer.company_roles r ON (r.company_id,r.id)=(a.company_id,a.role_id) WHERE m.company_id=cid AND m.user_id=driver AND m.active AND a.scope='company' AND r.active AND p.permission_code='company.shipments.drive') THEN RAISE EXCEPTION 'SHIPMENT_DRIVER_REQUIRED' USING ERRCODE='P0001'; END IF;
 UPDATE safeer.shipments SET driver_user_id=driver,version=version+1 WHERE company_id=cid AND id=sid RETURNING * INTO s;
 INSERT INTO safeer.shipment_events(company_id,shipment_id,event,actor_id,station_id) VALUES(cid,sid,'assigned',actor,st.id);
 INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id,branch_id,station_id) VALUES(gen_random_uuid(),cid,actor,'shipment.assigned',sid,st.branch_id,st.id);
 RETURN safeer.shipment_staff_row(cid,sid);
END $$;

REVOKE ALL ON FUNCTION safeer.shipment_public_row(uuid,uuid),safeer.shipment_staff_row(uuid,uuid),safeer.shipment_settings(uuid),safeer.shipment_settings_save(uuid,uuid,boolean,integer,text,integer),safeer.shipment_public_create(uuid,uuid,uuid,text,text,text,text,text,text,integer,text,integer,text,char,char),safeer.shipment_public_read(text,char),safeer.shipment_public_cancel(text,char),safeer.shipment_staff_list(uuid,text),safeer.shipment_staff_detail(uuid,uuid),safeer.shipment_accept(uuid,uuid,text,text,char,char),safeer.shipment_counter_create(uuid,uuid,uuid,text,text,text,text,text,text,integer,text,integer,text,text,char,char,char,char,text),safeer.shipment_assign(uuid,uuid,uuid,integer),safeer.shipment_move(uuid,uuid,text,text,text,integer,boolean),safeer.shipment_transition(uuid,uuid,text,text,text,integer),safeer.shipment_driver_transition(uuid,text,text,text,integer),safeer.shipment_driver_row(uuid,uuid),safeer.shipment_driver_list(),safeer.shipment_refund(uuid,uuid,text,char,char,text),safeer.erase_due_shipments() FROM PUBLIC;

-- Shipment money stays in the same station sessions and finance views as other station collections.
CREATE OR REPLACE FUNCTION safeer.session_totals(cid uuid,sid uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object(
  'cashIn',coalesce((SELECT sum(amount_minor) FROM safeer.payments WHERE company_id=cid AND session_id=sid AND method='cash'),0)+coalesce((SELECT sum(amount_minor) FROM safeer.shipment_payments WHERE company_id=cid AND session_id=sid AND method='cash'),0),
  'cashOut',coalesce((SELECT sum(amount_minor) FROM safeer.refunds WHERE company_id=cid AND session_id=sid AND method='cash'),0)+coalesce((SELECT sum(amount_minor) FROM safeer.shipment_refunds WHERE company_id=cid AND session_id=sid AND method='cash'),0),
  'otherIn',coalesce((SELECT sum(amount_minor) FROM safeer.payments WHERE company_id=cid AND session_id=sid AND method<>'cash'),0)+coalesce((SELECT sum(amount_minor) FROM safeer.shipment_payments WHERE company_id=cid AND session_id=sid AND method<>'cash'),0),
  'otherOut',coalesce((SELECT sum(amount_minor) FROM safeer.refunds WHERE company_id=cid AND session_id=sid AND method<>'cash'),0)+coalesce((SELECT sum(amount_minor) FROM safeer.shipment_refunds WHERE company_id=cid AND session_id=sid AND method<>'cash'),0),
  'payments',(SELECT count(*) FROM safeer.payments WHERE company_id=cid AND session_id=sid)+(SELECT count(*) FROM safeer.shipment_payments WHERE company_id=cid AND session_id=sid),
  'refunds',(SELECT count(*) FROM safeer.refunds WHERE company_id=cid AND session_id=sid)+(SELECT count(*) FROM safeer.shipment_refunds WHERE company_id=cid AND session_id=sid))
$$;

CREATE OR REPLACE FUNCTION safeer.finance_movements(cid uuid,starts timestamptz,ends timestamptz,cutoff timestamptz,station uuid,employee uuid,method text)
RETURNS TABLE(id uuid,kind text,at timestamptz,amount bigint,currency text,document text,employee_id uuid,employee_name text,station_id uuid,station_en text,station_ar text,trip_id uuid,route_en text,route_ar text,payment_method text,tickets integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 WITH permitted_stations AS MATERIALIZED (
  SELECT s.id FROM safeer.stations s WHERE s.company_id=cid AND (station IS NULL OR s.id=station) AND safeer.company_can(cid,'company.finance.read',s.branch_id,s.id)
 ), movements AS (
  SELECT p.id,'payment'::text AS kind,p.created_at AS at,p.amount_minor::bigint AS amount,p.currency::text,r.receipt_number::text AS document,p.session_id,p.taken_by AS employee_id,p.method::text AS payment_method,p.booking_id,NULL::uuid AS shipment_id,(SELECT count(*)::integer FROM safeer.tickets k WHERE k.company_id=cid AND k.booking_id=p.booking_id) AS tickets FROM safeer.payments p JOIN safeer.receipts r ON (r.company_id,r.payment_id)=(p.company_id,p.id) WHERE p.company_id=cid
  UNION ALL SELECT f.id,'refund',f.created_at,f.amount_minor::bigint,f.currency::text,f.refund_number::text,f.session_id,f.refunded_by,f.method::text,f.booking_id,NULL::uuid,(SELECT count(*)::integer FROM safeer.tickets k WHERE k.company_id=cid AND k.booking_id=f.booking_id) FROM safeer.refunds f WHERE f.company_id=cid
  UNION ALL SELECT p.id,'payment',p.created_at,p.amount_minor::bigint,p.currency::text,r.receipt_number::text,p.session_id,p.taken_by,p.method::text,NULL::uuid,p.shipment_id,0 FROM safeer.shipment_payments p JOIN safeer.shipment_receipts r ON (r.company_id,r.payment_id)=(p.company_id,p.id) WHERE p.company_id=cid
  UNION ALL SELECT f.id,'refund',f.created_at,f.amount_minor::bigint,f.currency::text,f.refund_number::text,f.session_id,f.refunded_by,f.method::text,NULL::uuid,f.shipment_id,0 FROM safeer.shipment_refunds f WHERE f.company_id=cid
 )
 SELECT m.id,m.kind,m.at,m.amount,m.currency,m.document,m.employee_id,u.display_name::text,s.station_id,st.name_en::text,st.name_ar::text,b.trip_id,
  coalesce(t.route_name_en,'Item shipment')::text,coalesce(t.route_name_ar,'شحنة بضائع')::text,m.payment_method,m.tickets
 FROM movements m JOIN safeer.cash_sessions s ON s.company_id=cid AND s.id=m.session_id JOIN permitted_stations permitted ON permitted.id=s.station_id
 JOIN safeer.stations st ON (st.company_id,st.id)=(s.company_id,s.station_id) JOIN safeer.users u ON u.id=m.employee_id
 LEFT JOIN safeer.bookings b ON b.company_id=cid AND b.id=m.booking_id LEFT JOIN safeer.trips t ON (t.company_id,t.id)=(b.company_id,b.trip_id)
 WHERE m.at>=starts AND m.at<ends AND m.at<=cutoff AND (station IS NULL OR s.station_id=station) AND (employee IS NULL OR m.employee_id=employee) AND (method IS NULL OR m.payment_method=method)
$$;

CREATE OR REPLACE FUNCTION safeer.finance_report(cid uuid,first_day date,last_day date,station uuid,employee uuid,method text,p_page integer,p_session_page integer,p_cutoff timestamptz,exporting boolean)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE tz text; starts timestamptz; ends timestamptz; cutoff timestamptz:=coalesce(p_cutoff,clock_timestamp()); result jsonb;
BEGIN
 IF NOT safeer.company_has(cid,'company.finance.read') THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 IF first_day IS NULL OR last_day IS NULL OR last_day<first_day OR last_day-first_day>30 OR p_page IS NULL OR p_page<0 OR p_page>1000000 OR p_session_page IS NULL OR p_session_page<0 OR p_session_page>1000000 OR cutoff>clock_timestamp() OR (method IS NOT NULL AND method NOT IN ('cash','bank_transfer','mobile_wallet')) THEN RAISE EXCEPTION 'INVALID_REPORT' USING ERRCODE='P0001'; END IF;
 SELECT timezone INTO tz FROM safeer.company_settings WHERE company_id=cid;
 IF tz IS NULL THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 starts:=first_day::timestamp AT TIME ZONE tz;ends:=(last_day+1)::timestamp AT TIME ZONE tz;
 WITH permitted_stations AS MATERIALIZED (
  SELECT st.id FROM safeer.stations st WHERE st.company_id=cid AND (station IS NULL OR st.id=station) AND safeer.company_can(cid,'company.finance.read',st.branch_id,st.id)
 ), m AS MATERIALIZED (SELECT * FROM safeer.finance_movements(cid,starts,ends,cutoff,station,employee,method)),
 totals AS (SELECT currency,coalesce(sum(amount) FILTER(WHERE kind='payment'),0)::text AS sales,coalesce(sum(amount) FILTER(WHERE kind='refund'),0)::text AS refunds,sum(CASE WHEN kind='payment' THEN amount ELSE -amount END)::text AS net,coalesce(sum(tickets) FILTER(WHERE kind='payment'),0)::integer AS sold,coalesce(sum(tickets) FILTER(WHERE kind='refund'),0)::integer AS returned FROM m GROUP BY currency),
 daily AS (SELECT currency,(at AT TIME ZONE tz)::date AS day,sum(CASE WHEN kind='payment' THEN amount ELSE -amount END)::text AS net FROM m GROUP BY currency,(at AT TIME ZONE tz)),
 methods AS (SELECT currency,payment_method AS method,sum(amount) FILTER(WHERE kind='payment') AS sales,sum(amount) FILTER(WHERE kind='refund') AS refunds FROM m GROUP BY currency,payment_method),
 breakdown AS (
  SELECT 'employee'::text AS category,employee_id AS id,employee_name AS name_en,employee_name AS name_ar,currency,sum(CASE WHEN kind='payment' THEN amount ELSE -amount END)::text AS net,count(*)::integer AS movements FROM m GROUP BY employee_id,employee_name,currency
  UNION ALL SELECT 'station',station_id,station_en,station_ar,currency,sum(CASE WHEN kind='payment' THEN amount ELSE -amount END)::text,count(*)::integer FROM m GROUP BY station_id,station_en,station_ar,currency
  UNION ALL SELECT 'trip',trip_id,route_en,route_ar,currency,sum(CASE WHEN kind='payment' THEN amount ELSE -amount END)::text,count(*)::integer FROM m GROUP BY trip_id,route_en,route_ar,currency
 ), eligible_sessions AS MATERIALIZED (
  SELECT s.*,st.name_en AS station_en,st.name_ar AS station_ar,u.display_name AS operator,c.name AS counter_name FROM safeer.cash_sessions s JOIN safeer.stations st ON (st.company_id,st.id)=(s.company_id,s.station_id) JOIN safeer.users u ON u.id=s.opened_by JOIN safeer.station_counters c ON (c.company_id,c.id)=(s.company_id,s.counter_id) JOIN permitted_stations permitted ON permitted.id=s.station_id
  WHERE s.company_id=cid AND s.opened_at<ends AND s.opened_at<=cutoff AND (s.closed_at IS NULL OR s.closed_at>=starts) AND (station IS NULL OR s.station_id=station) AND (employee IS NULL OR s.opened_by=employee)
 ), paged AS (SELECT * FROM m ORDER BY at DESC,id DESC,kind LIMIT CASE WHEN exporting THEN 10001 ELSE 75 END OFFSET CASE WHEN exporting THEN 0 ELSE p_page*75 END),
 sessions AS MATERIALIZED (
  SELECT s.*,
   coalesce((SELECT sum(p.amount_minor) FROM safeer.payments p WHERE p.company_id=cid AND p.session_id=s.id AND p.method='cash' AND p.created_at<=cutoff),0)+coalesce((SELECT sum(p.amount_minor) FROM safeer.shipment_payments p WHERE p.company_id=cid AND p.session_id=s.id AND p.method='cash' AND p.created_at<=cutoff),0) AS cash_in,
   coalesce((SELECT sum(f.amount_minor) FROM safeer.refunds f WHERE f.company_id=cid AND f.session_id=s.id AND f.method='cash' AND f.created_at<=cutoff),0)+coalesce((SELECT sum(f.amount_minor) FROM safeer.shipment_refunds f WHERE f.company_id=cid AND f.session_id=s.id AND f.method='cash' AND f.created_at<=cutoff),0) AS cash_out
  FROM (SELECT * FROM eligible_sessions ORDER BY opened_at DESC,id DESC LIMIT 50 OFFSET p_session_page*50) s
 )
 SELECT jsonb_build_object('from',first_day,'to',last_day,'timezone',tz,'asOf',cutoff,'page',p_page,'sessionPage',p_session_page,
  'movementCount',(SELECT count(*)::integer FROM m),'sessionCount',(SELECT count(*)::integer FROM eligible_sessions),
  'totals',coalesce((SELECT jsonb_agg(jsonb_build_object('currency',currency,'salesMinor',sales,'refundMinor',refunds,'netMinor',net,'ticketsSold',sold,'ticketsRefunded',returned) ORDER BY currency) FROM totals),'[]'::jsonb),
  'daily',coalesce((SELECT jsonb_agg(jsonb_build_object('currency',currency,'date',day,'netMinor',net) ORDER BY day,currency) FROM daily),'[]'::jsonb),
  'methods',coalesce((SELECT jsonb_agg(jsonb_build_object('currency',x.currency,'method',x.method,'salesMinor',coalesce(x.sales,0)::text,'refundMinor',coalesce(x.refunds,0)::text) ORDER BY x.currency,x.method) FROM methods x),'[]'::jsonb),
  'breakdown',coalesce((SELECT jsonb_agg(jsonb_build_object('category',category,'id',id,'nameEn',name_en,'nameAr',name_ar,'currency',currency,'netMinor',net,'movements',movements) ORDER BY category,name_en,id,currency) FROM breakdown),'[]'::jsonb),
  'movements',coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'kind',kind,'at',at,'amountMinor',amount::text,'currency',currency,'document',document,'employeeId',employee_id,'employee',employee_name,'stationId',station_id,'stationEn',station_en,'stationAr',station_ar,'tripId',trip_id,'routeEn',route_en,'routeAr',route_ar,'method',payment_method,'tickets',tickets) ORDER BY at DESC,id DESC,kind) FROM paged),'[]'::jsonb),
  'sessions',coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'counterName',counter_name,'stationEn',station_en,'stationAr',station_ar,'employee',operator,'openedAt',opened_at,'closedAt',CASE WHEN closed_at<=cutoff THEN closed_at END,'currency',currency,'openingMinor',opening_minor::text,'cashInMinor',cash_in::text,'cashOutMinor',cash_out::text,'expectedMinor',(opening_minor+cash_in-cash_out)::text,'countedMinor',CASE WHEN closed_at<=cutoff THEN counted_minor::text END,'varianceMinor',CASE WHEN closed_at<=cutoff THEN (counted_minor-expected_minor)::text END,'recordedExpectedMinor',CASE WHEN closed_at<=cutoff THEN expected_minor::text END,'stale',(closed_at IS NULL OR closed_at>cutoff) AND cutoff-opened_at>interval '24 hours') ORDER BY opened_at DESC,id DESC) FROM sessions),'[]'::jsonb)) INTO result;
 RETURN result;
END $$;
