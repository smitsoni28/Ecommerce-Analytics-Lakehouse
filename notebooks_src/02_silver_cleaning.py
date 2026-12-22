# %% [markdown]
# # Silver cleaning
#
# Apply the ordered rules and validate counts and quality before writing.

# %%
from pathlib import Path
import sys

repo_root = next(
    folder for folder in (Path.cwd(), *Path.cwd().parents)
    if (folder / "src" / "config.py").is_file()
)
sys.path.insert(0, str(repo_root))

from src.config import TIME_ZONE, table

spark.conf.set("spark.sql.session.timeZone", TIME_ZONE)

from src.silver import clean_transactions

bronze = spark.table(table("bronze_transactions"))
sales, cancellations, rejected = clean_transactions(bronze)
outputs = {
    "silver_sales": sales,
    "silver_cancellations": cancellations,
    "silver_rejected": rejected,
}
bronze_count = bronze.count()
sales_count = sales.count()
rejected_counts = rejected.selectExpr(
    "count(*) AS total",
    "count_if(reject_reason = 'BAD_FIELDS') AS bad_fields",
).first()
output_count = sales_count + cancellations.count() + rejected_counts.total
if bronze_count != output_count:
    raise ValueError(f"Row reconciliation failed: Bronze has {bronze_count}, Silver has {output_count}")

if sales_count * 10 < bronze_count * 7 or rejected_counts.bad_fields * 100 > bronze_count:
    raise ValueError(
        f"Silver quality thresholds failed: {sales_count}/{bronze_count} sales rows (minimum 70%); "
        f"{rejected_counts.bad_fields}/{bronze_count} BAD_FIELDS rows (maximum 1%)"
    )

for name, frame in outputs.items():
    frame.write.format("delta").mode("overwrite").saveAsTable(table(name))
