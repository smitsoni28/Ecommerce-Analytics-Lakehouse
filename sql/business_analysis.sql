-- Run in Databricks SQL. Money is GBP. Rates are fractions.
-- The December 2009 cohort may include older customers. December 2011 is partial.
SET TIME ZONE 'UTC';

-- 01. How much gross, cancelled, and net revenue did we record each month? Calendar join and separate revenue sums.
WITH activity AS (
    SELECT date_key, revenue AS gross, 0 AS cancelled FROM workspace.retail.fact_sales
    UNION ALL
    SELECT date_key, 0, -revenue FROM workspace.retail.fact_cancellations
)
SELECT d.year_month, MAX(d.is_partial_month) AS is_partial_month,
       COALESCE(SUM(a.gross), 0) AS gross, COALESCE(SUM(a.cancelled), 0) AS cancelled,
       COALESCE(SUM(a.gross), 0) - COALESCE(SUM(a.cancelled), 0) AS net
FROM workspace.retail.dim_date d LEFT JOIN activity a USING (date_key)
GROUP BY d.year_month ORDER BY d.year_month;

-- 02. How did net revenue change from the prior calendar month? Calendar spine and LAG.
WITH activity AS (
    SELECT date_key, revenue FROM workspace.retail.fact_sales
    UNION ALL
    SELECT date_key, revenue FROM workspace.retail.fact_cancellations
), monthly AS (
    SELECT d.year_month, MAX(d.is_partial_month) AS is_partial_month,
           COALESCE(SUM(a.revenue), 0) AS net
    FROM workspace.retail.dim_date d LEFT JOIN activity a USING (date_key)
    GROUP BY d.year_month
), comparison AS (
    SELECT *, LAG(net) OVER (ORDER BY year_month) AS prior_net FROM monthly
)
SELECT *, TRY_DIVIDE(net - prior_net, prior_net) AS mom_growth
FROM comparison ORDER BY year_month;

-- 03. How much net revenue accumulated in each year? Monthly CTE and running SUM.
WITH activity AS (
    SELECT date_key, revenue FROM workspace.retail.fact_sales
    UNION ALL
    SELECT date_key, revenue FROM workspace.retail.fact_cancellations
), monthly AS (
    SELECT d.year, d.year_month, COALESCE(SUM(a.revenue), 0) AS net
    FROM workspace.retail.dim_date d LEFT JOIN activity a USING (date_key)
    GROUP BY d.year, d.year_month
)
SELECT *, SUM(net) OVER (
    PARTITION BY year ORDER BY year_month ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
) AS running_net
FROM monthly ORDER BY year_month;

-- 04. What was average order value by month? Gross revenue divided by distinct sales invoice count.
SELECT d.year_month, COALESCE(SUM(s.revenue), 0) AS gross,
       COUNT(DISTINCT s.invoice_no) AS orders,
       TRY_DIVIDE(SUM(s.revenue), COUNT(DISTINCT s.invoice_no)) AS aov
FROM workspace.retail.dim_date d LEFT JOIN workspace.retail.fact_sales s USING (date_key)
GROUP BY d.year_month ORDER BY d.year_month;

-- 05. Which 10 products earned the most gross revenue? Join and descending aggregate.
SELECT p.stock_code, p.description, SUM(s.revenue) AS gross
FROM workspace.retail.fact_sales s JOIN workspace.retail.dim_product p USING (product_key)
GROUP BY p.stock_code, p.description ORDER BY gross DESC, p.stock_code LIMIT 10;

-- 06. Which 10 products sold the most units? Join and quantity aggregate.
SELECT p.stock_code, p.description, SUM(s.quantity) AS units
FROM workspace.retail.fact_sales s JOIN workspace.retail.dim_product p USING (product_key)
GROUP BY p.stock_code, p.description ORDER BY units DESC, p.stock_code LIMIT 10;

-- 07. Which products lead in each country? Partitioned RANK on gross revenue, including ties.
WITH totals AS (
    SELECT c.country, p.stock_code, p.description, SUM(s.revenue) AS gross
    FROM workspace.retail.fact_sales s
    JOIN workspace.retail.dim_country c USING (country_key)
    JOIN workspace.retail.dim_product p USING (product_key)
    GROUP BY c.country, p.stock_code, p.description
), ranked AS (
    SELECT *, RANK() OVER (PARTITION BY country ORDER BY gross DESC) AS product_rank
    FROM totals
)
SELECT * FROM ranked WHERE product_rank <= 3 ORDER BY country, product_rank, stock_code;

