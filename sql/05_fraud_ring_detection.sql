-- ============================================================
-- Query 4: Fraud Ring Detection (Shared Cards Across Accounts)
-- ============================================================
-- BUSINESS QUESTION:
--   Is any single payment card funding multiple DIFFERENT
--   customer accounts? A normal card maps to one customer;
--   a card reused across several accounts is a classic
--   multi-account abuse / stolen-card-testing signature.
--
-- WHY HAVING (not WHERE):
--   SQL executes in this order: FROM -> WHERE -> GROUP BY -> HAVING.
--   WHERE filters individual rows BEFORE grouping happens, so it
--   has no access to aggregate results like COUNT(DISTINCT ...).
--   HAVING filters GROUPS, after aggregation has already run --
--   which is exactly what we need to say "keep only cards linked
--   to more than one distinct customer."
--
-- WHY COUNT(DISTINCT customer_id), not COUNT(*):
--   If one customer accidentally registered the same card twice,
--   COUNT(*) would overcount it as "2 customers" when it's really
--   one person. COUNT(DISTINCT ...) is the defensive, correct choice.
-- ============================================================

-- Step 1: identify the suspicious cards themselves
WITH fraud_rings AS (
    SELECT
        card_fingerprint,
        COUNT(DISTINCT customer_id) AS distinct_customers
    FROM payment_methods
    GROUP BY card_fingerprint
    HAVING COUNT(DISTINCT customer_id) > 1
)

-- Step 2: drill down into WHO is actually behind each suspicious card
SELECT
    fr.card_fingerprint,
    fr.distinct_customers,
    c.customer_id,
    c.full_name,
    c.city,
    pm.added_date
FROM fraud_rings fr
JOIN payment_methods pm ON pm.card_fingerprint = fr.card_fingerprint
JOIN customers c ON c.customer_id = pm.customer_id
ORDER BY fr.distinct_customers DESC, fr.card_fingerprint, pm.added_date;
