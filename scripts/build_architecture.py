"""Render the ingestion and reporting flow as a portable documentation image."""

from pathlib import Path

import matplotlib

matplotlib.use("Agg")

import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch

ROOT = Path(__file__).resolve().parents[1]


def build_architecture() -> None:
    """Show the four notebook stages and their downstream reporting surfaces."""
    fig, ax = plt.subplots(figsize=(13, 5), facecolor="#f5f8fc")
    ax.set(xlim=(0, 13), ylim=(0, 5), aspect="equal")
    ax.axis("off")
    fig.subplots_adjust(left=0, right=1, bottom=0, top=1)
    ax.text(0.35, 4.52, "Ecommerce Analytics Lakehouse", size=22, weight="bold", color="#163047")
    ax.text(0.35, 4.12, "Databricks Free Edition • Unity Catalog • Delta", size=11, color="#37546c")

    boxes = (
        (0.35, 2.45, 1.65, "Source", "Excel workbook\nUnity Catalog volume", "#e7edf5"),
        (2.26, 2.45, 2.25, "01  Bronze", "Transactions\nPipeline audit", "#f7e6d9"),
        (4.77, 2.45, 2.25, "02  Silver", "Sales • cancellations\nRejected lines", "#e2eaf5"),
        (7.28, 2.45, 2.60, "03  Gold", "Four dimensions\nSales and cancellation facts", "#f7edce"),
        (10.14, 2.45, 2.51, "04  Segmentation", "Customer RFM\nSnapshot and segments", "#d9efe8"),
        (7.28, 0.45, 5.37, "Reporting and validation", "Business SQL • Data quality checks • AI/BI dashboard", "#e3eaf7"),
    )
    for x, y, width, title, detail, fill in boxes:
        ax.add_patch(FancyBboxPatch(
            (x, y), width, 1.20, boxstyle="round,pad=0.02,rounding_size=0.10",
            facecolor=fill, edgecolor="#aab9c8",
        ))
        ax.text(x + 0.14, y + 0.87, title, color="#163047", weight="bold", size=11)
        ax.text(x + 0.14, y + 0.47, detail, color="#37546c", size=9, va="center")

    for start, end in [(2.0, 2.26), (4.51, 4.77), (7.02, 7.28), (9.88, 10.14)]:
        ax.annotate("", (end + 0.02, 3.05), (start - 0.02, 3.05),
                    arrowprops={"arrowstyle": "->", "color": "#37546c"})
    for x in (8.58, 11.39):
        ax.annotate("", (x, 1.67), (x, 2.43),
                    arrowprops={"arrowstyle": "->", "color": "#37546c"})
    fig.savefig(ROOT / "docs" / "architecture.png", dpi=160)
    plt.close(fig)


if __name__ == "__main__":
    build_architecture()
