/* ------------------------------------------------------------
   1) Headline number: what share of customers ever bought twice?
   Step 1 (per_customer): count valid orders per real customer.
   Step 2: customers with more than 1 order are repeat customers.
   SUM(n_orders > 1) works because in SQLite a true condition = 1
   and a false condition = 0, so the SUM counts the true ones.
   ------------------------------------------------------------ */
WITH per_customer AS (
  SELECT c.customer_unique_id,
         COUNT(*) AS n_orders
  FROM orders o
  JOIN customers c ON o.customer_id = c.customer_id
  WHERE o.order_status NOT IN ('canceled', 'unavailable')
  GROUP BY 1
)
SELECT COUNT(*)                                          AS customers,
       SUM(n_orders > 1)                                 AS repeat_customers,
       ROUND(100.0 * SUM(n_orders > 1) / COUNT(*), 2)    AS repeat_rate_pct
FROM per_customer;



/* ------------------------------------------------------------
   2) Full cohort retention table (feeds the heatmap)
   Four layers, each one builds on the previous:
     customer_orders : every valid order, tagged with the real
                       customer and its month ('2017-10')
     first_order     : each customer's cohort = earliest order month
     activity        : months elapsed between cohort month and each
                       order month (SQLite has no month-difference
                       function, so we convert 'YYYY-MM' to
                       year*12 + month and subtract)
     cohort_counts   : distinct customers per cohort per month number
   DISTINCT in 'activity' makes a customer count once per month,
   even if they ordered twice in that month.
   Note: first_order is built from ALL months, so a customer whose
   first order was in 2016 stays in a 2016 cohort and is filtered
   out at the end, instead of being mislabeled as a 2017 newcomer.
   ------------------------------------------------------------ */
WITH customer_orders AS (
  SELECT c.customer_unique_id,
         strftime('%Y-%m', o.order_purchase_timestamp) AS order_month
  FROM orders o
  JOIN customers c ON o.customer_id = c.customer_id
  WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
first_order AS (
  SELECT customer_unique_id,
         MIN(order_month) AS cohort_month
  FROM customer_orders
  GROUP BY 1
),
activity AS (
  SELECT DISTINCT
         co.customer_unique_id,
         f.cohort_month,
         (CAST(substr(co.order_month, 1, 4) AS INT) * 12
        + CAST(substr(co.order_month, 6, 2) AS INT))
       - (CAST(substr(f.cohort_month, 1, 4) AS INT) * 12
        + CAST(substr(f.cohort_month, 6, 2) AS INT)) AS month_number
  FROM customer_orders co
  JOIN first_order f ON co.customer_unique_id = f.customer_unique_id
  WHERE co.order_month <= '2018-08'          -- ignore the cut-off months
),
cohort_counts AS (
  SELECT cohort_month,
         month_number,
         COUNT(*) AS customers
  FROM activity
  GROUP BY 1, 2
)
SELECT cohort_month,
       month_number,
       customers,
       -- FIRST_VALUE picks the month-0 count of the SAME cohort,
       -- which becomes the denominator for every month.
       ROUND(100.0 * customers /
             FIRST_VALUE(customers) OVER (PARTITION BY cohort_month
                                          ORDER BY month_number), 2) AS retention_pct
FROM cohort_counts
WHERE cohort_month BETWEEN '2017-01' AND '2018-08'
ORDER BY cohort_month, month_number;



/* ------------------------------------------------------------
   3) Cohort summary: size and retention at months 1, 3 and 6
   A compact version of query 2, one row per cohort. It is easier
   to read than the full heatmap and good for a README table.
   CASE WHEN inside MAX() turns rows into columns (a "pivot").
   NULL means "not observable yet" (the cohort is too recent),
   not zero.
   ------------------------------------------------------------ */
WITH customer_orders AS (
  SELECT c.customer_unique_id,
         strftime('%Y-%m', o.order_purchase_timestamp) AS order_month
  FROM orders o
  JOIN customers c ON o.customer_id = c.customer_id
  WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
first_order AS (
  SELECT customer_unique_id, MIN(order_month) AS cohort_month
  FROM customer_orders
  GROUP BY 1
),
activity AS (
  SELECT DISTINCT
         co.customer_unique_id,
         f.cohort_month,
         (CAST(substr(co.order_month, 1, 4) AS INT) * 12
        + CAST(substr(co.order_month, 6, 2) AS INT))
       - (CAST(substr(f.cohort_month, 1, 4) AS INT) * 12
        + CAST(substr(f.cohort_month, 6, 2) AS INT)) AS month_number
  FROM customer_orders co
  JOIN first_order f ON co.customer_unique_id = f.customer_unique_id
  WHERE co.order_month <= '2018-08'
),
cohort_counts AS (
  SELECT cohort_month, month_number, COUNT(*) AS customers
  FROM activity
  GROUP BY 1, 2
)
SELECT cohort_month,
       MAX(CASE WHEN month_number = 0 THEN customers END) AS cohort_size,
       ROUND(100.0 * MAX(CASE WHEN month_number = 1 THEN customers END)
             / MAX(CASE WHEN month_number = 0 THEN customers END), 2) AS month_1_pct,
       ROUND(100.0 * MAX(CASE WHEN month_number = 3 THEN customers END)
             / MAX(CASE WHEN month_number = 0 THEN customers END), 2) AS month_3_pct,
       ROUND(100.0 * MAX(CASE WHEN month_number = 6 THEN customers END)
             / MAX(CASE WHEN month_number = 0 THEN customers END), 2) AS month_6_pct
FROM cohort_counts
WHERE cohort_month BETWEEN '2017-01' AND '2018-08'
GROUP BY 1
ORDER BY 1;


/* ------------------------------------------------------------
   4) How long after the first order does the second one happen?
   ROW_NUMBER numbers each customer's orders by time. We join
   order #1 to order #2 and measure the gap in days.
   ------------------------------------------------------------ */
WITH ordered AS (
  SELECT c.customer_unique_id,
         o.order_purchase_timestamp AS ts,
         ROW_NUMBER() OVER (PARTITION BY c.customer_unique_id
                            ORDER BY o.order_purchase_timestamp) AS rn
  FROM orders o
  JOIN customers c ON o.customer_id = c.customer_id
  WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
gaps AS (
  SELECT a.customer_unique_id,
         julianday(b.ts) - julianday(a.ts) AS gap_days
  FROM ordered a
  JOIN ordered b ON a.customer_unique_id = b.customer_unique_id
                AND a.rn = 1 AND b.rn = 2
)
SELECT CASE WHEN gap_days < 1   THEN '1. Within 24 hours'
            WHEN gap_days <= 30  THEN '2. 1-30 days'
            WHEN gap_days <= 90  THEN '3. 31-90 days'
            WHEN gap_days <= 180 THEN '4. 91-180 days'
            ELSE '5. 181+ days' END AS gap_bucket,
       COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM gaps), 2) AS pct
FROM gaps
GROUP BY 1
ORDER BY 1;
