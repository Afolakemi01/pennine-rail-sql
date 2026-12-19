# Pennine Rail — SQL Analysis
SQL analysis of ticket sales data for Pennine Rail, a fictional train operator in the north of England, using PostgreSQL to answer commercial questions about sales, prices, routes and customer satisfaction.

## Dataset
One table, `tickets`, at the grain of one row per ticket sold. It covers 60 tickets for journeys between 1 and 14 October 2026. `customer_rating` holds a post-journey survey score from 1 to 5 and is NULL where no survey response was received.

Two reference tables support multi-table analysis:

- `regions`: one row per operating region (code, name, regional manager).
- `stations`: one row per station, with its region and its hub station. Tickets link to stations by station code.

The reference tables are loaded as received from the source system. Foreign keys and CHECK constraints are added afterwards by `08_constraints.sql` (see Data integrity).

A separate `warehouse` schema holds a star schema built from these tables for analytical reporting (see Analytical model).

## Repository structure

```
pennine-rail-sql/
├── README.md
├── docs/
│   └── data_model.md             # conceptual, logical and physical model, constraint review
└── sql/
    ├── 00_setup.sql              # creates and loads the tickets, stations and regions tables
    ├── 01_explore.sql            # data profiling checks
    ├── 02_business_questions.sql # commercial questions and answers
    ├── 03_aggregation_questions.sql # grouped totals, rating bands and averages
    ├── 04_join_questions.sql     # multi-table analysis and referential integrity checks
    ├── 05_subquery_questions.sql # subqueries, CTEs, NULL-safe anti-joins and fan-out checks
    ├── 06_dates_strings_sets.sql # date and string reporting, set operations and recursive CTEs
    ├── 07_window_functions.sql   # window-function analysis: revenue share, running totals, moving averages, ranking, latest record per station, month-on-month change and sales-gap detection
    ├── 08_constraints.sql        # orphan checks, data corrections, foreign keys and CHECK constraints
    ├── 09_normalisation.sql      # functional dependencies, normal-form review and fare-dependency check
    ├── 10_indexes.sql            # scaled-up test table, before/after query plans, index choices
    ├── 11_transactions.sql       # transactional reload, concurrency, deadlock and isolation-level demonstrations
    ├── 12_data_model.sql         # migrates ticket-to-station links to station_code and adds CHECK constraints
    ├── 13_warehouse.sql          # builds and loads the warehouse star schema (dim_date, dim_station, fact_ticket_sales)
    ├── 14_warehouse_checks.sql   # reconciles the warehouse against the source: row count, money totals, missing tickets
    ├── 15_warehouse_queries.sql  # role-playing dimension queries: revenue by origin, destination and region pair
    └── 16_shift_overlaps.sql     # staff shifts table and overlapping-shift self-join check
```

## How to run

Requires PostgreSQL. From the repository root:

```bash
createdb pennine_rail
psql -d pennine_rail -f sql/00_setup.sql
psql -d pennine_rail -P pager=off -f sql/08_constraints.sql
psql -d pennine_rail -P pager=off -f sql/01_explore.sql
psql -d pennine_rail -P pager=off -f sql/02_business_questions.sql
psql -d pennine_rail -P pager=off -f sql/03_aggregation_questions.sql
psql -d pennine_rail -P pager=off -f sql/04_join_questions.sql
psql -d pennine_rail -P pager=off -f sql/05_subquery_questions.sql
psql -d pennine_rail -P pager=off -f sql/06_dates_strings_sets.sql
psql -d pennine_rail -P pager=off -f sql/07_window_functions.sql
psql -d pennine_rail -P pager=off -f sql/09_normalisation.sql
psql -d pennine_rail -P pager=off -f sql/10_indexes.sql
psql -d pennine_rail -P pager=off -f sql/11_transactions.sql
psql -d pennine_rail -v ON_ERROR_STOP=1 -f sql/12_data_model.sql
psql -d pennine_rail -v ON_ERROR_STOP=1 -f sql/13_warehouse.sql
psql -d pennine_rail -P pager=off -f sql/14_warehouse_checks.sql
psql -d pennine_rail -P pager=off -f sql/15_warehouse_queries.sql
psql -d pennine_rail -P pager=off -f sql/16_shift_overlaps.sql
```

