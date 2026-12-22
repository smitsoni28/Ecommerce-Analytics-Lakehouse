-- Each query returns zero rows on a healthy run.
SET TIME ZONE 'UTC';

-- Q01. Workbook counts and audit must agree with the source contract.
WITH expected AS (
    SELECT 'Year 2009-2010' AS source_sheet, 525461 AS expected_row_count
    UNION ALL SELECT 'Year 2010-2011', 541910
), actual AS (
    SELECT source_sheet, COUNT(*) AS bronze_rows
    FROM workspace.retail.bronze_transactions GROUP BY source_sheet
), audit AS (
    SELECT source_sheet, COUNT(*) AS audit_rows, MAX(row_count) AS recorded_rows,
           MAX(expected_row_count) AS recorded_expected
    FROM workspace.retail.pipeline_audit GROUP BY source_sheet
)
SELECT * FROM expected FULL OUTER JOIN actual USING (source_sheet)
FULL OUTER JOIN audit USING (source_sheet)
WHERE expected_row_count IS NULL OR NOT (bronze_rows <=> expected_row_count)
   OR NOT (recorded_rows <=> expected_row_count) OR NOT (recorded_expected <=> expected_row_count)
   OR NOT (audit_rows <=> 1);

-- Q02. Bronze must reconcile to all three Silver outputs, by sheet and overall.
WITH counts AS (
    SELECT source_sheet, COUNT(*) AS delta FROM workspace.retail.bronze_transactions GROUP BY source_sheet
    UNION ALL SELECT source_sheet, -COUNT(*) FROM workspace.retail.silver_sales GROUP BY source_sheet
    UNION ALL SELECT source_sheet, -COUNT(*) FROM workspace.retail.silver_cancellations GROUP BY source_sheet
    UNION ALL SELECT source_sheet, -COUNT(*) FROM workspace.retail.silver_rejected GROUP BY source_sheet
)
SELECT source_sheet, SUM(delta) AS row_difference FROM counts GROUP BY source_sheet HAVING SUM(delta) <> 0;

-- Q03. Check ordered rejection reasons and one survivor per eligible business row.
WITH lines AS (
    SELECT invoice_no, stock_code, description, quantity, invoice_ts, unit_price, customer_id, country,
           source_sheet, CAST(NULL AS STRING) AS reject_reason, FALSE AS is_rejected
    FROM workspace.retail.silver_sales
    UNION ALL
    SELECT invoice_no, stock_code, description, quantity, invoice_ts, unit_price, customer_id, country,
           source_sheet, CAST(NULL AS STRING), FALSE FROM workspace.retail.silver_cancellations
    UNION ALL
    SELECT invoice_no, stock_code, description, quantity, invoice_ts, unit_price, customer_id, country,
           source_sheet, reject_reason, TRUE FROM workspace.retail.silver_rejected
), classified AS (
    SELECT *, CASE
        WHEN source_sheet = 'Year 2009-2010' AND invoice_ts >= TIMESTAMP '2010-12-01 00:00:00' THEN 'OVERLAP_COPY'
        WHEN invoice_no IS NULL OR stock_code IS NULL OR invoice_ts IS NULL OR quantity IS NULL OR unit_price IS NULL THEN 'BAD_FIELDS'
        WHEN invoice_no LIKE 'A%' THEN 'ADJUSTMENT'
        WHEN NOT (stock_code RLIKE '^[0-9]{5}') THEN 'NON_PRODUCT'
        WHEN unit_price <= 0 THEN 'BAD_PRICE'
        WHEN quantity = 0 OR (quantity < 0 AND invoice_no NOT LIKE 'C%')
                          OR (quantity > 0 AND invoice_no LIKE 'C%') THEN 'BAD_QUANTITY'
    END AS first_rule
    FROM lines
), checked AS (
    SELECT *, COUNT_IF(first_rule IS NULL AND NOT is_rejected) OVER (
        PARTITION BY invoice_no, stock_code, description, quantity, invoice_ts, unit_price, customer_id, country
    ) AS survivors
    FROM classified
)
SELECT * FROM checked
WHERE (is_rejected AND reject_reason IS NULL)
   OR (first_rule IS NOT NULL AND NOT (first_rule <=> reject_reason))
   OR (first_rule IS NULL AND (survivors <> 1 OR (is_rejected AND reject_reason <> 'EXACT_DUPLICATE')));

-- Q04. Check signed line amounts and the invoice split.
SELECT 'sales' AS flow, invoice_no, quantity, unit_price, line_amount
FROM workspace.retail.silver_sales
WHERE invoice_no LIKE 'C%' OR quantity <= 0 OR line_amount IS NULL
   OR NOT (line_amount <=> CAST(quantity * unit_price AS DECIMAL(18,2)))
