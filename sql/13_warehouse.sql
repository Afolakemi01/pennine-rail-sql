-- 13_warehouse.sql: Pennine Rail analytical star schema (5.3)
BEGIN;

DROP SCHEMA IF EXISTS warehouse CASCADE;
CREATE SCHEMA warehouse;

CREATE TABLE warehouse.bank_holidays (
    holiday_date  DATE,
    holiday_name  TEXT NOT NULL,
    CONSTRAINT pk_bank_holidays PRIMARY KEY (holiday_date)
);

CREATE TABLE warehouse.dim_date (
    date_key         INTEGER,
    full_date        DATE    NOT NULL UNIQUE,
    day_name         TEXT    NOT NULL,
    month_number     INTEGER NOT NULL,
    month_name       TEXT    NOT NULL,
    quarter          INTEGER NOT NULL,
    year             INTEGER NOT NULL,
    is_weekend       BOOLEAN NOT NULL,
    is_bank_holiday  BOOLEAN NOT NULL,
    CONSTRAINT pk_dim_date PRIMARY KEY (date_key),
    CONSTRAINT chk_dim_date_month CHECK(month_number BETWEEN 1 AND 12),
    CONSTRAINT chk_dim_date_quarter CHECK (quarter BETWEEN 1 AND 4)
);

CREATE TABLE warehouse.dim_station (
    station_key   INTEGER GENERATED ALWAYS AS IDENTITY,
    station_code  TEXT NOT NULL,
    station_name  TEXT NOT NULL,
    region_name   TEXT NOT NULL,
    CONSTRAINT pk_dim_station PRIMARY KEY (station_key),
    CONSTRAINT uq_dim_station_code UNIQUE (station_code),
    CONSTRAINT chk_dim_station_text
        CHECK (
            TRIM(station_code) <> ''
            AND TRIM(station_name) <> ''
            AND TRIM(region_name) <> ''
        )
);

-- Grain: one row per ticket sold (completed or refunded)
CREATE TABLE warehouse.fact_ticket_sales (
    ticket_id                INTEGER,
    travel_date_key          INTEGER NOT NULL,
    origin_station_key       INTEGER NOT NULL,
    destination_station_key  INTEGER NOT NULL,
    ticket_status            TEXT          NOT NULL,
    price_gbp                NUMERIC(10,2)  NOT NULL,
    revenue_gbp              NUMERIC(10,2)  NOT NULL,
    customer_rating          SMALLINT      NULL,
    CONSTRAINT chk_fact_ticket_status CHECK (ticket_status IN ('Completed', 'Refunded')),

    CONSTRAINT pk_fact_ticket_sales PRIMARY KEY (ticket_id),

    CONSTRAINT chk_origin_destination CHECK(origin_station_key <> destination_station_key),

    CONSTRAINT chk_customer_rating CHECK(customer_rating BETWEEN 1 AND 5),

    CONSTRAINT fk_fact_travel_date
        FOREIGN KEY (travel_date_key) REFERENCES warehouse.dim_date (date_key),

    CONSTRAINT fk_fact_origin_key
        FOREIGN KEY (origin_station_key) REFERENCES warehouse.dim_station (station_key),

    CONSTRAINT fk_fact_destination_key
        FOREIGN KEY (destination_station_key) REFERENCES warehouse.dim_station (station_key),

    CONSTRAINT chk_fact_price_non_negative CHECK (price_gbp >= 0),

    CONSTRAINT chk_fact_revenue_rule CHECK (
        (ticket_status = 'Completed' AND revenue_gbp = price_gbp)
        OR (ticket_status = 'Refunded'  AND revenue_gbp = 0))
);

INSERT INTO warehouse.bank_holidays (holiday_date, holiday_name) VALUES
    (DATE '2026-01-01', 'New Year''s Day'),
    (DATE '2026-04-03', 'Good Friday'),
    (DATE '2026-04-06', 'Easter Monday'),
    (DATE '2026-05-04', 'Early May bank holiday'),
    (DATE '2026-05-25', 'Spring bank holiday'),
    (DATE '2026-08-31', 'Summer bank holiday'),
    (DATE '2026-12-25', 'Christmas Day'),
    (DATE '2026-12-28', 'Boxing Day (substitute day)');

INSERT INTO warehouse.dim_date (date_key, full_date, day_name, month_number,month_name, quarter, year, is_weekend, is_bank_holiday)
SELECT
    TO_CHAR(d, 'YYYYMMDD')::INTEGER     AS date_key,
    d::date                             AS full_date,
    TO_CHAR(d, 'FMDay')                 AS day_name,
    EXTRACT(MONTH FROM d)::INTEGER      AS month_number,
    TO_CHAR(d, 'FMMonth')               AS month_name,
    EXTRACT(QUARTER FROM d)::INTEGER    AS quarter,
    EXTRACT(YEAR FROM d)::INTEGER       AS year,
    EXTRACT(ISODOW FROM d) IN (6, 7)    AS is_weekend,
    d:: DATE IN ( SELECT holiday_date
        FROM warehouse.bank_holidays)   AS is_bank_holiday
FROM generate_series(DATE '2026-01-01', DATE '2026-12-31', INTERVAL '1 day') AS gs(d);

INSERT INTO warehouse.dim_station (station_code, station_name, region_name)
SELECT s.station_code,
    s.station_name,
    r.region_name
FROM public.stations AS s
JOIN public.regions AS r
    ON s.region_code = r.region_code;

INSERT INTO warehouse.fact_ticket_sales
    (ticket_id, travel_date_key, origin_station_key, destination_station_key,
     ticket_status, price_gbp, revenue_gbp, customer_rating)
SELECT
    t.ticket_id,
    dd.date_key,
    o.station_key,
    ds.station_key,
    t.ticket_status,
    t.price_gbp,
    CASE WHEN t.ticket_status = 'Completed' THEN t.price_gbp
         WHEN t.ticket_status = 'Refunded'  THEN 0
         ELSE NULL
    END,
    t.customer_rating                  
FROM public.tickets AS t
JOIN warehouse.dim_date    AS dd
    ON dd.full_date = t.travel_date
JOIN warehouse.dim_station AS o
    ON o.station_code = t.origin_station_code
JOIN warehouse.dim_station AS ds
    ON ds.station_code = t.destination_station_code;

COMMIT;
