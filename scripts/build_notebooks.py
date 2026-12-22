"""Turn reviewable Python cell sources into importable Databricks notebooks."""

from pathlib import Path

import nbformat as nbf

ROOT = Path(__file__).resolve().parents[1]
MARKERS = {"# %%", "# %% [markdown]"}


def build_notebook(source: Path):
    """Preserve cell order and remove only the Markdown comment prefix."""
    cells = []
    marker = None
    lines = []
    for line in source.read_text(encoding="utf-8").splitlines() + ["# %%"]:
        if line not in MARKERS:
            if marker is not None:
                lines.append(line)
            elif line.strip():
                raise ValueError(f"Content before first cell in {source}")
            continue

        if marker == "# %% [markdown]":
            markdown = [item[2:] if item.startswith("# ") else item.removeprefix("#") for item in lines]
            cells.append(nbf.v4.new_markdown_cell("\n".join(markdown).strip()))
        elif marker == "# %%":
            cells.append(nbf.v4.new_code_cell("\n".join(lines).strip()))
        if cells and marker is not None:
            cells[-1]["id"] = f"cell-{len(cells):02d}"
        marker, lines = line, []

    notebook = nbf.v4.new_notebook(
        cells=cells,
        metadata={
            "kernelspec": {"display_name": "Python 3", "language": "python", "name": "python3"},
            "language_info": {"name": "python"},
        },
    )
    nbf.validate(notebook)
    return notebook


if __name__ == "__main__":
    output = ROOT / "notebooks"
    output.mkdir(exist_ok=True)
    for source in sorted((ROOT / "notebooks_src").glob("*.py")):
        nbf.write(build_notebook(source), output / f"{source.stem}.ipynb")
