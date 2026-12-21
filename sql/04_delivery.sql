/* ------------------------------------------------------------
   0) Optional check: how many orders have no review?
   LEFT JOIN keeps every order; a NULL on the review side means
   "no review". Across all 99,441 orders there are 768 without a
   review; within delivered Jan 2017 - Aug 2018 orders there are 644.
   ------------------------------------------------------------ */
SELECT
  COUNT(*) AS orders_without_review_all,
  SUM(o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND o.order_purchase_timestamp >= '2017-01-01'
      AND o.order_purchase_timestamp <  '2018-09-01') AS orders_without_review_delivered_window
FROM orders o
LEFT JOIN (SELECT DISTINCT order_id FROM reviews) r
       ON o.order_id = r.order_id
WHERE r.order_id IS NULL;


/* ------------------------------------------------------------
   1) Review score by delivery delay bucket
   Step 1 (review_per_order): average the score per order, so the
   547 orders with several reviews are counted only once.
   Step 2 (delays): delay in days for delivered orders in the
   window. julianday() converts a timestamp to a number of days,
   so subtracting two of them gives a difference in days.
   Bucket labels say "up to" because delays are fractional days.
   SUM(COUNT(*)) OVER () is the total across all buckets, which
   gives each bucket's share of orders.
   ------------------------------------------------------------ */
WITH review_per_order AS (
  SELECT order_id,
         AVG(review_score) AS score
  FROM reviews
  GROUP BY order_id
),
delays AS (
  SELECT order_id,
         julianday(order_delivered_customer_date)
       - julianday(order_estimated_delivery_date) AS delay_days
  FROM orders
  WHERE order_status = 'delivered'
    AND order_delivered_customer_date IS NOT NULL
    AND order_purchase_timestamp >= '2017-01-01'
    AND order_purchase_timestamp <  '2018-09-01'
)
SELECT CASE
         WHEN d.delay_days <= 0 THEN '1. On time or early'
         WHEN d.delay_days <= 3 THEN '2. Up to 3 days late'
         WHEN d.delay_days <= 7 THEN '3. 3-7 days late'
         ELSE                        '4. 7+ days late'
       END AS delivery_bucket,
       COUNT(*)                                          AS orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_of_orders,
       ROUND(AVG(r.score), 2)                            AS avg_review_score
FROM delays d
JOIN review_per_order r ON d.order_id = r.order_id
GROUP BY 1
ORDER BY 1;



/* ------------------------------------------------------------
   2) Late vs on-time: average score and share of unhappy / happy
   reviews. An average can hide the shape, so we also measure how
   many reviews are low (1-2 stars) and high (4-5 stars).
   ------------------------------------------------------------ */
WITH review_per_order AS (
  SELECT order_id, AVG(review_score) AS score
  FROM reviews
  GROUP BY order_id
),
delivered AS (
  SELECT order_id,
         CASE WHEN order_delivered_customer_date > order_estimated_delivery_date
              THEN 'Late' ELSE 'On time' END AS delivery_status
  FROM orders
  WHERE order_status = 'delivered'
    AND order_delivered_customer_date IS NOT NULL
    AND order_purchase_timestamp >= '2017-01-01'
    AND order_purchase_timestamp <  '2018-09-01'
)
SELECT d.delivery_status,
       COUNT(*)                                       AS orders,
       ROUND(AVG(r.score), 2)                         AS avg_review_score,
       ROUND(100.0 * SUM(r.score <= 2) / COUNT(*), 2) AS pct_low_1_2_stars,
       ROUND(100.0 * SUM(r.score >= 4) / COUNT(*), 2) AS pct_high_4_5_stars
FROM delivered d
JOIN review_per_order r ON d.order_id = r.order_id
GROUP BY 1;



/* ------------------------------------------------------------
   3) Do customers with a late FIRST order come back less?
   Design choices, so the comparison is fair:
   - 'ordered' lists every valid order per customer, numbered by
     purchase time (ROW_NUMBER), so rn = 1 is the first order.
   - 'first_orders' keeps customers whose first order was delivered
     and was purchased in the window.
   - Return = any later order placed AFTER the first order was
     delivered and within 90 days of delivery. Measuring from
     delivery removes split baskets (the 31% same-day repeats).
   - First orders delivered before 1 Jun 2018 only, so every
     customer has at least 90 days of follow-up before the data
     ends. Otherwise recent customers would look worse just
     because they had less time to return.
   LEFT JOIN keeps customers with no return; COUNT(DISTINCT
   o2.customer_unique_id) counts only those who did return.
   Note: Each query is kept self-contained so it can be highlighted
   and run standalone in DB Browser for SQLite.
   ------------------------------------------------------------ */