`00_setup.sql` drops and rebuilds the tables from the raw load, which removes all constraints and restores two uncorrected rows. Always run `08_constraints.sql` immediately after it.

`11_transactions.sql` includes a deliberate constraint violation; the ERROR and ROLLBACK it prints are expected. The two-session demonstrations are recorded as commented timelines and must be run by hand in two psql sessions.

`12_data_model.sql` changes how tickets link to stations (the `origin` and `destination` name columns become `origin_station_code` and `destination_station_code`). Scripts 01–11 query the schema as it was before this change; scripts 13–16 depend on it, so run them after 12.

`13_warehouse.sql` drops and rebuilds the `warehouse` schema inside one transaction, so it can be re-run safely.

## Data integrity

`sql/08_constraints.sql` adds the relationships and business rules the original load did not enforce. Every rule was checked against the existing data before it was added.

**Primary keys** (created in `00_setup.sql`): `tickets.ticket_id`, `stations.station_code`, `regions.region_code`. `stations.station_name` is also unique.

**Foreign keys**

| Constraint | Rule | ON DELETE | Reason |
|---|---|---|---|
| `fk_tickets_origin_station` | `tickets.origin_station_code` → `stations.station_code` | RESTRICT | Tickets are sales records; a station with ticket history cannot be removed |
| `fk_tickets_destination_station` | `tickets.destination_station_code` → `stations.station_code` | RESTRICT | As above |
| `fk_stations_region_code` | `stations.region_code` → `regions.region_code` | RESTRICT | Deleting a region must not silently remove its stations |
| `fk_stations_hub_code` | `stations.hub_station_code` → `stations.station_code` | SET NULL | NULL already means "no hub"; if a hub is removed, its stations become hub-less rather than invalid |

The ticket foreign keys originally referenced `stations.station_name`; `12_data_model.sql` moved them to the primary key (see Data model and normalisation).

**CHECK constraints**

| Constraint | Rule | Reason |
|---|---|---|
| `chk_tickets_price` | `price_gbp >= 0` | Free tickets (e.g. staff travel) are valid; negative prices are not |
| `chk_tickets_customer_rating` | `customer_rating BETWEEN 1 AND 5` | Matches the 1–5 survey scale; NULL (no response) is still allowed |
| `chk_tickets_purchase_before_travel` | `travel_date >= purchase_date` | Same-day purchases are valid; travel before purchase is not |
| `chk_tickets_status` | `ticket_status` is `Completed` or `Refunded` | The only statuses in use; a new status requires a deliberate change to this rule |
| `chk_tickets_origin_not_destination` | `origin_station_code <> destination_station_code` | A ticket is a journey between two different stations |
| `chk_stations_not_own_hub` | `hub_station_code <> station_code` | A hub is recorded as NULL; a self-reference would give "is a hub" two representations |

**Data corrections**

Two rows broke the new rules and were corrected before the constraints were added:

- **Wakefield (`WKF`)** had region code `WYK`, which does not exist in `regions`. Corrected to `WY` (West Yorkshire): every other region code has two letters, and Wakefield's hub, Leeds, is also in West Yorkshire.
- **Ticket 13** had a customer rating of 0, outside the 1–5 scale. Set to NULL (no valid response).

Correcting the rating raised the network average rating from 3.76 to 3.85 and changed which stations fall below it: York replaced Sheffield. The findings below reflect the corrected data.

## Data model and normalisation

`sql/09_normalisation.sql` documents the functional dependencies behind the schema and reviews it against the first three normal forms.

