-- ============================================================
-- Query 5: Coupon / Discount Abuse Detection
-- ============================================================
-- BUSINESS QUESTION:
--   Every coupon code has a documented maximum allowed discount
--   (a business rule, stored in coupon_policy). Are any order-items
--   applying a discount ABOVE that policy ceiling? If so, is it
--   concentrated in one coupon (a specific bug) or spread evenly
--   across all coupons (a systemic checkout-validation issue)?
--
-- WHY the business rule lives in its own TABLE, not hardcoded in
-- the query: real companies store policy as data so it can change
-- without a developer rewriting SQL every time. Treating "the rule"
-- as a first-class table is what makes this JOIN possible at all.
--
-- WHY INNER JOIN:
--   Rows with no coupon_code (NULL / no coupon used) naturally have
--   no match in coupon_policy and get excluded -- which is exactly
--   correct, since "no coupon" can't be "coupon abuse."
-- ============================================================

-- Prerequisite: run 03_coupon_policy_table.sql first to create
-- and populate the coupon_policy reference table.

SELECT
    oi.order_item_id,
    oi.order_id,
    oi.coupon_code,
    oi.discount_pct AS applied_discount,
    cp.max_discount_pct AS allowed_max,
    (oi.discount_pct - cp.max_discount_pct) AS excess_discount_pct
FROM order_items oi
INNER JOIN coupon_policy cp ON oi.coupon_code = cp.coupon_code
WHERE oi.discount_pct > cp.max_discount_pct
ORDER BY excess_discount_pct DESC;

-- Business-impact rollup by coupon (run separately or as a second query):
--
-- SELECT
--     oi.coupon_code,
--     COUNT(*) AS abusive_orders,
--     ROUND(AVG(oi.discount_pct - cp.max_discount_pct), 2) AS avg_excess_pct,
--     ROUND(SUM(oi.quantity * oi.unit_price * (oi.discount_pct - cp.max_discount_pct) / 100), 2) AS excess_revenue_leaked
-- FROM order_items oi
-- INNER JOIN coupon_policy cp ON oi.coupon_code = cp.coupon_code
-- WHERE oi.discount_pct > cp.max_discount_pct
-- GROUP BY oi.coupon_code
-- ORDER BY excess_revenue_leaked DESC;
