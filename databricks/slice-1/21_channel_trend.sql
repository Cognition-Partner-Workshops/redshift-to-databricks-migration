-- Converted from sql/reports/21_channel_trend.sql.
-- :run_date replaces GETDATE(); empty means today (UTC).
SELECT
    order_date,
    channel_group,
    SUM(gross_revenue) AS revenue,
    SUM(order_count) AS orders
FROM migration_demo.mig_run16_slice_1.daily_revenue
WHERE order_date >= DATE_ADD(COALESCE(CAST(NULLIF(:run_date, '') AS DATE), CURRENT_DATE()), -30)
GROUP BY order_date, channel_group
ORDER BY order_date, channel_group;
