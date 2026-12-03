-- Transaction safety for pennine_rail: daily sales summary reload,
-- concurrency and deadlock demonstrations, and isolation-level comparison.

DROP TABLE IF EXISTS daily_sales_summary;

CREATE TABLE daily_sales_summary (
    travel_date DATE PRIMARY KEY,
    tickets_sold INT NOT NULL,
    revenue_gbp numeric(10,2) NOT NULL,
    CONSTRAINT chk_revenue CHECK (revenue_gbp >= 0)
);

INSERT INTO daily_sales_summary (travel_date, tickets_sold, revenue_gbp)
SELECT travel_date,
    COUNT(*),
    SUM(price_gbp)
FROM tickets
WHERE ticket_status = 'Completed'
GROUP BY travel_date
;

-- ---------------------------------------------------------------
-- Safe reload: rebuild the summary inside one transaction.
-- Readers keep seeing the old rows until COMMIT (MVCC visibility).
-- Commit only if the summary matches the source on days, tickets and revenue.
-- ---------------------------------------------------------------
BEGIN;

DELETE FROM daily_sales_summary;

INSERT INTO daily_sales_summary (travel_date, tickets_sold, revenue_gbp)
SELECT travel_date, COUNT(*), SUM(price_gbp)
FROM tickets
WHERE ticket_status = 'Completed'
GROUP BY travel_date;

-- Check: summary totals
SELECT COUNT(*) AS days, SUM(tickets_sold) AS tickets, SUM(revenue_gbp) AS revenue
FROM daily_sales_summary;

-- Check: source totals (must match the row above)
SELECT COUNT(DISTINCT travel_date) AS days, COUNT(*) AS tickets, SUM(price_gbp) AS revenue
FROM tickets
WHERE ticket_status = 'Completed';
-- Result: both rows 14 days, 52 tickets, 622.50

COMMIT;

-- ---------------------------------------------------------------
-- Failure test: a bad row aborts the transaction, COMMIT returns
-- ROLLBACK, and the previous 14 rows survive.
-- ---------------------------------------------------------------
BEGIN;
DELETE FROM daily_sales_summary;
INSERT INTO daily_sales_summary VALUES ('2026-01-01', 1, -5.00);  -- violates chk_revenue
COMMIT;  -- prints ROLLBACK

SELECT COUNT(*) FROM daily_sales_summary;
-- Result: 14

-- ---------------------------------------------------------------
-- Concurrency: seat-booking race (two psql sessions, A and B)
-- ---------------------------------------------------------------
DROP TABLE IF EXISTS service_seats;
CREATE TABLE service_seats (
    service_id INT PRIMARY KEY,
    seats_left INT NOT NULL CHECK (seats_left >= 0)
);
INSERT INTO service_seats VALUES (101, 5);

-- Bug: lost update. Both sessions read 5 and write a value computed
-- in the application. B waits for A's row lock, then overwrites it.
-- A: BEGIN; SELECT seats_left ... WHERE service_id = 101;   -- 5
-- B: BEGIN; SELECT seats_left ... WHERE service_id = 101;   -- 5
-- A: UPDATE service_seats SET seats_left = 4 WHERE service_id = 101;
-- B: UPDATE service_seats SET seats_left = 4 WHERE service_id = 101;  -- waits
-- A: COMMIT;   B: UPDATE 1, COMMIT;
-- Result: seats_left = 4 after two bookings (expected 3). One booking lost.

-- Fix 1: SELECT ... FOR UPDATE locks the row at read time, so B's read
-- waits until A commits and then returns the latest committed value.
-- A: BEGIN; SELECT seats_left ... FOR UPDATE;               -- 5
-- B: BEGIN; SELECT seats_left ... FOR UPDATE;               -- waits
-- A: UPDATE ... SET seats_left = 4 ...; COMMIT;
-- B: SELECT returns 4; UPDATE ... SET seats_left = 3 ...; COMMIT;
-- Result: seats_left = 3.

-- Fix 2: let the database evaluate the change. After waiting for the
-- lock, the UPDATE re-reads the latest committed row before writing.
UPDATE service_seats SET seats_left = seats_left - 1 WHERE service_id = 101;

-- ---------------------------------------------------------------
-- Concurrency: deadlock from opposite lock orders
-- ---------------------------------------------------------------
INSERT INTO service_seats VALUES (102, 5);

-- Bug: A locks 101 then 102; B locks 102 then 101.
-- A: BEGIN; UPDATE ... WHERE service_id = 101;
-- B: BEGIN; UPDATE ... WHERE service_id = 102;
-- A: UPDATE ... WHERE service_id = 102;   -- waits for B
-- B: UPDATE ... WHERE service_id = 101;   -- ERROR: deadlock detected
-- PostgreSQL detects the wait cycle and aborts B as the victim; B's
-- COMMIT prints ROLLBACK. A's waiting update then completes.

-- Fix: every transaction locks its rows in one consistent order
-- (ORDER BY service_id) before updating, so a cycle cannot form.
-- A second session waits on the first row instead of deadlocking.
-- The application should still retry the whole transaction on a
-- deadlock error, as a safety net.
UPDATE service_seats SET seats_left = 5;

BEGIN;
SELECT * FROM service_seats
WHERE service_id IN (101, 102)
ORDER BY service_id
FOR UPDATE;
UPDATE service_seats SET seats_left = seats_left - 1 WHERE service_id IN (101, 102);
COMMIT;
-- Run in two sessions: B waits at the SELECT, then completes after A.
-- Result: 101 = 3, 102 = 3.

-- ---------------------------------------------------------------
-- Isolation: two-query report while another session commits a new day
-- B's single INSERT autocommits at step 3.
-- ---------------------------------------------------------------
-- Read Committed (default): each statement takes a new snapshot.
-- 1 A: BEGIN;
-- 2 A: SELECT SUM(revenue_gbp) FROM daily_sales_summary;   -- 622.50 (14 days)
-- 3 B: INSERT INTO daily_sales_summary VALUES ('2026-12-31', 2, 30.00);  -- COMMITTED
-- 4 A: SELECT COUNT(*) FROM daily_sales_summary;           -- 15
-- 5 A: COMMIT;
-- Result: revenue covers 14 days but the count shows 15; the report is inconsistent.

-- Repeatable Read: one snapshot, taken at the first query (step 2),
-- is reused for the whole transaction.
-- 1 A: BEGIN ISOLATION LEVEL REPEATABLE READ;
-- 2 A: SELECT SUM(revenue_gbp) ...;                        -- 622.50, snapshot taken
-- 3 B: INSERT ... ('2026-12-31', 2, 30.00);                -- COMMITTED after the snapshot
-- 4 A: SELECT COUNT(*) ...;                                -- 14
-- 5 A: COMMIT;
-- 5b A: SELECT COUNT(*) ...;                               -- 15 (new transaction, new snapshot)
-- Result: both report queries see the same 14 days.

-- Cleanup
DELETE FROM daily_sales_summary WHERE travel_date = '2026-12-31';
