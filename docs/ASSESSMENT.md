# Redshift → Databricks Migration Assessment

Scope: every SQL asset under `sql/` (7 files: 2 DDL, 3 ETL, 2 BI reports) for the
order-analytics warehouse on Redshift Serverless (`demo-wg` / `demo`, us-east-1),
targeting Unity Catalog `migration_demo` on a Databricks serverless SQL warehouse.
Findings marked **measured** were reproduced against live Redshift and the
backfilled Delta tables in `migration_demo.core`.

## Summary risk table

| Rank | Asset | Risk | Redshift-specific features | Why it is hard to migrate faithfully |
|---|---|---|---|---|
| 1 | `sql/etl/10_build_daily_revenue.sql` | **Critical** | CHAR blank-padded compare, `TRUNC`, `DECODE`, `GETDATE`, DECIMAL division, `DISTSTYLE ALL`/`SORTKEY` CTAS | `order_status <> 'CANCELLED  '` silently stops filtering on Databricks: 10,190 cancelled orders ($9,408,910.83) would flow into revenue (**measured**) |
| 2 | `sql/etl/11_build_customer_ltv.sql` | **Critical** | CHAR blank-padded compare, `AVG(DECIMAL)` truncation, `DATEDIFF(day, ts, ts)`, `DISTKEY`/`SORTKEY` CTAS | Same cancelled-order leak; `avg_order_value` differs at the cent (Redshift truncates); `active_days` differs for 1,001 of 2,000 customers if translated literally (**measured**) |
| 3 | `sql/ddl/02_core_tables.sql` | **High** | `IDENTITY(1,1)`, `CHAR(n)`, `DEFAULT GETDATE()`, `DISTSTYLE KEY`/`DISTKEY`, `SORTKEY`/`COMPOUND SORTKEY`, `SMALLINT` | Surrogate-key generation, CHAR padding and column defaults all change behaviour; physical layout must be redesigned (liquid clustering) |
| 4 | `sql/etl/12_sp_refresh_marts.sql` | **Medium** | PL/pgSQL stored procedure, `RAISE INFO`, `GETDATE`, `$$ … $$ LANGUAGE plpgsql` | No PL/pgSQL on Databricks; orchestration moves to a Databricks job (logic itself is trivial) |
| 5 | `sql/reports/21_channel_trend.sql` | **Medium** | `DATEADD`, `TRUNC(GETDATE())` | Date-window functions need rewriting; output depends on rank-1 mart |
| 6 | `sql/reports/20_region_topline.sql` | **Low** | none directly (ANSI aggregate) | Inherits the `AVG` truncation and CHAR issues from rank-2 mart; `AVG(avg_order_value)` re-truncates on Redshift |
| 7 | `sql/ddl/01_schemas.sql` | **Low** | none | `CREATE SCHEMA` maps 1:1 to `migration_demo.core` / `migration_demo.mart` |

Feature-level ranking (hardest first): CHAR blank-padding semantics → DECIMAL
`AVG`/division semantics → `DATEDIFF` boundary semantics → `IDENTITY` →
stored procedure → `GETDATE`/`TRUNC`/`DATEADD` → `DECODE` → `DISTKEY`/`SORTKEY`.

## Inventory

| File | Type | Objects | Reads | Writes | Run cadence |
|---|---|---|---|---|---|
| `sql/ddl/01_schemas.sql` | DDL | schemas `core`, `mart` | – | – | one-off |
| `sql/ddl/02_core_tables.sql` | DDL | `core.customers`, `core.orders`, `core.order_items` | – | core tables | one-off |
| `sql/etl/10_build_daily_revenue.sql` | ETL (DROP + CTAS) | `mart.daily_revenue` | `core.orders`, `core.customers` | `mart.daily_revenue` | nightly, step 1 |
| `sql/etl/11_build_customer_ltv.sql` | ETL (DROP + CTAS) | `mart.customer_ltv` | `core.orders`, `core.customers` | `mart.customer_ltv` | nightly, step 2 |
| `sql/etl/12_sp_refresh_marts.sql` | Stored procedure | `mart.sp_refresh_marts()` | – | drops `mart.daily_revenue_stage` | nightly wrapper |
| `sql/reports/20_region_topline.sql` | BI query | – | `mart.customer_ltv` | – | dashboard |
| `sql/reports/21_channel_trend.sql` | BI query | – | `mart.daily_revenue` | – | dashboard |

