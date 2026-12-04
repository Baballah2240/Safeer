-- Trip readers may inspect a transfer only within the same company.
CREATE POLICY trip_connections_read ON safeer.trip_connections FOR SELECT
 USING(safeer.company_can(company_id,'company.trips.read'));