```mermaid
erDiagram
    REGION  ||--o{ STATION : "contains"
    STATION ||--o{ TICKET  : "is origin of"
    STATION ||--o{ TICKET  : "is destination of"
    STATION |o--o{ STATION : "is hub for"
```

The full conceptual, logical and physical model, with a review of the model against the live constraints, is in [`docs/data_model.md`](docs/data_model.md).

**Functional dependencies**
- `tickets`: `ticket_id -> purchase_date, travel_date, origin_station_code, destination_station_code, ticket_type, travel_class, passenger_type, sales_channel, price_gbp, ticket_status, customer_rating`
- `stations`: `station_code -> station_name, region_code, hub_station_code` and `station_name -> station_code, region_code, hub_station_code` (two candidate keys; `station_code` is the primary key and `station_name` is `UNIQUE`)
- `regions`: `region_code -> region_name, regional_manager`

**Verdict:** all three tables are in 3NF. Every column holds a single value (1NF), and every determinant is a candidate key, so no column depends on part of a key (2NF) or on a non-key column (3NF).

**Design decisions**
- **Price is stored on each ticket.** A check for `(origin, destination, ticket_type, travel_class, passenger_type) -> price_gbp` found no conflicting prices, but only 11 of 47 combinations occur more than once. Fares change over time, so `price_gbp` records the price paid at purchase. Moving it to a fares table would rewrite historical sales whenever a fare changed.
- **Region is not copied onto tickets.** Regional reporting joins `tickets -> stations -> regions`. Storing the region on each ticket would save one join but create an update anomaly if a station changed region.
- **Fixed value sets use CHECK constraints, not lookup tables.** These columns have no attributes of their own, so a lookup table would add joins without removing any dependency. `ticket_status` has a CHECK; adding the same for ticket type, class, passenger type and channel is a planned improvement.
- **Tickets reference stations by primary key, not name.** `12_data_model.sql` moved the ticket foreign keys from `station_name` to `station_code` inside one transaction (before and after: 60 rows, £756.50, 5 origin and 5 destination stations). A station can now be renamed without touching tickets. Trade-off: reports need a join to `stations` to show names.
- **A hub is recorded as a NULL `hub_station_code`.** A CHECK blocks self-references, so hub counts stay correct and a hub chain cannot loop back on itself.
- **The schema change runs in a single transaction, guarded by constraints.** Each new NOT NULL, FK and CHECK constraint validates existing rows, so any failure rolls back the whole change. Trade-off: `ALTER TABLE` locks `tickets` while it runs; negligible at 60 rows, but at production scale it would be scheduled for a quiet window.

## Analytical model

The `warehouse` schema holds a star schema built on top of the operational tables, so ticket revenue can be analysed by date, origin and destination without touching the source tables.

```mermaid
erDiagram
    dim_date ||--o{ fact_ticket_sales : "travel date"
    dim_station ||--o{ fact_ticket_sales : "origin"
    dim_station ||--o{ fact_ticket_sales : "destination"

    dim_date {
        INTEGER date_key PK
        DATE full_date UK
        BOOLEAN is_weekend
        BOOLEAN is_bank_holiday
    }
    dim_station {
        INTEGER station_key PK
        TEXT station_code UK
        TEXT station_name
        TEXT region_name
    }
    fact_ticket_sales {
        INTEGER ticket_id PK
        INTEGER travel_date_key FK
        INTEGER origin_station_key FK
        INTEGER destination_station_key FK
        NUMERIC price_gbp
        NUMERIC revenue_gbp
        SMALLINT customer_rating
    }
```

**Grain:** one row per ticket sold (completed or refunded), enforced by the primary key on `ticket_id`.

