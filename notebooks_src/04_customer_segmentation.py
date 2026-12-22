# %% [markdown]
# # Customer segmentation
#
# Build a single RFM snapshot from the current sales fact.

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

from src.rfm import build_rfm

sales = spark.table(table("fact_sales"))
customers = spark.table(table("dim_customer"))
build_rfm(sales, customers).write.format("delta").mode("overwrite").saveAsTable(
    table("gold_customer_rfm")
)
