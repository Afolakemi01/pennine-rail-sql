-- Revenue by origin region:
SELECT s.region_name AS origin_region,
    COUNT(*) AS ticket_count,
    SUM(f.revenue_gbp) AS total_revenue_gbp
FROM warehouse.fact_ticket_sales f
JOIN warehouse.dim_station s
ON f.origin_station_key = s.station_key
GROUP BY s.region_name
ORDER BY total_revenue_gbp DESC;

-- Revenue by destination region
SELECT s.region_name AS destination_region,
    COUNT(*) AS ticket_count,
    SUM(f.revenue_gbp) AS total_revenue_gbp
FROM warehouse.fact_ticket_sales f
JOIN warehouse.dim_station s
ON f.destination_station_key = s.station_key
GROUP BY s.region_name
ORDER BY total_revenue_gbp DESC;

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