**Design decisions**
- `dim_station` is a role-playing dimension: the fact table references it twice, once for origin and once for destination, and queries join two aliased copies.
- `dim_station` uses a surrogate key (`GENERATED ALWAYS AS IDENTITY`); `station_code` is kept as a UNIQUE natural key so the load's key lookup can never fan out.
- Refunded tickets stay in the fact table with `revenue_gbp = 0`, enforced by a CHECK, so the grain is complete and revenue is never overstated.
- All constraints are named (`pk_`, `fk_`, `uq_`, `chk_`), and foreign keys use the default `NO ACTION`, so dimension rows referenced by facts cannot be deleted.
- `sql/13_warehouse.sql` rebuilds the schema inside one transaction, so a failed run leaves the previous warehouse untouched.

**Reconciliation** (`sql/14_warehouse_checks.sql`)

| Check | Source | Warehouse | Result |
|---|---|---|---|
| Row count | 60 | 60 | match |
| Total price (£) | 756.50 | 756.50 | match |
| Revenue, completed only (£) | 622.50 | 622.50 | match |
| Missing tickets (anti-join) | — | 0 rows | pass |

**Findings** (`sql/15_warehouse_queries.sql`)
- North Yorkshire generates the most revenue as an origin (£204.50), while Greater Manchester leads as a destination (£265.00).
- The highest-revenue region pair is North Yorkshire → Greater Manchester (£112.00 from 7 tickets).
- West Yorkshire has the most journeys within a single region (12 tickets) but the lowest value per ticket among the main pairs (£54.50, about £4.54 each).

**Rules constraints cannot enforce** (`sql/16_shift_overlaps.sql`)

A CHECK only sees one row, so overlapping staff shifts are caught with a self-join instead: same staff, same date, different shift, and each shift starting before the other ends. The test data returns one genuine clash and correctly ignores back-to-back shifts.

## Performance and indexing

The live tables are small (60 tickets fit in 1 page), so a Seq Scan is always cheapest and an
index cannot help. To test indexing properly, `sql/10_indexes.sql` builds `tickets_big`:
the 60 tickets copied 20,000 times (1,200,000 rows) with dates spread over 34 months.
The real tables are unchanged.

| Query | Before | After | Change |
|---|---|---|---|
| Travel in March 2028 (bare date range) | Parallel Seq Scan, read 16,256 pages, removed 1,162,800 rows, 49.0 ms | Bitmap Index Scan on `travel_date`, read 754 pages, 0 rows removed, 20.9 ms | ~2.3× faster |
| Same query using `DATE_TRUNC` on the column | Parallel Seq Scan, index ignored, guessed 6,000 rows vs 37,200 actual, 139.1 ms | Rewritten as a bare range: 20.9 ms | ~6.7× faster |

**Why each index:**
- `travel_date`: the B-tree is sorted by date, so a one-month range jumps to the first date and reads forward, touching about 3% of rows instead of all of them.
- `origin`, `destination`: foreign keys to `stations`. Deleting a station makes PostgreSQL search tickets for matching rows. The index turns that full scan into a direct lookup.
- No index on `stations` FK columns: 7 rows fit in 1 page, so a Seq Scan is cheaper.

**Function-on-column fix:** `DATE_TRUNC('month', travel_date) = ...` hides the raw column, and the index is sorted by the raw value, so the planner cannot use it. PostgreSQL also has no statistics on the expression and guesses a default 0.5%. A bare range (`>= '2028-03-01' AND < '2028-04-01'`) uses the index and gives the same result. The earlier query files were checked and only use `DATE_TRUNC` in SELECT and GROUP BY, where an index would not help anyway.

**Trade-off:** `tickets_big` has 4 indexes, so every inserted ticket costs 1 table write + 4 index writes. None is redundant: each covers a different column.

## Transactions and concurrency

`sql/11_transactions.sql` adds a daily sales summary table and shows how transactions keep it correct under failure and concurrent access. The two-session demonstrations were run in two psql sessions (A and B) on PostgreSQL 18.

**Safe reload**

`daily_sales_summary` (one row per travel date: completed tickets and revenue) is rebuilt with `DELETE` + `INSERT ... SELECT` inside one transaction. Before `COMMIT`, the summary's totals are compared with the same totals calculated from `tickets`, with no hard-coded values:

