# Build the Databricks AI/BI dashboard

After notebook 04 finishes, open **Dashboards** → **Create dashboard** and select the Free Edition SQL warehouse. In the **Data** tab, add a SQL dataset for each named block in [datasets.sql](datasets.sql). Paste each statement by itself and use the exact dataset name in its comment. Create three pages in Canvas in the order below. Use these separate controls for page-level filtering. [Databricks dashboard tutorial](https://docs.databricks.com/aws/en/dashboards/tutorials/create-dashboard)

Set these single-value string parameters to `All` in the dataset editor. For each filter widget, choose **Single value**, connect the listed parameters and use the listed option field to populate values. `All` is already supplied by the option query. Keep the widget default at `All`. [Databricks dashboard parameters](https://docs.databricks.com/aws/en/dashboards/manage/filters/parameters)

| Page | Filter title | Option field | Bind to |
| --- | --- | --- | --- |
| Executive | Year | `year_options.year_option` | `executive_year` in `executive_kpis` and `executive_monthly` |
| Executive | Country | `country_options.country_option` | `executive_country` in `executive_kpis` and `executive_monthly` |
| Product and country | Country | `country_options.country_option` | `product_country` in `top_products`, `cancelled_products`, and `country_performance` |

Format money as GBP and rate fractions as percentages. On Counter widgets, use the named field as **Value** with no comparison. Leave one-row values unaggregated if offered, or use MAX. The layout below lists widgets from left to right within each row. [AI/BI visualization types](https://docs.databricks.com/aws/en/dashboards/manage/visualizations/types)

## Page 1 · Executive

| Row | Widget | Dataset and configuration |
| --- | --- | --- |
| 1 | Year, Country filters | Place side by side |
| 2 | Gross, Net, Orders, AOV, Cancellation rate counters | Five equal-width widgets from `executive_kpis`. Use `gross`, `net`, `orders`, `aov`, and `cancel_rate_invoices` respectively. |
| 3 | Monthly revenue line chart | Full width. From `executive_monthly`, X `month_start` (month, ascending), Y SUM of `value`, Color `metric`. Widget field filter `metric` includes Gross, Cancelled, Net. Add `is_partial_month` to tooltip. |
| 4 | Month-over-month net growth line chart | Full width. From `executive_monthly`, X `month_start` (month, ascending), Y AVG of `value` as a percent. Widget field filter `metric` equals Net growth. Add `is_partial_month` to tooltip. |

The year filter limits visible months after growth is calculated, so January can compare with the prior December. The cancellation counter measures invoices.

## Page 2 · Customers

| Row | Widget | Dataset and configuration |
| --- | --- | --- |
| 1 | Repeat rate counter, Segment size bar, Segment gross revenue bar | Counter from `repeat_rate` using `repeat_rate` as a percent. Bars from `segments` use X `segment`, Y SUM of `customers` or `gross`, with X sorted by Y descending. |
| 2 | Cohort retention heatmap | Full width. From `cohort_retention`, X `month_number` (categorical, numeric ascending 0–12), Y `cohort_month` (categorical, ascending), Color AVG of `retention_rate` as a percent. Include `cohort_size` and `active_customers` in the tooltip. |
| 3 | Revenue concentration bar, At Risk table | One-third and two-thirds width. Bar from `concentration` uses X `top_percent` (categorical, numeric ascending), Y AVG of `gross_share` as a percent, and tooltip `customers`. Table from `at_risk` shows `customer_id`, `primary_country`, `recency_days`, `frequency`, `monetary`, `r_score`, `f_score`, `m_score`. Sort by `monetary` descending, then `customer_id` ascending. |

The December 2009 cohort may include older customers. December 2011 is partial. Heatmap cells beyond the observed months are blank.

## Page 3 · Product and country

| Row | Widget | Dataset and configuration |
| --- | --- | --- |
| 1 | Country filter | Place above both product charts |
| 2 | Top products by net revenue, Top products by cancelled value | Two equal-width horizontal bars. Use `top_products` with X SUM of `net` and `cancelled_products` with X SUM of `cancelled`. Set Y to `stock_code`, sorted by X descending, and show `description` in both tooltips plus `units` for top products. |
| 3 | Gross by country bar, Country performance table | Use `country_performance` for both. Horizontal bar with X SUM of `gross`, Y `country` sorted by X descending. Table shows `country`, `gross`, `cancelled`, `net`, `orders`, `cancel_invoices`, `aov`, `cancel_rate_invoices`, `cancel_rate_value`. Sort by `gross` descending, then `country` ascending. |

In preview, switch the Executive year and country and confirm both charts and all counters update. On Product and country, select a country and confirm the two top-ten datasets rerank within it. Check the December boundary on the heatmap, then publish when ready.
