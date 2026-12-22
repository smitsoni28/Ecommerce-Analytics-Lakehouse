"""Keep notebook naming and source expectations consistent."""

CATALOG = "workspace"
SCHEMA = "retail"
VOLUME = "raw"
NAMESPACE = f"{CATALOG}.{SCHEMA}"
SOURCE_FILE = f"/Volumes/{CATALOG}/{SCHEMA}/{VOLUME}/online_retail_II.xlsx"
TIME_ZONE = "UTC"

SHEET_COUNTS = {
    "Year 2009-2010": 525461,
    "Year 2010-2011": 541910,
}
OVERLAP_SHEET = "Year 2009-2010"
OVERLAP_START = "2010-12-01"
UNKNOWN_CUSTOMER_KEY = -1


def table(name: str) -> str:
    """Qualify names so writes target the same schema from every notebook."""
    return f"{NAMESPACE}.{name}"