| Check | Summary | Source (`tickets`, Completed) |
|---|---|---|
| Days | 14 | 14 |
| Tickets | 52 | 52 |
| Revenue | £622.50 | £622.50 |

- **Readers never see a half-built table.** The `DELETE` writes new row versions marked as deleted by the reload transaction. Until a commit record for that transaction is written to the WAL, MVCC visibility rules hide those changes from other sessions, which kept seeing all 14 rows.
- **A failed reload leaves the old data in place.** A test row with negative revenue violates `chk_revenue`, the transaction is aborted, and `COMMIT` returns `ROLLBACK`. No commit record is written, so the deleted-row marks never become visible and the original 14 rows remain.

**Lost update (seat booking)**

| | Before | Two bookings | Result |
|---|---|---|---|
| Value computed in the application | 5 seats | Both sessions read 5 and write 4 | 4 (one booking lost) |
| `SELECT ... FOR UPDATE` | 5 seats | B's read waits for A's commit, then reads 4 and writes 3 | 3 |
| `SET seats_left = seats_left - 1` | 5 seats | B's update waits, then re-reads the committed row | 3 |

Without a lock, B's write was based on an out-of-date read and overwrote A's booking. `FOR UPDATE` locks the row when it is read, so the second session reads only the latest committed value. When no decision is needed before the write, letting the database evaluate the expression is the simpler fix.

**Deadlock**

Session A updated service 101 then 102; session B updated 102 then 101. Each waited for a lock the other held, PostgreSQL detected the cycle (`ERROR: deadlock detected`), and aborted B. B's `COMMIT` returned `ROLLBACK`. The fix is to lock rows in one consistent order before updating (`SELECT ... ORDER BY service_id FOR UPDATE`). The second session then waits on the first row without holding any lock, so no cycle can form; both bookings completed (101 = 3, 102 = 3). Applications should still retry the whole transaction on a deadlock error.

**Isolation level for reports**

A two-query report (total revenue, then number of days) ran while another session committed a new day between the two queries:

| Isolation level | Revenue query | Day count | Consistent? |
|---|---|---|---|
| Read Committed (default) | £622.50 (14 days) | 15 | No: each statement takes a new snapshot, so the second query sees the new commit |
| Repeatable Read | £622.50 (14 days) | 14 | Yes: one snapshot, taken at the first query, is used for the whole transaction |

Multi-query reports that must agree with each other run under Repeatable Read.

## Findings

**Data profiling**
- The three ticket types in the data (Advance, Anytime, Off-Peak) match the documented values, with no spelling variants.
- The lowest price is £2.00 and there are no zero or negative prices.
- Ticket IDs follow purchase order, so the first rows are all Advance tickets and are not a representative sample.

**Commercial questions**
- Advance tickets are sold only through the App and the Website; none are sold at stations.
- First class tickets were sold on 6 routes, all starting or ending in Leeds or York.
- The two most expensive refunded tickets bought at a station or online (£51.00 and £31.50) were both bought at a station.
- When ranking the top 2 Adult Standard tickets, 2nd and 3rd place are tied at £22.00, so both are reported rather than one being dropped arbitrarily.

**Aggregation analysis**
- Website generated the most revenue from completed tickets (£237.50 from 20 tickets), £16.00 ahead of App (£221.50, also 20 tickets); Station was lowest (£163.50 from 12 tickets).
- 11 of the 16 routes sold at least 3 tickets. York → Leeds and York → Manchester were the busiest (7 tickets each), followed by Leeds ↔ Huddersfield (6 each way).
- Of the 41 valid survey ratings, 31 (76%) were Satisfied (4–5). 19 tickets had no valid response, including all 8 refunded tickets.
- Standard class had a higher average customer rating of 3.91, based on 35 valid survey responses, compared with First class's average of 3.50, based on 6 valid responses. However, this comparison should be treated with caution because First class had a much lower response rate (50%) than Standard class (75%). The smaller number of First class responses means its average may be less representative of all First class passengers' experiences.

