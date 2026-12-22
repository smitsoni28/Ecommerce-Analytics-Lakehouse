"""Model accepted lines at their original grain for consistent reporting."""

from typing import Dict

from pyspark.sql import DataFrame, Window, functions as F

from src.config import UNKNOWN_CUSTOMER_KEY


def build_dimensions(sales: DataFrame, cancellations: DataFrame) -> Dict[str, DataFrame]:
    """Include values from both flows so every accepted line can join."""
    lines = sales.unionByName(cancellations)
    return {
        "dim_date": build_date(lines),
        "dim_customer": build_customer(lines, sales),
        "dim_product": build_product(lines),
        "dim_country": build_country(lines),
    }


def build_date(lines: DataFrame) -> DataFrame:
    """Expand observed bounds to a daily calendar with edge-month flags."""
    bounds = lines.agg(
        F.min(F.to_date("invoice_ts")).alias("first_date"),
        F.max(F.to_date("invoice_ts")).alias("last_date"),
    )
    dates = bounds.withColumn("date", F.explode(F.sequence("first_date", "last_date")))
    month = F.trunc("date", "month")
    return dates.select(
        F.date_format("date", "yyyyMMdd").cast("int").alias("date_key"),
        "date",
        F.dayofmonth("date").alias("day"),
        F.month("date").alias("month"),
        F.year("date").alias("year"),
        F.date_format("date", "yyyy-MM").alias("year_month"),
        F.dayofweek("date").alias("weekday"),
        (
            ((month == F.trunc("first_date", "month")) & (month < F.col("first_date")))
            | ((month == F.trunc("last_date", "month")) & (F.last_day("date") > F.col("last_date")))
        ).alias("is_partial_month"),
    )


def build_customer(lines: DataFrame, sales: DataFrame) -> DataFrame:
    """Keep the latest observed country and the first actual purchase."""
    latest = Window.partitionBy("customer_id").orderBy(
        F.col("invoice_ts").desc(), F.col("country").asc_nulls_last(),
    )
    observed = (
        lines.where(F.col("customer_id").isNotNull())
        .select("customer_id", "invoice_ts", "country")
        .withColumn("_rank", F.row_number().over(latest))
        .where(F.col("_rank") == 1)
        .select("customer_id", F.col("country").alias("primary_country"))
    )
    first_purchase = sales.where(F.col("customer_id").isNotNull()).groupBy("customer_id").agg(
        F.min(F.to_date("invoice_ts")).alias("first_purchase_date"),
    )
    customers = _with_key(observed.join(first_purchase, "customer_id", "left"), "customer_key", "customer_id")
    unknown = lines.agg(F.count("*")).select(
        F.lit(UNKNOWN_CUSTOMER_KEY).cast("long").alias("customer_key"),
        F.lit(None).cast("long").alias("customer_id"),
        F.lit("Unknown").alias("primary_country"),
        F.lit(None).cast("date").alias("first_purchase_date"),
    )
    return customers.unionByName(unknown)


def build_product(lines: DataFrame) -> DataFrame:
    """Choose one stable description even when the source label varies."""
    descriptions = lines.groupBy("stock_code", "description").count()
    preference = Window.partitionBy("stock_code").orderBy(
        F.col("description").isNull(), F.col("count").desc(), "description",
    )
    products = (
        descriptions.withColumn("_rank", F.row_number().over(preference))
        .where(F.col("_rank") == 1)
        .select("stock_code", "description")
    )
    return _with_key(products, "product_key", "stock_code")


def build_country(lines: DataFrame) -> DataFrame:
    """Represent every observed country value, including a missing value."""
    return _with_key(lines.select("country").distinct(), "country_key", "country")


def _with_key(frame: DataFrame, key: str, label: str) -> DataFrame:
    """Assign unique deterministic keys across a full rebuild."""
    return frame.select(
        F.row_number().over(Window.orderBy(F.col(label).asc_nulls_first())).cast("long").alias(key),
        "*",
    )


def build_fact(lines: DataFrame, dimensions: Dict[str, DataFrame]) -> DataFrame:
    """Use dimension lookups without dropping or multiplying invoice lines."""
    fact = lines.withColumn("date", F.to_date("invoice_ts"))
    fact = (
        fact.join(dimensions["dim_date"].select("date", "date_key"), "date", "left")
        .join(dimensions["dim_customer"].select("customer_id", "customer_key"), "customer_id", "left")
        .join(dimensions["dim_product"].select("stock_code", "product_key"), "stock_code", "left")
    )
    country = dimensions["dim_country"].alias("dc")
    fact = fact.alias("line").join(country, F.col("line.country").eqNullSafe(F.col("dc.country")), "left")
    return fact.select(
        "invoice_no", "invoice_ts", "date_key",
        F.coalesce("customer_key", F.lit(UNKNOWN_CUSTOMER_KEY)).alias("customer_key"),
        "product_key", "country_key", "quantity", "unit_price", F.col("line_amount").alias("revenue"),
    )
