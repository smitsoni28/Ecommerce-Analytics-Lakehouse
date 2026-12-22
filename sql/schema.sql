-- Optional precreation of the managed Gold tables. Run after creating the retail schema.
SET TIME ZONE 'UTC';

CREATE TABLE IF NOT EXISTS workspace.retail.dim_date (
    date_key INT COMMENT 'Calendar date as YYYYMMDD',
    date DATE,
    day INT COMMENT 'Day of month',
    month INT,
    year INT,
    year_month STRING COMMENT 'YYYY-MM',
    weekday INT COMMENT 'Sunday is 1 and Saturday is 7',
    is_partial_month BOOLEAN COMMENT 'Observed date bounds truncate the calendar month'
) USING DELTA COMMENT 'One UTC calendar day between the observed bounds';

CREATE TABLE IF NOT EXISTS workspace.retail.dim_customer (
    customer_key BIGINT COMMENT 'Surrogate, with -1 reserved for Unknown',
    customer_id BIGINT COMMENT 'Source customer ID, null for Unknown',
    primary_country STRING COMMENT 'Most recent country on an accepted line',
    first_purchase_date DATE COMMENT 'Earliest accepted sale date'
) USING DELTA COMMENT 'One row per observed known customer plus Unknown';

CREATE TABLE IF NOT EXISTS workspace.retail.dim_product (
    product_key BIGINT,
    stock_code STRING COMMENT 'Normalized source product code',
    description STRING COMMENT 'Most frequent non-null accepted description'
) USING DELTA COMMENT 'One row per accepted stock code';

CREATE TABLE IF NOT EXISTS workspace.retail.dim_country (
    country_key BIGINT,
    country STRING COMMENT 'Trimmed source country, nullable'
) USING DELTA COMMENT 'One row per observed country value';

CREATE TABLE IF NOT EXISTS workspace.retail.fact_sales (
    invoice_no STRING,
    invoice_ts TIMESTAMP,
    date_key INT,
    customer_key BIGINT,
    product_key BIGINT,
    country_key BIGINT,
    quantity INT,
    unit_price DECIMAL(10,2),
    revenue DECIMAL(18,2) COMMENT 'Quantity times unit price'
) USING DELTA COMMENT 'One row per accepted sales invoice line';

CREATE TABLE IF NOT EXISTS workspace.retail.fact_cancellations (
    invoice_no STRING,
    invoice_ts TIMESTAMP,
    date_key INT,
    customer_key BIGINT,
    product_key BIGINT,
    country_key BIGINT,
    quantity INT,
    unit_price DECIMAL(10,2),
    revenue DECIMAL(18,2) COMMENT 'Signed negative cancellation revenue'
) USING DELTA COMMENT 'One row per accepted cancellation invoice line';

CREATE TABLE IF NOT EXISTS workspace.retail.gold_customer_rfm (
    customer_key BIGINT,
    customer_id BIGINT,
    snapshot_date DATE COMMENT 'One day after the last accepted sale',
    recency_days INT,
    frequency BIGINT COMMENT 'Distinct sales invoices',
    monetary DECIMAL(28,2) COMMENT 'Gross spend across accepted sale lines',
    r_score INT,
    f_score INT,
    m_score INT,
    segment STRING
) USING DELTA COMMENT 'Current RFM snapshot for known purchasers';