-- 08. What is each country's gross revenue and share? Grouped SUM and window total.
WITH totals AS (
    SELECT c.country, SUM(s.revenue) AS gross
    FROM workspace.retail.fact_sales s JOIN workspace.retail.dim_country c USING (country_key)
    GROUP BY c.country
)
SELECT *, TRY_DIVIDE(gross, SUM(gross) OVER ()) AS gross_share
FROM totals ORDER BY gross DESC, country;

-- 09. How does UK gross revenue compare with the rest by month? Conditional aggregates.
SELECT d.year_month,
       SUM(CASE WHEN c.country = 'United Kingdom' THEN s.revenue ELSE 0 END) AS uk_gross,
       SUM(CASE WHEN c.country IS NOT NULL AND c.country <> 'United Kingdom'
                THEN s.revenue ELSE 0 END) AS rest_gross,
       SUM(CASE WHEN c.country IS NULL THEN s.revenue ELSE 0 END) AS missing_country_gross
FROM workspace.retail.fact_sales s
JOIN workspace.retail.dim_date d USING (date_key)
JOIN workspace.retail.dim_country c USING (country_key)
GROUP BY d.year_month ORDER BY d.year_month;

-- 10. How many known buyers were new or returning each month? Distinct customer months and first-purchase join.
WITH activity AS (
    SELECT DISTINCT s.customer_key, d.year_month
    FROM workspace.retail.fact_sales s JOIN workspace.retail.dim_date d USING (date_key)
    WHERE s.customer_key <> -1
), months AS (
    SELECT DISTINCT year_month FROM workspace.retail.dim_date
)
SELECT m.year_month,
       COUNT_IF(DATE_FORMAT(c.first_purchase_date, 'yyyy-MM') = m.year_month) AS new_customers,
       COUNT_IF(DATE_FORMAT(c.first_purchase_date, 'yyyy-MM') < m.year_month) AS returning_customers
FROM months m LEFT JOIN activity a USING (year_month)
LEFT JOIN workspace.retail.dim_customer c USING (customer_key)
GROUP BY m.year_month ORDER BY m.year_month;

-- 11. How many known buyers returned in months 0–12 after their first purchase? Cohort CTEs and conditional pivot.
WITH cohorts AS (
    SELECT customer_key, TRUNC(first_purchase_date, 'MM') AS cohort_month
    FROM workspace.retail.dim_customer WHERE customer_key <> -1 AND first_purchase_date IS NOT NULL
), sizes AS (
    SELECT cohort_month, COUNT(*) AS cohort_size FROM cohorts GROUP BY cohort_month
), activity AS (
    SELECT DISTINCT s.customer_key, TRUNC(d.date, 'MM') AS activity_month
    FROM workspace.retail.fact_sales s JOIN workspace.retail.dim_date d USING (date_key)
    WHERE s.customer_key <> -1
), retained AS (
    SELECT c.cohort_month, CAST(MONTHS_BETWEEN(a.activity_month, c.cohort_month) AS INT) AS month_number,
           COUNT(*) AS active_customers
    FROM cohorts c JOIN activity a USING (customer_key)
    WHERE a.activity_month BETWEEN c.cohort_month AND ADD_MONTHS(c.cohort_month, 12)
    GROUP BY 1, 2
), bounds AS (
    SELECT TRUNC(MAX(date), 'MM') AS last_month FROM workspace.retail.dim_date
), grid AS (
    SELECT s.cohort_month, s.cohort_size, months.month_number,
           CASE WHEN ADD_MONTHS(s.cohort_month, months.month_number) <= b.last_month
                THEN TRY_DIVIDE(COALESCE(r.active_customers, 0), s.cohort_size) END AS retention_rate
    FROM sizes s CROSS JOIN (SELECT EXPLODE(SEQUENCE(0, 12)) AS month_number) months
    CROSS JOIN bounds b LEFT JOIN retained r
        ON r.cohort_month = s.cohort_month AND r.month_number = months.month_number
)
SELECT cohort_month, cohort_size,
       MAX(IF(month_number = 0, retention_rate, NULL)) AS m0,
       MAX(IF(month_number = 1, retention_rate, NULL)) AS m1,
       MAX(IF(month_number = 2, retention_rate, NULL)) AS m2,
       MAX(IF(month_number = 3, retention_rate, NULL)) AS m3,
       MAX(IF(month_number = 4, retention_rate, NULL)) AS m4,
       MAX(IF(month_number = 5, retention_rate, NULL)) AS m5,
       MAX(IF(month_number = 6, retention_rate, NULL)) AS m6,
       MAX(IF(month_number = 7, retention_rate, NULL)) AS m7,
       MAX(IF(month_number = 8, retention_rate, NULL)) AS m8,
       MAX(IF(month_number = 9, retention_rate, NULL)) AS m9,
       MAX(IF(month_number = 10, retention_rate, NULL)) AS m10,
       MAX(IF(month_number = 11, retention_rate, NULL)) AS m11,
       MAX(IF(month_number = 12, retention_rate, NULL)) AS m12
