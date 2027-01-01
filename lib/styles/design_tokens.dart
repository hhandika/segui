/// Canonical visual values for SEGUI.
///
/// Keep values on the curated even-number scale shared with NAHPU. Ratios,
/// animation durations, responsive calculations, and window size class
/// breakpoints (see `decoration.dart`) are not design tokens.
abstract final class SeguiSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 12;
  static const double xl = 16;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double display = 48;
  static const double displayLarge = 64;
}

/// Space between neighboring panels on a page, such as a header and the
/// view below it.
abstract final class SeguiPanelGap {
  static const double regular = SeguiSpacing.xs;

  /// On phones.
  static const double compact = SeguiSpacing.xxs;
}

abstract final class SeguiRadius {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;

  /// Fully rounded ends, such as pills and search bars.
  static const double full = 999;
}

abstract final class SeguiStroke {
  static const double none = 0;
  static const double thin = 1;
  static const double regular = 2;
  static const double thick = 4;
}

abstract final class SeguiElevation {
  static const double none = 0;
  static const double low = 2;
  static const double medium = 4;
  static const double high = 8;
  static const double overlay = 12;
}

abstract final class SeguiControlSize {
  static const double indicator = 8;

  /// Width over height of a shortcut tile on the phone More tab.
  static const double moreTileAspect = 1.7;
  static const double iconSmall = 16;
  static const double iconMedium = 20;
  static const double icon = 24;
  static const double badge = 28;
  static const double iconLarge = 32;
  static const double avatar = 36;

  /// Round color choices, such as clade mark colors.
  static const double swatch = 36;
  static const double control = 40;

  /// Width a chip adds around its label, and around an icon beside it.
  static const double chipInset = 34;
  static const double chipIcon = 24;

  /// Height of the divider between viewer toolbar groups, the same in
  /// every toolbar whatever the groups hold.
  static const double toolbarDivider = 24;
  static const double touchTarget = 48;

  /// Height of silhouettes in search results and mark settings.
  static const double silhouettePreview = 72;

  /// Side of a silhouette in the list of matched names.
  static const double matchThumbnail = 40;

  /// Width and height of a navigation rail item's indicator.
  static const double railIndicatorWidth = 56;
  static const double railIndicatorHeight = 32;

  /// Height of a navigation drawer row.
  static const double drawerTile = 56;

  /// Height of the primary run button on tool pages.
  static const double primaryAction = 52;
  static const double prominent = 64;
  static const double illustrationSmall = 72;
  static const double illustration = 80;
  static const double illustrationLarge = 96;

  /// Height of the feature diagram preview on quick start guide cards.
  static const double diagramPreview = 140;

  /// Width of the gull scene preview on a compact theme choice.
  static const double themePreview = 120;

  /// Height of the mascot art on the about sheet.
  static const double aboutArt = 128;

  /// Height of the line that shows a metric's spread in a tree report.
  static const double rangeStripHeight = 28;

  /// Tallest tool search suggestions view on larger screens.
  static const double searchViewMax = 520;

  /// Tallest scrolling list inside a form card, such as batch samples.
  static const double formListMax = 320;

  /// Tallest list of viewer trees in the compare sheet, about four rows.
  static const double compareListMax = 224;

  /// Width of the tree number beside a picked file in the compare sheet.
  static const double compareNumber = 232;

  /// Lane beside scrolling content that holds its scrollbar, as wide as
  /// a hovered Material scrollbar, so the thumb never covers content.
  static const double scrollbarGutter = SeguiSpacing.lg;

  /// Grab area on a side panel's edge that resizes the panel.
  static const double resizeHandle = SeguiSpacing.md;
}

/// Spacing inside tool forms. Fields in a [FormCard] sit [fieldGap] apart,
/// while a helper text sits [helperGap] below the field it explains, so each
/// helper reads as part of its field rather than of the next one.
abstract final class SeguiFormLayout {
  static const double fieldGap = SeguiSpacing.xl;
  static const double helperGap = SeguiSpacing.xs;
  static const double cardPadding = SeguiSpacing.xl;
  static const double cardRadius = SeguiRadius.lg;
  static const double fieldRadius = SeguiRadius.md;
  static const double sectionTitleTop = SeguiSpacing.xxl;
  static const double sectionTitleBottom = SeguiSpacing.md;
}

/// Gap between a scrolling page and the window edge.
abstract final class SeguiPageMargin {
  static const double compact = SeguiSpacing.lg;
  static const double regular = SeguiSpacing.xxl;
}

