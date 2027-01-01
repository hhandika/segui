"""Export benchmark replicates for the charts on the What's new page.

Reads `results/` from a segul2-ms checkout and writes the replicates to
`website/src/data/whats-new-benchmark.csv`. The charts compute means and
standard deviations at build time.

Usage:
    python3 scripts/docs/export_whats_new.py <path-to-segul2-ms> [reads.csv]

Pass a second file to take the read results from it instead of
`results/reads.csv`.
"""

import csv
import sys
from collections.abc import Iterator
from pathlib import Path

FIELDS = ["chart", "panel", "app", "time_secs", "ram_mb"]
NEW, OLD = "SEGUL v1.0.0", "SEGUL v0.20.0"

# SEGUL v0.20.0 is the version in Handika and Esselstyn 2024.
VERSION_TASKS = {
    "concat": ("Concatenate", "oliveros-2019"),
    "split": ("Split", "oliveros-2019"),
    "translate": ("Translate", "oliveros-2019"),
    "summary": ("Summarize", "oliveros-2019"),
    "convert": ("Convert", "oliveros-2019"),
    "id": ("Extract IDs", "oliveros-2019"),
    "reads": ("Summarize reads", "raw-reads"),
}
VERSION_APPS = {"segul": NEW, "v0.20.0": OLD}

# One dataset per task: (file, filters, panel, {tool: label}).
TOOLS = [
    (
        "reads.csv",
        {"dataset": "SRR6053068"},
        "Read quality",
        {"segul": "SEGUL", "fastqc": "FastQC", "fastp": "fastp"},
    ),
    (
        "contigs.csv",
        {"input": "all three", "format": "fasta"},
        "Contigs",
        {"segul": "SEGUL", "seqkit": "SeqKit"},
    ),
    (
        "distance.csv",
        {"benchmark": "loci", "input": "oliveros-2019"},
        "Distances",
        {"segul": "SEGUL", "ape-parallel": "ape", "scikit-bio-parallel": "scikit-bio"},
    ),
    (
        "trees.csv",
        {"benchmark": "rf", "input": "4000"},
        "Compare trees",
        {"segul": "SEGUL", "raxml-ng": "RAxML-NG", "iqtree": "IQ-TREE"},
    ),
    (
        "trees.csv",
        {"benchmark": "mcc", "input": "90000"},
        "MCC tree",
        {"segul": "SEGUL", "treeannotator": "TreeAnnotator"},
    ),
    (
        "maf.csv",
        {"task": "extract", "input": "mouse chr16-19", "format": "plain"},
        "Genome alignments",
        {"segul": "SEGUL", "mafsinregion": "mafsInRegion", "biopython-parallel": "Biopython"},
    ),
]


def main() -> None:
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    results = Path(sys.argv[1]) / "results"
    reads = Path(sys.argv[2]) if len(sys.argv) == 3 else results / "reads.csv"
    target = (
        Path(__file__).resolve().parents[2]
        / "website"
        / "src"
        / "data"
        / "whats-new-benchmark.csv"
    )
    rows = []
    for command, (panel, dataset) in VERSION_TASKS.items():
        filters = {"command": command, "input": dataset}
        rows += replicates(results / "apps.csv", filters, "versions", panel, VERSION_APPS)
    for name, filters, panel, apps in TOOLS:
        source = reads if name == "reads.csv" else results / name
        rows += replicates(source, filters, "tools", panel, apps)
    with target.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=FIELDS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    print(f"Wrote {len(rows)} rows to {target}")


def replicates(
    source: Path, filters: dict[str, str], chart: str, panel: str, apps: dict[str, str]
) -> Iterator[dict]:
    """Rows of the chosen tools, in the order of `apps`."""
    with source.open(newline="") as handle:
        rows = [r for r in csv.DictReader(handle) if all(r[k] == v for k, v in filters.items())]
    for tool, label in apps.items():
        runs = [row for row in rows if row["tool"] == tool]
        if not runs or any(row["exit_code"] != "0" for row in runs):
            sys.exit(f"No complete runs of {tool} for {panel} in {source}")
        for row in runs:
            yield {
                "chart": chart,
                "panel": panel,
                "app": label,
                "time_secs": round(float(row["wall_s"]), 4),
                "ram_mb": round(float(row["max_rss_mb"]), 1),
            }


if __name__ == "__main__":
    main()
