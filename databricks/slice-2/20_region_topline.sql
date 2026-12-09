-- Converted from sql/reports/20_region_topline.sql.
SELECT
    region,
    COUNT(*) AS customers,
    SUM(lifetime_revenue) AS revenue,
    AVG(avg_order_value) AS aov
FROM migration_demo.mig_run16_slice_2.customer_ltv
GROUP BY region
ORDER BY revenue DESC;