abstract final class SeguiContentWidth {
  /// Side panels and pickers beside a page.
  static const double panel = 320;

  /// Thumbnails in the figure tray and saved figures.
  static const double figureThumbnail = 120;

  /// Silhouettes in the PhyloPic results; three share a row on phones.
  static const double silhouetteTile = 104;
  static const double card = 380;

  /// Confirmations and other short dialogs.
  static const double dialog = 480;
  static const double form = 600;
  static const double reading = 800;
  static const double wide = 900;

  /// Quick start pages with multi-column guide grids.
  static const double guide = 1100;

  /// Genetic code picker in the alignment viewer.
  static const double geneticCodePicker = 240;

  /// Zoom slider in the alignment viewer toolbar.
  static const double zoomSlider = 120;

  /// Statistic tiles, such as the file count on the data usage page.
  static const double statTile = 200;

  /// Narrowest a statistic tile gets on phones, where tiles share a row.
  static const double statTileMin = 150;

  /// Narrowest workbench file summary tile before input and output stack.
  static const double summaryTile = 140;

  /// Narrowest theme choice card before the choices stack as rows.
  static const double themeChoice = 200;

  /// App bar tool search field.
  static const double searchBar = 280;

  /// Narrowest tool search suggestions view on larger screens.
  static const double searchViewMin = 360;

  /// Narrowest list of database records shown as a table.
  static const double recordTable = 480;

  /// Narrowest table of database records with room for titles.
  static const double recordTableTitles = 760;

  /// Widest label of a search option chip before it is cut.
  static const double optionChipLabel = 200;

  /// Side panel that searches the sequence databases.
  static const double databasePanel = 520;
}

/// Sizes in the alignment viewer.
abstract final class SeguiSheetLayout {
  /// Share of the screen height a bottom sheet with a long, filterable
  /// list takes.
  static const double listHeight = 0.8;
}

abstract final class SeguiAlignmentLayout {
  /// Narrowest and widest residue cell, and the starting width.
  static const double cellMin = 2;
  static const double cellMax = 24;
  static const double cellDefault = 14;

  /// Zoom step for the zoom buttons and Ctrl (or Cmd) + scroll.
  static const double cellStep = 2;

  /// Narrowest cell that still shows residue letters.
  static const double letterMin = 10;

  /// Narrowest cell drawn with a gap between neighbors.
  static const double cellGapMin = 6;

  /// Rows stay tall enough for taxon names when cells are narrow.
  static const double rowMin = 14;

  /// Room below the last sequence, so it clears the panel border.
  static const double gridBottomPadding = SeguiSpacing.sm;

  static const double ruler = 24;

  /// Shortest the grid panel gets; shorter windows scroll the viewer.
  static const double gridMin = 320;

  static const double overview = 48;

  /// Shorter overview on phones, which keeps the grid tall.
  static const double overviewCompact = 28;

  /// Band marking the sites to trim along the top of the overview.
  static const double trimBand = 6;

  /// Narrowest trim panel that shows every option as a chip.
  static const double trimChipsFull = 1100;

  /// Share of the screen height the window list sheet fills on phones.
  static const double windowSheetHeight = 0.7;
  static const double nameColumn = 160;
  static const double nameColumnCompact = 96;

  /// Range the name panel can be dragged to.
  static const double nameColumnMin = 64;
  static const double nameColumnMax = 400;

  /// Grab area of the divider between the names and the grid.
  static const double nameDivider = 8;
  static const double windowSidebar = 200;

  /// Width of the MAF block list and the height of each of its rows.
  static const double mafBlockList = 240;
  static const double mafBlockTile = 84;

  /// Tallest the MAF notes under the grid grow before they scroll.
  static const double mafNotesMax = 96;

  /// List of files to switch between, beside the viewer.
  static const double fileList = 240;

  /// Narrowest toolbar with every group on one line. Narrower ones use the
  /// compact groups.
  static const double toolbarFull = 1900;

  /// The same for the MAF viewer, which has fewer groups.
  static const double mafToolbarFull = 1250;

  /// Widest genetic code name in the compact groups.
  static const double codeLabel = 96;

  /// Widest the go-to-site field grows to fit its label and hint.
  static const double siteFieldMax = 200;

  /// Height of one legend entry, its label's line, which the divider
  /// before the overview key matches.
  static const double legendRow = 16;

  /// Width of the color scale in the missing-data legend.
  static const double legendScale = 96;
}

abstract final class SeguiTreeLayout {
  /// Height of one tip row.
  static const double row = 20;

  /// Room left of the root and after the longest branch.
  static const double inset = 12;