UNION ALL
SELECT 'cancellations', invoice_no, quantity, unit_price, line_amount
FROM workspace.retail.silver_cancellations
WHERE invoice_no NOT LIKE 'C%' OR quantity >= 0 OR line_amount IS NULL
   OR NOT (line_amount <=> CAST(quantity * unit_price AS DECIMAL(18,2)));

-- Q05. Dimension keys must be present and unique.
WITH keys AS (
    SELECT 'dim_date' AS dimension, date_key AS dimension_key FROM workspace.retail.dim_date
    UNION ALL SELECT 'dim_customer', customer_key FROM workspace.retail.dim_customer
    UNION ALL SELECT 'dim_product', product_key FROM workspace.retail.dim_product
    UNION ALL SELECT 'dim_country', country_key FROM workspace.retail.dim_country
)
SELECT dimension, dimension_key, COUNT(*) AS row_count FROM keys
GROUP BY dimension, dimension_key HAVING dimension_key IS NULL OR COUNT(*) <> 1;

-- Q06. Fact builds must preserve Silver line counts and missing-customer lines.
WITH counts AS (
    SELECT 'sales' AS flow, COUNT(*) AS line_delta, COUNT_IF(customer_id IS NULL) AS unknown_delta
    FROM workspace.retail.silver_sales
    UNION ALL
    SELECT 'sales', -COUNT(*), -COUNT_IF(customer_key = -1) FROM workspace.retail.fact_sales
    UNION ALL
    SELECT 'cancellations', COUNT(*), COUNT_IF(customer_id IS NULL) FROM workspace.retail.silver_cancellations
    UNION ALL
    SELECT 'cancellations', -COUNT(*), -COUNT_IF(customer_key = -1) FROM workspace.retail.fact_cancellations
)
SELECT flow, SUM(line_delta) AS line_difference, SUM(unknown_delta) AS unknown_difference
FROM counts GROUP BY flow HAVING SUM(line_delta) <> 0 OR SUM(unknown_delta) <> 0;

-- Q07. The Unknown customer must exist exactly once.
SELECT COUNT(*) AS unknown_rows
FROM workspace.retail.dim_customer
WHERE customer_key = -1 AND customer_id IS NULL AND primary_country = 'Unknown' AND first_purchase_date IS NULL
HAVING COUNT(*) <> 1;

-- Q08. All fact dimension keys must resolve.
WITH facts AS (
    SELECT 'sales' AS flow, invoice_no, date_key, customer_key, product_key, country_key
    FROM workspace.retail.fact_sales
    UNION ALL
    SELECT 'cancellations', invoice_no, date_key, customer_key, product_key, country_key
    FROM workspace.retail.fact_cancellations
)
SELECT f.* FROM facts f
LEFT JOIN workspace.retail.dim_date d USING (date_key)
LEFT JOIN workspace.retail.dim_customer c USING (customer_key)
LEFT JOIN workspace.retail.dim_product p USING (product_key)
LEFT JOIN workspace.retail.dim_country co USING (country_key)
WHERE d.date_key IS NULL OR c.customer_key IS NULL OR p.product_key IS NULL OR co.country_key IS NULL;

-- Q09. RFM scores must be on the 1–5 scale and belong to known buyers.
SELECT * FROM workspace.retail.gold_customer_rfm
WHERE customer_key IS NULL OR customer_key = -1 OR customer_id IS NULL OR frequency IS NULL OR frequency < 1
   OR r_score IS NULL OR r_score NOT BETWEEN 1 AND 5
   OR f_score IS NULL OR f_score NOT BETWEEN 1 AND 5
   OR m_score IS NULL OR m_score NOT BETWEEN 1 AND 5;

-- Q10. Sales must be at least 70% of Bronze rows and BAD_FIELDS at most 1%.
WITH bronze AS (
    SELECT COUNT(*) AS bronze_rows FROM workspace.retail.bronze_transactions
), sales AS (
    SELECT COUNT(*) AS sales_rows FROM workspace.retail.silver_sales
), rejected AS (
    SELECT COUNT(*) AS bad_fields_rows FROM workspace.retail.silver_rejected
    WHERE reject_reason = 'BAD_FIELDS'
)
SELECT bronze_rows, sales_rows, bad_fields_rows,
       TRY_DIVIDE(sales_rows, bronze_rows) AS sales_share,
       TRY_DIVIDE(bad_fields_rows, bronze_rows) AS bad_fields_share
FROM bronze CROSS JOIN sales CROSS JOIN rejected
WHERE CAST(sales_rows AS DECIMAL(20,0)) * 10 < CAST(bronze_rows AS DECIMAL(20,0)) * 7
   OR CAST(bad_fields_rows AS DECIMAL(20,0)) * 100 > bronze_rows;