Lineage: `core.customers` + `core.orders` → (`10`) `mart.daily_revenue` → `21`;
`core.customers` + `core.orders` → (`11`) `mart.customer_ltv` → `20`.
`core.order_items` is not consumed by any ETL or report today.

Source volumes (live Redshift): `core.customers` 2,000 rows, `core.orders` 60,767,
`core.order_items` 151,803.

## Findings by feature

### 1. CHAR blank-padding semantics — Critical
- `order_status CHAR(10)`, `region CHAR(4)`, `customer_code CHAR(12)`, `sku CHAR(16)`.
- Redshift stores CHAR values blank-padded and **ignores trailing blanks when
  comparing**, so `order_status <> 'CANCELLED  '` (two trailing blanks) excludes
  `'CANCELLED '` rows.
- Federation lands CHAR as `STRING` **with the padding kept** (`length(order_status) = 10`
  for every row). A STRING compare is exact, so the same predicate excludes nothing.
- Measured: rows passing the ETL filter are 50,577 on Redshift vs 60,767 on
  Databricks. 10,190 cancelled orders worth $9,408,910.83 would be counted as revenue.
- `region` and `customer_code` values fill their full width (all 4 / 12 chars), so
  they are unaffected today; any shorter future value would carry padding into joins
  and group keys.
- **Fix:** trim CHAR columns once at the core layer
  (`RTRIM(order_status) AS order_status`, same for `region`, `customer_code`, `sku`)
  and write predicates against the trimmed value (`order_status <> 'CANCELLED'`).
  Do not rely on literal padding in any predicate.

### 2. DECIMAL AVG / division semantics — Critical
- Redshift `AVG(DECIMAL(12,2))` returns the input scale and **truncates**:
  `AVG(order_total)` = 921.92. Databricks returns `decimal(16,6)` = 921.928482; the
  correctly rounded value is 921.93 (**measured**).
- `SUM(order_total) / COUNT(...)` (daily_revenue `avg_order_value`) returns scale 4 on
  Redshift (921.9284) and `decimal(38,18)` on Databricks (921.928481741734823177).
- Impact: `mart.customer_ltv.avg_order_value`, `mart.daily_revenue.avg_order_value`
  and the region topline `aov` will not reconcile to the cent without an explicit rule.
- **Fix:** agree the business rule (truncate vs round half-up) and make it explicit:
  `CAST(TRUNC(AVG(order_total), 2) AS DECIMAL(12,2))` to reproduce Redshift, or
  `CAST(ROUND(AVG(order_total), 2) AS DECIMAL(12,2))` for correct rounding. Same for
  the division in `10_`.

### 3. DATEDIFF boundary semantics — High
- Redshift `DATEDIFF(day, ts1, ts2)` counts **day boundaries crossed**. Databricks
  `datediff(DAY, ts1, ts2)` (alias of `timestampdiff`) counts **whole 24-hour units
  elapsed**.
- Measured on `customer_ltv.active_days`: literal translation gives 650,466 total
  days vs 651,467 on Redshift; 1,001 of 2,000 customers differ by one day.
- **Fix:** `datediff(CAST(MAX(order_ts) AS DATE), CAST(MIN(order_ts) AS DATE))`
  reproduces Redshift exactly (651,467, measured).

### 4. IDENTITY columns — High
- `customer_id`, `order_id`, `order_item_id` are `IDENTITY(1,1)`.
- CTAS through federation lands them as plain `INT`/`BIGINT`; identity generation is lost.
- Redshift IDENTITY values are unique but not guaranteed gap-free or ordered;
  downstream logic must not assume contiguity on either platform.
