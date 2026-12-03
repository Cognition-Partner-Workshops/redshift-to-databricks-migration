-- BI report: region topline (consumed by the exec dashboard)
-- Converted from sql/reports/20_region_topline.sql. AVG over DECIMAL(38,2) truncates to
-- scale 2 on Redshift, reproduced explicitly here.
SELECT
    region,
    COUNT(*)                    AS customers,
    SUM(lifetime_revenue)       AS revenue,
    CAST(SIGN(AVG(avg_order_value)) * FLOOR(ABS(AVG(avg_order_value)) * 100) / 100 AS DECIMAL(38,2))
                                AS aov
FROM migration_demo.mart.customer_ltv
GROUP BY region
ORDER BY revenue DESC
