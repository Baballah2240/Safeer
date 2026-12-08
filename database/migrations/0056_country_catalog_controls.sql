CREATE TABLE safeer.country_catalog_controls (
 country_code text PRIMARY KEY CHECK(country_code IN ('SD','EG','SS','SA','QA','KW','LY','TD','ET','ER','CF')),
 city_creation_open boolean NOT NULL DEFAULT false,
 notes varchar(500) NOT NULL DEFAULT '',
 version integer NOT NULL DEFAULT 1
);
ALTER TABLE safeer.country_catalog_controls ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON safeer.country_catalog_controls FROM PUBLIC;
INSERT INTO safeer.country_catalog_controls(country_code,city_creation_open)
 SELECT code,code='SD' FROM unnest(ARRAY['SD','EG','SS','SA','QA','KW','LY','TD','ET','ER','CF']) AS code;

CREATE FUNCTION safeer.country_catalog_read() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT safeer.company_super() THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 RETURN (SELECT jsonb_agg(jsonb_build_object('countryCode',country_code,'cityCreationOpen',city_creation_open,
   'notes',notes,'version',version) ORDER BY country_code) FROM safeer.country_catalog_controls);
END $$;

CREATE FUNCTION safeer.country_catalog_save(code text,is_open boolean,new_notes text,expected integer) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT safeer.company_super() THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 UPDATE safeer.country_catalog_controls SET city_creation_open=is_open,notes=new_notes,version=version+1
 WHERE country_code=code AND version=expected;
 IF NOT FOUND THEN RAISE EXCEPTION 'STALE_VERSION'; END IF;
 INSERT INTO safeer.identity_audit(id,actor_id,action)
 VALUES(gen_random_uuid(),safeer.company_actor(),'platform.country_catalog_changed');
END $$;

CREATE FUNCTION safeer.guard_city_catalog_country() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW.country_code=OLD.country_code THEN RETURN NEW; END IF;
 END IF;
 PERFORM 1 FROM safeer.country_catalog_controls WHERE country_code=NEW.country_code AND city_creation_open FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'COUNTRY_CLOSED'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER guard_city_catalog_country BEFORE INSERT OR UPDATE OF country_code ON safeer.cities
 FOR EACH ROW EXECUTE FUNCTION safeer.guard_city_catalog_country();
REVOKE ALL ON FUNCTION safeer.country_catalog_read(),safeer.country_catalog_save(text,boolean,text,integer),
 safeer.guard_city_catalog_country() FROM PUBLIC;