- **Fix:** during backfill/cutover keep source keys. If Databricks becomes the
  system of record, define `BIGINT GENERATED BY DEFAULT AS IDENTITY (START WITH <max+1>)`
  so backfilled keys are preserved and new keys do not collide.

### 5. Stored procedure — Medium
- `mart.sp_refresh_marts()` is PL/pgSQL with `RAISE INFO` logging; actual mart
  builds run as separate scheduler steps (`10` → `11`).
- **Fix:** replace with a Databricks job: tasks `daily_revenue` → `customer_ltv`
  (SQL tasks on the serverless warehouse), with job run history replacing
  `RAISE INFO`. The `daily_revenue_stage` drop becomes `DROP TABLE IF EXISTS`.

### 6. GETDATE / TRUNC / DATEADD / DECODE — Medium
| Redshift | Databricks SQL | Note |
|---|---|---|
| `GETDATE()` | `current_timestamp()` | Redshift returns UTC without time zone; Databricks follows session time zone (warehouse is `Etc/UTC`). Pin `SET TIME ZONE 'UTC'` in jobs. |
| `TRUNC(ts)` | `CAST(ts AS DATE)` / `to_date(ts)` | Databricks `trunc()` takes a date + format and returns a date; no one-arg form. |
| `TRUNC(GETDATE())` | `current_date()` | |
| `DATEADD(day, -30, d)` | `date_add(d, -30)` or `dateadd(DAY, -30, d)` | |
| `DECODE(x, a, r1, b, r2, default)` | `CASE x WHEN a THEN r1 WHEN b THEN r2 ELSE default END` | `decode()` exists on Databricks but `CASE` is unambiguous. Live `sales_channel` values are `app`, `phone`, `store`, `web` — no NULLs today, but `DECODE` treats NULL = NULL and `CASE` does not. |
| `DEFAULT GETDATE()` | `DEFAULT current_timestamp()` | Requires Delta table feature `allowColumnDefaults`. |

### 7. DISTKEY / SORTKEY / DISTSTYLE — Low (functional), Medium (performance)
- No functional effect, but every DDL and CTAS carries them and they will not parse
  on Databricks.
- **Fix:** drop the clauses; use liquid clustering: `core.orders CLUSTER BY (order_ts, customer_id)`,
  `core.order_items CLUSTER BY (order_id)`, `core.customers CLUSTER BY (customer_id)`.
  `DISTSTYLE ALL` on `mart.daily_revenue` has no equivalent and is unnecessary at this size.

### 8. Type mapping observed via federation
| Redshift | Delta (as landed) | Action |
|---|---|---|
| `CHAR(n)` | `STRING` (padding kept) | trim at core layer (finding 1) |
| `VARCHAR(n)` | `STRING` | none; length no longer enforced |
| `SMALLINT` (`quantity`) | `INT` | acceptable widening |
| `DECIMAL(p,s)` | `DECIMAL(p,s)` | none |
| `TIMESTAMP` | `TIMESTAMP` | values identical in UTC (verified min/max) |
| `INTEGER/BIGINT IDENTITY` | `INT/BIGINT` | finding 4 |

## Migration plan

1. **Core backfill (done):** CTAS via Lakehouse Federation (`redshift_src` → `migration_demo.core`),
   verified with `scripts/verify_backfill.py`.
2. **Core normalisation:** trimmed CHAR columns, identity strategy, clustering keys.
3. **Marts:** rewrite `10_` and `11_` as `CREATE OR REPLACE TABLE migration_demo.mart.*`
   with the fixes above; reconcile row counts and aggregates to the cent against Redshift marts.
4. **Reports:** rewrite `20_`/`21_` date functions; parity-check dashboard outputs.
5. **Orchestration:** Databricks job replacing `sp_refresh_marts` and the scheduler.
6. **Cutover:** incremental sync of `core.*` (append-only, `loaded_at` watermark) until switch.
