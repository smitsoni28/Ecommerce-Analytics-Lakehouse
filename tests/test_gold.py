"""Check dimension selection and fact cardinality on synthetic lines."""

from datetime import datetime, timezone
from decimal import Decimal

from src.gold import build_dimensions, build_fact


def test_gold_dimensions_and_fact_cardinality(spark):
    def line(invoice, day, customer, country, description, quantity=1):
        return (
            invoice, datetime(2020, 1, day, tzinfo=timezone.utc), customer, country, "12345", description,
            quantity, Decimal("2.50"), quantity * Decimal("2.50"),
        )

    schema = """invoice_no string, invoice_ts timestamp, customer_id long, country string,
        stock_code string, description string, quantity int, unit_price decimal(10,2),
        line_amount decimal(18,2)"""
    sales = spark.createDataFrame(
        [
            line("1", 3, 5, "UK", "B"),
            line("1", 3, 5, "UK", "A"),
            line("2", 5, 5, "FR", "B"),
            line("3", 5, None, None, "A"),
        ],
        schema,
    )
    cancellations = spark.createDataFrame([line("C1", 7, 5, "DE", None, -1)], schema)

    dimensions = build_dimensions(sales, cancellations)
    for name, dimension in dimensions.items():
        key = name.removeprefix("dim_") + "_key"
        keys = [row[key] for row in dimension.collect()]
        assert None not in keys
        assert len(keys) == len(set(keys))

    dates = dimensions["dim_date"].orderBy("date").collect()
    assert [row.date_key for row in dates] == list(range(20200103, 20200108))
    assert all(row.is_partial_month for row in dates)
    assert dimensions["dim_product"].first().description == "A"
    customers = {row.customer_id: row for row in dimensions["dim_customer"].collect()}
    assert customers[None].customer_key == -1
    assert customers[None].primary_country == "Unknown"
    assert customers[5].primary_country == "DE"
    assert customers[5].first_purchase_date.isoformat() == "2020-01-03"

    for source in (sales, cancellations):
        facts = build_fact(source, dimensions).collect()
        assert len(facts) == source.count()
        assert all(None not in (row.date_key, row.customer_key, row.product_key, row.country_key) for row in facts)
        if source is sales:
            assert next(row for row in facts if row.invoice_no == "3").customer_key == -1
            assert sum(row.invoice_no == "1" for row in facts) == 2
        else:
            assert facts[0].revenue == Decimal("-2.50")
