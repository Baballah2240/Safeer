-- The queue returns the existing validated type, without loading private proof bytes.
CREATE OR REPLACE FUNCTION safeer.passenger_transfer_queue(cid uuid,p_after uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT safeer.passenger_transfer_can_review(cid) THEN RAISE EXCEPTION 'Not permitted' USING ERRCODE='42501'; END IF;
 RETURN (SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY id),'[]') FROM (
 SELECT b.id,b.reference,b.currency,b.amount_minor AS "amountMinor",f.reference AS "transferReference",f.content_type AS "proofType",
  f.submission_id AS "submission",b.status='held' AND b.expires_at>statement_timestamp() AS "canApprove",
  d.bank,d.holder,d.account,f.destination_revision IS DISTINCT FROM
   (SELECT max(revision) FROM safeer.passenger_transfer_destinations WHERE company_id=cid) AS "destinationChanged"
 FROM safeer.passenger_payment_choices f JOIN safeer.bookings b ON (b.company_id,b.id)=(f.company_id,f.booking_id)
 LEFT JOIN safeer.passenger_transfer_destinations d ON (d.company_id,d.revision)=(f.company_id,f.destination_revision)
 WHERE f.company_id=cid AND f.status='submitted' AND (p_after IS NULL OR b.id>p_after) ORDER BY b.id LIMIT 50) q);
END $$;