  /// Width of the tree style panel and its slider labels.
  static const double stylePanel = 320;
  static const double styleLabel = 72;
  static const double styleLengthField = 96;

  /// Narrowest toolbar with every group on one line, selected-branch
  /// actions included. Narrower ones use the compact groups.
  static const double toolbarFull = 1850;

  /// Widest value name in the compact groups.
  static const double layerLabel = 120;

  /// Width of the selected node's name in the toolbar.
  static const double selectionLabel = 160;

  /// Width of a topology's share bar in the density legend.
  static const double densityShareBar = 40;

  /// Width of the burn-in slider in the density toolbar.
  static const double densitySlider = 160;

  /// Shortest row that still shows tip names in density trees.
  static const double densityNameMin = 8;

  /// Width of the tree size panel on larger screens.
  static const double sizePanel = 380;

  /// How far a tap may land from a node in whole-tree shapes.
  static const double shapeTapRadius = 24;

  /// Height of the labels under an overview plot.
  static const double overviewLabels = 16;

  /// Largest share of the view the tip names take; longer names are cut.
  static const double nameShareMax = 0.5;

  /// Largest share of a circular or unrooted view kept for silhouettes.
  static const double shapeMarkShareMax = 0.12;

  /// Least share of the view the branches keep beside large silhouettes.
  static const double treeShareMin = 0.2;
  static const double ruler = 24;

  /// Height of one geologic timescale band row.
  static const double timescaleRow = 18;
  static const double overview = 56;

  /// Space between the tree and the rounded outline of its panel.
  static const double panelInset = SeguiSpacing.sm;

  /// Phones keep room for the axis value and zero.
  static const double overviewCompact = 40;
  static const double sidebar = 200;

  /// Share of the screen height the tree list sheet fills on phones.
  static const double sheetHeight = 0.7;

  /// Shortest the tree panel gets; shorter windows scroll the viewer.
  static const double canvasMin = 320;

  /// Narrowest and widest the find field gets on larger screens.
  static const double findFieldMin = 240;
  static const double findFieldMax = 420;

  /// Room right of the names for lines between conflicting clades.
  static const double arcRoom = 48;

  /// Width of the gutter of lines between two trees side by side.
  static const double tangleGutter = 96;

  /// How far a click or a touch may land from a line between two trees.
  static const double lineReach = 6;
  static const double lineReachTouch = 12;

  /// Opacity of the halo of a selected line, and the width it adds.
  static const double lineHalo = 0.3;
  static const double lineHaloWidth = 8;

  /// Narrowest compare panel with its tools and line settings in one row.
  static const double compareFull = 2050;

  /// Branch line widths, plain and at the cursor.
  static const double branch = 1.2;
  static const double branchSelected = 2.5;

  /// Width the selected branch adds to the styled branch width.
  static const double branchSelectedExtra = branchSelected - branch;

  /// Width of node support symbols on the tree and in the legend.
  static const double nodeSymbol = 8;

  /// Width of clade label bars, the space before each bar column, and the
  /// share of a row a bar stops short of at each end.
  static const double cladeBar = 3;
  static const double cladeBarGap = SeguiSpacing.sm;
  static const double cladeBarInset = 0.1;

  /// Width highlighted clade branches add to the styled branch width.
  static const double branchMarkedExtra = 1.5;

  /// Opacity of the shaded box behind a highlighted clade.
  static const double cladeBoxOpacity = 0.18;

  /// Room a clade box leaves around its node and tips, in rows.

  static const double cladeBoxPad = 0.35;

  /// Widest the tree legend grows.
  static const double legendMax = 280;
}

abstract final class SeguiChartLayout {
  /// Height of a chart in the read report.
  static const double height = 360;

  /// Space for the tick labels left of and below the plot area.
  static const double leftAxis = 44;
  static const double bottomAxis = 32;

  /// Space right of the plot area, so the last tick label is not cut off.
  static const double rightInset = 24;

  /// Space right of a compact icon button above a chart, so its icon lines
  /// up with the plot's right edge. The button pads its icon by 8.
  static const double actionInset = rightInset - 8;

  /// Space between neighboring category labels on a bar chart's axis.
  static const double labelGap = 8;

  /// Space for an axis name.
  static const double axisName = 24;

  /// Narrowest a chart gets before it scrolls sideways, so ticks, labels,
  /// and bars do not overlap on small screens.
  static const double minWidth = 480;

  /// Narrowest a chart gets on phones, where zoom spreads dense points.
  static const double compactMinWidth = 300;

