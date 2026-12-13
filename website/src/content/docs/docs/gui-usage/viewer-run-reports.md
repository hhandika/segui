---
title: Run Reports
sidebar:
  order: 98.5
---

Every task writes a `report.json`. It opens here from the `Run` tab of a summary report, `Run details` on the Workbench `Report` card, or the Viewer.

| Section | Shows |
| --- | --- |
| Status | Whether files were checked. `Check files` compares sizes and SHA-256 digests with the files on disk |
| Run | Task, versions, start time, run time, platform, threads, checksum mode |
| Parameters | Settings in words, with a button to copy them as JSON |
| Inputs and outputs | File counts, sizes, and SHA-256 (tap to copy), with check results, problems first |
| Lineage | Reports this run used. Select one to open it |

## Actions

- **Rerun**: runs the task again into a folder you pick, checking the recorded inputs.
- **Load into tool**: fills the tool form with the saved inputs and settings.
- **Export methods**: a Methods summary in Markdown or plain text, to copy or save.
- **Export workflow**: saves a `segul-workflow.json` from the report lineage or the current session.

To rerun without opening a report, use the [Run page](/docs/gui-usage/reproducibility/#rerun-an-analysis). See also [Reproducibility and Run Reports](/docs/advance-guides/reproducibility/).
