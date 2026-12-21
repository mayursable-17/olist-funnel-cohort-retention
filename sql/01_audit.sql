/* ============================================================
   File:     01_audit.sql
   Purpose:  Check data quality before any analysis.
   Run each query separately (highlight + Ctrl+Enter).
   ============================================================ */

-- a) Row counts: did every CSV import completely?
SELECT 'orders' AS tbl, COUNT(*) AS n FROM orders
UNION ALL SELECT 'customers', COUNT(*) FROM customers
UNION ALL SELECT 'order_items', COUNT(*) FROM order_items
UNION ALL SELECT 'payments', COUNT(*) FROM payments
UNION ALL SELECT 'reviews', COUNT(*) FROM reviews
UNION ALL SELECT 'products', COUNT(*) FROM products
UNION ALL SELECT 'sellers', COUNT(*) FROM sellers
UNION ALL SELECT 'category_translation', COUNT(*) FROM category_translation;


-- b) customer_id vs customer_unique_id
-- customer_id is created per order; customer_unique_id is the real person.
SELECT COUNT(DISTINCT customer_id)        AS customer_ids,
       COUNT(DISTINCT customer_unique_id) AS real_customers
FROM customers;


-- c) Order status distribution
SELECT order_status,
       COUNT(*) AS orders,
       ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM orders), 2) AS pct
FROM orders
GROUP BY 1
ORDER BY 2 DESC;


-- d) Monthly order volume (find sparse months)
SELECT strftime('%Y-%m', order_purchase_timestamp) AS month,
       COUNT(*) AS orders
FROM orders
GROUP BY 1
ORDER BY 1;


-- e) NULL checks, impossible dates and stage-ordering checks
SELECT
  SUM(order_approved_at IS NULL)                                 AS missing_approved,
  SUM(order_delivered_carrier_date IS NULL)                      AS missing_shipped,
  SUM(order_delivered_customer_date IS NULL)                     AS missing_delivered,
  SUM(order_approved_at < order_purchase_timestamp)              AS approved_before_purchase,
  SUM(order_delivered_carrier_date < order_approved_at)          AS shipped_before_approved,
  SUM(order_delivered_customer_date < order_delivered_carrier_date) AS delivered_before_shipped,
  SUM(order_delivered_customer_date < order_purchase_timestamp)  AS delivered_before_purchase,
  SUM(order_delivered_carrier_date IS NOT NULL
      AND order_approved_at IS NULL)                             AS shipped_without_approval,
  SUM(order_delivered_customer_date IS NOT NULL
      AND order_delivered_carrier_date IS NULL)                  AS delivered_without_carrier,
  SUM(order_status = 'delivered'
      AND order_delivered_customer_date IS NULL)                 AS delivered_status_missing_date
FROM orders;


-- f) Orders with more than one review (double-counting risk)
SELECT order_id, COUNT(*) AS n
FROM reviews
GROUP BY 1
HAVING n > 1
ORDER BY n DESC
LIMIT 10;


SELECT COUNT(*) AS orders_with_multiple_reviews
FROM (
  SELECT order_id
  FROM reviews
  GROUP BY order_id
  HAVING COUNT(*) > 1
);


-- g) Order status breakdown of funnel leaks (why weren't orders shipped/delivered?)
SELECT order_status,
       COUNT(*)                                    AS total_orders,
       SUM(order_approved_at IS NULL)              AS missing_approved,
       SUM(order_approved_at IS NOT NULL
           AND order_delivered_carrier_date IS NULL) AS approved_not_shipped,
       SUM(order_delivered_carrier_date IS NOT NULL
           AND order_delivered_customer_date IS NULL) AS shipped_not_delivered
FROM orders
GROUP BY 1
ORDER BY total_orders DESC;