# Cleaning decisions and assumptions

## Ingestion

- Verify each sheet count against the source contract before replacing Bronze. Store actual and expected counts by sheet in `pipeline_audit`.
- Treat invoice, stock, and customer numeric-looking cells as source strings in Bronze. The fallback treats empty Excel cells as null and keeps literal text such as `NA`. Excel can render cells differently across readers, so Bronze retains the strings supplied by the selected reader.
- Use UTC for parsing naive invoice timestamps and deriving dates. Read `/Volumes/workspace/retail/raw/online_retail_II.xlsx` from sheets `Year 2009-2010` (525,461 rows) and `Year 2010-2011` (541,910 rows). The run order assumes the workbook stays fixed during ingestion and no other run writes the same tables concurrently. Overwrites are atomic per table. Ingestion timestamps describe the latest write.

## First matching rule

| Priority | Reason | Rule and rationale |
| --- | --- | --- |
| 1 | `OVERLAP_COPY` | Reject older-sheet lines on or after midnight UTC on December 1, 2010. The newer sheet is authoritative from that date. |
| 2 | `BAD_FIELDS` | Reject missing invoice, stock code, timestamp, quantity, or unit price after normalization and tolerant casting. These fields are required for valid line facts. Blank invoice and stock codes become null. |
| 3 | `ADJUSTMENT` | Reject invoices beginning with `A` to keep accounting adjustments out of sales and cancellations. |
| 4 | `NON_PRODUCT` | Keep stock codes beginning with five digits, including suffixes. Other lines stay in the rejection output to separate product revenue from other charges. |
| 5 | `BAD_PRICE` | Reject prices at or below zero because gross and cancellation value use positive unit prices. |
| 6 | `BAD_QUANTITY` | Reject zero quantities and sign mismatches. Sale quantities are positive and invoices beginning with `C` carry negative quantities. |
| 7 | `EXACT_DUPLICATE` | Within rows passing rules 1–6, compare all eight normalized business fields with nulls grouped together. Retain one row using ascending sheet, source file, and ingestion timestamp. Rows identical in all those values are interchangeable. |

Trim invoice and stock codes and uppercase them. Trim descriptions and countries. Cast quantity to INT, timestamp to TIMESTAMP, and unit price to DECIMAL(10,2). Strip a trailing all-zero fractional portion from customer IDs before attempting BIGINT conversion. Unparseable IDs become null and remain eligible. The fixed precision for `line_amount` assumes each valid source line fits DECIMAL(18,2). Silver keeps normalized rejected fields and lineage. Bronze retains the source text.

## Modelling and reporting

- Build the calendar from the earliest to the latest accepted sale or cancellation. A month is partial when either observed boundary falls inside it. Weekday follows Spark numbering, with Sunday as 1.
- Choose primary country from the latest accepted line across both flows, breaking timestamp ties alphabetically with null last. First purchase is the earliest accepted sale. A known cancellation-only customer has a null first purchase date. The Unknown customer uses key `-1`. Missing countries remain a distinct null member and are displayed as `(Missing)` in dashboard aggregate labels. The dashboard reserves the labels `All` and `(Missing)` in filter choices.
- Choose the most frequent non-null product description across both flows, breaking ties alphabetically. Preserve a null description when all accepted descriptions for a product are null. Empty trimmed descriptions and countries remain strings.
- Assign ordered surrogate keys from distinct business values. Keys are stable on repeated builds of the same inputs and can shift when dimension membership changes. Rebuild both facts and the RFM snapshot together with the dimensions.
- Anchor RFM to the day after the last accepted sale, including sales with unknown customers in the date bound. Rank strongest first, breaking ties by ascending customer ID, and score as `6 - ntile(5)`. A population below five uses the highest available scores. Segment rules apply in the order specified.
- Report money in GBP. Gross and net include unknown-customer sales, while customer metrics and concentration use known purchasers. Count distinct invoice numbers within each reporting slice. Leave an undefined ratio null. MoM growth uses prior-month net as its denominator and includes calendar months with zero activity.
- Define new and returning by first observed purchase month. The December 2009 cohort may include older customers, and December 2011 is partial. Report retention in month 0 to 12, leaving future months blank. Compute median spacing using UTC day differences between consecutive invoices, including same-day orders. Use at least 50 combined sale and cancellation invoices for country cancellation comparisons. Round concentration group sizes up and order equal spend by ascending customer ID.

## Technical trade-offs

- Exact duplicate removal prevents repeated rows from inflating totals. Two legitimate lines with the same eight normalized fields can collapse into one because the workbook has no line ID.
- The five-digit stock-code prefix keeps suffixed product codes and excludes many non-product charges. Genuine products outside that pattern are rejected too.
- RFM uses gross spend to measure purchase activity. A customer with large cancellations can still score highly. Net spend captures those cancellations and would answer a different question about customer value.
- `NTILE(5)` produces roughly equal-sized score bands. The customer ID tiebreaker makes the scores reproducible, though equal input values can land in different bands.
- Full-table Delta overwrites make reruns straightforward for a fixed workbook. Every run rewrites the data, and the tables commit individually.