WITH ordered AS (
  SELECT c.customer_unique_id,
         o.order_purchase_timestamp       AS ts,
         o.order_delivered_customer_date  AS delivered_ts,
         o.order_estimated_delivery_date  AS est_ts,
         ROW_NUMBER() OVER (PARTITION BY c.customer_unique_id
                            ORDER BY o.order_purchase_timestamp, o.order_id) AS rn
  FROM orders o
  JOIN customers c ON o.customer_id = c.customer_id
  WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
first_orders AS (
  SELECT customer_unique_id, ts, delivered_ts, est_ts
  FROM ordered
  WHERE rn = 1
    AND delivered_ts IS NOT NULL
    AND ts >= '2017-01-01'
    AND delivered_ts < '2018-06-01'
)
SELECT CASE WHEN f.delivered_ts > f.est_ts
            THEN 'First order late' ELSE 'First order on time' END AS first_order_delivery,
       COUNT(DISTINCT f.customer_unique_id)  AS customers,
       COUNT(DISTINCT o2.customer_unique_id) AS returned_within_90d,
       ROUND(100.0 * COUNT(DISTINCT o2.customer_unique_id)
             / COUNT(DISTINCT f.customer_unique_id), 2) AS return_rate_pct
FROM first_orders f
LEFT JOIN ordered o2
       ON o2.customer_unique_id = f.customer_unique_id
      AND o2.rn > 1
      AND o2.ts < '2018-09-01'
      AND julianday(o2.ts) >  julianday(f.delivered_ts)
      AND julianday(o2.ts) <= julianday(f.delivered_ts) + 90
GROUP BY 1;



/* ------------------------------------------------------------
   4) Same analysis by delay bucket (shows the dose-response)
   If late delivery really matters, the return rate should fall
   as the delay grows, not just between "late" and "on time".
   Same CTEs and rules as query 3; only the grouping changes.
   ------------------------------------------------------------ */
WITH ordered AS (
  SELECT c.customer_unique_id,
         o.order_purchase_timestamp       AS ts,
         o.order_delivered_customer_date  AS delivered_ts,
         o.order_estimated_delivery_date  AS est_ts,
         ROW_NUMBER() OVER (PARTITION BY c.customer_unique_id
                            ORDER BY o.order_purchase_timestamp, o.order_id) AS rn
  FROM orders o
  JOIN customers c ON o.customer_id = c.customer_id
  WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
first_orders AS (
  SELECT customer_unique_id, ts, delivered_ts, est_ts,
         julianday(delivered_ts) - julianday(est_ts) AS delay_days
  FROM ordered
  WHERE rn = 1
    AND delivered_ts IS NOT NULL
    AND ts >= '2017-01-01'
    AND delivered_ts < '2018-06-01'
)
SELECT CASE
         WHEN f.delay_days <= 0 THEN '1. On time or early'
         WHEN f.delay_days <= 3 THEN '2. Up to 3 days late'
         WHEN f.delay_days <= 7 THEN '3. 3-7 days late'
         ELSE                        '4. 7+ days late'
       END AS first_order_delay,
       COUNT(DISTINCT f.customer_unique_id)  AS customers,
       COUNT(DISTINCT o2.customer_unique_id) AS returned_within_90d,
       ROUND(100.0 * COUNT(DISTINCT o2.customer_unique_id)
             / COUNT(DISTINCT f.customer_unique_id), 2) AS return_rate_pct
FROM first_orders f
LEFT JOIN ordered o2
       ON o2.customer_unique_id = f.customer_unique_id
      AND o2.rn > 1
      AND o2.ts < '2018-09-01'
      AND julianday(o2.ts) >  julianday(f.delivered_ts)
      AND julianday(o2.ts) <= julianday(f.delivered_ts) + 90
GROUP BY 1
ORDER BY 1;