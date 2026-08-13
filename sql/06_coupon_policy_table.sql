-- Coupon business rules — the "should be" ceiling for each coupon code.
-- Run this in your own database before Phase 5 queries.

DROP TABLE IF EXISTS coupon_policy;

CREATE TABLE coupon_policy (
    coupon_code       VARCHAR(20) PRIMARY KEY,
    max_discount_pct  NUMERIC(5,2) NOT NULL
);

INSERT INTO coupon_policy (coupon_code, max_discount_pct) VALUES
    ('WELCOME10', 10.0),
    ('FEST15',    15.0),
    ('SAVE20',    20.0),
    ('LOYAL25',   25.0),
    ('FLASH30',   30.0);
