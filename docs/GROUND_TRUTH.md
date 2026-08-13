# Ground Truth Answer Key

This project uses **synthetic data with deliberately planted anomalies** (see `scripts/generate_data.py`), generated with a fixed random seed (42) for reproducibility. Every analysis query in this project was validated against these known values before being trusted.

| Pattern | Expected Value | Validated By Query |
|---|---|---|
| Orders with a duplicate successful charge | **383** | `02_duplicate_transactions.sql` |
| Revenue leaked from duplicate charges | **₹84,29,837.70** | `02_duplicate_transactions.sql` (business-impact variant) |
| Fraud ring: unique cards shared across accounts | **15 rings** | `05_fraud_ring_detection.sql` |
| Fraud ring: total flagged accounts | **65 accounts** | `05_fraud_ring_detection.sql` |
| Gateway outage window | **CCAvenue, 1 Mar – 15 Apr 2025** | `04_gateway_failure_ranking.sql` |
| Gateway outage peak failure rate | **~42% (raw), 38.2% (monthly aggregate)** | `04_gateway_failure_ranking.sql` |
| Order-items with coupon discount above policy | **596 rows** | `07_coupon_abuse_detection.sql` |
| Coupon abuse revenue leakage | **₹24,91,852.15** | `07_coupon_abuse_detection.sql` (rollup variant) |

## Why this matters

With a downloaded real-world dataset, there's no way to know if a query is "right" — it just returns some rows, and you have to trust it. Because this dataset's anomalies were planted with known parameters, every query's result can be checked against a specific expected number. That turns "I ran a query and got some output" into "I validated my query against ground truth" — a materially stronger claim in a technical interview.

## Reproducing this table

Re-run `scripts/generate_data.py` (same seed = same data) — it prints this exact answer key to stdout as its final step.
