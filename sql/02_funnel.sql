/* ------------------------------------------------------------
   1) Overall funnel (long format, ready for Power BI)
   COUNT(*) counts every order, while COUNT(column) skips NULLs,
   so it counts only orders that reached that stage. This is why
   the NULL fix in 00_setup.sql mattered.
   The CTE 'f' computes the four counts once, and each SELECT
   below turns one count into a row (one row per stage).
   ------------------------------------------------------------ */
WITH f AS (
  SELECT COUNT(*)                             AS purchased,
         COUNT(order_approved_at)             AS approved,
         COUNT(order_delivered_carrier_date)  AS shipped,
         COUNT(order_delivered_customer_date) AS delivered
  FROM orders
)
SELECT '1. Purchased' AS stage, purchased AS orders, 100.0 AS pct_of_purchased FROM f
UNION ALL
SELECT '2. Approved',  approved,  ROUND(100.0 * approved  / purchased, 2) FROM f
UNION ALL
SELECT '3. Shipped',   shipped,   ROUND(100.0 * shipped   / purchased, 2) FROM f
UNION ALL
SELECT '4. Delivered', delivered, ROUND(100.0 * delivered / purchased, 2) FROM f;



/* ------------------------------------------------------------
   2) Drop-off between stages
   Question: at which step do we lose the most orders?
   pct_lost is measured against the stage the orders were lost
   FROM (not against total purchased), which is the standard
   way to read a funnel.
   Note: Assumes nested stage timestamps (verified by 01_audit.sql).
   ------------------------------------------------------------ */
WITH f AS (
  SELECT COUNT(*)                             AS purchased,
         COUNT(order_approved_at)             AS approved,
         COUNT(order_delivered_carrier_date)  AS shipped,
         COUNT(order_delivered_customer_date) AS delivered
  FROM orders
)
SELECT 'Purchased -> Approved' AS step,
       purchased - approved AS orders_lost,
       ROUND(100.0 * (purchased - approved) / purchased, 2) AS pct_lost
FROM f
UNION ALL
SELECT 'Approved -> Shipped',
       approved - shipped,
       ROUND(100.0 * (approved - shipped) / approved, 2)
FROM f
UNION ALL
SELECT 'Shipped -> Delivered',
       shipped - delivered,
       ROUND(100.0 * (shipped - delivered) / shipped, 2)
FROM f;



/* ------------------------------------------------------------
   3) Funnel by month: is delivery getting better or worse?
   strftime('%Y-%m', ...) turns a timestamp into '2017-10'.
   The WHERE clause keeps only the analysis window decided in
   the audit (Jan 2017 to Aug 2018), because the other months
   are too sparse or partial.
   ------------------------------------------------------------ */
SELECT strftime('%Y-%m', order_purchase_timestamp)          AS month,
       COUNT(*)                                             AS purchased,
       COUNT(order_delivered_customer_date)                 AS delivered,
       ROUND(100.0 * COUNT(order_delivered_customer_date)
             / COUNT(*), 2)                                 AS delivered_pct
FROM orders
WHERE order_purchase_timestamp >= '2017-01-01'
  AND order_purchase_timestamp <  '2018-09-01'
GROUP BY 1
ORDER BY 1;



/* ------------------------------------------------------------
   4) Funnel by customer state: where do orders fail?
   Joins orders to customers to get each order's state.
   HAVING purchased >= 100 hides tiny states, where one lost
   order would swing the percentage and mislead. (HAVING filters
   AFTER grouping; WHERE filters BEFORE.)
   Sorted from worst to best delivered_pct.
   ------------------------------------------------------------ */
SELECT c.customer_state,
       COUNT(*)                                             AS purchased,
       COUNT(o.order_delivered_customer_date)               AS delivered,
       ROUND(100.0 * COUNT(o.order_delivered_customer_date)
             / COUNT(*), 2)                                 AS delivered_pct
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
WHERE o.order_purchase_timestamp >= '2017-01-01'
  AND o.order_purchase_timestamp <  '2018-09-01'
GROUP BY 1
HAVING purchased >= 100
ORDER BY delivered_pct;


/* ------------------------------------------------------------
   5) Diagnostic: break down undelivered orders by order_status
   Helps separate cancellations/unavailable stock from fulfillment
   delays inside Approved -> Shipped and Shipped -> Delivered.
   ------------------------------------------------------------ */
SELECT order_status,
       COUNT(*) AS orders,
       SUM(order_approved_at IS NOT NULL
           AND order_delivered_carrier_date IS NULL) AS approved_not_shipped,
       SUM(order_delivered_carrier_date IS NOT NULL
           AND order_delivered_customer_date IS NULL) AS shipped_not_delivered
FROM orders
WHERE order_delivered_customer_date IS NULL
GROUP BY 1
ORDER BY orders DESC;