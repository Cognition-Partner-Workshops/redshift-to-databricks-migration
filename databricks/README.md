# Databricks side of run-16

Converted from `sql/`. One folder per migration slice; each is a Databricks Asset Bundle with one paused job.

| Folder | Builds | From |
|---|---|---|
| `slice-0/` | `migration_demo.mig_run16_slice_0.{customers,orders,order_items}` | `sql/ddl/02_core_tables.sql` |
| `slice-1/` | `migration_demo.mig_run16_slice_1.daily_revenue`, report 21 | `sql/etl/10`, `sql/reports/21` |
| `slice-2/` | `migration_demo.mig_run16_slice_2.customer_ltv`, report 20 | `sql/etl/11`, `sql/reports/20` |

Run a file: `python3 databricks/run_sql.py databricks/slice-1/build_daily_revenue.sql run_date=2026-10-27 "source_watermark=2026-10-27 23:59:59"`.

Rebuild and reconcile a slice: `databricks/prove.sh slice-1 daily_revenue databricks/slice-1/build_daily_revenue.sql run_date=2026-10-27 "source_watermark=2026-10-27 23:59:59"`. Results land in `.migration/recon/<slice>/out/`.

Parameters are strings and empty means the default: `run_date` defaults to today (UTC), `source_watermark` to no limit.
