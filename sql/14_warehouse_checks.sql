-- Check 1: every ticket loaded exactly once (pass = count_match is t)
SELECT
    (SELECT COUNT(*) FROM public.tickets)              AS source_count,
    (SELECT COUNT(*) FROM warehouse.fact_ticket_sales) AS fact_count,
    (SELECT COUNT(*) FROM public.tickets)
      = (SELECT COUNT(*) FROM warehouse.fact_ticket_sales) AS count_match;

-- Check 2: money reconciles (pass = price_match and revenue_match are t)
-- Source revenue applies the same rule as the load: refunded tickets earn 0
SELECT
    (SELECT SUM(price_gbp) FROM public.tickets)                      AS source_price,
    (SELECT SUM(price_gbp) FROM warehouse.fact_ticket_sales)         AS fact_price,
    (SELECT SUM(price_gbp) FROM public.tickets)
      = (SELECT SUM(price_gbp) FROM warehouse.fact_ticket_sales)     AS price_match,
    (SELECT SUM(price_gbp) FROM public.tickets
      WHERE ticket_status = 'Completed')                             AS source_revenue,
    (SELECT SUM(revenue_gbp) FROM warehouse.fact_ticket_sales)       AS fact_revenue,
    (SELECT SUM(price_gbp) FROM public.tickets
      WHERE ticket_status = 'Completed')
      = (SELECT SUM(revenue_gbp) FROM warehouse.fact_ticket_sales)   AS revenue_match;

-- Check 3: which source tickets are missing from the fact table? (pass = 0 rows)
SELECT t.ticket_id, t.travel_date, t.origin_station_code, t.destination_station_code
FROM public.tickets AS t
LEFT JOIN warehouse.fact_ticket_sales AS f ON f.ticket_id = t.ticket_id
WHERE f.ticket_id IS NULL;
