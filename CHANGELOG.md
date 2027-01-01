# Release Notes

## v2.0.0 (Unreleased)

### New Features

- Search and download sequences, reads, and assemblies directly from GenBank and ENA as tool inputs.
- Set the maximum number of download connections in **Settings › Databases**.
- New Trees tool group for tree format conversion, tip renaming, tree inference, summary tree annotation, and pairwise tree distances.
- Interactive tree viewer with multiple layouts, rerooting, clade rotation, weak-branch collapsing, node support symbols, HPD node bars, geologic timescales, and tip styling.
- Export trees and summary report charts as publication-ready figures.
- Figure composer for trees and charts over one or more pages, with text, lines, shapes, images, and panel borders. Each export comes with a report that draws the figure again in SEGUI, the command line, or Python.
- Separate top, bottom, left, and right margins in composed figures.
- Import styles into a composed figure from a report or a saved figure.
- Copy chart, heatmap, table, and alignment colors as hex codes in **Settings › Colors**. Composed figures and their reports record colors as hex codes, with the palette of each chart.
- PhyloPic silhouettes on tree clades and figure pages, with licenses and credits.
- Interactive workflow runner to replay saved workflows on new samples or batch-run across folders, pause between steps, retry failures, and compare results.
- L50, L90, auN, length quartiles, and N per 100 kb in contig summaries, and a minimum contig length.
- Contig summary reports with charts and tables, and multi-sample comparison in read summary reports.
- More alignment trimming methods, which can be combined.
- Trimming reports with charts and tables.
- Preview trimming in the alignment viewer.
- Run history in **Settings › Run history**: find past runs by tool or folder, including those from the command line, and open their reports. Turn it off or clear it at any time.
- Run times estimated from past runs, before and during a run.
- Rerun a past run or load it into its tool from its menu in the run history. The **Run** page lists recent runs from the history, including those from the command line.

### Improvements

- Partition tracks, navigation, and search suggestions in the alignment viewer.
- Shannon entropy, GC content, and ambiguous residue graphs in the alignment overview, with totals for the whole alignment.
- Mean entropy, complete sites, and ambiguous residues in alignment reports.
- Reading frame and genetic code choice for the stop codon overview in the alignment viewer.
- One-line toolbars on laptops in the alignment and MAF viewers, with simpler menus.
- Tool search on the home screen stays in view while scrolling.
- Geologic timescale settings for checking updates or choosing a custom chart.
- Storage usage overview by data type with a searchable file tree and multi-select.
- Resizable name column in report bar charts, kept when switching views.
- Shortest, longest, mean, and median locus length of each taxon in alignment reports.
- Resizable report table columns, cleaner adapter reporting in read summaries, and updated suggested workflows.
- More accurate duplicate read percentages in read summaries.
- Steadier run times for read summaries of several files.

### Bug Fixes

- Fix sequence ID renaming when using a CSV or TSV mapping file.
- Fix the run button staying disabled after filling required fields.
- Show the default summary interval of 5 when summarizing alignments.
- Open large reports faster without freezing the app, and mention a download only when a file is still arriving from cloud storage.
- Open the output folder picker in the chosen output folder or next to the input files.
- Keep subfolders in shared archives, so files with the same name no longer clash, and stop saving the archive beside the output folder.
- Stop per-locus outputs from sharing a file when names contain dots, and report alignments with the same name before writing.
- Fix settings and navigation layout overflow on narrow screens.
- Record the full run time of partition conversions in their reports.
- Find the inputs and output folder of command line runs that used relative paths, when you check, rerun, or load them into a tool.
- Keep saved workflows on the home screen after many runs, and add exported workflows to them.

## v1.2.1 - 2026-11-11

### Improvements

- Add progress bar for file copying and archive extraction in the mobile app.

### Bug Fixes

- Fix a bug where OS navigation buttons were covering the viewers.

## v1.2.0 - 2026-11-10

### New Features

- Redesigned interface: a searchable tool catalog, suggested workflows, new icons and colors, and layouts for phones, tablets, and large screens.
- New tools: genetic distance, alignment trimming and unaligning, MAF conversion and summary, and sequence addition, filtering, and transposition.
- Input from folders and archives (`.zip`, `.tar.gz`), with faster loading on mobile and files shared from other apps.
- Workbench with a file inspector, run parameters, and next steps that pass output to the next tool.
- Export output as `.zip` or `.tar.gz` archives.
- Alignment viewer for large alignments, with file switching, color modes, zoom, an overview strip, and sequence selection.
- Interactive reports for read summaries, alignment summaries, and genetic distances, with charts, sortable tables, and heatmaps.

### Improvements

- Updated SEGUL and other dependencies, with native assets builds and Windows arm64 downloads.
- New documentation website with visual guides for each feature.
- CSV tables sort by any column, page through rows, and show bars behind numbers.
- New **Settings › Colors** page for chart, heatmap, table, and alignment colors. Charts default to ColorBrewer Dark2 and meet WCAG 2.2 AA contrast.

### Bug Fixes

- Fix Android launch issues.

## v1.1.3 - 2026-08-31

### Bug Fixes

- Fix issue with trailing whitespaces in the sequence IDs.
- Fix menu drawer keeps opening after toggling the hamburger menu.
- Fix window size buttons.

## v1.1.2 - 2024-05-18

- Improve number formatting for tabular data.

## v1.1.1

- Fix empty window help text not displayed properly.

## v1.1.0 - 2024-05-13

### New Features

- Now support viewing large tabular data.

### Bug Fixes

- Fix help text not displayed properly.
- Improve help text description.

## v1.0.1 - 2024-05-13

- Fix contig summary could not find the contig files
- Fix quick action button label improperly displayed

## v1.0.0 - 2024-05-10

- First stable release
