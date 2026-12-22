# Data dictionary

All tables are managed Delta tables in `workspace.retail`. Timestamps use UTC. Financial values are in GBP.

## Bronze

### `bronze_transactions`

One row per line from either workbook sheet. Business fields retain the reader's source strings.

| Column | Type | Meaning |
| --- | --- | --- |
| `invoice_no` | STRING | Invoice |
| `stock_code` | STRING | StockCode |
| `description` | STRING | Description |
| `quantity` | STRING | Quantity |
| `invoice_ts` | STRING | InvoiceDate |
| `unit_price` | STRING | Price |
| `customer_id` | STRING | Customer ID |
| `country` | STRING | Country |
| `source_file` | STRING | Workbook path |
| `source_sheet` | STRING | Workbook sheet name |
| `ingested_at` | TIMESTAMP | Time Bronze was written |

### `pipeline_audit`

One row per ingested workbook sheet for the latest run.

| Column | Type | Meaning |
| --- | --- | --- |
| `source_file` | STRING | Workbook path |
| `source_sheet` | STRING | Workbook sheet name |
| `row_count` | BIGINT | Observed Bronze count for the sheet |
| `ingested_at` | TIMESTAMP | Bronze write timestamp |
| `expected_row_count` | BIGINT | Count specified for the sheet |

## Silver

`silver_sales` contains one row per accepted sale line. `silver_cancellations` contains one row per accepted cancellation line with negative quantity and amount. `silver_rejected` contains one row per rejected line with the first matching reason.

| Column | Type | Meaning |
| --- | --- | --- |
| `invoice_no` | STRING | Uppercase trimmed invoice identifier |
| `stock_code` | STRING | Uppercase trimmed stock code |
| `description` | STRING | Trimmed product description |
| `quantity` | INT | Signed units |
| `invoice_ts` | TIMESTAMP | Invoice event time |
| `unit_price` | DECIMAL(10,2) | Unit price |
| `customer_id` | BIGINT | Source customer identifier, nullable |
| `country` | STRING | Trimmed transaction country |
| `source_file` | STRING | Workbook path |
| `source_sheet` | STRING | Workbook sheet name |
| `ingested_at` | TIMESTAMP | Bronze write timestamp |
| `line_amount` | DECIMAL(18,2) | Signed quantity times unit price, sales and cancellations only |
| `reject_reason` | STRING | First matching [rule](cleaning_decisions.md), rejected only |

## Gold dimensions

### `dim_date`

One row per UTC day within the accepted data range.

| Column | Type | Meaning |
| --- | --- | --- |
| `date_key` | INT | Calendar key in YYYYMMDD form |
| `date` | DATE | Calendar day |
| `day` | INT | Day of month |
| `month` | INT | Month of year |
| `year` | INT | Calendar year |
| `year_month` | STRING | Month label in YYYY-MM form |
| `weekday` | INT | Day of week, Sunday 1 through Saturday 7 |
| `is_partial_month` | BOOLEAN | First or last month with a truncated observed range |

### `dim_customer`

One row per known customer plus Unknown.

| Column | Type | Meaning |
| --- | --- | --- |
| `customer_key` | BIGINT | Surrogate key, `-1` for Unknown |
| `customer_id` | BIGINT | Source customer identifier, null for Unknown |
| `primary_country` | STRING | Latest accepted transaction country or `Unknown` on the reserved row |
| `first_purchase_date` | DATE | First observed sale date, null until a known sale exists |

### `dim_product`

One row per accepted stock code.

| Column | Type | Meaning |
| --- | --- | --- |
| `product_key` | BIGINT | Product surrogate key |
| `stock_code` | STRING | Normalized product code |
| `description` | STRING | Most frequent non-null description, ties alphabetical |

### `dim_country`

One row per distinct accepted country value, including null if observed.

| Column | Type | Meaning |
| --- | --- | --- |
| `country_key` | BIGINT | Country surrogate key |
| `country` | STRING | Trimmed transaction country, nullable |

## Gold facts

`fact_sales` contains one row per accepted sale line. `fact_cancellations` contains one row per accepted cancellation line.

| Column | Type | Meaning |
| --- | --- | --- |
| `invoice_no` | STRING | Invoice identifier, which may repeat across lines |
| `invoice_ts` | TIMESTAMP | Invoice event time |
| `date_key` | INT | Reference to `dim_date` |
| `customer_key` | BIGINT | Reference to `dim_customer`, including `-1` |
| `product_key` | BIGINT | Reference to `dim_product` |
| `country_key` | BIGINT | Reference to `dim_country` |
| `quantity` | INT | Signed units |
| `unit_price` | DECIMAL(10,2) | Unit price |
| `revenue` | DECIMAL(18,2) | Signed line amount |

## `gold_customer_rfm`

One row per known purchasing customer in the current snapshot.

| Column | Type | Meaning |
| --- | --- | --- |
| `customer_key` | BIGINT | Reference to `dim_customer` |
| `customer_id` | BIGINT | Source customer identifier and score tiebreaker |
| `snapshot_date` | DATE | Day after the latest sale in the complete sales fact |
| `recency_days` | INT | Days from the customer's last sale to snapshot |
| `frequency` | BIGINT | Distinct sales invoices |
| `monetary` | DECIMAL(28,2) | Gross spend across sale lines |
| `r_score` | INT | Recency score 1–5, 5 for most recent |
| `f_score` | INT | Frequency score 1–5, 5 for highest frequency |
| `m_score` | INT | Monetary score 1–5, 5 for highest spend |
| `segment` | STRING | Champions, Loyal, New, At Risk, Hibernating, or Potential |
