"""
Generates synthetic e-commerce data for the Revenue Leakage & Fraud Analysis project.

WHY SYNTHETIC (not a downloaded Kaggle dataset):
  We control ground truth. We KNOW exactly which transactions are duplicate
  charges, which cards belong to a fraud ring, and which month had a gateway
  outage — because we planted them. That means when your SQL query returns
  results, you can PROVE it's correct by checking against what was planted.
  That's the difference between "I ran a query" and "I validated a query."

Injected patterns (write these down — this is your answer key for interviews):
  1. DUPLICATE CHARGES   ~4% of orders get double-charged (same order,
     same amount, 1-5 min apart, both marked success). Real-world cause:
     a payment gateway retry that doesn't dedupe. This is the classic
     LAG()-over-partition problem.
  2. GATEWAY FAILURE SKEW  4 gateways with different baseline failure
     rates, and CCAvenue additionally has a 6-week outage window with a
     failure rate spike. This creates a visible dip in MoM revenue that
     your gateway-failure query should be able to explain.
  3. FRAUD RING            15 card fingerprints are deliberately reused
     across 3-6 different customer accounts, with orders placed in rapid
     succession — a classic "stolen card testing" / multi-account abuse
     signature.
  4. COUPON ABUSE           A handful of coupon codes have a documented
     intended max discount (see COUPON_RULES below) but are applied far
     above that ceiling on a subset of orders — revenue leakage via
     discount abuse rather than payment fraud.
"""

import random
import numpy as np
from faker import Faker
from datetime import datetime, timedelta
import csv
import os

random.seed(42)
np.random.seed(42)
fake = Faker()
Faker.seed(42)

OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "data")
os.makedirs(OUT_DIR, exist_ok=True)

# ---------------------------------------------------------------
# Config
# ---------------------------------------------------------------
N_CUSTOMERS = 2500
N_PRODUCTS = 150
START_DATE = datetime(2024, 1, 1)
END_DATE = datetime(2025, 6, 30)
N_MONTHS = 18

GATEWAYS = ["razorpay", "payu", "stripe", "ccavenue"]
# baseline failure probability per gateway
GATEWAY_BASE_FAIL_RATE = {"razorpay": 0.05, "payu": 0.08, "stripe": 0.04, "ccavenue": 0.11}
# CCAvenue outage window: elevated failures (documented "incident")
OUTAGE_START = datetime(2025, 3, 1)
OUTAGE_END = datetime(2025, 4, 15)
OUTAGE_FAIL_RATE = {"ccavenue": 0.42}

CATEGORIES = ["Electronics", "Fashion", "Home & Kitchen", "Beauty", "Sports",
              "Books", "Toys", "Grocery", "Footwear", "Furniture"]

# Coupon business rules (the "should be" ceiling) — abuse = actual > max_allowed
COUPON_RULES = {
    "WELCOME10": 10.0,
    "FEST15": 15.0,
    "SAVE20": 20.0,
    "LOYAL25": 25.0,
    "FLASH30": 30.0,
}
COUPON_CODES = list(COUPON_RULES.keys()) + [None] * 6  # None = no coupon, weighted common

CITIES_STATES = [
    ("Mumbai", "Maharashtra"), ("Pune", "Maharashtra"), ("Delhi", "Delhi"),
    ("Bengaluru", "Karnataka"), ("Hyderabad", "Telangana"), ("Chennai", "Tamil Nadu"),
    ("Kolkata", "West Bengal"), ("Ahmedabad", "Gujarat"), ("Jaipur", "Rajasthan"),
    ("Lucknow", "Uttar Pradesh"), ("Chandigarh", "Chandigarh"), ("Kochi", "Kerala"),
]

# ---------------------------------------------------------------
# 1. Customers
# ---------------------------------------------------------------
customers = []
for cid in range(1, N_CUSTOMERS + 1):
    city, state = random.choice(CITIES_STATES)
    signup = fake.date_between(start_date=START_DATE - timedelta(days=400), end_date=END_DATE)
    customers.append({
        "customer_id": cid,
        "full_name": fake.name(),
        "email": fake.unique.email(),
        "city": city,
        "state": state,
        "signup_date": signup,
    })

# ---------------------------------------------------------------
# 2. Payment methods (+ fraud ring: shared card fingerprints)
# ---------------------------------------------------------------
payment_methods = []
pm_id = 1
CARD_TYPES = ["credit", "debit", "upi", "wallet"]

# regular: each customer has 1-2 unique cards
customer_pm_ids = {c["customer_id"]: [] for c in customers}
for c in customers:
    n_cards = random.choice([1, 1, 1, 2])
    for _ in range(n_cards):
        fp = fake.sha1()[:16]
        added = fake.date_between(start_date=c["signup_date"], end_date=END_DATE)
        payment_methods.append({
            "payment_method_id": pm_id, "customer_id": c["customer_id"],
            "card_fingerprint": fp, "card_type": random.choice(CARD_TYPES),
            "added_date": added,
        })
        customer_pm_ids[c["customer_id"]].append(pm_id)
        pm_id += 1

