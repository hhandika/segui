---
title: Figures
sidebar:
  order: 98.6
---

Trees and report charts export as publication figures. Export one at a time, or compose several into labeled panels over one or more pages.

## Quick export

The export button in the tree viewer or above a chart opens `Export figure`.

| Option | Choices |
| --- | --- |
| `Format` | PDF, SVG, PNG, Typst source |
| `Width` | Fit, 85 mm (single column), 120 mm, 180 mm (full width) |
| `Colors` | Light or dark |
| `Resolution` | PNG scale |
| `Title`, `Axis title` | Optional |
| `Archival PDF` | For long-term storage |

Trees keep names, italics, folds, support, branch colors, node bars, highlighted and labeled clades, and the scale bar in its position, and are always drawn rectangular. With `Show legend` on, the legend comes along in its corner, size, layout, name order, and title. Charts show the whole chart, not the zoomed part. On phones, figures save beside the source file and offer `Share`.

An export that takes more than a second shows `Exporting` with `Cancel`. A cancelled export writes no file.

### Size limits

Any tree opens in the viewer, but figures have limits so an export cannot run out of memory:

- **Figure**: up to 250,000 lines, labels, and symbols, about 50,000 tips of a resolved tree with names and support. `Export figure` shows the limit for the tree and how many of its tips fit. Fold clades, hide tip names or support, or export a subtree to fit.
- **PNG**: up to 100 million pixels and 32,767 pixels per side. Taller trees offer fewer resolutions; export PDF or SVG instead.
- **Composed figures**: a tree shrunk into a panel leaves out text too small to read and merges lines, so large trees still fit as panels.

## Compose a figure

1. In `Export figure`, select `Add to figure`. The tree or chart goes to the figure tray.
2. Select `Composer` below `Run` in the navigation rail, in `More` on phones, or in a viewer's top-right actions.
3. Drag items from the tray onto the page, or tap them. The tray button in the top panel shows or hides the tray and saved figures; on phones it opens them in a sheet.
4. Arrange panels, set the page size and grid in the top panel, and adjust the rest in `Settings`. The preview is the exported page.
5. Select `Export`.

The tray is kept between launches. Save the figure to keep it too; saved figures are listed below the tray, where you can open, rename, duplicate, or delete them.

## Pages and panels

The top panel holds the figure's name and summary, `Undo`, `Save`, the ⋮ menu (`New figure`, `Open file…`, `Save as file…`), the tray and settings buttons, and `Export`. Below a divider:

- **Pages**: page tabs, add a page, or remove the current one. Drag a panel onto a tab to move it there.
- **Page size**: A4, US Letter, or `Custom`, and portrait or landscape. A custom page takes a width and height in millimeters, which turn with the page.
- **Grid**: `Columns` and `Rows` of the current page. Panels fill it left to right, top to bottom; rows grow as needed.

On phones, the top panel is one row of buttons, each opening a sheet: the page button (`Page 1 of 2`) lists, adds, and removes pages; the page button beside `Settings` holds `Page size` and `Grid`. The figure's name and summary sit under the page.

`Settings` shows beside the page on wide windows, and as a sheet on phones:

- **Panel**: `Columns spanned`, `Rows spanned`, `Caption`, the panel's page, and `Remove panel`. Drag a panel to reorder it.
- **Spacing**: `Margin (mm)` and `Gap (mm)`.
- **Labels**: `Title` and `Panel labels` ((a), a, A, or none).
- **Colors**: light or dark.

Panel labels count across pages.

## Export

| Format | Output |
| --- | --- |
| PDF | One file, one page per figure page |
| SVG, PNG | One file per page: `name-1.svg`, `name-2.svg`, … |
| Typst | Editable source |

A figure recipe, `name.segul-figure.json`, is saved beside every export.

## Saved figures

- **Save**: stores the figure in the app. `Saved figures` lists them with pages, panels, and date, to open, rename, duplicate, or delete.
- **Save as file…**: writes a recipe anywhere, such as beside your data.
- **Open file…**: opens a recipe from disk.

## Figure recipes

A recipe (`*.segul-figure.json`) records everything needed to redraw a figure:

- the source file of each panel, with its SHA-256;
- tree view settings: root, order, folds, collapse, support, tip names, and style;
- chart data and settings;
- page layout and export options.

Paths next to the recipe are stored relative to it, so a folder with data and recipe can move together.

When a recipe opens, each source is checked. A panel whose file changed or is missing shows a warning in the panel settings. Select `Relink file` to pick the file again.
