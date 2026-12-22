"""Cover rejection priority and the accepted line contract."""

from collections import Counter
from decimal import Decimal

from src.silver import clean_transactions


def test_rejections_reconcile_and_retained_values(spark):
    def line(
        invoice, stock="12345", quantity="2", price="3.25",
        customer="13085.0", timestamp="2011-01-02 12:00:00", sheet="Year 2010-2011",
    ):
        return (
            invoice, stock, " Widget ", quantity, timestamp, price, customer,
            " United Kingdom ", "synthetic.xlsx", sheet, timestamp,
        )

    rows = [
        line(" 10001 ", stock=" 12345a "),
        line("10001", stock="12345A", sheet="Year 2009-2010"),
        line("10001", stock="12345A"),
        line(" c10001 ", stock="12345A", quantity="-2", customer=None),
        line("10002", customer=None),
        line("A0001", stock="other", price="-1", sheet="Year 2009-2010"),
        line("A0002", quantity="tampered", price="-1"),
        line("A0003", stock="other", price="-1"),
        line("10003", stock="9999A", price="-1", quantity="0"),
        line("10004", price="0", quantity="0"),
        line("10005", quantity="0"),
        line("10006", quantity="-1"),
        line("C10007", quantity="1"),
        line(" ", price="junk"),
        line("10008", timestamp="junk"),
    ]
    bronze = spark.createDataFrame(
        rows,
        """invoice_no string, stock_code string, description string, quantity string,
        invoice_ts string, unit_price string, customer_id string, country string,
        source_file string, source_sheet string, ingested_at string""",
    )
    sales, cancellations, rejected = [output.collect() for output in clean_transactions(bronze)]

    assert Counter(row.reject_reason for row in rejected) == {
        "OVERLAP_COPY": 2, "BAD_FIELDS": 3, "ADJUSTMENT": 1, "NON_PRODUCT": 1,
        "BAD_PRICE": 1, "BAD_QUANTITY": 3, "EXACT_DUPLICATE": 1,
    }
    assert len(sales) + len(cancellations) + len(rejected) == bronze.count()
    assert {row.invoice_no for row in sales} == {"10001", "10002"}
    known = next(row for row in sales if row.invoice_no == "10001")
    assert (known.customer_id, known.stock_code, known.description, known.country) == (
        13085, "12345A", "Widget", "United Kingdom",
    )
    assert known.line_amount == Decimal("6.50")
    assert next(row for row in sales if row.invoice_no == "10002").customer_id is None
    assert len(cancellations) == 1
    assert cancellations[0].invoice_no == "C10001"
    assert cancellations[0].line_amount == Decimal("-6.50")
