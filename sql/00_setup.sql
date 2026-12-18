/* ------------------------------------------------------------
   PART 1: Convert empty strings to NULL
   Why: DB Browser imports blank CSV cells as '' (empty text),
   not NULL. That breaks COUNT(column), which only skips NULLs,
   and any "IS NULL" check. A NULL timestamp means the order
   never reached that stage, so it must be a real NULL for the
   funnel to work.
   Safe to re-run: if a value is already NULL, nothing changes.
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
   ------------------------------------------------------------*/

-- Join key: orders -> customers
CREATE INDEX idx_orders_customer ON orders(customer_id);

-- Join key: orders -> order_items / reviews / payments
CREATE INDEX idx_orders_id ON orders(order_id);

-- Join key: customers -> orders
CREATE INDEX idx_customers_id ON customers(customer_id);

-- Used when grouping or counting real customers (retention analysis)
CREATE INDEX idx_customers_unique ON customers(customer_unique_id);

-- Join key: reviews -> orders (delivery vs. satisfaction analysis)
CREATE INDEX idx_reviews_order ON reviews(order_id);

-- Join key: order_items -> orders
CREATE INDEX idx_items_order ON order_items(order_id);