# E-Commerce Revenue Leakage & Fraud Analysis — Setup

## What's in this folder
- `ecommerce_fraud_full_dump.sql` — full database (schema + all data). Load this and you're ready to query.
- `01_schema.sql` — just the table definitions, for reference/reading.
- `generate_data.py` — the script that generated the data, with the fraud patterns documented in comments. Re-run it if you ever want a fresh dataset (same seed = same data, reproducible).
- `sql/` — the analysis queries we build together, one file per query.

## Loading the dump into your own PostgreSQL

1. **Install PostgreSQL** if you don't have it:
   - Windows: https://www.postgresql.org/download/windows/
   - Mac: `brew install postgresql@16`
   - Linux: `sudo apt install postgresql`

2. **Create an empty database:**
   ```bash
   createdb ecommerce_fraud
   # or, if that command isn't found:
   psql -U postgres -c "CREATE DATABASE ecommerce_fraud;"
   ```

3. **Load the dump:**
   ```bash
   psql -U postgres -d ecommerce_fraud -f ecommerce_fraud_full_dump.sql
   ```

4. **Verify it loaded correctly** — these counts should match exactly:
   ```bash
   psql -U postgres -d ecommerce_fraud -c "
   SELECT 'customers' t, count(*) FROM customers UNION ALL
   SELECT 'orders', count(*) FROM orders UNION ALL
   SELECT 'order_items', count(*) FROM order_items UNION ALL
   SELECT 'payments', count(*) FROM payments UNION ALL
   SELECT 'payment_methods', count(*) FROM payment_methods UNION ALL
   SELECT 'refunds', count(*) FROM refunds;
   "
   ```
   Expected: customers=2500, orders=9693, order_items=16791, payments=10522, payment_methods=3227, refunds=488.

5. **Recommended tool for writing queries:** [DBeaver](https://dbeaver.io/) (free, works with any DB, good for building a portfolio habit) or `psql` on the command line, or VS Code with the PostgreSQL extension. pgAdmin also works if you already have it.

## Ground truth answer key (for self-checking as we build queries)
| Pattern | Expected value |
|---|---|
| Orders with a duplicate successful charge | 383 |
| Revenue leaked from duplicate charges | ₹84,29,837.70 |
| Fraud ring: shared cards across accounts | 15 rings, 65 accounts |
| Gateway outage window | CCAvenue, 2025-03-01 to 2025-04-15 |
| Order-items with coupon discount above policy | 596 |

If your query's numbers don't match these, that's not a failure — it's the debugging step, and debugging is exactly what you'll be asked to explain in interviews.
