"""Preserve source values and verify sheet coverage before writing Bronze."""

from py4j.protocol import Py4JJavaError
from pyspark.errors import PySparkException
from pyspark.sql import DataFrame, SparkSession, functions as F
from pyspark.sql.types import StringType, StructField, StructType

from src.config import SHEET_COUNTS

SOURCE_COLUMNS = {
    "Invoice": "invoice_no",
    "StockCode": "stock_code",
    "Description": "description",
    "Quantity": "quantity",
    "InvoiceDate": "invoice_ts",
    "Price": "unit_price",
    "Customer ID": "customer_id",
    "Country": "country",
}
EXCEL_SCHEMA = StructType([StructField(name, StringType()) for name in SOURCE_COLUMNS])


def read_sheet(spark: SparkSession, path: str, sheet: str) -> DataFrame:
    """Use the native Excel reader when the compute supports it."""
    try:
        frame = (
            spark.read.format("excel")
            .option("headerRows", 1)
            .option("dataAddress", sheet)
            .schema(EXCEL_SCHEMA)
            .load(path)
        )
        # Spark Connect may defer source validation until it resolves the schema.
        if frame.schema == EXCEL_SCHEMA:
            return frame
        return frame.select(*(F.col(name).cast("string").alias(name) for name in SOURCE_COLUMNS))
    except (PySparkException, Py4JJavaError) as error:
        # Spark 3.5 uses getErrorClass; newer Spark prefers getCondition.
        get_condition = getattr(error, "getCondition", getattr(error, "getErrorClass", None))
        condition = get_condition() if get_condition else None
        message = str(error).lower()
        unavailable = condition in {
            "DATA_SOURCE_NOT_FOUND",
            "UNSUPPORTED_DATASOURCE_FOR_DIRECT_QUERY",
        } or ("excel" in message and any(
            phrase in message for phrase in (
                "[data_source_not_found]", "not a valid spark sql data source",
                "not supported", "unsupported", "not allowlisted", "not allowed",
            )
        ))
        if not unavailable:
            raise

    import pandas as pd

    values = pd.read_excel(
        path, sheet_name=sheet, dtype=str, engine="openpyxl", keep_default_na=False,
    )
    values = values[list(SOURCE_COLUMNS)].replace("", None)
    return spark.createDataFrame(values, schema=EXCEL_SCHEMA)


def prepare_sheet(raw: DataFrame, path: str, sheet: str) -> DataFrame:
    """Add lineage while retaining the eight original values."""
    return raw.select(
        *(F.col(source).alias(target) for source, target in SOURCE_COLUMNS.items()),
        F.lit(path).alias("source_file"),
        F.lit(sheet).alias("source_sheet"),
        F.current_timestamp().alias("ingested_at"),
    )


def build_audit(bronze: DataFrame) -> DataFrame:
    """Record actual counts against the expected count for each sheet."""
    expected = F.create_map(*[F.lit(value) for pair in SHEET_COUNTS.items() for value in pair])
    return bronze.groupBy("source_file", "source_sheet").agg(
        F.count("*").alias("row_count"),
        F.max("ingested_at").alias("ingested_at"),
    ).withColumn("expected_row_count", expected[F.col("source_sheet")].cast("long"))
