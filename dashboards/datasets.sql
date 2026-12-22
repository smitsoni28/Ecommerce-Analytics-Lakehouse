-- Add each named SELECT as a separate Databricks AI/BI SQL dataset.
-- Parameters are strings and default to All. See BUILD_GUIDE.md.

-- Dataset: year_options
SELECT 'All' AS year_option
UNION ALL SELECT DISTINCT CAST(year AS STRING) FROM workspace.retail.dim_date
ORDER BY year_option;

-- Dataset: country_options
SELECT 'All' AS country_option
UNION ALL SELECT DISTINCT COALESCE(country, '(Missing)') FROM workspace.retail.dim_country
ORDER BY country_option;

-- Dataset: executive_kpis
WITH activity AS (
    SELECT invoice_no, date_key, country_key, revenue, FALSE AS is_cancel FROM workspace.retail.fact_sales
    UNION ALL
    SELECT invoice_no, date_key, country_key, revenue, TRUE FROM workspace.retail.fact_cancellations
), totals AS (
    SELECT COALESCE(SUM(CASE WHEN NOT a.is_cancel THEN a.revenue ELSE 0 END), 0) AS gross,
           COALESCE(ABS(SUM(CASE WHEN a.is_cancel THEN a.revenue ELSE 0 END)), 0) AS cancelled,
           COUNT(DISTINCT CASE WHEN NOT a.is_cancel THEN a.invoice_no END) AS orders,
           COUNT(DISTINCT CASE WHEN a.is_cancel THEN a.invoice_no END) AS cancel_invoices
    FROM activity a
    JOIN workspace.retail.dim_date d USING (date_key)
    JOIN workspace.retail.dim_country c USING (country_key)
    WHERE (:executive_year = 'All' OR CAST(d.year AS STRING) = :executive_year)
      AND (:executive_country = 'All' OR COALESCE(c.country, '(Missing)') = :executive_country)
)
SELECT gross, gross - cancelled AS net, orders, TRY_DIVIDE(gross, orders) AS aov,
       TRY_DIVIDE(cancel_invoices, cancel_invoices + orders) AS cancel_rate_invoices
FROM totals;

-- Dataset: executive_monthly
WITH activity AS (
    SELECT date_key, country_key, revenue, FALSE AS is_cancel FROM workspace.retail.fact_sales
    UNION ALL
    SELECT date_key, country_key, revenue, TRUE FROM workspace.retail.fact_cancellations
), country_activity AS (
    SELECT a.date_key, a.revenue, a.is_cancel
    FROM activity a JOIN workspace.retail.dim_country c USING (country_key)
    WHERE :executive_country = 'All' OR COALESCE(c.country, '(Missing)') = :executive_country
), monthly AS (
    SELECT TRUNC(d.date, 'MM') AS month_start, d.year, MAX(d.is_partial_month) AS is_partial_month,
           SUM(CASE WHEN NOT a.is_cancel THEN a.revenue ELSE 0 END) AS gross,
           ABS(SUM(CASE WHEN a.is_cancel THEN a.revenue ELSE 0 END)) AS cancelled
    FROM workspace.retail.dim_date d LEFT JOIN country_activity a USING (date_key)
    GROUP BY TRUNC(d.date, 'MM'), d.year
), comparison AS (
    SELECT *, gross - cancelled AS net,
           LAG(gross - cancelled) OVER (ORDER BY month_start) AS prior_net
    FROM monthly
)
SELECT month_start, is_partial_month, metric, value
FROM comparison
LATERAL VIEW STACK(4,
    'Gross', CAST(gross AS DOUBLE),
    'Cancelled', CAST(cancelled AS DOUBLE),
    'Net', CAST(net AS DOUBLE),
    'Net growth', CAST(TRY_DIVIDE(net - prior_net, prior_net) AS DOUBLE)
) series AS metric, value
WHERE :executive_year = 'All' OR CAST(year AS STRING) = :executive_year
ORDER BY month_start, metric;

-- Dataset: segments
SELECT segment, COUNT(*) AS customers, SUM(monetary) AS gross
FROM workspace.retail.gold_customer_rfm GROUP BY segment ORDER BY gross DESC, segment;

-- Dataset: cohort_retention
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
)
SELECT DATE_FORMAT(s.cohort_month, 'yyyy-MM') AS cohort_month, months.month_number, s.cohort_size,
       COALESCE(r.active_customers, 0) AS active_customers,
       TRY_DIVIDE(COALESCE(r.active_customers, 0), s.cohort_size) AS retention_rate
