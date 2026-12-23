# Ecommerce Analytics Lakehouse

Build a Databricks Free Edition lakehouse for sales, cancellations, products, countries, and customer retention using UCI Online Retail II. Four serverless notebooks ingest and reconcile the workbook, clean invoice lines, build a star schema, and score customers with RFM.

![Lakehouse architecture](docs/architecture.png)

## Results

| Measure | Value |
| --- | --- |
| Raw rows loaded | 1,067,371 |
| Gross revenue | £19,642,692 |
| Cancelled value | £716,426 |
| Net revenue | £18,926,266 |
| Known customers | 5,852 |
| Repeat purchase rate | 72.4% |

### Key findings

- The top 20% of known customers generate 77.2% of known-customer gross revenue.
- 1,048 "At Risk" customers account for £1.89M of past gross revenue.
- Gross revenue can mislead: the fourth-ranked product by gross had all of that value cancelled.
- 13.1% of gross revenue has no customer ID.
- December 2011 is a partial month (data ends on 9 December).

See [query results](docs/results.md) and [recommendations](docs/business_insights.md).

## Dashboard

### Executive sales overview
![Executive sales overview](docs/screenshots/executive.png)

### Customer segmentation and retention
![Customer segmentation and retention](docs/screenshots/customers.png)

### Product and country performance
![Product and country performance](docs/screenshots/products.png)

To reuse the dashboard, import [the dashboard file](dashboards/retail_dashboard.lvdash.json) in Databricks after running the pipeline.

## A problem worth noting

The first Silver run rejected every row because dates such as `12/1/10 8:26` could not be parsed. A quality threshold stopped the write, and an explicit `M/d/yy H:mm` format fixed it.

## Databricks setup and run order

1. Place the project in a Databricks Workspace Git folder or a Workspace folder. Keep `src/` and `notebooks/` under the same project root. Import the four generated `.ipynb` files as notebooks if uploading manually. Use serverless notebook compute. The defaults use catalog `workspace`, schema `retail`, and volume `raw`. If your workspace catalog differs, update `src/config.py` and the qualified references in `sql/` and `dashboards/datasets.sql`. [Databricks Free Edition limitations](https://docs.databricks.com/aws/en/getting-started/free-edition-limitations)
2. Open `01_bronze_ingestion` and run its first code cell. In Catalog Explorer, open the resulting `workspace.retail.raw` volume and upload the extracted workbook as `online_retail_II.xlsx`. If the native Excel reader is unavailable, the fallback uses notebook environment dependencies `pandas` and `openpyxl`. [Databricks Excel reader](https://docs.databricks.com/aws/en/query/formats/excel)
3. Run the second code cell in `01_bronze_ingestion`, then run all cells in `02_silver_cleaning`, `03_gold_modelling`, and `04_customer_segmentation` in order. Writes replace the managed Delta tables. Run the stages sequentially.
4. In the SQL warehouse, run [data quality checks](sql/data_quality_checks.sql) as separate statements. Each check returns zero rows when healthy. [Gold DDL](sql/schema.sql) is optional for precreation after the schema exists. Run the [business analysis](sql/business_analysis.sql) queries individually and use the evidence to complete [business insights](docs/business_insights.md).
5. In AI/BI, add the [dashboard datasets](dashboards/datasets.sql) and build the three pages using the [dashboard guide](dashboards/BUILD_GUIDE.md).

## Metrics

| Metric | Definition |
| --- | --- |
| Gross | Sum of sales revenue |
| Cancelled | Absolute sum of cancellation revenue |
| Net | Gross less cancelled |
| AOV | Gross per distinct sales invoice |
| Invoice cancellation rate | Distinct cancellation invoices divided by distinct cancellation plus distinct sales invoices |
| Value cancellation rate | Cancelled value divided by gross |
| Repeat rate | Known purchasers with at least two distinct sales invoices divided by known purchasers |

Customer metrics exclude the Unknown customer key `-1`. See [cleaning decisions](docs/cleaning_decisions.md) and the [data dictionary](docs/data_dictionary.md).

## Local build and tests

Use Python 3.9 or later and Java 17 on your path or in `JAVA_HOME`.

```bash
python -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python scripts/build_notebooks.py
python scripts/build_architecture.py
python -m pytest -q
```

Pytest uses tiny in-memory Spark DataFrames. The source workbook and Delta are unnecessary for these tests.

## Dataset credit

Chen, Daqing (2012). *Online Retail II*. UCI Machine Learning Repository. Licensed under CC BY 4.0. [Dataset and license](https://archive.ics.uci.edu/dataset/502/online%2Bretail%2Bii) · [DOI](https://doi.org/10.24432/C5CG6D)
