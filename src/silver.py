"""Type invoice lines and account for each row in one output."""

from typing import Tuple

from pyspark.sql import DataFrame, Window, functions as F

from src.config import OVERLAP_SHEET, OVERLAP_START

BUSINESS_COLUMNS = (
    "invoice_no", "stock_code", "description", "quantity",
    "invoice_ts", "unit_price", "customer_id", "country",
)
LINEAGE_COLUMNS = ("source_file", "source_sheet", "ingested_at")


def clean_transactions(bronze: DataFrame) -> Tuple[DataFrame, DataFrame, DataFrame]:
    """Apply ordered rules before deduplication to preserve rejection reasons."""
    typed = bronze.select(
        F.upper(F.expr("nullif(trim(invoice_no), '')")).alias("invoice_no"),
        F.upper(F.expr("nullif(trim(stock_code), '')")).alias("stock_code"),
        F.trim("description").alias("description"),
        F.expr("try_cast(trim(quantity) AS INT)").alias("quantity"),
        F.expr("""coalesce(
            try_to_timestamp(trim(invoice_ts), 'M/d/yy H:mm'),
            try_cast(trim(invoice_ts) AS TIMESTAMP)
        )""").alias("invoice_ts"),  
        #F.expr("try_cast(trim(invoice_ts) AS TIMESTAMP)").alias("invoice_ts"),
        F.expr("try_cast(trim(unit_price) AS DECIMAL(10,2))").alias("unit_price"),
        F.expr("try_cast(regexp_replace(trim(customer_id), '[.]0+$', '') AS BIGINT)")
        .alias("customer_id"),
        F.trim("country").alias("country"),
        *LINEAGE_COLUMNS,
    )
    is_cancel = F.col("invoice_no").startswith("C")
    bad_fields = (
        F.col("invoice_no").isNull() | F.col("stock_code").isNull()
        | F.col("invoice_ts").isNull() | F.col("quantity").isNull()
        | F.col("unit_price").isNull()
    )
    quantity = F.col("quantity")
    rule = (
        F.when(
            (F.col("source_sheet") == OVERLAP_SHEET)
            & (F.col("invoice_ts") >= F.lit(OVERLAP_START).cast("timestamp")),
            "OVERLAP_COPY",
        )
        .when(bad_fields, "BAD_FIELDS")
        .when(F.col("invoice_no").startswith("A"), "ADJUSTMENT")
        .when(~F.col("stock_code").rlike("^[0-9]{5}"), "NON_PRODUCT")
        .when(F.col("unit_price") <= 0, "BAD_PRICE")
        .when(
            (quantity == 0) | ((quantity < 0) & ~is_cancel) | ((quantity > 0) & is_cancel),
            "BAD_QUANTITY",
        )
    )
    # Eligible rows sort first, so an earlier rejection cannot displace their survivor.
    duplicates = Window.partitionBy(*BUSINESS_COLUMNS).orderBy(
        F.col("reject_reason").asc_nulls_first(),
        "source_sheet", "source_file", "ingested_at",
    )
    classified = (
        typed.withColumn("reject_reason", rule)
        .withColumn("_duplicate_rank", F.row_number().over(duplicates))
        .withColumn(
            "reject_reason",
            F.coalesce("reject_reason", F.when(F.col("_duplicate_rank") > 1, "EXACT_DUPLICATE")),
        )
        .drop("_duplicate_rank")
    )
    accepted = classified.where(F.col("reject_reason").isNull()).drop("reject_reason")
    accepted = accepted.withColumn(
        "line_amount", (F.col("quantity") * F.col("unit_price")).cast("decimal(18,2)"),
    )
    return accepted.where(~is_cancel), accepted.where(is_cancel), classified.where(
        F.col("reject_reason").isNotNull(),
    )