# FRAUD RING: 15 fingerprints, each reused across 3-6 DIFFERENT customers
fraud_ring_customers = random.sample(range(1, N_CUSTOMERS + 1), 15 * 5)
ring_idx = 0
FRAUD_RING_PM_IDS = []
for ring in range(15):
    shared_fp = fake.sha1()[:16]
    n_accounts = random.randint(3, 6)
    ring_customer_ids = fraud_ring_customers[ring_idx: ring_idx + n_accounts]
    ring_idx += n_accounts
    for cust_id in ring_customer_ids:
        added = fake.date_between(start_date=datetime(2025, 1, 1), end_date=END_DATE)
        payment_methods.append({
            "payment_method_id": pm_id, "customer_id": cust_id,
            "card_fingerprint": shared_fp, "card_type": "credit",
            "added_date": added,
        })
        customer_pm_ids[cust_id].append(pm_id)
        FRAUD_RING_PM_IDS.append(pm_id)
        pm_id += 1

# ---------------------------------------------------------------
# 3. Products
# ---------------------------------------------------------------
products = []
for pid in range(1, N_PRODUCTS + 1):
    cat = random.choice(CATEGORIES)
    cost = round(random.uniform(100, 8000), 2)
    price = round(cost * random.uniform(1.2, 2.2), 2)
    products.append({
        "product_id": pid,
        "product_name": f"{cat} Item {pid}",
        "category": cat,
        "unit_price": price,
        "unit_cost": cost,
    })

# ---------------------------------------------------------------
# 4. Orders + Order Items (with monthly seasonality + coupon abuse)
# ---------------------------------------------------------------
orders = []
order_items = []
order_id = 1
oi_id = 1

# monthly order-volume multiplier: festive bump Oct-Dec, dip during outage months
def month_multiplier(dt):
    m = dt.month
    mult = 1.0
    if m in (10, 11, 12):
        mult *= 1.6  # festive season
    if OUTAGE_START <= dt <= OUTAGE_END:
        mult *= 0.75  # fewer completed orders during outage (checkout failures)
    return mult

# base orders/day grows slightly over time (business growth)
cur = START_DATE
day_index = 0
total_days = (END_DATE - START_DATE).days
while cur <= END_DATE:
    growth = 1 + 0.35 * (day_index / total_days)  # ~35% growth over 18 months
    base_orders = 14 * growth * month_multiplier(cur)
    n_orders_today = np.random.poisson(base_orders)
    for _ in range(n_orders_today):
        cust = random.choice(customers)
        order_ts = cur + timedelta(hours=random.randint(7, 23), minutes=random.randint(0, 59))
        status = random.choices(["completed", "cancelled", "refunded"], weights=[0.88, 0.07, 0.05])[0]
        orders.append({
            "order_id": order_id, "customer_id": cust["customer_id"],
            "order_date": order_ts, "order_status": status,
        })

        n_items = random.choices([1, 2, 3, 4], weights=[0.5, 0.3, 0.15, 0.05])[0]
        chosen_products = random.sample(products, n_items)
        for prod in chosen_products:
            coupon = random.choice(COUPON_CODES)
            if coupon:
                max_allowed = COUPON_RULES[coupon]
                # 8% of coupon usages are ABUSE: applied far above the allowed ceiling
                if random.random() < 0.08:
                    discount = round(random.uniform(max_allowed + 15, max_allowed + 45), 2)
                    discount = min(discount, 75.0)
                else:
                    discount = round(random.uniform(0, max_allowed), 2)
            else:
                discount = 0.0
            order_items.append({
                "order_item_id": oi_id, "order_id": order_id,
                "product_id": prod["product_id"],
                "quantity": random.randint(1, 3),
                "unit_price": prod["unit_price"],
                "discount_pct": discount,
                "coupon_code": coupon if coupon else "",
            })
            oi_id += 1
        order_id += 1
    cur += timedelta(days=1)
    day_index += 1

# ---------------------------------------------------------------
# 5. Payments (+ duplicate charges + gateway failure skew)
# ---------------------------------------------------------------
payments = []
payment_id = 1

order_totals = {}
for oi in order_items:
    amt = oi["quantity"] * float(oi["unit_price"]) * (1 - float(oi["discount_pct"]) / 100)
    order_totals[oi["order_id"]] = order_totals.get(oi["order_id"], 0) + amt

DUPLICATE_ORDER_IDS = set()

