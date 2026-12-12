# Release Notes

## Unreleased

### New Features

- Search GenBank and ENA from tools that read unaligned sequences, reads, or assemblies, and add the records as input. Downloads run in parallel, check free storage first, and have their own settings page.
- Contig summary report with charts and tables.
- Read summary reports compare all samples in one run.
- New Trees group with tree format conversion between Newick, extended Newick, NEXUS, PhyloXML, and NeXML. It sits after Sequences in the navigation rail and drawer, and opens from More on phones.
- Tip renaming in the Trees group renames tree tips with a CSV or TSV table of names, or by removing or replacing text and regex matches, like sequence ID renaming. Support values and annotations are kept, and runs can be replayed from their report.
- Tree inference in the Trees group builds one tree per DNA or amino acid alignment with Neighbor-Joining, BIONJ, UPGMA, or Maximum Parsimony, with optional bootstrap support, midpoint or outgroup rooting, and progress with cancel.
- Tree summary in the Trees group builds one tree from bootstrap, posterior, or gene trees: the maximum clade credibility or MAP tree, a majority-rule, extended majority-rule, or strict consensus, or a target tree you choose labeled with support. It drops burn-in trees, summarizes branch lengths, node heights, and annotations, and writes tables of clades and topologies.
- Tree distance in the Trees group compares trees with Robinson-Foulds, normalized Robinson-Foulds, weighted Robinson-Foulds, or branch score distances. Compare trees with each other, with a target tree, or with another set of trees, drop burn-in trees, and compare trees with different taxa on the taxa they share. It writes a distance matrix or table per metric and a summary.

- The tree viewer exports the tree as shown as a figure in PDF, SVG, PNG, or Typst source, with a journal column width, light or dark colors, and an optional title and axis title.
- Charts in the summary reports export as figures in PDF, SVG, PNG, or Typst source from the button beside each legend, with the same values, colors, and ranges as on screen.
- New workflow page runs a saved workflow on new samples: the recorded files, new files for one run, or a batch with one run per sample folder or file. It shows the steps and the files passed between them, follows each step live with outputs that open in the viewers, can pause after any step for review, retries failed steps, and compares batch samples in a table. Edit a workflow's name, step folders, and settings, and save it as a copy. Open it from the Run page, after exporting a workflow, or from Your workflows on the home page.

### Improvements

- The tree viewer collapses weak branches into polytomies. Turn on `Collapse weak branches` under `Node support` in the style panel and set the cutoff. It reads the value the symbols use, or UFboot or the first value with symbols off. Collapsed lengths move to the branches below, so tips stay at the same distance from the root. Rooting and copying as Newick work on the collapsed tree, and the legend shows the cutoff.
- Node bars in the tree viewer start at 20% of the row height instead of 60%, so they sit lightly behind the branches. The Style panel still sets their thickness.
- The tree viewer's overview lines up lineages through time, tip depth density, and node age density with the tree, following zoom and scrolling, and every plot has a labeled y-axis. Branch length and support histograms use fewer, wider bars.
- The tree viewer shows the geologic timescale (ICS International Chronostratigraphic Chart) for dated trees: bands under rectangular trees, columns beside vertical trees, and rings behind circular trees, with optional shading behind the tree. The Style panel picks the divisions (automatic, or any of eon to age), the colors (ICS colorblind friendly by default, ICS standard, greyscale, or SEGUL colorblind friendly), and the unit of node ages. Tap a band to see its name and ages. The chart version, license, and citation are one tap away, with a copy button.
- New Timescale settings page shows the chart in use, checks the ICS for updates, checks or uses a chart file, and goes back to the bundled chart.
- The tree viewer rotates the selected branch from the Root menu or with `T`, and clicking anywhere on a branch selects it. A new vertical shape puts the root at the bottom, and vertical, circular, and unrooted trees now show the scale bar, running beside vertical trees.
- The tree viewer opens with a ruler above the tree and a scale bar centered below it, with its length under the bar, instead of rulers above and below. The Style panel turns the top and bottom rulers on and off on their own.
- The "Build a phylogenomic supermatrix" workflow ends with tree inference on the concatenated alignment. The workflow note now names aligning sequences and maximum likelihood trees as steps outside SEGUI.
- The alignment viewer shows the partitions of concatenated alignments as a track above the ruler, lists them beside the grid, and steps between them.
- The alignment viewer's Go to field takes a site, partition, partition:site, or taxon, and suggests matching partitions. The Page option is removed.
- Data usage shows storage by data type, with a searchable file tree and multi-select.
- Read reports show only the adapters found in the data.
- Report table columns can be resized.
- Workflows note that some steps may need tools outside SEGUI.
- The tree viewer zooms with Ctrl or Cmd and the mouse wheel, or by pinching, around the pointer. It shows the zoom level, has a Fit to window button, and draws the length scale below the tree as well as above it.
- The tree viewer's Root menu roots on the selected branch or at the midpoint, and restores the root from the file. Support values stay with their branches.
- The tree viewer centers each clade's node between its first and last child, and the overview's view box stays inside the strip.
- The tree viewer sizes the name column to the longest tip name, up to half the view, and cuts longer names with an ellipsis before the edge.
- The tree viewer has a Heights scale that places nodes by age for BEAST and other time trees, which open on it with an age axis. Intervals such as 95% HPDs show as node bars, picked under Node bars, and tip labels leave out values that are the same on every tip.
- The tree viewer can make rows taller or shorter, or fit every tip in view, and a Style panel sets branch width, node bar color, opacity, and thickness, the axis parts (any mix of rulers, grid lines, and a scale bar with or without end marks, its length on the right or centered above or below, placed at the top or bottom and left, center, or right, with a set or automatic length), with Fit height leaving room for the scale bar, and separate decimals for values and axis labels. Tips whose interval is `{0,0}` get no node bar.
- The tree viewer draws trees rectangular, slanted, curved, vertical, circular (with an adjustable fan), or unrooted. The overview switches between tip depth along rows, lineages through time, tip depth density, branch lengths, support, and node age density. Clades can be ladderized, the tree made narrower or wider beyond the zoom, and the axis widens so node bars past the tree stay in view. Scale bar end marks start off.
- The tree viewer clears the selection when you click empty space or press Esc, and a Show selection switch draws the selected node like the others for clean figures.
- The tree viewer's Style panel has Tip names settings: font size, bold, aligned names with dotted leaders, underscores as spaces, italic genus and species (with subspecies, the first words, or a regex), and find and replace with text or regex. Renaming changes only what the viewer shows.
- Tree summary takes branch lengths of rooted trees from node heights, so BEAST summaries are ultrametric, and leaves height values off tips that are always at height 0.

### Bug Fixes

- Rename sequence IDs with an input file uses the selected CSV or TSV file instead of failing.
- Fix the run button staying disabled after filling required fields.
- Fix overflow in settings and navigation on narrow screens.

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