  /// Space between bar groups when sizing a bar chart's narrowest width.
  static const double barGroupGap = 8;

  /// Narrowest heatmap column when sizing a heatmap's narrowest width.
  static const double heatmapColumnMin = 4;

  /// Largest zoom on the horizontal axis.
  static const double maxZoom = 20;

  /// Widest tooltip text before it wraps.
  static const double tooltipWidth = 220;

  /// Width of a bar in bar charts, and in charts of one series such as
  /// histograms.
  static const double barWidth = 10;
  static const double wideBarWidth = 28;

  /// Row of a horizontal sample bar: its height, the sample name column,
  /// the bar's thickness, and the value column.
  static const double barRow = 28;
  static const double barLabel = 140;
  static const double barThickness = 14;
  static const double barValue = 64;

  /// Narrowest the sample name column and the bar track of a horizontal
  /// sample bar get on small screens.
  static const double barLabelMin = 72;
  static const double barTrackMin = 96;

  /// Narrowest the bar track gets when the name column is dragged wider.
  static const double barTrackResizedMin = 40;

  /// Tallest the menu of compared samples gets, as a share of the screen
  /// height and in pixels, before it scrolls.
  static const double compareMenuShare = 0.5;
  static const double compareMenuMax = 420;

  /// Rows of a sample heatmap: the tallest and shortest a row gets, and
  /// the shortest that still fits a sample name beside it.
  static const double heatmapRowMax = 16;
  static const double heatmapRowMin = 2;
  static const double heatmapLabelRow = 12;

  /// Faintest shade of a heatmap cell, so small values stay visible.
  static const double heatmapMinAlpha = 0.04;

  /// Dash and gap lengths of dashed lines.
  static const List<int> dash = [6, 4];
}

abstract final class SeguiTableLayout {
  /// Heights of the column header and of a row in paged tables.
  static const double heading = 48;
  static const double row = 48;

  /// Space between a cell's content and the cell edges.
  static const double cellPadding = SeguiSpacing.lg;

  /// Rows per page a paged table offers, the first being the default.
  static const List<int> pageSizes = [50, 100, 250, 500];

  /// Width of a character when sizing a column from its text, and the
  /// narrowest and widest a sized column gets.
  static const double charWidth = 8;
  static const double minColumn = 80;
  static const double maxColumn = 320;

  /// Widest a column gets when dragged, and the grab area of its resize
  /// handle, wider on touch screens.
  static const double maxResizedColumn = 640;
  static const double resizeHandle = 12;
  static const double touchResizeHandle = cellPadding * 2;

  /// Width of the light line between columns.
  static const double columnDivider = 0.5;

  /// Heatmap cells: space around each colored cell, inside the row.
  static const double heatmapInset = SeguiSpacing.xs;

  /// Width of the colormap in a heatmap table's legend.
  static const double heatmapLegendWidth = 120;

  /// Width of a value column in a distance matrix.
  static const double matrixColumn = 96;

  /// In-cell data bars: their opacity and the shortest bar as a share of
  /// the cell. Bars are as tall as the number over them.
  static const double dataBarAlpha = 0.3;
  static const double dataBarMinFraction = 0.06;

  /// Shortest a report tab gets before its controls stop staying in place
  /// and the whole tab scrolls instead.
  static const double stickyMinHeight = 560;

  /// Height of a table or list inside a tab that scrolls as a whole.
  static const double scrollingHeight = 480;
}

abstract final class SeguiColorSettingsLayout {
  /// Width of the category rail.
  static const double railWidth = 200;

  /// The option list takes this share of the space beside the rail,
  /// between its narrowest and widest size.
  static const double optionsShare = 0.4;
  static const double optionsWidth = 280;
  static const double optionsMaxWidth = 520;

  /// Narrowest preview beside the option list before the page stacks.
  static const double previewWidth = 360;

  /// Palette swatches: the fill height and the line drawn under it.
  static const double swatchHeight = 16;
  static const double swatchLine = 4;

  /// Height of a colormap gradient bar.
  static const double gradientHeight = 16;

  /// Side of a residue cell in option rows and in the preview.
  static const double residueCell = 14;
  static const double previewResidueCell = 28;

  /// Heights of the chart and heatmap in the preview.
  static const double chartHeight = 240;

  /// Line chart preview: outward tick length, marker radius, and the
  /// line drawn beside each legend name.
  static const double chartTick = 4;
  static const double chartMarker = 3;
  static const double chartLegendKey = 18;
  static const double heatmapHeight = 200;

  /// Row height of the data bar table.
  static const double tableRow = 36;
}
