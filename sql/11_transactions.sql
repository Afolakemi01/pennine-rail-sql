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
