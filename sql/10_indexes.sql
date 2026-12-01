-- 10_indexes.sql — Indexes and performance (Topic 4.3)

-- Step 1: Take stock. How many rows are there, and which indexes already exist?
SELECT 'tickets'  AS table_name, COUNT(*) AS row_count FROM tickets
UNION ALL
SELECT 'stations', COUNT(*) FROM stations
UNION ALL
SELECT 'regions',  COUNT(*) FROM regions;

SELECT tablename, indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
ORDER BY tablename, indexname;

-- Step 2: Scaled-up test copy (real tables unchanged).
-- 60 rows fit in 1 page, so the planner always picks a Seq Scan there.

DROP TABLE IF EXISTS tickets_big;

CREATE TABLE tickets_big AS
SELECT
    ROW_NUMBER() OVER (ORDER BY g, t.ticket_id)::integer AS ticket_id,  -- new unique id
    t.purchase_date + (g % 1000)  AS purchase_date,   -- date + integer = that many days later
    t.travel_date   + (g % 1000)  AS travel_date,     -- same shift, so travel >= purchase still holds
    t.origin,
    t.destination,
    t.ticket_type,
    t.travel_class,
    t.passenger_type,
    t.sales_channel,
    t.price_gbp,
    t.ticket_status,
    t.customer_rating
FROM tickets AS t
CROSS JOIN generate_series(1, 20000) AS g;   -- pairs every ticket with every number 1..20000

ALTER TABLE tickets_big ADD PRIMARY KEY (ticket_id);
ANALYZE tickets_big;   -- fresh statistics, so the planner's guesses are based on the new data

SELECT COUNT(*) AS row_count FROM tickets_big;

-- Step 3: Date-range query (before index)
SELECT MIN(travel_date) AS first_travel,
       MAX(travel_date) AS last_travel
FROM tickets_big;

-- Q1: Tickets and revenue for travel in March 2028 (before index)
EXPLAIN ANALYZE
SELECT COUNT(*)       AS tickets_sold,
       SUM(price_gbp) AS revenue_gbp
FROM tickets_big
WHERE travel_date >= DATE '2028-03-01'
    AND travel_date < DATE '2028-04-01';
-- Q1 BEFORE: Parallel Seq Scan (3 processes). Guess ~38,500 (16,037 per process x 2.4), actual 37,200.
--   Rows Removed by Filter 1,162,800 (37,200 + 1,162,800 = 1,200,000). Read all 16,256 pages. 49.0 ms.

CREATE INDEX idx_tickets_big_travel_date ON tickets_big (travel_date);
-- Q1 AFTER: same query, re-run
EXPLAIN ANALYZE
SELECT COUNT(*)       AS tickets_sold,
       SUM(price_gbp) AS revenue_gbp
FROM tickets_big
WHERE travel_date >= DATE '2028-03-01'
  AND travel_date <  DATE '2028-04-01';
-- Q1 AFTER: Bitmap Index Scan + Bitmap Heap Scan. Guess 38,488, actual 37,200 (~3% off).
--   No rows removed: Index Cond returns only matching entries. Read 754 pages (34 index + 720 table)
--   instead of 16,256. 49.0 ms -> 20.9 ms.
-- Why this index: the range matches ~3% of rows, and a B-tree sorted by travel_date jumps to
--   2028-03-01 and reads forward until 2028-04-01, so it never touches the other 97%.

-- Step 4: Function-on-column trap
-- Q2: Same question, written with a function on the column (index present)
EXPLAIN ANALYZE
SELECT COUNT(*)       AS tickets_sold,
       SUM(price_gbp) AS revenue_gbp
FROM tickets_big
WHERE DATE_TRUNC('month', travel_date) = DATE '2028-03-01';
-- Q2 (function on column): Parallel Seq Scan, index ignored. Index is sorted by raw travel_date;
--   the WHERE asks about DATE_TRUNC(travel_date), so the planner can't jump to a range.
--   Guess 6,000 (default ~0.5%, no stats on the expression) vs actual 37,200. 139.1 ms.
-- FIX: rewrite as the bare range in Q1 -> Bitmap Index Scan, 20.9 ms (~6.7x faster), same result.

-- Step 5: Index the foreign-key columns on tickets.
-- Deleting or renaming a station makes PostgreSQL search tickets for rows that still use it
-- (ON DELETE RESTRICT). Without an index, each search reads every page of tickets.
CREATE INDEX idx_tickets_big_origin      ON tickets_big (origin);
CREATE INDEX idx_tickets_big_destination ON tickets_big (destination);
-- stations.region_code and stations.hub_station_code are also FKs, but stations has 7 rows
-- (1 page), so a Seq Scan is always cheapest there. No index added.

-- Step 6: Redundancy check and write cost.
SELECT indexname, indexdef
FROM pg_indexes
WHERE tablename = 'tickets_big'
ORDER BY indexname;
-- 4 indexes, each on a different single column, so none is redundant
--   (no index's leading column is repeated by another).
-- Write cost: each inserted ticket = 1 table write + 4 index writes = 5 writes.
