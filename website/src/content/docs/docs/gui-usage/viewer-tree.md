---
title: Tree Viewer
sidebar:
  order: 98.2
---

Tree files open here: Newick (`.nwk`, `.tre`, `.tree`, `.treefile`, IQ-TREE `.contree`, `.ufboot`, `.bionj`, and others), Extended Newick, NEXUS `trees` blocks, PhyloXML, and NeXML. Only the rows on screen are drawn, so trees with hundreds of thousands of tips scroll smoothly. It works like [`segul view tree`](/docs/cli-usage/view-tree/).

## Select and navigate

- **Select**: click a node or its branch. Click the line joining sister clades to select their parent. `Esc` or empty space clears it.
- **Fold**: click a selected clade again to fold it into one row; again to unfold. `Unfold all` is under `Layout`.
- **Find tip**: type in the search field. Matches are highlighted; `Enter` or the arrows move between them, unfolding clades as needed.
- **Select several**: `Ctrl`/`Cmd`-click adds or removes nodes. `Select multiple` in the `Selection` group (or the `Selection` sheet on phones) does the same with plain clicks and taps.
- **Selection group**: the toolbar's last group has root, highlight, copy, and edit-name buttons. They stay off until something is selected.

## Highlight and label clades

Select one or more clades, then open `Highlight and label` in the `Selection` group (`Selection` sheet on phones).

- **Highlight**: color the clade's `Branches`, or shade a `Box` behind it and its tip names.
- **Add clade label**: a colored bar beside the tip names, with your text. Nested clades get bars side by side.
- **Remove marks** clears the selected clades; `Clear all marks` clears every one.

Marks stay on their clades when you reroot, rotate, or ladderize, and show in exported and composed figures.

| Key | Action |
| --- | --- |
| `↑` `↓` | Previous or next row |
| `←` `→` | Parent or first child |
| `Space`, `Enter` | Fold or unfold |
| `Enter`, `F2` on a tip | Edit name |
| `R`, `Shift` + `R`, `Ctrl` + `R` | Root on selection, at midpoint, or as in file |
| `T` | Rotate selected clade |
| `[` `]` | Previous or next tree |
| `D` | Density tree |
| `+` `-` `0` | Zoom in, out, or fit |
| `Ctrl` + `C` / `Ctrl` + `S` | Copy subtree / save |

Use `Cmd` for `Ctrl` on macOS.

## Layout

- **Scale**: `Lengths` places nodes by branch length, `Heights` by age (time trees, such as BEAST output), and `Cladogram` lines up the tips. Trees without lengths open as cladograms.
- **Shape**: rectangular, slanted, or curved scroll by rows. Vertical, circular, and unrooted fit the whole tree; drag to move and `Ctrl` + wheel or pinch to zoom. `Opening` under `Branches` turns a circle into a fan.
- **Size**: presets `Shape`, `Fit to panel`, and `Readable`, plus `Tip spacing` and `Tree width`. `Ctrl` + `Shift` + wheel changes row height.
- **Order**: larger or smaller clades first, or file order. `Rotate selected branch` flips one clade.
- **Root**: on the selected branch, at the midpoint, or as in the file. Support stays with its branch. The file changes only when you save.
- **Several trees**: files with many trees open on the first. Step with the arrows next to `Tree 1 of N`, or open the tree list.

## Values and support

- **Values**: chips toggle `Support`, `Lengths`, and annotations such as BEAST `posterior` or IQ-TREE `gCF`. `Color by` colors branches by a value.
- **IQ-TREE labels**: combined labels split into one value each, such as `SH-aLRT/UFboot` (`82.1/99`) or `Support/gCF/sCF`. Rename them under `Value names`.
- **Support from**: `Auto`, `Node label`, or a named value.
- **Symbols**: filled for strong, open for weak support.

| Preset | Strong | Weak |
| --- | --- | --- |
| `Bootstrap` | 70 | 50 |
| `UFboot` | 95 | 70 |
| `Posterior` | 0.95 | 0.5 |
| `SH-aLRT + UFboot` | both pass (80, 95) | one passes |
| `Custom` | your cutoffs | your cutoffs |

- **Collapse weak branches**: branches below `Collapse below` become polytomies; tips keep their distance from the root.
- **Node bars**: intervals such as `height_95%_HPD` draw as bars. Pick another interval, or `None`, under `Node bars`.
- **Overview**: the strip above the tree shows mean root distance, or lineages through time, tip depth, branch lengths, support, or node ages. Tap or drag it to jump.

## Style

The `Style` group has four panels (one sheet on phones). The style stays when you open another tree.

| Panel | Sets |
| --- | --- |
| `Labels` | Tip and branch labels, decimals, name size, bold, aligned names, underscores as spaces, italics, display renaming |
| `Branches` | Thickness, circular opening, `Show selection`, node bar style |
| `Support` | Support source, symbols, collapse, value names, legend |
| `Axis` | Rulers, grid, scale bar, units, decimals, geologic timescale |

- **Italics**: genus and species, subspecies, first words, or a `Custom` regex.
- **Rename tips**: find and replace, with regex and `$1` captures. Changes only what is shown.
- **Legend**: keys the symbols, colors, bars, and comparisons in use. Set its corner, background, size, layout, names first or last, and title. Stacked rows line up names and keys in columns.
- **Geologic timescale**: dated trees on `Heights` show the ICS chart as bands. Pick divisions, colors, age unit, and youngest-tip age. **Settings › Timescale** updates the chart.
- **Clean figures**: turn off `Show selection` under `Branches`.

## Density tree

For files with several trees, `Density` (or `D`) draws every tree on shared tip rows. `Tree` goes back.

- **Trees**: `Burn-in` (10%) and the most trees drawn (1,000).
- **Color by**: `Topology` colors the top three topologies; `Heatmap` colors by how many trees pass through.
- **Summary tree**: the most common topology on top, at mean node positions.
- **Topologies**: click one to bring it forward, or open its first tree.
- **Line up**: tips on the right for time trees (`Auto`), or at `Tips` or `Root`.
- **Tip order**: `Fewer crossings`, `Most common`, or `First tree`.

Every tree needs the same tips.

## Compare two trees

`Compare` opens a dialog. Pick the second tree and, optionally, a `Tip links` `.csv`/`.tsv` pairing tips with different names.

- **Side by side**: the second tree mirrored on the right, with lines between linked tips. `Untangle` reduces crossings; `Swap sides` flips them.
- **Conflicts**: contradicted clades in the error color, unresolved ones in gray, and lines to where moved clades go.

The header shows the Robinson–Foulds distance, links, and crossings.

## Edit and save

- **Edit tip name**: select a tip and press `Edit name`, click it again, or `F2`. `Reset` restores the file's name.
- **Copy subtree**: copies the selection as Newick.
- **Save**: a dot marks unsaved changes. `Overwrite` keeps the format; `Save to` picks a format and `All trees` or `This tree only`. Saved trees keep names, root, order, and collapsed branches, but not italics or display renaming.

## Export

The export button draws the tree as a figure, or adds it to a composed figure. See [Figures](/docs/gui-usage/viewer-figures/).
