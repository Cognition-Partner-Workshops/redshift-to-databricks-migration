-- Replaces the PL/pgSQL wrapper mart.sp_refresh_marts() (sql/etl/12_sp_refresh_marts.sql).
-- Databricks SQL has no PL/pgSQL, the nightly refresh runs as a Databricks job with SQL
-- tasks on the serverless warehouse, in order:
--   1. databricks/etl/12_refresh_marts.sql   (this file: housekeeping)
--   2. databricks/etl/10_build_daily_revenue.sql
--   3. databricks/etl/11_build_customer_ltv.sql   (depends_on: 2)
-- Job run history replaces the RAISE INFO start/finish log lines.

DROP TABLE IF EXISTS migration_demo.mart.daily_revenue_stage
