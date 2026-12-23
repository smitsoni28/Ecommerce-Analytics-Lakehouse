# Ecommerce Analytics Lakehouse

This Databricks Free Edition lakehouse analyzes sales, cancellations, and customer retention using UCI Online Retail II. Four serverless notebooks ingest the workbook, clean invoice lines, build a star schema, and score customers by recency, frequency, and monetary value (RFM).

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

- The top 20% of known customers accounted for 77.2% of gross revenue from known customers.
- The 1,048 "At Risk" customers accounted for £1.89M in historical gross revenue.
- Product `23843` ranked fourth by gross revenue. Cancellations offset its entire £168,469.60 in sales.
- Sales without a customer ID accounted for 13.1% of gross revenue.
- December 2011 covers only the first nine days of the month.

See [query results](docs/results.md) and [recommendations](docs/business_insights.md).

## Dashboard

### Executive sales overview
![Executive sales overview](docs/Screenshots/executive.png)

### Customer segmentation and retention
![Customer segmentation and retention](docs/Screenshots/customers.png)

### Product and country performance
![Product and country performance](docs/Screenshots/products.png)

To reuse the dashboard, import [the dashboard file](dashboards/retail_dashboard.lvdash.json) in Databricks after running the pipeline.

## Timestamp parsing

The first Silver run could not parse dates such as `12/1/10 8:26`. The quality threshold stopped it before writing. Silver now explicitly handles the `M/d/yy H:mm` format.

## Databricks setup and run order

1. Place the project in a Databricks Workspace Git folder or a Workspace folder. Keep `src/` and `notebooks/` under the same project root. Import the four generated `.ipynb` files as notebooks if uploading manually. Use serverless notebook compute. The defaults use catalog `workspace`, schema `retail`, and volume `raw`. If your workspace catalog differs, update `src/config.py` and the qualified references in `sql/` and `dashboards/datasets.sql`. [Databricks Free Edition limitations](https://docs.databricks.com/aws/en/getting-started/free-edition-limitations)
2. Open `01_bronze_ingestion` and run its first code cell. In Catalog Explorer, open the resulting `workspace.retail.raw` volume and upload the extracted workbook as `online_retail_II.xlsx`. If the native Excel reader is unavailable, the fallback uses notebook environment dependencies `pandas` and `openpyxl`. [Databricks Excel reader](https://docs.databricks.com/aws/en/query/formats/excel)
3. Run the second code cell in `01_bronze_ingestion`, then run all cells in `02_silver_cleaning`, `03_gold_modelling`, and `04_customer_segmentation` in order. Writes replace the managed Delta tables. Run the stages sequentially.
4. In the SQL warehouse, run [data quality checks](sql/data_quality_checks.sql) as separate statements. Each check returns zero rows when healthy. [Gold DDL](sql/schema.sql) is optional for precreation after the schema exists. Run the [business analysis](sql/business_analysis.sql) queries individually to reproduce the [saved results](docs/results.md).
5. In AI/BI, either import the dashboard export or build the three pages from the [dashboard datasets](dashboards/datasets.sql) using the [dashboard guide](dashboards/BUILD_GUIDE.md).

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

Pytest runs on synthetic Spark DataFrames without the workbook or Delta. GitHub Actions runs the same tests on pushes and pull requests.

Edit notebook sources in `notebooks_src/` and rebuild `notebooks/` with the command above. Keep DataFrame transformations in `src/` and orchestration in the notebooks. The pipeline uses serverless DataFrame operations without RDDs, caching, or cluster settings. Keep the source workbook out of Git.

## Future improvements

- Orchestrate the four stages and quality checks as a single Databricks job.
- Add incremental ingestion for new files with file tracking and deduplication across batches.

## Dataset credit

Chen, Daqing (2012). *Online Retail II*. UCI Machine Learning Repository. Licensed under CC BY 4.0. [Dataset and license](https://archive.ics.uci.edu/dataset/502/online%2Bretail%2Bii) · [DOI](https://doi.org/10.24432/C5CG6D)
