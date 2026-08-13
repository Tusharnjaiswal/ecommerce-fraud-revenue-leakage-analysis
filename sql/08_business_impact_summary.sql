-- ============================================================
-- Query 6: Business Impact Summary (Executive Dashboard Foundation)
-- ============================================================
-- Combines all 4 findings into one table using UNION ALL.
-- Each SELECT must return the same number/type of columns.
--
-- IMPORTANT DISTINCTION (say this in interviews):
--   - "Confirmed leakage" = money that has definitely already left
--     incorrectly (duplicate charges, coupon abuse over policy)
--   - "Risk exposure" = suspicious pattern flagged for investigation,
--     not yet a confirmed loss (fraud ring accounts)
--   - "At-risk / blocked revenue" = revenue that COULD have been lost
--     due to an operational issue, but customers may have retried
--     successfully (gateway outage)
-- Treating all four as identical "losses" would overstate the case
-- and undermine credibility with a technical interviewer.
-- ============================================================

SELECT
    'Duplicate Charges' AS finding,
    'Confirmed Leakage' AS category,
    COUNT(*) AS row_count,
    ROUND(SUM(amount), 2) AS revenue_impact
FROM (
    SELECT amount
    FROM (
        SELECT
            amount,
            LAG(amount) OVER (PARTITION BY order_id ORDER BY payment_ts) AS prev_amount,
            LAG(payment_ts) OVER (PARTITION BY order_id ORDER BY payment_ts) AS prev_ts,
            payment_ts
        FROM payments
        WHERE status = 'success'
    ) t
    WHERE amount = prev_amount AND payment_ts - prev_ts <= INTERVAL '5 minutes'
) dup

UNION ALL

SELECT
    'Coupon Discount Abuse' AS finding,
    'Confirmed Leakage' AS category,
    COUNT(*) AS row_count,
    ROUND(SUM(oi.quantity * oi.unit_price * (oi.discount_pct - cp.max_discount_pct) / 100), 2) AS revenue_impact
FROM order_items oi
INNER JOIN coupon_policy cp ON oi.coupon_code = cp.coupon_code
WHERE oi.discount_pct > cp.max_discount_pct

UNION ALL

SELECT
    'Fraud Ring Accounts' AS finding,
    'Risk Exposure (Needs Investigation)' AS category,
    COUNT(DISTINCT pm.customer_id) AS row_count,
    NULL AS revenue_impact   -- deliberately NULL: not a confirmed loss, needs manual review
FROM payment_methods pm
WHERE pm.card_fingerprint IN (
    SELECT card_fingerprint FROM payment_methods
    GROUP BY card_fingerprint HAVING COUNT(DISTINCT customer_id) > 1
)

UNION ALL

SELECT
    'Gateway Outage Blocked Revenue (CCAvenue, Mar-Apr 2025)' AS finding,
    'At-Risk Revenue (Customer May Have Retried)' AS category,
    COUNT(*) AS row_count,
    ROUND(SUM(amount), 2) AS revenue_impact
FROM payments
WHERE gateway = 'ccavenue'
  AND status = 'failed'
  AND payment_ts BETWEEN '2025-03-01' AND '2025-04-15'

ORDER BY revenue_impact DESC NULLS LAST;
