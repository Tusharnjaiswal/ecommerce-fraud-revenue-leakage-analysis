-- ============================================================
-- Query 2: Month-over-Month Revenue Growth
-- ============================================================
-- BUSINESS QUESTION:
--   Which months grew, which declined, and which declines were
--   "expected" (seasonal) vs "abnormal" (needs investigation)?
--
-- WHY TWO CTEs (aggregate, then window):
--   You cannot GROUP BY and window-function over the ungrouped
--   result in the same breath. First collapse payments down to
--   one row per month (GROUP BY), THEN window over that already-
--   aggregated result (LAG). This "aggregate first, window second"
--   pattern is extremely common in analytics SQL.
--
-- WHY DATE_TRUNC AND NOT TO_CHAR(..., 'Mon') FOR GROUPING:
--   TO_CHAR(payment_ts, 'Mon') collapses the YEAR away -- Jan 2024
--   and Jan 2025 both become the string 'Jan' and get merged into
--   one group. DATE_TRUNC('month', payment_ts) keeps year+month
--   together, so multi-year data aggregates correctly. TO_CHAR is
--   only safe to use for DISPLAY formatting, wrapped around the
--   DATE_TRUNC value, never for the GROUP BY / ORDER BY itself.
-- ============================================================

WITH monthly_revenue AS (
    SELECT
        DATE_TRUNC('month', payment_ts) AS month,
        SUM(amount) AS revenue
    FROM payments
    WHERE status = 'success'
    GROUP BY DATE_TRUNC('month', payment_ts)
),

with_lag AS (
    SELECT
        month,
        revenue,
        LAG(revenue) OVER (ORDER BY month) AS prev_month_revenue
        -- No PARTITION BY here: unlike order_id in query 1, there's
        -- no independent "group" to keep separate -- it's one
        -- continuous company-wide revenue timeline.
    FROM monthly_revenue
)

SELECT
    TO_CHAR(month, 'Mon YYYY') AS month_label,   -- display formatting only
    revenue,
    prev_month_revenue,
    ROUND(
        (revenue - prev_month_revenue) / prev_month_revenue * 100
        -- Parentheses matter: SQL respects normal operator precedence
        -- (division/multiplication before subtraction), so the
        -- subtraction MUST be grouped or the formula silently breaks.
    , 2) AS mom_growth_pct
FROM with_lag
ORDER BY month;
