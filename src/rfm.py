"""Score known purchasers on recency, frequency, and gross spend."""

from pyspark.sql import DataFrame, Window, functions as F

from src.config import UNKNOWN_CUSTOMER_KEY


def build_rfm(sales: DataFrame, customers: DataFrame) -> DataFrame:
    """Anchor a snapshot to the full sales range and break score ties by customer."""
    dated_sales = sales.withColumn("_sale_date", F.to_date("invoice_ts"))
    snapshot = dated_sales.agg(F.date_add(F.max("_sale_date"), 1).alias("snapshot_date"))
    measures = dated_sales.where(F.col("customer_key") != UNKNOWN_CUSTOMER_KEY).groupBy(
        "customer_key",
    ).agg(
        F.max("_sale_date").alias("_last_purchase"),
        F.countDistinct("invoice_no").alias("frequency"),
        F.sum("revenue").alias("monetary"),
    )
    rfm = (
        measures.join(customers.select("customer_key", "customer_id"), "customer_key")
        .crossJoin(snapshot)
        .withColumn("recency_days", F.datediff("snapshot_date", "_last_purchase"))
    )
    for score, ranking in (
        ("r_score", F.col("recency_days").asc()),
        ("f_score", F.col("frequency").desc()),
        ("m_score", F.col("monetary").desc()),
    ):
        rfm = rfm.withColumn(score, 6 - F.ntile(5).over(Window.orderBy(ranking, "customer_id")))

    r, f, m = F.col("r_score"), F.col("f_score"), F.col("m_score")
    segment = (
        F.when((r >= 4) & (f >= 4) & (m >= 4), "Champions")
        .when((r >= 3) & (f >= 4), "Loyal")
        .when((r >= 4) & (F.col("frequency") == 1), "New")
        .when((r <= 2) & ((f >= 3) | (m >= 3)), "At Risk")
        .when(r <= 2, "Hibernating")
        .otherwise("Potential")
    )
    return rfm.withColumn("segment", segment).select(
        "customer_key", "customer_id", "snapshot_date", "recency_days",
        "frequency", "monetary", "r_score", "f_score", "m_score", "segment",
    )