FROM grid GROUP BY cohort_month, cohort_size ORDER BY cohort_month;

-- 12. What share of known buyers purchased twice or more? Customer-level distinct invoice count.
WITH orders AS (
    SELECT customer_key, COUNT(DISTINCT invoice_no) AS invoices
    FROM workspace.retail.fact_sales WHERE customer_key <> -1 GROUP BY customer_key
)
SELECT COUNT(*) AS known_customers, COUNT_IF(invoices >= 2) AS repeat_customers,
       TRY_DIVIDE(COUNT_IF(invoices >= 2), COUNT(*)) AS repeat_rate
FROM orders;

-- 13. How often do known customers order? Bucket customer-level distinct invoice counts.
WITH orders AS (
    SELECT customer_key, COUNT(DISTINCT invoice_no) AS invoices
    FROM workspace.retail.fact_sales WHERE customer_key <> -1 GROUP BY customer_key
), buckets AS (
    SELECT CASE WHEN invoices <= 3 THEN CAST(invoices AS STRING)
                WHEN invoices <= 9 THEN '4–9' ELSE '10+' END AS invoice_bucket,
           CASE WHEN invoices <= 3 THEN invoices WHEN invoices <= 9 THEN 4 ELSE 10 END AS sort_order
    FROM orders
)
SELECT invoice_bucket, COUNT(*) AS customers FROM buckets
GROUP BY invoice_bucket, sort_order ORDER BY sort_order;

-- 14. How long do repeat buyers wait between orders? Deduplicate invoices, use LAG, then MEDIAN.
WITH orders AS (
    SELECT customer_key, invoice_no, MIN(invoice_ts) AS ordered_at
    FROM workspace.retail.fact_sales WHERE customer_key <> -1 GROUP BY customer_key, invoice_no
), gaps AS (
    SELECT DATEDIFF(TO_DATE(ordered_at), TO_DATE(LAG(ordered_at) OVER (
        PARTITION BY customer_key ORDER BY ordered_at, invoice_no
    ))) AS days_between
    FROM orders
)
SELECT MEDIAN(days_between) AS median_days_between_orders FROM gaps;

-- 15. What share of invoices and gross value was cancelled by month? Union with typed invoice counts.
WITH activity AS (
    SELECT date_key, invoice_no, revenue, FALSE AS is_cancel FROM workspace.retail.fact_sales
    UNION ALL
    SELECT date_key, invoice_no, revenue, TRUE FROM workspace.retail.fact_cancellations
), totals AS (
    SELECT d.year_month,
           COUNT(DISTINCT CASE WHEN NOT a.is_cancel THEN a.invoice_no END) AS orders,
           COUNT(DISTINCT CASE WHEN a.is_cancel THEN a.invoice_no END) AS cancel_invoices,
           SUM(CASE WHEN NOT a.is_cancel THEN a.revenue ELSE 0 END) AS gross,
           ABS(SUM(CASE WHEN a.is_cancel THEN a.revenue ELSE 0 END)) AS cancelled
    FROM workspace.retail.dim_date d LEFT JOIN activity a USING (date_key)
    GROUP BY d.year_month
)
SELECT *, TRY_DIVIDE(cancel_invoices, cancel_invoices + orders) AS cancel_rate_invoices,
       TRY_DIVIDE(cancelled, gross) AS cancel_rate_value
