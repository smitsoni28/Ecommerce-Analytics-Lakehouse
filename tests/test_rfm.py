"""Check the score scale, tie ordering, and purchase-only measures."""

from datetime import datetime, timezone
from decimal import Decimal

from src.rfm import build_rfm


def test_rfm_scores_measures_and_unknown_exclusion(spark):
    sales = spark.createDataFrame(
        [
            (key, f"order-{key}", datetime(2020, 2, 1, tzinfo=timezone.utc), Decimal("10.00"))
            for key in range(1, 7)
        ] + [
            (1, "order-1", datetime(2020, 2, 1, tzinfo=timezone.utc), Decimal("5.00")),
            (-1, "order-unknown", datetime(2020, 2, 2, tzinfo=timezone.utc), Decimal("10.00")),
        ],
        "customer_key long, invoice_no string, invoice_ts timestamp, revenue decimal(18,2)",
    )
    customers = spark.createDataFrame(
        [(key, 100 + key) for key in range(1, 8)] + [(-1, None)],
        "customer_key long, customer_id long",
    )
    rows = {row.customer_key: row for row in build_rfm(sales, customers).collect()}

    assert set(rows) == set(range(1, 7))
    assert all(row.snapshot_date.isoformat() == "2020-02-03" for row in rows.values())
    assert all(row.recency_days == 2 for row in rows.values())
    for score in ("r_score", "f_score", "m_score"):
        assert {row[score] for row in rows.values()} == {1, 2, 3, 4, 5}
        assert [rows[key][score] for key in range(1, 7)] == [5, 5, 4, 3, 2, 1]
    assert rows[1].frequency == 1
    assert rows[1].monetary == Decimal("15.00")
    assert rows[1].segment == "Champions"
    assert rows[6].segment == "Hibernating"
