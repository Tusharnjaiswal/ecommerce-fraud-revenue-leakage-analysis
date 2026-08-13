-- ============================================================
-- Query 1: Duplicate / Double-Charge Detection
-- ============================================================
-- BUSINESS QUESTION:
--   "Are we accidentally charging customers twice for the same order?"
--   (gateway retries that don't dedupe are a common real-world cause)
--
-- WHY LAG() AND NOT A SELF-JOIN:
--   A self-join (payments p1 JOIN payments p2 ON p1.order_id = p2.order_id
--   AND p1.payment_id < p2.payment_id) works but produces duplicate pairs
--   and gets expensive as the table grows, since it's a row x row comparison.
--   LAG() does one pass over the data, per partition -- O(n) instead of O(n^2),
--   and reads naturally as "compare this row to the one before it."
--   This performance argument is worth saying out loud in an interview.
--
-- LOGIC:
--   1. Filter to successful payments only (a failed + retry isn't "leakage").
--   2. Partition by order_id, order by payment_ts.
--   3. LAG(amount) and LAG(payment_ts) pull the previous successful payment's
--      amount/time into the current row.
--   4. Flag as duplicate if: same amount AND within 5 minutes of the prior charge.
-- ============================================================

WITH successful_payments AS (
    SELECT
        payment_id,
        order_id,
        amount,
        payment_ts,
        gateway
    FROM payments
    WHERE status = 'success'
),

payment_with_lag AS (
    SELECT
        payment_id,
        order_id,
        amount,
        payment_ts,
        gateway,
        LAG(amount)      OVER (PARTITION BY order_id ORDER BY payment_ts) AS prev_amount,
        LAG(payment_ts)  OVER (PARTITION BY order_id ORDER BY payment_ts) AS prev_ts
    FROM successful_payments
),

flagged AS (
    SELECT
        *,
        (prev_amount = amount
         AND payment_ts - prev_ts <= INTERVAL '5 minutes') AS is_duplicate
    FROM payment_with_lag
)

SELECT
    order_id,
    payment_id,
    gateway,
    amount,
    payment_ts,
    prev_ts,
    EXTRACT(EPOCH FROM (payment_ts - prev_ts)) / 60 AS minutes_since_prev_charge
FROM flagged
WHERE is_duplicate = TRUE
ORDER BY order_id;
