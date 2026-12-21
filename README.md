# Olist E-commerce: Order Funnel, Cohort Retention & Delivery Impact

**[🔗 Open Live Interactive Dashboard](https://mayursable-17.github.io/olist-funnel-cohort-retention/dashboard/interactive_dashboard.html)**

**Business question:** Why do so few Olist customers order again, and is late delivery the cause?

**Answer in one line:** Only 3.04% of 94,990 customers ordered twice. Late delivery cuts review scores from 4.30 to 2.57 on average, but it explains little of the low retention (90-day return rate 0.85% for late first orders vs 1.17% for on-time ones).

**Tools:** SQLite (CTEs, window functions, multi-table joins), Power BI
**Data:** [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) (99,441 orders, 8 tables imported, Jan 2017 - Aug 2018 analysed)

## Key Results

| Area | Finding |
|---|---|
| Order funnel | 97.02% of orders are delivered. The biggest leak is Approved → Shipped (1,623 orders). |
| Retention | 3.04% of customers ordered twice (2.10% excluding repeat orders placed within 24 hours). Month-1 retention is 0.22%-0.71% in every cohort with month-1 data. |
| Satisfaction | Late orders average 2.57 stars vs 4.30 for on-time orders. |
| Delivery vs retention | Late first order: 0.85% returned within 90 days. On-time first order: 1.17%. |

## Dashboard

![Order funnel](dashboard/page1_funnel.png)
![Cohort retention](dashboard/page2_cohort.png)
![Delivery and satisfaction](dashboard/page3_delivery.png)

## Project Structure

```
olist-funnel-cohort-retention/
├── sql/         00_setup, 01_audit, 02_funnel, 03_cohort, 04_delivery
├── scripts/     build_and_export.py (rebuilds DB, exports CSVs, verifies stats)
├── exports/     12 query results (CSV) used by the dashboard
├── dashboard/   olist_dashboard.pbix, olist_dashboard.pdf and page screenshots
├── LICENSE
└── README.md
```

## Data Audit Findings

**Rows per table**

| Table | Rows |
|---|---|
| orders | 99,441 |
| customers | 99,441 |
| order_items | 112,650 |
| payments | 103,886 |
| reviews | 99,224 |
| products | 32,951 |

The sellers and category-translation tables were also imported but are not used in this analysis. The geolocation table was skipped.

**Key findings**
- **Customer identity:** 99,441 orders map to 96,096 unique customers. `customer_id` is created per order, so all retention analysis uses `customer_unique_id`. The overall repeat-rate query counts **94,990** customers across all valid orders (excluding canceled and unavailable orders), while the Jan 2017 - Aug 2018 cohort table sums to **94,697** (293 customers placed their first valid order in 2016 or Sep-Oct 2018).
- **Order status:** 97.02% of orders were delivered. 1.24% were canceled or unavailable (excluded from cohorts) and 1.74% never completed delivery (shipped but not delivered, or stuck before shipping).
- **Analysis window:** Volume is sparse before Jan 2017 (329 orders across Sep-Dec 2016, with Nov missing) and the data cuts off after Aug 2018 (20 orders in Sep-Oct 2018). The analysis covers **Jan 2017 to Aug 2018**, which keeps 99,092 of 99,441 orders (99.65%).
- **Seasonality:** Orders peak in Nov 2017 (7,544, likely Black Friday) and plateau at roughly 6,000-7,300 per month through 2018.
- **Missing timestamps:** 160 orders were never approved, 1,783 never shipped and 2,965 have no delivery date. These are genuine funnel drop-offs, so they were kept, not deleted. Blank cells were converted from empty text to NULL so `COUNT()` works for funnel stages.
- **Date integrity:** 0 orders have a delivery date earlier than the purchase date, so no timestamp cleaning was needed.
- **Duplicate reviews:** 547 orders have more than one review (4 have three). Scores are averaged per order before joining, to avoid double-counting.
- **Missing reviews:** 768 orders have no review across all 99,441 orders (644 among delivered orders in the Jan 2017 - Aug 2018 window). They are excluded from satisfaction analysis only.

## Order Funnel Findings

Olist has no clickstream data, so the funnel is the order lifecycle (Purchased → Approved → Shipped → Delivered).

| Stage | Orders | % of purchased |
|---|---|---|
| Purchased | 99,441 | 100.00% |
| Approved | 99,281 | 99.84% |
| Shipped | 97,658 | 98.21% |
| Delivered | 96,476 | 97.02% |

- **Biggest leak:** Approved → Shipped loses 1,623 orders (1.63%), more than Purchased → Approved (160) or Shipped → Delivered (1,182).
- **Improving over time:** Delivery completion rose from 93.75% (Jan 2017) to a peak of 98.85% (Jun 2018). Nov 2017, the peak-volume month (7,544 orders), held at 96.61%.
- **Small geographic spread:** Across the 24 states with 100+ orders, completion ranges from 95.68% (SE) to 98.18% (ES). 8 of the 10 lowest states are in the Northeast.
- **Rio de Janeiro is the outlier among large markets:** 12.9% of orders but 16.7% of undelivered orders.
- **Method notes:** The overall funnel uses all 99,441 orders. The monthly and state views use the Jan 2017 - Aug 2018 window. States with under 100 orders (3 states, 193 orders) were excluded to avoid small-sample noise. Late-2018 months may be slightly understated because some orders were still in transit at the data cutoff. Delivery completion also counts cancellations as failures.

## Cohort Retention Findings

Customers are grouped by the month of their first order (cohort). Retention is the share of each cohort that ordered again N months later. All queries use `customer_unique_id`; canceled and unavailable orders are excluded.

- **Repeat rate is very low:** only 2,888 of 94,990 customers (3.04%) placed more than one order.
- **Month-1 retention is under 1% in every cohort that has month-1 data** (range 0.22% to 0.71%).
- **No retention decay curve:** returning customers appear at a low, steady rate for up to 19 months, rather than clustering shortly after the first purchase.
- **Nearly a third of repeat customers ordered again within 24 hours:** 896 of the 2,888 (31%). This is more likely a split or duplicate purchase than a real return. Excluding them, only **1,992 customers (2.10%)** came back more than a day later, and **1,421 (1.50%)** after more than 30 days.
- **No best moment to win customers back:** among customers who returned after 24 hours, return timing is spread evenly across 1-30 days (29%), 31-90 days (25%), 91-180 days (21%) and 181+ days (25%).
- **Black Friday cohort has the lowest month-6 retention:** the Nov 2017 cohort (7,190 customers, the largest) retains 0.11% at month 6 (about 8 customers), against 0.16%-0.42% for other cohorts with month-6 data. The counts are small, so this is a hypothesis to test, not a conclusion.
- **Method notes:** Orders after Aug 2018 are excluded from the cohort tables, so recent cohorts show blanks ("not yet observable") for future months while observable zero-return months (`2017-01` months 9 and 18; `2017-02` month 18) are explicitly recorded as `0.0%`. Overall repeat rate and repeat-gap buckets span all valid orders (`94,990` customers). Later cohorts had less time to return, so long-gap returns are understated for them. Early cohorts (Jan-Feb 2017, under 2,000 customers) are small, so one customer moves their percentages by 0.06-0.13 points.

## Delivery, Satisfaction & Repeat Purchase Findings

Delay = delivered date minus estimated delivery date. Window: orders purchased Jan 2017 - Aug 2018. Review scores are averaged per order to avoid double-counting.

| Delivery | Orders | Avg review score |
|---|---|---|
| On time or early | 87,902 | 4.30 |
| Up to 3 days late | 2,635 | 3.77 |
| 3-7 days late | 1,773 | 2.32 |
| 7+ days late | 3,250 | 1.73 |

- **Late delivery sharply lowers satisfaction:** late orders (about 8% of reviewed orders) average 2.57 stars vs 4.30 for on-time orders, and 54% of them get 1-2 stars vs 9%.
- **Scores fall steadily with lateness**, and the 7+ days bucket (3,250 orders, 42% of all late orders) scores lowest at 1.73.
- **Late delivery has only a small association with repeat purchase:** 0.85% of customers with a late first order ordered again within 90 days of delivery, vs 1.17% for on-time first orders (two-proportion z-test, `z = -2.25`, `p = 0.024`). That is a ~28% relative drop, but only a 0.32 percentage-point gap in absolute terms—if the whole gap were caused by lateness, it would account for roughly 19 customers.
- **No clear gradient in return rate:** 1.17% (on time), 1.03% (up to 3 days late), 0.57% (3-7 days) and 0.86% (7+ days). Late-bucket counts are small (8-24 returning customers, with overlapping 95% Wilson CIs), so differences between late buckets should not be over-read.
- **Takeaway:** delivery speed explains review scores far better than it explains retention. Even customers with on-time first orders rarely return (1.17%), so the retention problem lies elsewhere.
- **Method notes:** Return = a later order placed within 90 days after the first order was delivered, which excludes same-day split orders. First orders delivered before Jun 2018 only, so every customer has 90 days of follow-up. Of the 768 orders with no review overall, 644 are delivered orders in the Jan 2017 - Aug 2018 window and are excluded from satisfaction analysis.

## Recommendations

1. **Fix late deliveries to protect ratings, not to fix retention.** Prioritise orders 7+ days late: 42% of late orders and the lowest score (1.73).
2. **Look beyond delivery for the retention problem.** Even customers with an on-time first order return only 1.17% of the time within 90 days. Examine product category, price and one-off purchases next.
3. **A/B test win-back timing.** Returns are spread evenly over 6+ months, so test offers at 30, 90 and 180 days instead of assuming one window.

## Limitations

- Results show association, not causation. Late orders cluster in certain months and regions.
- The dataset has no web or app activity, so the funnel is the order lifecycle.
- Late-bucket return counts are small (8-24 customers).
- Customers acquired late in 2018 had less time to return before the data ends.
- Review analysis covers only orders where the customer left a review.

## How to Reproduce

**Automated (recommended):**
1. Download the dataset from Kaggle and place the CSV files in `data/` (gitignored).
2. Run `python scripts/build_and_export.py --build` to load all 8 tables into SQLite, apply `sql/00_setup.sql`, export all 12 CSVs to `exports/`, verify consistency, and run the statistical tests.
3. Open `dashboard/olist_dashboard.pbix` in Power BI Desktop and refresh.

**Verify existing exports only (no raw data needed):**
```bash
python scripts/build_and_export.py --verify
```

**Manual (DB Browser for SQLite):**
1. Import the CSVs into SQLite using table names `orders`, `customers`, `order_items`, `payments`, `reviews`, `products`, `sellers` and `category_translation`.
2. Run the SQL files in `sql/` in order: `00_setup`, `01_audit`, `02_funnel`, `03_cohort`, `04_delivery`.
3. Export each query result to `exports/` and open `dashboard/olist_dashboard.pbix` in Power BI Desktop.
