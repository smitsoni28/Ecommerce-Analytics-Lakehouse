# SPEC: ecommerce-analytics-lakehouse

## Rules
- Build every file listed. Simple, readable code; short docstrings saying WHY.
- Target: Databricks Free Edition (serverless). No RDD, cache/persist, cluster config.
- Never open or print the dataset. Never invent results or numbers.
- Logic lives in src/ as pure DataFrame->DataFrame functions; notebooks only call it.
- Write notebooks as notebooks_src/*.py (cells split by "# %%", markdown by
  "# %% [markdown]"); scripts/build_notebooks.py converts them with nbformat to
  notebooks/*.ipynb. Run it. Each notebook adds the repo root to sys.path.
- All writes are Delta, overwrite, idempotent.

## Files
AGENTS.md (<=20 lines), README.md, requirements.txt, .gitignore (ignore data files)
src/{config,bronze,silver,gold,rfm}.py
notebooks_src + notebooks: 01_bronze_ingestion, 02_silver_cleaning,
  03_gold_modelling, 04_customer_segmentation
sql/schema.sql, sql/business_analysis.sql
tests/conftest.py, tests/test_silver.py, tests/test_gold.py, tests/test_rfm.py
sql/data_quality_checks.sql
dashboards/datasets.sql, dashboards/BUILD_GUIDE.md
docs/architecture.png (generate with matplotlib script in scripts/),
docs/data_dictionary.md, docs/business_insights.md, docs/cleaning_decisions.md
requirements.txt: pyspark>=3.5,<4, pytest, nbformat, matplotlib, pandas, openpyxl

## Config
catalog=workspace, schema=retail, volume=raw
file=/Volumes/workspace/retail/raw/online_retail_II.xlsx
SQL session time zone UTC. Notebook 01 creates schema and volume if missing.

## Bronze: bronze_transactions
- Source columns: Invoice, StockCode, Description, Quantity, InvoiceDate, Price,
  Customer ID, Country. Sheets: "Year 2009-2010", "Year 2010-2011".
- Read with built-in reader spark.read.format("excel"), headerRows=1,
  dataAddress=<sheet>, all columns STRING. If unsupported, fall back to
  pandas(dtype=str, openpyxl).
- Rename to snake_case only (needed for Delta); values untouched.
- Add source_file, source_sheet, ingested_at.
- Save row counts per sheet to pipeline_audit. Expected 525461 and 541910;
  fail loudly if different.

## Silver
Types: invoice_no STRING upper/trim; stock_code STRING upper/trim; description
trim; quantity INT; invoice_ts TIMESTAMP; unit_price DECIMAL(10,2); customer_id
BIGINT ("13085.0" -> 13085, null allowed); country trim.
Use try_cast. First matching rule rejects the row:
 1 OVERLAP_COPY     sheet 2009-2010 and invoice_ts >= 2010-12-01
 2 BAD_FIELDS       null invoice_no, stock_code, invoice_ts, quantity or price
 3 ADJUSTMENT       invoice_no starts with A
 4 NON_PRODUCT      stock_code does not match ^[0-9]{5}
 5 BAD_PRICE        unit_price <= 0
 6 BAD_QUANTITY     0, or negative without C, or positive with C
 7 EXACT_DUPLICATE  repeat across the 8 business columns (keep one)
Outputs: silver_sales, silver_cancellations (invoice_no starts with C),
silver_rejected (+reject_reason). line_amount = quantity*unit_price DECIMAL(18,2);
cancellations stay negative. Assert bronze = sales+cancellations+rejected.

## Gold
- dim_date(date_key yyyymmdd, date, day, month, year, year_month, weekday,
  is_partial_month): full calendar over the data range.
- dim_customer(customer_key, customer_id, primary_country = latest seen,
  first_purchase_date). customer_key -1 = Unknown.
- dim_product(product_key, stock_code, description = most frequent non-null,
  ties alphabetical).
- dim_country(country_key, country).
- fact_sales and fact_cancellations: invoice_no, invoice_ts, date_key,
  customer_key, product_key, country_key, quantity, unit_price, revenue.
  Grain = one invoice line. Deterministic surrogate keys.
- gold_customer_rfm (known customers with a purchase): snapshot = max sale date
  + 1 day; recency_days, frequency = distinct invoices, monetary = gross spend.
  Scores 1-5 with ntile (ties broken by customer_id), 5 = best.
  Segment, first match: Champions r,f,m>=4; Loyal r>=3,f>=4; New r>=4 and
  frequency=1; At Risk r<=2 and (f>=3 or m>=3); Hibernating r<=2; else Potential.

## Metrics (use everywhere)
gross = sum sales revenue; cancelled = abs sum cancellation revenue;
net = gross - cancelled; AOV = gross / distinct sales invoices;
cancel_rate_invoices = cancel invoices / (cancel + sales invoices);
cancel_rate_value = cancelled / gross; repeat_rate = known customers with 2+
invoices / known customers. Customer metrics exclude key -1.

## business_analysis.sql
Numbered, each with a comment: business question + technique. Across the file use
joins, CTEs, window functions, aggregations, subqueries.
1 monthly gross, cancelled, net  2 month-over-month growth (LAG)
3 running net revenue by year  4 AOV by month  5 top 10 products by revenue
6 top 10 by units  7 top 3 products per country (RANK)  8 revenue and share by
country  9 UK vs rest by month  10 monthly new vs returning customers
11 cohort retention matrix (months 0-12)  12 repeat rate  13 orders-per-customer
buckets  14 median days between orders  15 cancellation rates by month
16 products with highest cancel value  17 cancel rate by country (min 50 invoices)
18 RFM segment size and revenue  19 At Risk customers by spend  20 revenue share
of top 1/5/10/20 percent customers  21 customers above average spend (subquery)
22 share of revenue with unknown customer
Note in comments that Dec 2009 cohort may include older customers and Dec 2011
is partial.

## schema.sql
Documented CREATE TABLE IF NOT EXISTS DDL for gold tables, matching the code.

## Tests
pytest on tiny in-memory DataFrames (local Spark, no Delta): each rejection
reason, row reconciliation, missing customer kept, cancellation split,
line_amount, unique dimension keys, joins do not change fact row count, RFM
scores in 1..5. data_quality_checks.sql: same checks on real tables; each query
returns zero rows when healthy.

## Dashboard
datasets.sql: named queries for 3 pages. BUILD_GUIDE.md: exact widget, fields,
filter and layout for each, in Databricks AI/BI.
P1 Executive: gross, net, orders, AOV, cancel rate counters; monthly trend;
   growth; year and country filters.
P2 Customers: segment counts and revenue, cohort heatmap, repeat rate,
   concentration, At Risk table.
P3 Product and country: top products, cancelled products, country bar, country
   table; country filter.

## Docs
README: goal, architecture, setup on Free Edition, run order, tests, screenshot
placeholders, dataset credit (UCI Online Retail II, Daqing Chen, CC BY 4.0).
data_dictionary: every table and column. cleaning_decisions: each rule, why, and
assumptions. business_insights.md: template for 5 recommendations (evidence
query number, finding, action, expected effect, how to measure), values TBD.

## Done when
pytest passes; notebooks build; every table and query name is consistent.
If tests cannot run (e.g. no Java), say so; do not claim they passed.