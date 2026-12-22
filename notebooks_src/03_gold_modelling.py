# %% [markdown]
# # Gold modelling
#
# Build the dimensions and use the persisted lookups for both line-level facts.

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

from src.gold import build_dimensions, build_fact

sales = spark.table(table("silver_sales"))
cancellations = spark.table(table("silver_cancellations"))

dimensions = build_dimensions(sales, cancellations)
for name, frame in dimensions.items():
    frame.write.format("delta").mode("overwrite").saveAsTable(table(name))

lookups = {name: spark.table(table(name)) for name in dimensions}
build_fact(sales, lookups).write.format("delta").mode("overwrite").saveAsTable(table("fact_sales"))
build_fact(cancellations, lookups).write.format("delta").mode("overwrite").saveAsTable(
    table("fact_cancellations")
)
