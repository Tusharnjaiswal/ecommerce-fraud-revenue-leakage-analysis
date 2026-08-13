-- ============================================================
-- Query 3: Payment Gateway Failure Rate Ranking
-- ============================================================
-- BUSINESS QUESTION:
--   Which payment gateway fails most often, in which month --
--   specifically, can we prove CCAvenue's outage caused the
--   March 2025 revenue dip found in query 2?
--
-- WHY DENSE_RANK():
--   We want, for EACH month independently, to rank the 4 gateways
--   by failure rate (worst = rank 1). DENSE_RANK (vs RANK) means
--   ties share a rank without skipping the next number -- more
--   intuitive for this kind of business reporting.
--
-- WHY PARTITION BY month (not gateway):
--   We want a fresh "mini competition" every month, comparing the
--   4 gateways against EACH OTHER within that month. Partitioning
--   by gateway instead would rank each gateway's own 18 months
--   against itself -- never comparing gateways to each other,
--   which defeats the purpose.
--
-- COUNT(*) FILTER (WHERE ...):
--   Lets us compute both "total attempts" and "failed attempts"
--   in a single pass over the data, instead of two separate queries.
-- ============================================================

WITH gateway_monthly AS (
    SELECT
        DATE_TRUNC('month', payment_ts) AS month,
        gateway,
        COUNT(*) AS total_attempts,
        COUNT(*) FILTER (WHERE status = 'failed') AS failed_attempts,
        ROUND(
            COUNT(*) FILTER (WHERE status = 'failed')::NUMERIC / COUNT(*) * 100
        , 2) AS failure_rate_pct
    FROM payments
    GROUP BY DATE_TRUNC('month', payment_ts), gateway
)

SELECT
    TO_CHAR(month, 'Mon YYYY') AS month_label,
    gateway,
    total_attempts,
    failed_attempts,
    failure_rate_pct,
    DENSE_RANK() OVER (
        PARTITION BY month
        ORDER BY failure_rate_pct DESC
    ) AS failure_rank
FROM gateway_monthly
ORDER BY month, failure_rank;
