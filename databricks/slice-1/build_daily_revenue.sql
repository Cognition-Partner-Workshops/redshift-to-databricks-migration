-- slice-1: nightly full refresh of daily_revenue.
-- Converted from sql/etl/10_build_daily_revenue.sql.
-- Parameters (strings; empty means the default):
--   :run_date          the day the job runs for; replaces GETDATE(). Default: today (UTC).
--   :source_watermark  only use orders loaded up to this timestamp. Default: no limit.
-- Redshift truncates decimal division to scale 4; CAST alone would round, so truncate first.
-- TRUNC(ts) -> CAST(ts AS DATE); DECODE -> CASE; CHAR literal 'CANCELLED  ' -> 'CANCELLED'.
CREATE SCHEMA IF NOT EXISTS migration_demo.mig_run16_slice_1;

CREATE OR REPLACE TABLE migration_demo.mig_run16_slice_1.daily_revenue
CLUSTER BY (order_date)
AS
SELECT
    CAST(o.order_ts AS DATE) AS order_date,
    c.region,
    CASE WHEN o.sales_channel IN ('web', 'app') THEN 'ONLINE' ELSE 'RETAIL' END AS channel_group,
    COUNT(DISTINCT o.order_id) AS order_count,
    CAST(SUM(o.order_total) AS DECIMAL(38,2)) AS gross_revenue,
    CAST(CASE WHEN SUM(o.order_total) < 0
              THEN CEIL(SUM(o.order_total) / NULLIF(COUNT(DISTINCT o.order_id), 0) * 10000)
              ELSE FLOOR(SUM(o.order_total) / NULLIF(COUNT(DISTINCT o.order_id), 0) * 10000)
         END / 10000 AS DECIMAL(38,4)) AS avg_order_value
FROM migration_demo.mig_run16_slice_0.orders o
JOIN migration_demo.mig_run16_slice_0.customers c ON c.customer_id = o.customer_id
WHERE o.order_status <> 'CANCELLED'
  AND o.order_ts < COALESCE(CAST(NULLIF(:run_date, '') AS DATE), CURRENT_DATE())
  AND (NULLIF(:source_watermark, '') IS NULL
       OR o.loaded_at <= CAST(:source_watermark AS TIMESTAMP_NTZ))
GROUP BY 1, 2, 3;
