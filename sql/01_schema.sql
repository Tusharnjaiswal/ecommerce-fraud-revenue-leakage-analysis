-- ============================================================
-- E-Commerce Revenue Leakage & Fraud Analysis
-- Schema: 01_schema.sql
-- ============================================================
-- Design notes (say this in interviews):
--   - card_fingerprint on payment_methods is the key to catching
--     "one card funding many accounts" fraud rings.
--   - payments is separate from orders because ONE order can be
--     charged multiple times (retries, duplicate charges) — that
--     separation is exactly what makes duplicate-charge detection
--     possible with SQL instead of hidden in application logs.
--   - discount_pct lives on order_items (line level), not orders,
--     because coupon abuse usually targets specific products/lines.
-- ============================================================

DROP TABLE IF EXISTS refunds CASCADE;
DROP TABLE IF EXISTS payments CASCADE;
DROP TABLE IF EXISTS order_items CASCADE;
DROP TABLE IF EXISTS orders CASCADE;
DROP TABLE IF EXISTS payment_methods CASCADE;
DROP TABLE IF EXISTS products CASCADE;
DROP TABLE IF EXISTS customers CASCADE;

CREATE TABLE customers (
    customer_id     SERIAL PRIMARY KEY,
    full_name       VARCHAR(100) NOT NULL,
    email           VARCHAR(150) NOT NULL,
    city            VARCHAR(60),
    state           VARCHAR(60),
    signup_date     DATE NOT NULL
);

CREATE TABLE payment_methods (
    payment_method_id  SERIAL PRIMARY KEY,
    customer_id         INT NOT NULL REFERENCES customers(customer_id),
    card_fingerprint     VARCHAR(40) NOT NULL,  -- hashed card id; SAME card can appear
                                                  -- under multiple customer_ids (fraud signal)
    card_type            VARCHAR(20),             -- credit / debit / upi / wallet
    added_date            DATE NOT NULL
);

CREATE TABLE products (
    product_id      SERIAL PRIMARY KEY,
    product_name    VARCHAR(120) NOT NULL,
    category        VARCHAR(50) NOT NULL,
    unit_price      NUMERIC(10,2) NOT NULL,
    unit_cost       NUMERIC(10,2) NOT NULL
);

CREATE TABLE orders (
    order_id        SERIAL PRIMARY KEY,
    customer_id     INT NOT NULL REFERENCES customers(customer_id),
    order_date      TIMESTAMP NOT NULL,
    order_status    VARCHAR(20) NOT NULL   -- placed / completed / cancelled / refunded
);

CREATE TABLE order_items (
    order_item_id   SERIAL PRIMARY KEY,
    order_id        INT NOT NULL REFERENCES orders(order_id),
    product_id      INT NOT NULL REFERENCES products(product_id),
    quantity        INT NOT NULL,
    unit_price      NUMERIC(10,2) NOT NULL,   -- price at time of sale (snapshot)
    discount_pct    NUMERIC(5,2) NOT NULL DEFAULT 0,  -- 0-100
    coupon_code     VARCHAR(20)
);

CREATE TABLE payments (
    payment_id          SERIAL PRIMARY KEY,
    order_id            INT NOT NULL REFERENCES orders(order_id),
    payment_method_id   INT NOT NULL REFERENCES payment_methods(payment_method_id),
    amount               NUMERIC(10,2) NOT NULL,
    payment_ts            TIMESTAMP NOT NULL,
    gateway                VARCHAR(20) NOT NULL,   -- razorpay / payu / stripe / ccavenue
    status                  VARCHAR(20) NOT NULL   -- success / failed
);

CREATE TABLE refunds (
    refund_id       SERIAL PRIMARY KEY,
    order_id        INT NOT NULL REFERENCES orders(order_id),
    refund_amount   NUMERIC(10,2) NOT NULL,
    refund_ts       TIMESTAMP NOT NULL,
    reason          VARCHAR(60)
);

-- Indexes you'd actually add in production (mention this in interviews —
-- shows you think about query performance, not just correctness)
CREATE INDEX idx_orders_customer ON orders(customer_id);
CREATE INDEX idx_orders_date ON orders(order_date);
CREATE INDEX idx_payments_order ON payments(order_id);
CREATE INDEX idx_payments_ts ON payments(payment_ts);
CREATE INDEX idx_payment_methods_fingerprint ON payment_methods(card_fingerprint);
CREATE INDEX idx_order_items_order ON order_items(order_id);
