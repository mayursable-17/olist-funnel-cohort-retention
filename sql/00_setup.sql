/* ------------------------------------------------------------
   PART 1: Convert empty strings to NULL
   Why: DB Browser imports blank CSV cells as '' (empty text),
   not NULL. That breaks COUNT(column), which only skips NULLs,
   and any "IS NULL" check. A NULL timestamp means the order
   never reached that stage, so it must be a real NULL for the
   funnel to work.
   Safe to re-run: if a value is already NULL, nothing changes.
   Note: DB Browser imports CSV columns as TEXT by default, so
   numeric comparisons/aggregations in later scripts rely on
   SQLite type affinity or explicit CAST/AVG expressions.
   ------------------------------------------------------------ */

-- Orders that were never approved
UPDATE orders
SET order_approved_at = NULL
WHERE order_approved_at = '';

-- Orders never handed to the carrier (never shipped)
UPDATE orders
SET order_delivered_carrier_date = NULL
WHERE order_delivered_carrier_date = '';

-- Orders never delivered to the customer
UPDATE orders
SET order_delivered_customer_date = NULL
WHERE order_delivered_customer_date = '';


/*------------------------------------------------------------
   PART 2: Indexes
   Why: An index works like a book's index. Instead of scanning
   all ~99K rows every time we join, SQLite jumps straight to the
   matching rows. It makes the joins in the funnel and cohort
   queries much faster.
   Naming convention: idx_<table>_<column>
   Safe to re-run: IF NOT EXISTS skips already-created indexes.
   ------------------------------------------------------------*/

-- Join key: orders -> customers
CREATE INDEX IF NOT EXISTS idx_orders_customer ON orders(customer_id);

-- Join key: orders -> order_items / reviews / payments
CREATE INDEX IF NOT EXISTS idx_orders_id ON orders(order_id);

-- Join key: customers -> orders
CREATE INDEX IF NOT EXISTS idx_customers_id ON customers(customer_id);

-- Used when grouping or counting real customers (retention analysis)
CREATE INDEX IF NOT EXISTS idx_customers_unique ON customers(customer_unique_id);

-- Join key: reviews -> orders (delivery vs. satisfaction analysis)
CREATE INDEX IF NOT EXISTS idx_reviews_order ON reviews(order_id);

-- Join key: order_items -> orders
CREATE INDEX IF NOT EXISTS idx_items_order ON order_items(order_id);

-- Purchase date & status filters used across funnel, cohort and delivery queries
CREATE INDEX IF NOT EXISTS idx_orders_purchase_ts ON orders(order_purchase_timestamp);
CREATE INDEX IF NOT EXISTS idx_orders_status ON orders(order_status);