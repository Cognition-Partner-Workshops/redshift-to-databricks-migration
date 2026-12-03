# Reconciliation: converted marts vs live Redshift

Target: Unity Catalog `migration_demo.mart`, built on SQL warehouse `565cd2fd713738c4` from
`migration_demo.core` with the converted SQL under `databricks/`. Source of truth: live Redshift
(`demo-wg` / `demo`) read through the Lakehouse Federation catalog `redshift_src`, and the Redshift
report queries run natively through the Redshift Data API. Recon queries: `recon/01_row_counts.sql`,
`recon/02_aggregates.sql`, `recon/03_row_diffs.sql`, `recon/job/recon_check.sql`.

Source volumes at run time (2026-12-03 ~04:10 UTC): `core.customers` 2,000, `core.orders` 60,767,
`core.order_items` 151,803; no drift between `redshift_src.core` and `migration_demo.core`.

## Run 3 (after the `sales_channel` change): marts and reports GREEN, `core.orders` drifted

`databricks/etl/10_build_daily_revenue.sql` now groups on `RTRIM(sales_channel)`: Redshift ignores
trailing blanks in VARCHAR equality, so `DECODE('web ', 'web', ...)` maps to `ONLINE` there, while a
plain Databricks `CASE` would map it to `RETAIL`. Live values today are `app`, `phone`, `store`, `web`
with no padding, so mart output is unchanged.

Raw output: [`recon/run3_recon.txt`](recon/run3_recon.txt).

| Check | Result |
|---|---|
| Row counts `core.customers` / `core.order_items` / both marts | match |
| Row count `core.orders` | **Redshift 61,167 vs Databricks 60,767** |
| `SUM(order_total)` / `MAX(order_ts)` | **56,122,421.79 / 2026-12-03 04:04:53 vs 56,022,828.05 / 2026-10-26 23:57:13** |
| `customer_ltv.avg_order_value` mismatches | 0 |
| EXCEPT diffs, both marts, both directions | 0 / 0 / 0 / 0 |
| `recon/job/recon_check.sql` | **FAILED** (the `core.orders` count and aggregate above) |
| Reports 20 / 21 / 21 anchored | identical |

The `core.orders` mismatch is source drift, not a conversion defect: 400 new orders (`order_id`
60,768-61,167, `order_ts` 2026-12-02 04:10 to 2026-12-03 04:04, $99,593.74) were appended to
Redshift `core.orders` with `loaded_at` 2026-12-03 04:10:54 UTC, right after run 2 completed. The
Redshift marts have not been rebuilt since, so both mart comparisons still match. Clearing it needs
`migration_demo.core.orders` resynced from `redshift_src.core.orders` and both sides' marts rebuilt.

## Run 2 (first green run)

| Check | Redshift | Databricks | Result |
|---|---|---|---|
| Row count `core.customers` / `core.orders` / `core.order_items` | 2,000 / 60,767 / 151,803 | 2,000 / 60,767 / 151,803 | match |
| Row count `mart.daily_revenue` | 2,920 | 2,920 | match |
| Row count `mart.customer_ltv` | 2,000 | 2,000 | match |
| `SUM(orders.order_total)` / `MAX(order_ts)` | 56,022,828.05 / 2026-10-26 23:57:13 | 56,022,828.05 / 2026-10-26 23:57:13 | match |
| `customer_ltv.avg_order_value` mismatched rows | | | 0 |
| `daily_revenue` EXCEPT diffs (src-only / tgt-only) | | | 0 / 0 |
| `customer_ltv` EXCEPT diffs (src-only / tgt-only) | | | 0 / 0 |
| `recon/job/recon_check.sql` | | | `RECONCILIATION GREEN` |
| Report `20_region_topline` output | 4 rows | 4 rows | identical |
| Report `21_channel_trend` output (today's 30-day window) | 0 rows | 0 rows | identical |
| Report `21_channel_trend` anchored at 2026-10-27 | 60 rows | 60 rows | identical |

The latest order is 2026-10-26, so report 21's live 30-day window is empty on both platforms. To
exercise it on real data it was also run on both platforms with the anchor date pinned to
2026-10-27 (`TRUNC(GETDATE())` / `current_date()` replaced by that date); outputs are identical.

Raw output: [`recon/run2_recon.txt`](recon/run2_recon.txt), reports
`recon/report*_redshift.tsv` vs `recon/run2_report*_databricks.tsv`.

## First run (run 1): FAILED on `daily_revenue` row diffs

Raw output: [`recon/run1_recon.txt`](recon/run1_recon.txt).

| Check | Result |
|---|---|
| Row counts (all 5 tables) | match |
| Aggregates, `avg_mismatch_rows` | match, 0 |
| `daily_revenue` EXCEPT diffs | **1,110 src-only / 1,110 tgt-only** |
| `customer_ltv` EXCEPT diffs | 0 / 0 |
| `recon_check.sql` | GREEN (it checks counts and core aggregates only) |
| Reports 20 / 21 | identical |

The first `recon_check.sql` submission in the run 1 log failed with a parse error because the
runner split the file on a `;` inside a comment; it was resubmitted as one statement and returned
GREEN. The same runner issue hit the first build of `11_build_customer_ltv.sql`
([`recon/run1_build.txt`](recon/run1_build.txt)); comments in `databricks/` no longer contain `;`.

### Diagnosis

Joining the two `daily_revenue` tables on `(order_date, region, channel_group)`
([`recon/run1_diagnosis.txt`](recon/run1_diagnosis.txt)): all 2,920 keys join, `order_count` and
`gross_revenue` match on every row, and `avg_order_value` differs on exactly 1,110 rows, each time by
+0.0001 on Databricks:

| order_date | region | channel | orders | gross_revenue | exact quotient | Redshift | Databricks (run 1) |
|---|---|---|---|---|---|---|---|
| 2025-10-27 | EAST | ONLINE | 18 | 10,629.91 | 590.550556 | 590.5505 | 590.5506 |
| 2025-10-27 | NRTH | RETAIL | 19 | 18,261.87 | 961.151053 | 961.1510 | 961.1511 |
| 2025-10-28 | EAST | ONLINE | 17 | 17,132.97 | 1007.821765 | 1007.8217 | 1007.8218 |

Root cause: Redshift `SUM(DECIMAL(12,2)) / COUNT(...)` returns `NUMERIC(38,4)` and **truncates** the
quotient. The first conversion pinned the type with `CAST(... AS DECIMAL(38,4))`, which on
Databricks **rounds half-up**, so every quotient whose 5th decimal is >= 5 came out 0.0001 high.

### Fix

`databricks/etl/10_build_daily_revenue.sql` now truncates the quotient to 4 dp explicitly
(`SIGN(q) * FLOOR(ABS(q) * 10000) / 10000`, cast to `DECIMAL(38,4)`), matching the truncation
already applied to `AVG` in `11_build_customer_ltv.sql` and report 20. Legacy SQL under `sql/` is
unchanged. Rebuilt both marts and re-ran the full recon (run 2 above): green.