FROM sizes s CROSS JOIN (SELECT EXPLODE(SEQUENCE(0, 12)) AS month_number) months
CROSS JOIN bounds b LEFT JOIN retained r
    ON r.cohort_month = s.cohort_month AND r.month_number = months.month_number
WHERE ADD_MONTHS(s.cohort_month, months.month_number) <= b.last_month
ORDER BY cohort_month, month_number;

-- Dataset: repeat_rate
WITH orders AS (
    SELECT customer_key, COUNT(DISTINCT invoice_no) AS invoices
    FROM workspace.retail.fact_sales WHERE customer_key <> -1 GROUP BY customer_key
)
SELECT TRY_DIVIDE(COUNT_IF(invoices >= 2), COUNT(*)) AS repeat_rate FROM orders;

-- Dataset: concentration
WITH ranked AS (
    SELECT monetary, ROW_NUMBER() OVER (ORDER BY monetary DESC, customer_id) AS spend_rank,
           COUNT(*) OVER () AS population
    FROM workspace.retail.gold_customer_rfm
)
SELECT t.top_percent, COUNT_IF(r.spend_rank <= CEIL(r.population * t.top_percent / 100.0)) AS customers,
       TRY_DIVIDE(SUM(CASE WHEN r.spend_rank <= CEIL(r.population * t.top_percent / 100.0)
                           THEN r.monetary ELSE 0 END), SUM(r.monetary)) AS gross_share
FROM (SELECT EXPLODE(ARRAY(1, 5, 10, 20)) AS top_percent) t LEFT JOIN ranked r ON TRUE
GROUP BY t.top_percent ORDER BY t.top_percent;

-- Dataset: at_risk
SELECT r.customer_id, c.primary_country, r.recency_days, r.frequency, r.monetary,
       r.r_score, r.f_score, r.m_score
FROM workspace.retail.gold_customer_rfm r JOIN workspace.retail.dim_customer c USING (customer_key)
WHERE r.segment = 'At Risk' ORDER BY r.monetary DESC, r.customer_id;

-- Dataset: top_products
WITH activity AS (
    SELECT product_key, country_key, revenue AS gross, revenue AS net, quantity AS units
    FROM workspace.retail.fact_sales
    UNION ALL
    SELECT product_key, country_key, 0, revenue, 0
    FROM workspace.retail.fact_cancellations
)
SELECT p.stock_code, p.description, SUM(a.gross) AS gross, SUM(a.net) AS net, SUM(a.units) AS units
FROM activity a
JOIN workspace.retail.dim_country c USING (country_key)
JOIN workspace.retail.dim_product p USING (product_key)
WHERE :product_country = 'All' OR COALESCE(c.country, '(Missing)') = :product_country
GROUP BY p.stock_code, p.description ORDER BY net DESC, p.stock_code LIMIT 10;

-- Dataset: cancelled_products
SELECT p.stock_code, p.description, ABS(SUM(f.revenue)) AS cancelled
FROM workspace.retail.fact_cancellations f
JOIN workspace.retail.dim_country c USING (country_key)
JOIN workspace.retail.dim_product p USING (product_key)
WHERE :product_country = 'All' OR COALESCE(c.country, '(Missing)') = :product_country
GROUP BY p.stock_code, p.description ORDER BY cancelled DESC, p.stock_code LIMIT 10;

-- Dataset: country_performance
WITH activity AS (
    SELECT country_key, invoice_no, revenue, FALSE AS is_cancel FROM workspace.retail.fact_sales
    UNION ALL
    SELECT country_key, invoice_no, revenue, TRUE FROM workspace.retail.fact_cancellations
), totals AS (
    SELECT COALESCE(c.country, '(Missing)') AS country,
           SUM(CASE WHEN NOT a.is_cancel THEN a.revenue ELSE 0 END) AS gross,
           ABS(SUM(CASE WHEN a.is_cancel THEN a.revenue ELSE 0 END)) AS cancelled,
           COUNT(DISTINCT CASE WHEN NOT a.is_cancel THEN a.invoice_no END) AS orders,
           COUNT(DISTINCT CASE WHEN a.is_cancel THEN a.invoice_no END) AS cancel_invoices
    FROM activity a JOIN workspace.retail.dim_country c USING (country_key)
    WHERE :product_country = 'All' OR COALESCE(c.country, '(Missing)') = :product_country
    GROUP BY COALESCE(c.country, '(Missing)')
)
SELECT *, gross - cancelled AS net, TRY_DIVIDE(gross, orders) AS aov,
       TRY_DIVIDE(cancel_invoices, orders + cancel_invoices) AS cancel_rate_invoices,
       TRY_DIVIDE(cancelled, gross) AS cancel_rate_value
FROM totals ORDER BY gross DESC, country;
