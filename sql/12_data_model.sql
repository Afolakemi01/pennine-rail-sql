-- Re-point tickets to stations by primary key (station_code) instead of
-- station_name, and enforce two business rules that had no constraint.
-- Run once, after 00–11:
--   psql -d pennine_rail -v ON_ERROR_STOP=1 -f sql/12_data_model.sql

BEGIN;

-- 1. Baseline: row count, revenue and station counts before the change
SELECT COUNT(*)                    AS ticket_rows,
       SUM(price_gbp)              AS total_price_gbp,
       COUNT(DISTINCT origin)      AS origin_stations,
       COUNT(DISTINCT destination) AS destination_stations
FROM tickets;

-- 2. New key-based columns (named like stations.hub_station_code)
ALTER TABLE tickets
    ADD COLUMN origin_station_code      text,
    ADD COLUMN destination_station_code text;

-- 3. Backfill each code from the station name
UPDATE tickets
SET origin_station_code = (SELECT s.station_code
                           FROM stations AS s
                           WHERE s.station_name = tickets.origin),
    destination_station_code = (SELECT s.station_code
                                FROM stations AS s
                                WHERE s.station_name = tickets.destination);

-- 4. Unmapped tickets (expected: 0)
SELECT COUNT(*) AS unmapped_tickets
FROM tickets
WHERE origin_station_code IS NULL
   OR destination_station_code IS NULL;

-- 5. Enforce the new links and the origin <> destination rule
ALTER TABLE tickets
    ALTER COLUMN origin_station_code      SET NOT NULL,
    ALTER COLUMN destination_station_code SET NOT NULL,
    ADD CONSTRAINT fk_tickets_origin_station
        FOREIGN KEY (origin_station_code) REFERENCES stations (station_code)
        ON DELETE RESTRICT,

    ADD CONSTRAINT fk_tickets_destination_station
        FOREIGN KEY (destination_station_code) REFERENCES stations (station_code)
        ON DELETE RESTRICT,

    ADD CONSTRAINT chk_tickets_origin_not_destination
        CHECK (origin_station_code <> destination_station_code);

-- 6. A station cannot be its own hub
ALTER TABLE stations
    ADD CONSTRAINT chk_stations_not_own_hub
    CHECK (hub_station_code <> station_code);

-- 7. Remove the name-based links and columns
ALTER TABLE tickets
    DROP CONSTRAINT fk_tickets_origin,
    DROP CONSTRAINT fk_tickets_destination,
    DROP COLUMN origin,
    DROP COLUMN destination;

-- 8. PostgreSQL does not index FK columns automatically
CREATE INDEX idx_tickets_origin_station      ON tickets (origin_station_code);
CREATE INDEX idx_tickets_destination_station ON tickets (destination_station_code);

-- 9. After: must match step 1 exactly
SELECT COUNT(*)                                 AS ticket_rows,
       SUM(price_gbp)                           AS total_price_gbp,
       COUNT(DISTINCT origin_station_code)      AS origin_stations,
       COUNT(DISTINCT destination_station_code) AS destination_stations
FROM tickets;

COMMIT;
