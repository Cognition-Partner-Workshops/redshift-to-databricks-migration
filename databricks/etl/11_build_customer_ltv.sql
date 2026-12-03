-- Nightly ETL: rebuild migration_demo.mart.customer_ltv.
-- Converted from sql/etl/11_build_customer_ltv.sql (Redshift).
--   DROP + CTAS              -> CREATE OR REPLACE TABLE
--   DISTKEY / SORTKEY        -> dropped
--   CHAR(10) padded compare  -> RTRIM(order_status) <> 'CANCELLED'
--   AVG(DECIMAL(12,2))       -> Redshift returns the input scale and truncates, Databricks
--                               returns DECIMAL(16,6). Truncate to 2 dp explicitly.
--   DATEDIFF(day, ts1, ts2)  -> Redshift counts day boundaries crossed, Databricks
--                               datediff(DAY, ts, ts) counts whole 24h units. Diff the dates.

CREATE OR REPLACE TABLE migration_demo.mart.customer_ltv AS
SELECT
    c.customer_id,
    c.customer_code,
    c.region,
    MIN(o.order_ts)                                     AS first_order_ts,
    MAX(o.order_ts)                                     AS last_order_ts,
    COUNT(o.order_id)                                   AS lifetime_orders,
    CAST(SUM(o.order_total) AS DECIMAL(38,2))           AS lifetime_revenue,
    CAST(SIGN(AVG(o.order_total)) * FLOOR(ABS(AVG(o.order_total)) * 100) / 100 AS DECIMAL(38,2))
                                                        AS avg_order_value,
    CAST(datediff(CAST(MAX(o.order_ts) AS DATE), CAST(MIN(o.order_ts) AS DATE)) AS BIGINT)
                                                        AS active_days
FROM migration_demo.core.customers c
JOIN migration_demo.core.orders o ON o.customer_id = c.customer_id
WHERE RTRIM(o.order_status) <> 'CANCELLED'
GROUP BY c.customer_id, c.customer_code, c.region
