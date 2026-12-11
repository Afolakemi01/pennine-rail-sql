# Data model

The `pennine_rail` database modelled at three levels: conceptual, logical and physical.

**In scope:** `regions`, `stations`, `tickets`.
**Excluded:**

| Table | Reason |
|---|---|
| `tickets_big` | Performance test copy of `tickets` (see `sql/10_indexes.sql`) |
| `daily_sales_summary` | Derived reporting table, rebuilt from `tickets` |
| `service_seats` | Seat-booking concurrency example (see `sql/11_transactions.sql`) |

## Conceptual model

Entities: **Region**, **Station**, **Ticket**

- A region **contains** stations.
- A station **is the origin of** tickets.
- A station **is the destination of** tickets.
- A station **is the hub for** other stations.

## Logical model

```mermaid
erDiagram
    REGION  ||--o{ STATION : "contains"
    STATION ||--o{ TICKET  : "is origin of"
    STATION ||--o{ TICKET  : "is destination of"
    STATION |o--o{ STATION : "is hub for"

    REGION {
        text region_code PK
        text region_name
        text regional_manager
    }
    STATION {
        text station_code PK
        text station_name UK
        text region_code FK
        text hub_station_code FK "nullable; NULL = station is a hub"
    }
    TICKET {
        integer ticket_id PK
        date purchase_date
        date travel_date
        text origin_station_code FK
        text destination_station_code FK
        text ticket_type
        text travel_class
        text passenger_type
        text sales_channel
        numeric price_gbp "numeric(6,2), >= 0"
        text ticket_status "Completed or Refunded"
        smallint customer_rating "nullable, 1 to 5"
    }
```

| Rule | Enforced by |
|---|---|
| Each station is in exactly one region | `region_code` NOT NULL + FK |
| A region contains zero or more stations | Not enforced (see review, item 4) |
| Each ticket has exactly one origin and one destination station | NOT NULL + FK on both code columns |
| A ticket's origin and destination differ | `chk_tickets_origin_not_destination` |
| Each station has zero or one hub | `hub_station_code` nullable + self-referencing FK |
| A station is not its own hub | `chk_stations_not_own_hub` |

## Physical model

PostgreSQL 18. Keys and constraints as shown by `\d`:

| Table | Keys | Checks | Indexes |
|---|---|---|---|
| `regions` | PK `region_code` | | PK |
| `stations` | PK `station_code`; UNIQUE `station_name`; FK `region_code` → `regions` (ON DELETE RESTRICT); FK `hub_station_code` → `stations` (ON DELETE SET NULL) | not own hub | PK, UNIQUE |
| `tickets` | PK `ticket_id`; FK `origin_station_code`, `destination_station_code` → `stations.station_code` (ON DELETE RESTRICT) | price ≥ 0; rating 1–5; travel ≥ purchase date; status in (Completed, Refunded); origin ≠ destination | PK, both FK columns |

Dates use `DATE`, money uses `NUMERIC(6,2)`, and the rating uses `SMALLINT`.

## Model vs database review

| # | Finding | Action |
|---|---|---|
| 1 | `tickets` referenced `stations` by `station_name` (a changeable candidate key) instead of the primary key `station_code`. Renaming a station was blocked by the default `ON UPDATE NO ACTION`. | Migrated to `origin_station_code` / `destination_station_code` → `stations(station_code)`; name columns removed (`sql/12_data_model.sql`) |
| 2 | Origin ≠ destination was a business rule with no constraint. | Data checked (0 violations), CHECK added |
| 3 | A station recorded as its own hub was not prevented. | Data checked (0 violations), CHECK added |
| 4 | "Every region has at least one station" cannot be enforced by NOT NULL, UNIQUE or FK: the parent row has no column to check. | Left as zero-or-more; monitor with a data-quality query (below) if the rule is required |
| 5 | `ticket_type`, `travel_class`, `passenger_type` and `sales_channel` are free text; only `ticket_status` has an allowed-values CHECK. | Future improvement: CHECKs or lookup tables |

```sql
-- Regions with no stations (item 4)
SELECT r.region_code
FROM regions AS r
LEFT JOIN stations AS s ON s.region_code = r.region_code
WHERE s.station_code IS NULL;
```

## Migration: `sql/12_data_model.sql`

Runs in one transaction. The new NOT NULL, FK and CHECK constraints validate every existing row as they are added, so any unmapped or invalid row aborts the script and rolls everything back. Before and after checks matched: 60 rows, £756.50 total, 5 origin and 5 destination stations.