FROM totals ORDER BY year_month;

-- 16. Which products lost the most value to cancellations? Product join and absolute signed sum.
SELECT p.stock_code, p.description, ABS(SUM(c.revenue)) AS cancelled
FROM workspace.retail.fact_cancellations c JOIN workspace.retail.dim_product p USING (product_key)
GROUP BY p.stock_code, p.description ORDER BY cancelled DESC, p.stock_code LIMIT 10;

-- 17. Where are cancellation rates highest among countries with at least 50 invoices? Conditional aggregation and threshold.
WITH activity AS (
    SELECT country_key, invoice_no, revenue, FALSE AS is_cancel FROM workspace.retail.fact_sales
    UNION ALL
    SELECT country_key, invoice_no, revenue, TRUE FROM workspace.retail.fact_cancellations
), totals AS (
    SELECT c.country,
           COUNT(DISTINCT CASE WHEN NOT a.is_cancel THEN a.invoice_no END) AS orders,
           COUNT(DISTINCT CASE WHEN a.is_cancel THEN a.invoice_no END) AS cancel_invoices,
           SUM(CASE WHEN NOT a.is_cancel THEN a.revenue ELSE 0 END) AS gross,
           ABS(SUM(CASE WHEN a.is_cancel THEN a.revenue ELSE 0 END)) AS cancelled
    FROM activity a JOIN workspace.retail.dim_country c USING (country_key)
    GROUP BY c.country
)
SELECT *, TRY_DIVIDE(cancel_invoices, orders + cancel_invoices) AS cancel_rate_invoices,
       TRY_DIVIDE(cancelled, gross) AS cancel_rate_value
FROM totals WHERE orders + cancel_invoices >= 50
ORDER BY cancel_rate_invoices DESC, country;

-- 18. How many known buyers and how much gross revenue are in each RFM segment? Grouped snapshot measures.
SELECT segment, COUNT(*) AS customers, SUM(monetary) AS gross
FROM workspace.retail.gold_customer_rfm GROUP BY segment ORDER BY gross DESC, segment;

-- 19. Which At Risk buyers have the highest historical spend? Snapshot filter, customer join, and descending sort.
SELECT r.customer_id, c.primary_country, r.recency_days, r.frequency, r.monetary,
       r.r_score, r.f_score, r.m_score
FROM workspace.retail.gold_customer_rfm r JOIN workspace.retail.dim_customer c USING (customer_key)
WHERE r.segment = 'At Risk' ORDER BY r.monetary DESC, r.customer_id;

-- 20. What share of known-buyer gross comes from the top 1, 5, 10, and 20 percent? Windows and conditional sums.
WITH ranked AS (
    SELECT monetary, ROW_NUMBER() OVER (ORDER BY monetary DESC, customer_id) AS spend_rank,
           COUNT(*) OVER () AS population
    FROM workspace.retail.gold_customer_rfm
), thresholds AS (
    SELECT EXPLODE(ARRAY(1, 5, 10, 20)) AS top_percent
)
SELECT t.top_percent, COUNT_IF(r.spend_rank <= CEIL(r.population * t.top_percent / 100.0)) AS customers,
       TRY_DIVIDE(SUM(CASE WHEN r.spend_rank <= CEIL(r.population * t.top_percent / 100.0)
                           THEN r.monetary ELSE 0 END), SUM(r.monetary)) AS gross_share
FROM thresholds t LEFT JOIN ranked r ON TRUE
GROUP BY t.top_percent ORDER BY t.top_percent;

-- 21. Which known customers spend more than the average customer? Scalar subquery on the RFM snapshot.
SELECT customer_id, monetary
FROM workspace.retail.gold_customer_rfm
WHERE monetary > (SELECT AVG(monetary) FROM workspace.retail.gold_customer_rfm)
ORDER BY monetary DESC, customer_id;

-- 22. What share of gross cannot be attributed to a known customer? Conditional revenue share.
SELECT SUM(CASE WHEN customer_key = -1 THEN revenue ELSE 0 END) AS unknown_gross,
       SUM(revenue) AS gross,
       TRY_DIVIDE(SUM(CASE WHEN customer_key = -1 THEN revenue ELSE 0 END), SUM(revenue)) AS unknown_gross_share
FROM workspace.retail.fact_sales;
