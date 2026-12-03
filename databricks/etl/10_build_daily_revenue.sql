-- Nightly ETL: rebuild migration_demo.mart.daily_revenue from migration_demo.core.orders.
-- Converted from sql/etl/10_build_daily_revenue.sql (Redshift).
--   DROP + CTAS             -> CREATE OR REPLACE TABLE (atomic swap)
--   DISTSTYLE ALL / SORTKEY -> dropped (no equivalent needed at this size)
--   TRUNC(ts)               -> CAST(ts AS DATE)
--   DECODE(...)             -> CASE RTRIM(sales_channel) (Redshift ignores trailing blanks in
--                              VARCHAR equality, NULL falls to 'RETAIL' in both)
--   TRUNC(GETDATE())        -> current_date() (warehouse session time zone is UTC)
--   CHAR(10) padded compare -> RTRIM(order_status) <> 'CANCELLED' (federation keeps the
--                              CHAR padding, so the literal 'CANCELLED  ' would match nothing)
--   result types pinned to the Redshift mart types: SUM -> DECIMAL(38,2), AOV -> DECIMAL(38,4)
--   DECIMAL division        -> Redshift truncates the quotient to scale 4, a plain CAST to
--                              DECIMAL(38,4) rounds half-up. Truncate explicitly.

CREATE OR REPLACE TABLE migration_demo.mart.daily_revenue AS
SELECT
    CAST(o.order_ts AS DATE)                            AS order_date,
    c.region,
    CASE RTRIM(o.sales_channel)
        WHEN 'web' THEN 'ONLINE'
        WHEN 'app' THEN 'ONLINE'
        ELSE 'RETAIL'
    END                                                 AS channel_group,
    COUNT(DISTINCT o.order_id)                          AS order_count,
    CAST(SUM(o.order_total) AS DECIMAL(38,2))           AS gross_revenue,
    CAST(SIGN(SUM(o.order_total) / NULLIF(COUNT(DISTINCT o.order_id), 0))
         * FLOOR(ABS(SUM(o.order_total) / NULLIF(COUNT(DISTINCT o.order_id), 0)) * 10000) / 10000
         AS DECIMAL(38,4))
                                                        AS avg_order_value
FROM migration_demo.core.orders o
JOIN migration_demo.core.customers c ON c.customer_id = o.customer_id
WHERE RTRIM(o.order_status) <> 'CANCELLED'
  AND o.order_ts < current_date()
GROUP BY 1, 2, 3