**Joins**
- Departures by station: Leeds and York lead with 16 departures each; Bradford and Wakefield have none. Counts total 60, reconciling with the tickets table.
- Advance tickets: Huddersfield and Leeds lead with 6 Advance departures each.
- Data quality: the integrity check found one orphan in the raw load: Wakefield's region code `WYK` had no match in `regions`. It was corrected to `WY` (see Data integrity), and the check now returns no orphans. All ticket origins and destinations match a known station.
- Network structure: Leeds is the hub for four stations; Sheffield's hub is Manchester.
- By region: North Yorkshire has the highest ticket value (£265.00); West Yorkshire has the most departures (27). Humber has no stations.

**Subqueries and CTEs**
- Price: 29 of the 60 tickets sold for more than the network average of £12.61. The most expensive was £51.00 (York → Manchester).
- Customer experience: departures from Huddersfield, Leeds and Manchester received at least one 1–2 star rating.
- Ratings by station: Huddersfield (3.17 from 6 ratings) and York (3.82 from 11) are rated below the network average of 3.85.
- Hub coverage: five stations (Bradford, Huddersfield, Sheffield, Wakefield, York) are not a hub for any station. A `NOT IN` version of this query returns no rows, because `hub_station_code` contains NULL; `NOT EXISTS` is used instead.
- Departures per station: the 5 stations with departures average 12.0 each. Across all 7 stations the average would be 8.6, because Bradford and Wakefield have none, so the figure depends on which stations are included.
- Departures and arrivals: joining tickets to stations twice multiplies the rows (Huddersfield's 11 departures × 9 arrivals = 99). Counting each side before joining gives the correct figures, which reconcile to 60 departures and 60 arrivals. Manchester receives the most arrivals (20).

**Dates, strings and set operations**
- Booking lead time: Advance tickets are bought 18.1 days ahead on average (up to 27 days); Off-Peak and Anytime tickets are bought within 3 days.
- Daily demand: every day from 1 to 14 October had at least one ticket. The busiest day was Saturday 3 October (8 tickets).
- Station directory: all 7 stations are listed with their region. A station with an unmatched region code is labelled "Region unknown" rather than dropped from the list.
- Route balance: all 16 routes sold were also sold in the reverse direction, so there are no one-way routes. This was confirmed with an INTERSECT count, because an empty result alone does not prove the query is correct.
- Network depth: Leeds and Manchester are the only top-level hubs, and every other station is exactly one level below its hub.
- York gaps: York had 16 departures, and no departures on 4 of the 14 days (4, 6, 8 and 14 October). These gaps were found by joining a generated calendar to the tickets.

**Window functions**
- Channel mix by ticket type: Advance revenue comes mainly from the Website (63.1%), Anytime from the App (46.2%) and Off-Peak from station sales (45.7%).
- Station takings: completed station sales built up to £163.50 across 12 tickets between 29 September and 11 October 2026.
- Daily trend: daily completed revenue ranged from £6.00 to £93.50; the 3-day moving average peaked at £71.33 on 11 October. Travel dates after 13 October are under-represented because the data covers purchases up to that date.
- Top price points: Manchester has the highest top price (£33.00); Leeds has two tickets tied at £22.00, so price points are ranked with `DENSE_RANK` to keep its second price point (£17.00).
- Latest sale per station: four stations' latest tickets were completed; Huddersfield's latest (#55) was refunded. Leeds made the most recent sale, on 13 October 2026.
- Month-on-month: completed revenue rose from £220.00 (September purchases) to £402.50 (October purchases), an increase of £182.50.
- Sales gaps: three one-week gaps were found: Leeds and York (week beginning 14 September) and Manchester (week beginning 21 September). Gaps before a station's first sale or after its last are not detectable with this method.
