-- slice-2: nightly full refresh of customer_ltv.
-- Converted from sql/etl/11_build_customer_ltv.sql.
-- Parameter (string; empty means the default):
--   :source_watermark  only use orders loaded up to this timestamp. Default: no limit.
-- Redshift AVG on DECIMAL(12,2) truncates to scale 2; Databricks AVG keeps more digits, so truncate.
-- DATEDIFF(day, a, b) counts calendar-day boundaries -> DATEDIFF(DATE(b), DATE(a)).
CREATE SCHEMA IF NOT EXISTS migration_demo.mig_run16_slice_2;

CREATE OR REPLACE TABLE migration_demo.mig_run16_slice_2.customer_ltv
CLUSTER BY (customer_id)
AS
SELECT
    c.customer_id,
    c.customer_code,
    c.region,
    MIN(o.order_ts) AS first_order_ts,
    MAX(o.order_ts) AS last_order_ts,
    COUNT(o.order_id) AS lifetime_orders,
    CAST(SUM(o.order_total) AS DECIMAL(38,2)) AS lifetime_revenue,
    CAST(CASE WHEN SUM(o.order_total) < 0
              THEN CEIL(SUM(o.order_total) / COUNT(o.order_total) * 100)
              ELSE FLOOR(SUM(o.order_total) / COUNT(o.order_total) * 100)
         END / 100 AS DECIMAL(38,2)) AS avg_order_value,
    CAST(DATEDIFF(CAST(MAX(o.order_ts) AS DATE), CAST(MIN(o.order_ts) AS DATE)) AS BIGINT)
        AS active_days
FROM migration_demo.mig_run16_slice_0.customers c
JOIN migration_demo.mig_run16_slice_0.orders o ON o.customer_id = c.customer_id
WHERE o.order_status <> 'CANCELLED'
  AND (NULLIF(:source_watermark, '') IS NULL
       OR o.loaded_at <= CAST(:source_watermark AS TIMESTAMP_NTZ))
GROUP BY c.customer_id, c.customer_code, c.region;
