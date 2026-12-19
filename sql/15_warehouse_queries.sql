-- R1: Revenue by origin region:
SELECT s.region_name AS origin_region,
    COUNT(*) AS ticket_count,
    SUM(f.revenue_gbp) AS total_revenue_gbp
FROM warehouse.fact_ticket_sales f
JOIN warehouse.dim_station s
ON f.origin_station_key = s.station_key
GROUP BY s.region_name
ORDER BY total_revenue_gbp DESC;
-- Result: 4 rows. North Yorkshire leads origin revenue (£204.50, 16 tickets);
-- West Yorkshire has the most tickets (27) but less revenue (£195.50).
-- Column total = £622.50 across 60 tickets (matches the reconciliation).

-- Revenue by destination region
SELECT s.region_name AS destination_region,
    COUNT(*) AS ticket_count,
    SUM(f.revenue_gbp) AS total_revenue_gbp
FROM warehouse.fact_ticket_sales f
JOIN warehouse.dim_station s
ON f.destination_station_key = s.station_key
GROUP BY s.region_name
ORDER BY total_revenue_gbp DESC;
-- Result: 4 rows. Greater Manchester leads destination revenue (£265.00, 20 tickets);
-- South Yorkshire is lowest (£52.50, 5 tickets).
-- Column total = £622.50 across 60 tickets: each ticket has exactly one destination.

-- Revenue by origin → destination region pair:
SELECT o.region_name AS origin_region,
    d.region_name AS destination_region,
    COUNT(*) AS ticket_count,
    SUM(f.revenue_gbp) AS total_revenue_gbp
FROM warehouse.fact_ticket_sales f
JOIN warehouse.dim_station o
    ON f.origin_station_key = o.station_key
JOIN warehouse.dim_station d
    ON f.destination_station_key = d.station_key
GROUP BY o.region_name, d.region_name
ORDER BY total_revenue_gbp DESC;
-- Result: 13 rows. Top pair is North Yorkshire -> Greater Manchester (£112.00, 7 tickets).
-- West Yorkshire -> West Yorkshire has the most tickets (12) but only £54.50.
-- Column total = £622.50 across 60 tickets.
