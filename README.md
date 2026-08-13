# E-Commerce Revenue Leakage & Fraud Analysis

**SQL (PostgreSQL) analysis project detecting duplicate charges, payment gateway failures, fraud rings, and coupon abuse in an e-commerce dataset — with every finding validated against known ground truth.**

---

## Problem Statement

Generic SQL portfolio projects answer questions like *"who is the top customer?"* — interesting to write, but with no real business stakes. This project instead asks the questions a finance/risk team actually needs answered:

- Are we accidentally charging customers twice for the same order?
- Which payment gateway is unreliable, and is it costing us revenue?
- Is a single stolen/shared card funding multiple customer accounts?
- Are discount coupons being abused beyond their approved policy?

Each answer is expressed not just as a row count, but as a **rupee figure a VP or Director can act on** — and each is validated against a known, planted ground truth rather than taken on faith.

## Why Synthetic Data (and why that's a strength, not a shortcut)

The dataset is generated (`scripts/generate_data.py`, seeded for reproducibility) rather than downloaded, because **the generator plants exact, known anomalies** — a specific count of duplicate charges, a specific gateway outage window, specific fraud rings. This means every query's output can be checked against a known-correct answer, turning "I ran a query" into "I validated a query." See [`docs/GROUND_TRUTH.md`](docs/GROUND_TRUTH.md) for the full answer key.

## Schema

```mermaid
erDiagram
  CUSTOMERS ||--o{ PAYMENT_METHODS : owns
  CUSTOMERS ||--o{ ORDERS : places
  ORDERS ||--|{ ORDER_ITEMS : contains
  ORDERS ||--o{ PAYMENTS : "charged via"
  ORDERS ||--o{ REFUNDS : "may have"
  PAYMENT_METHODS ||--o{ PAYMENTS : funds
  PRODUCTS ||--o{ ORDER_ITEMS : "sold as"
  ORDER_ITEMS ||--o| COUPON_POLICY : "references"

  CUSTOMERS {
    int customer_id PK
    string full_name
    string city
    date signup_date
  }
  PAYMENT_METHODS {
    int payment_method_id PK
    int customer_id FK
    string card_fingerprint
    string card_type
  }
  ORDERS {
    int order_id PK
    int customer_id FK
    timestamp order_date
    string order_status
  }
  ORDER_ITEMS {
    int order_item_id PK
    int order_id FK
    int product_id FK
    numeric discount_pct
    string coupon_code
  }
  PAYMENTS {
    int payment_id PK
    int order_id FK
    int payment_method_id FK
    numeric amount
    timestamp payment_ts
    string gateway
    string status
  }
  PRODUCTS {
    int product_id PK
    string category
    numeric unit_price
  }
  REFUNDS {
    int refund_id PK
    int order_id FK
    numeric refund_amount
  }
  COUPON_POLICY {
    string coupon_code PK
    numeric max_discount_pct
  }
```

`payments` is deliberately separate from `orders` — one order can have multiple payment attempts, which is what makes duplicate-charge detection a SQL problem rather than something hidden in application logs. `card_fingerprint` lives on `payment_methods` so the same physical card can be traced across multiple customer accounts.

## Key Findings

| # | Finding | Technique | Result |
|---|---|---|---|
| 1 | **Duplicate charges** — same order charged twice within 5 minutes | `LAG()`, row-to-row, `PARTITION BY order_id` | 383 orders, **₹84.3L leaked** (3.9% of revenue) |
| 2 | **Month-over-month revenue** — which dips are seasonal vs. abnormal | `LAG()` over aggregated monthly totals | Oct 2024 festive spike (+73.7%); **Mar 2025 abnormal dip (-22.1%)** |
| 3 | **Gateway failure ranking** — which gateway is unreliable, and when | `DENSE_RANK()`, `PARTITION BY month`, `COUNT(...) FILTER (...)` | CCAvenue hit **38.2% failure rate** in Mar 2025 — explains the finding above |
| 4 | **Fraud rings** — one card funding multiple accounts | `GROUP BY` + `HAVING COUNT(DISTINCT ...)` | 15 rings, 65 accounts flagged for review |
| 5 | **Coupon abuse** — discounts applied above policy ceiling | `INNER JOIN` against a business-rule table | 596 order-items, **₹24.9L leaked**, evenly spread across coupons (systemic, not one bad coupon) |
| 6 | **Consolidated summary** | `UNION ALL` across all findings | **₹1.09 crore confirmed leakage** + 65 flagged accounts under review |

Full queries with inline commentary explaining *why* each technique was chosen are in [`sql/`](sql/).

## Sample Query — Duplicate Charge Detection

```sql
WITH successful_payments AS (
    SELECT payment_id, order_id, amount, payment_ts
    FROM payments
    WHERE status = 'success'
),
payment_with_lag AS (
    SELECT
        payment_id, order_id, amount, payment_ts,
        LAG(amount)     OVER (PARTITION BY order_id ORDER BY payment_ts) AS prev_amount,
        LAG(payment_ts) OVER (PARTITION BY order_id ORDER BY payment_ts) AS prev_ts
    FROM successful_payments
)
SELECT order_id, payment_id, amount, payment_ts, prev_ts
FROM payment_with_lag
WHERE prev_amount = amount
  AND payment_ts - prev_ts <= INTERVAL '5 minutes'
ORDER BY order_id;
```

`LAG()` avoids an O(n²) self-join: partitioned by `order_id` and ordered by time, it pulls the previous successful payment's amount/timestamp into the current row in a single sorted pass, so a plain `WHERE` can then compare same-amount, close-in-time pairs directly.

## Methodology Notes (worth reading before an interview)

- **Confirmed leakage vs. risk exposure vs. at-risk revenue** are treated as three different categories, not lumped together — overstating "losses" by counting flagged-but-unconfirmed fraud as hard loss would be a credibility problem in front of a technical interviewer, so the final summary keeps them separate.
- **Every finding was validated against planted ground truth** before being trusted (e.g., the duplicate-charge query returns exactly 383 rows, matching the number planted by the generator).
- A documented false-positive limitation exists in the duplicate-charge rule (a genuine repeat purchase of an identical-priced item within 5 minutes would also be flagged) — acknowledging this explicitly is intentional; a good analyst states the limits of their own rule.

## Repo Structure

```
sql/
  01_schema.sql
  02_duplicate_transactions.sql
  03_mom_revenue_growth.sql
  04_gateway_failure_ranking.sql
  05_fraud_ring_detection.sql
  06_coupon_policy_table.sql
  07_coupon_abuse_detection.sql
  08_business_impact_summary.sql
scripts/
  generate_data.py        -- reproducible synthetic data generator (seeded)
data/
  ecommerce_fraud_full_dump.sql   -- full DB dump (schema + data), ready to restore
docs/
  GROUND_TRUTH.md          -- the answer key used to validate every query
SETUP.md                   -- how to restore the database locally
```

## Setup

See [`SETUP.md`](SETUP.md) for restoring the database in your own PostgreSQL instance (~2 minutes).

## AI Productivity Note

This project's SQL logic, business framing, and validation were developed interactively with Claude (Anthropic) as a learning/pair-analysis tool — used to design the schema, generate a reproducible synthetic dataset with known ground truth for validation, and to work through each query's reasoning (why a window function was needed, why a specific partition/order choice was correct, common bugs like `TO_CHAR` silently collapsing the year in a `GROUP BY`). Every query was independently re-derived and validated against the planted ground truth, not accepted as-is — the goal was to build genuine understanding of the CTE / window-function reasoning underneath each result, not just a working query.
