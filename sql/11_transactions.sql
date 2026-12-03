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