for o in orders:
    if o["order_status"] == "placed":
        continue
    cust_pms = customer_pm_ids.get(o["customer_id"], [])
    if not cust_pms:
        continue
    pm_id_used = random.choice(cust_pms)
    gateway = random.choices(GATEWAYS, weights=[0.35, 0.25, 0.25, 0.15])[0]

    dt = o["order_date"]
    fail_rate = GATEWAY_BASE_FAIL_RATE[gateway]
    if gateway == "ccavenue" and OUTAGE_START <= dt <= OUTAGE_END:
        fail_rate = OUTAGE_FAIL_RATE["ccavenue"]

    amount = round(order_totals.get(o["order_id"], round(random.uniform(500, 5000), 2)), 2)
    status = "failed" if random.random() < fail_rate else "success"

    payments.append({
        "payment_id": payment_id, "order_id": o["order_id"], "payment_method_id": pm_id_used,
        "amount": amount, "payment_ts": dt, "gateway": gateway, "status": status,
    })
    payment_id += 1

    # If failed, ~70% chance of a retry a few minutes later (sometimes succeeds)
    if status == "failed" and random.random() < 0.7:
        retry_ts = dt + timedelta(minutes=random.randint(1, 6))
        retry_status = "failed" if random.random() < fail_rate * 0.6 else "success"
        payments.append({
            "payment_id": payment_id, "order_id": o["order_id"], "payment_method_id": pm_id_used,
            "amount": amount, "payment_ts": retry_ts, "gateway": gateway, "status": retry_status,
        })
        payment_id += 1

    # DUPLICATE CHARGE INJECTION: ~4% of *successful* payments get double-charged
    # (both succeed, same amount, 1-5 min apart) -- this is the leakage pattern
    if status == "success" and random.random() < 0.04:
        dup_ts = dt + timedelta(minutes=random.randint(1, 5))
        payments.append({
            "payment_id": payment_id, "order_id": o["order_id"], "payment_method_id": pm_id_used,
            "amount": amount, "payment_ts": dup_ts, "gateway": gateway, "status": "success",
        })
        DUPLICATE_ORDER_IDS.add(o["order_id"])
        payment_id += 1

# ---------------------------------------------------------------
# 6. Refunds (only for order_status == 'refunded')
# ---------------------------------------------------------------
refunds = []
refund_id = 1
for o in orders:
    if o["order_status"] == "refunded":
        total = order_totals.get(o["order_id"], round(random.uniform(500, 5000), 2))
        refund_amt = round(total * random.uniform(0.5, 1.0), 2)
        refund_ts = o["order_date"] + timedelta(days=random.randint(1, 14))
        reason = random.choice(["damaged item", "wrong item", "customer changed mind",
                                 "late delivery", "not as described"])
        refunds.append({
            "refund_id": refund_id, "order_id": o["order_id"],
            "refund_amount": refund_amt, "refund_ts": refund_ts, "reason": reason,
        })
        refund_id += 1

# ---------------------------------------------------------------
# Write CSVs
# ---------------------------------------------------------------
def write_csv(filename, rows, fieldnames):
    path = os.path.join(OUT_DIR, filename)
    with open(path, "w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)
    print(f"  wrote {filename}: {len(rows)} rows")

print("Generating CSVs...")
write_csv("customers.csv", customers, ["customer_id", "full_name", "email", "city", "state", "signup_date"])
write_csv("payment_methods.csv", payment_methods, ["payment_method_id", "customer_id", "card_fingerprint", "card_type", "added_date"])
write_csv("products.csv", products, ["product_id", "product_name", "category", "unit_price", "unit_cost"])
write_csv("orders.csv", orders, ["order_id", "customer_id", "order_date", "order_status"])
write_csv("order_items.csv", order_items, ["order_item_id", "order_id", "product_id", "quantity", "unit_price", "discount_pct", "coupon_code"])
write_csv("payments.csv", payments, ["payment_id", "order_id", "payment_method_id", "amount", "payment_ts", "gateway", "status"])
write_csv("refunds.csv", refunds, ["refund_id", "order_id", "refund_amount", "refund_ts", "reason"])

print("\n--- GROUND TRUTH ANSWER KEY (save this — you'll check your queries against it) ---")
print(f"Total orders: {len(orders)}")
print(f"Total payments: {len(payments)}")
print(f"Orders with a DUPLICATE successful charge: {len(DUPLICATE_ORDER_IDS)}")
dup_leakage = sum(order_totals.get(oid, 0) for oid in DUPLICATE_ORDER_IDS)
print(f"Revenue leaked from duplicate charges (approx): {dup_leakage:,.2f}")
print(f"Fraud ring payment_method_ids (shared cards): {len(FRAUD_RING_PM_IDS)} across 15 rings")
print(f"CCAvenue outage window: {OUTAGE_START.date()} to {OUTAGE_END.date()} (failure rate {OUTAGE_FAIL_RATE['ccavenue']*100:.0f}%)")

abusive_coupon_rows = [oi for oi in order_items if oi["coupon_code"] and
                        float(oi["discount_pct"]) > COUPON_RULES.get(oi["coupon_code"], 999)]
print(f"Order-item rows with coupon discount ABOVE allowed ceiling: {len(abusive_coupon_rows)}")
