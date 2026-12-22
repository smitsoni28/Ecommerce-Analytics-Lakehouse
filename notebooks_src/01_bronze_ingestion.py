# %% [markdown]
# # Bronze ingestion
#
# Run the first code cell to create the volume. Upload the workbook before running the second cell.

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

from src.bronze import build_audit, prepare_sheet, read_sheet
from src.config import NAMESPACE, SHEET_COUNTS, SOURCE_FILE, VOLUME

spark.sql(f"CREATE SCHEMA IF NOT EXISTS {NAMESPACE}")
spark.sql(f"CREATE VOLUME IF NOT EXISTS {NAMESPACE}.{VOLUME}")

# %%
first_sheet, second_sheet = SHEET_COUNTS
first = prepare_sheet(read_sheet(spark, SOURCE_FILE, first_sheet), SOURCE_FILE, first_sheet)
second = prepare_sheet(read_sheet(spark, SOURCE_FILE, second_sheet), SOURCE_FILE, second_sheet)
bronze = first.unionByName(second)

counts = {row.source_sheet: row.row_count for row in build_audit(bronze).collect()}
if counts != SHEET_COUNTS:
    raise ValueError(f"Unexpected workbook row counts: expected {SHEET_COUNTS}, got {counts}")

bronze.write.format("delta").mode("overwrite").saveAsTable(table("bronze_transactions"))
audit = build_audit(spark.table(table("bronze_transactions")))
audit.write.format("delta").mode("overwrite").saveAsTable(table("pipeline_audit"))
