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

Trees keep names, italics, folds, support, branch colors, node bars, and the scale. They are always drawn rectangular. Charts show the whole chart, not the zoomed part. On phones, figures save beside the source file and offer `Share`.

An export that takes more than a second shows `Exporting` with `Cancel`. A cancelled export writes no file.

### Size limits

Any tree opens in the viewer, but figures have limits so an export cannot run out of memory:

- **Figure**: up to 250,000 lines, labels, and symbols, about 50,000 tips of a resolved tree with names and support. `Export figure` shows the limit for the tree and how many of its tips fit. Fold clades, hide tip names or support, or export a subtree to fit.
- **PNG**: up to 100 million pixels and 32,767 pixels per side. Taller trees offer fewer resolutions; export PDF or SVG instead.
- **Composed figures**: a tree shrunk into a panel leaves out text too small to read and merges lines, so large trees still fit as panels.

## Compose a figure

1. In `Export figure`, select `Add to figure`. The tree or chart goes to the figure tray.
2. Select `Figures` below `Run` in the navigation rail, in `More` on phones, or in a viewer's top-right actions. It shows once the tray has an item, with the item count.
3. Drag items from `Tray` onto the page, or tap them. On phones, `Tray` opens the tray and saved figures, and `Settings` the panel, page, and figure settings.
4. Arrange panels and set the layout. The preview is the exported page.
5. Select `Export`.

The tray is kept between launches. Save the figure to keep it too; saved figures are listed below the tray, where you can open, rename, duplicate, or delete them.

## Pages and panels

Each page is a grid. Panels fill it left to right, top to bottom; rows grow as needed.

- **Panel**: `Columns spanned`, `Rows spanned`, and `Caption`. Drag a panel to reorder it, or move it to another page.
- **Page**: `Columns`, `Rows`, `Remove page`. The `Page` button adds one.
- **Layout**: `Title`, `Paper` (A4, US Letter, `Custom`), portrait or landscape, `Margin (mm)`, `Gap (mm)`, `Panel labels` ((a), a, A, or none), and light or dark colors.
- **Undo**: the undo button reverts the last change.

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
