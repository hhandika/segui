import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_load.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

/// The open tree at a path and index. Its rows are laid out as they are
/// shown and released when the viewer closes.
final treeDataProvider =
    FutureProvider.autoDispose.family<TreeViewData, ({String path, int index})>(
  (ref, args) async {
    bool isDisposed = false;
    TreeViewData? data;
    ref.onDispose(() {
      isDisposed = true;
      data?.dispose();
    });
    // Rust counts bytes as it reads; the viewer polls the count.
    final ValueNotifier<TreeLoadStatus?> status =
        ref.watch(treeLoadStatusProvider(args));
    final TreeLoadProgress progress = TreeLoadProgress();
    final Timer poll = Timer.periodic(treeLoadPollInterval, (_) {
      if (!isDisposed) status.value = progress.status();
    });
    ref.onDispose(poll.cancel);
    final TreeViewData loaded;
    try {
      loaded = await loadTreeView(args.path, args.index, progress: progress);
    } finally {
      poll.cancel();
      progress.dispose();
    }
    if (isDisposed) {
      loaded.dispose();
    } else {
      data = loaded;
    }
    return loaded;
  },
);

/// How often the viewer checks how far a tree has been read.
const Duration treeLoadPollInterval = Duration(milliseconds: 250);

/// How far the tree at a path and index has been read, null until the
/// first check. Kept alive by [treeDataProvider] while it loads.
final treeLoadStatusProvider = Provider.autoDispose
    .family<ValueNotifier<TreeLoadStatus?>, ({String path, int index})>(
  (ref, args) {
    final ValueNotifier<TreeLoadStatus?> status = ValueNotifier(null);
    ref.onDispose(status.dispose);
    return status;
  },
);

/// Trees in the file at a path, counted without building them.
final treeCountProvider = FutureProvider.autoDispose.family<int, String>(
  (ref, path) => countTreeFile(path: path),
);

/// Color of node bars: a theme color, or the branch color of the layer
/// coloring the branches.
enum TreeBarColor { primary, secondary, tertiary, error, branch }

/// Where the scale bar shows its length.
enum TreeScaleBarLabel {
  /// After the bar.
  right,

  /// Centered above the bar.
  above,

  /// Centered below the bar.
  below,
}

/// How the tree is drawn.
enum TreeViewShape {
  /// Root on the left, tips in rows on the right.
  rectangular,

  /// Root at the top, tips along the bottom.
  vertical,

  /// Root at the bottom, tips along the top.
  verticalUp,

  /// Straight diagonal branches.
  slanted,

  /// Smooth curved branches.
  curved,

  /// Root in the middle, tips around a circle or fan.
  circular,

  /// Equal-angle layout without a root direction.
  unrooted;

  /// Whether the shape draws the whole tree at once instead of in rows.
  bool get isWhole => this == circular || this == unrooted;

  /// Whether depth runs up or down the view instead of across it.
  bool get isVertical => this == vertical || this == verticalUp;
}

/// Where the scale bar sits across the view.
enum TreeScaleBarAlign { left, center, right }

/// How density trees color their lines: by topology, or as a heatmap of
/// how many trees pass.
enum TreeDensityColor { topology, heatmap }

/// Shape of node support symbols: filled for strong support, open for weak.
enum TreeNodeShape { circle, square, diamond, triangle }

/// Corner of the tree panel holding the legend.
enum TreeLegendCorner { bottomLeft, bottomRight, topLeft, topRight }

/// What the legend sits on: a filled card, an outline, or nothing.
enum TreeLegendBackground { card, outline, none }

/// Size of legend text and symbols: a preset, or the text size the user
/// sets.
enum TreeLegendSize { small, medium, large, custom }

/// Text size of the small legend in the viewer, in logical pixels; others
/// scale from it.
const double treeLegendBaseFont = 12;

/// Range of a custom legend text size, in logical pixels.
const double treeLegendFontMin = 8;
const double treeLegendFontMax = 32;

/// Rows the legend can show.
enum TreeLegendItem { symbols, colors, bars, collapse, compare }

/// Legend rows stacked, or side by side on one line.
enum TreeLegendLayout { stacked, row }

/// Where legend rows put their names: before or after their keys, or
/// nowhere.
enum TreeLegendNames { first, last, none }

/// Title above the legend: none, the file name, or the user's own text.
enum TreeLegendTitle { none, fileName, custom }

/// Size of legend text, symbols, and bars of [style] relative to the small
/// legend.
double treeLegendScale(TreeViewStyle style) => switch (style.legendSize) {
      TreeLegendSize.small => 1,
      TreeLegendSize.medium => 1.25,
      TreeLegendSize.large => 1.5,
      TreeLegendSize.custom => style.legendFontSize / treeLegendBaseFont,
    };

/// Whole numbers without decimals, others with up to four.
String treeLegendValue(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value
      .toStringAsFixed(4)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// Row heights, in pixels, the tree viewer allows.
const double treeRowHeightMin = 12;

/// Shortest rows fitting gets, so long trees fit the panel as an outline.
const double treeRowHeightFloor = 1;
const double treeRowHeightMax = 60;

/// Pixels added or removed per taller or shorter step.
const double treeRowHeightStep = 4;

/// Most decimals the viewer offers for values and axis labels.
const int treeDecimalsMax = 6;

/// Tip name font sizes the viewer offers.
const double treeTipFontMin = 8;
const double treeTipFontMax = 24;

/// How the tree viewer draws a tree. It carries over when the viewer opens
/// another tree or file.
class TreeViewStyle {
  const TreeViewStyle({
    this.rowHeight = SeguiTreeLayout.row,
    this.branchWidth = SeguiTreeLayout.branch,
    this.barColor = TreeBarColor.primary,
    this.barOpacity = 0.28,
    this.barThickness = 0.2,
    this.showTopRuler = false,
    bool? showBottomRuler,
    this.showGrid = false,
    bool? showScaleBar,
    this.isDated = false,
    this.scaleBarEnds = false,
    this.scaleBarLabel = TreeScaleBarLabel.below,
    this.scaleBarLength,
    this.scaleBarTop = false,
    this.scaleBarAlign = TreeScaleBarAlign.center,
    this.axisUnit = '',
    this.densityColor = TreeDensityColor.topology,
    this.densityOpacity = 1,
    this.densitySummary = true,
    this.densitySlanted = true,
    this.densityAxis = true,
    this.shape = TreeViewShape.rectangular,
    this.openAngle = 360,
    this.overview = TreeOverviewKind.profile,
    this.ladder = TreeLadder.fileOrder,
    this.showSelection = true,
    this.labelDecimals,
    this.axisDecimals,
    this.tipFontSize,
    this.boldTips = false,
    this.alignTips = false,
    this.tipSpaces = false,
    this.italicRule = TreeItalicRule.off,
    this.italicWords = 2,
    this.italicPattern = '',
    this.tipFind = '',
    this.tipReplace = '',
    this.tipRegex = false,
    this.tipAllMatches = true,
    this.supportPreset,
    this.supportWeak = 50,
    this.supportStrong = 70,
    this.supportPart,
    this.supportNames = const [],
    this.nodeShape = TreeNodeShape.circle,
    this.showLegend = false,
    this.legendCorner = TreeLegendCorner.bottomLeft,
    this.legendBackground = TreeLegendBackground.card,
    this.legendSize = TreeLegendSize.small,
    this.legendFontSize = treeLegendBaseFont,
    this.legendBold = false,
    this.legendItalic = false,
    this.legendItems = const {...TreeLegendItem.values},
    this.legendLayout = TreeLegendLayout.stacked,
    this.legendNames = TreeLegendNames.first,
    this.legendTitle = TreeLegendTitle.none,
    this.legendTitleText = '',
    this.supportSource,
    this.showSettings = true,
    this.showTipNames = true,
    this.showBranchLabels = true,
    this.background,
  })  : _showBottomRuler = showBottomRuler,
        _showScaleBar = showScaleBar;

  /// Background of the tree as `0xAARRGGBB`, also used by exported
  /// figures; null follows the app theme.
  final int? background;

  /// Height of one tip row.
  final double rowHeight;
  final double branchWidth;
  final TreeBarColor barColor;

  /// Opacity of node bars, from 0.1 to 1.
  final double barOpacity;

  /// Node bar height as a share of the row, from 0.2 to 1.
  final double barThickness;

  /// Whether the tree is drawn on node ages, which picks the axis until
  /// the user does. Set for the open tree with [forDated].
  final bool isDated;

  // Null until the user shows or hides them.
  final bool? _showBottomRuler;
  final bool? _showScaleBar;

  /// Axis parts, each shown or hidden: rulers above and below the tree,
  /// faint lines through the tree at each step, and a scale bar. Dated
  /// trees start with the bottom ruler, others and shapes without rulers
  /// with the scale bar.
  final bool showTopRuler;
  bool get showBottomRuler => _showBottomRuler ?? _startsWithRuler;
  final bool showGrid;
  bool get showScaleBar => _showScaleBar ?? !_startsWithRuler;

  bool get _startsWithRuler => isDated && !shape.isWhole;

  /// This style for a tree that is, or is not, drawn on node ages.
  TreeViewStyle forDated(bool isDated) =>
      isDated == this.isDated ? this : copyWith(isDated: isDated);

  /// Draws end marks on the scale bar.
  final bool scaleBarEnds;
  final TreeScaleBarLabel scaleBarLabel;

  /// Scale bar length in tree units; null picks a round one.
  final double? scaleBarLength;

  /// Scale bar at the top of the view instead of the bottom.
  final bool scaleBarTop;
  final TreeScaleBarAlign scaleBarAlign;

  /// Unit after the scale bar length and at the end of the rulers, such
  /// as `subs/site`; empty for none.
  final String axisUnit;

  /// How density trees color their lines.
  final TreeDensityColor densityColor;

  /// Opacity of density tree lines, times the opacity that suits the
  /// number of trees.
  final double densityOpacity;

  /// Whether density trees draw the summary tree on top.
  final bool densitySummary;

  /// Whether density trees join nodes straight, as DensiTree does, rather
  /// than with elbows.
  final bool densitySlanted;

  /// Whether density trees show the axis below.
  final bool densityAxis;
  final TreeViewShape shape;

  /// How far a circular tree goes around, in degrees: 360 for a circle,
  /// less for a fan.
  final double openAngle;

  /// What the overview plots, when the tree has data for it.
  final TreeOverviewKind overview;

  /// Order of sister clades.
  final TreeLadder ladder;

  /// Draws the selected node highlighted. Off, it looks like any other
  /// node, for clean figures, while keys still move the selection.
  final bool showSelection;

  /// Decimals of layer values and of axis labels; null picks them.
  final int? labelDecimals;
  final int? axisDecimals;

  /// Tip name size; null uses the theme size.
  final double? tipFontSize;
  final bool boldTips;

  /// Lines up tip names after the farthest tip, with dotted leaders.
  final bool alignTips;

  /// Shows underscores in tip names as spaces.
  final bool tipSpaces;

  /// Which part of tip names is italic: [italicWords] words for
  /// [TreeItalicRule.firstWords], [italicPattern] for a regex.
  final TreeItalicRule italicRule;
  final int italicWords;
  final String italicPattern;

  /// Find and replace in shown tip names, as text or a regex that replaces
  /// every match or only the first. The tree keeps its names.
  final String tipFind;
  final String tipReplace;
  final bool tipRegex;
  final bool tipAllMatches;

  /// Cutoffs for node support symbols; null draws none. Custom cutoffs use
  /// [supportWeak] and [supportStrong], on the tree's own scale.
  final TreeSupportPreset? supportPreset;
  final double supportWeak;
  final double supportStrong;

  /// Value of labels such as IQ-TREE `82.1/99` that custom cutoffs read;
  /// null reads the first.
  final int? supportPart;

  /// Names for the values in support labels, in order; empty names keep
  /// the guessed ones, such as `SH-aLRT` and `UFboot`.
  final List<String> supportNames;
  final TreeNodeShape nodeShape;

  /// Shows a key to node symbols, branch colors, and node bars.
  final bool showLegend;
  final TreeLegendCorner legendCorner;
  final TreeLegendBackground legendBackground;
  final TreeLegendSize legendSize;

  /// Text size of a [TreeLegendSize.custom] legend, in logical pixels.
  final double legendFontSize;

  /// Legend names and values in bold, and in italic.
  final bool legendBold;
  final bool legendItalic;

  /// Rows the legend shows when the tree has them.
  final Set<TreeLegendItem> legendItems;
  final TreeLegendLayout legendLayout;
  final TreeLegendNames legendNames;
  final TreeLegendTitle legendTitle;

  /// Title for [TreeLegendTitle.custom].
  final String legendTitleText;

  /// Where support is read from, as in [TreeSource.supportSources]: node
  /// labels or a value key such as IQ-TREE `label`. Null picks it.
  final String? supportSource;

  /// Shows the display settings, layers, and overview above the tree.
  /// Hiding them leaves more room for the tree.
  final bool showSettings;

  /// Draws tip names; without them the branches use the full width.
  final bool showTipNames;

  /// Draws layer values on branches and beside tips.
  final bool showBranchLabels;

  /// Rename and italic settings for the tree in Rust.
  TreeTipFormat get tipFormat => TreeTipFormat(
        find: tipFind,
        replace: tipReplace,
        isRegex: tipRegex,
        isAll: tipAllMatches,
        spaces: tipSpaces,
        italic: italicRule,
        italicWords: italicWords,
        italicPattern: italicPattern,
      );

  TreeViewStyle copyWith({
    double? rowHeight,
    double? branchWidth,
    TreeBarColor? barColor,
    double? barOpacity,
    double? barThickness,
    bool? showTopRuler,
    bool? showBottomRuler,
    bool? showGrid,
    bool? showScaleBar,
    bool? isDated,
    bool? scaleBarEnds,
    TreeScaleBarLabel? scaleBarLabel,
    double? Function()? scaleBarLength,
    bool? scaleBarTop,
    TreeScaleBarAlign? scaleBarAlign,
    String? axisUnit,
    TreeDensityColor? densityColor,
    double? densityOpacity,
    bool? densitySummary,
    bool? densitySlanted,
    bool? densityAxis,
    TreeViewShape? shape,
    double? openAngle,
    TreeOverviewKind? overview,
    TreeLadder? ladder,
    bool? showSelection,
    int? Function()? labelDecimals,
    int? Function()? background,
    int? Function()? axisDecimals,
    double? Function()? tipFontSize,
    bool? boldTips,
    bool? alignTips,
    bool? tipSpaces,
    TreeItalicRule? italicRule,
    int? italicWords,
    String? italicPattern,
    String? tipFind,
    String? tipReplace,
    bool? tipRegex,
    bool? tipAllMatches,
    TreeSupportPreset? Function()? supportPreset,
    double? supportWeak,
    double? supportStrong,
    int? Function()? supportPart,
    List<String>? supportNames,
    TreeNodeShape? nodeShape,
    bool? showLegend,
    TreeLegendCorner? legendCorner,
    TreeLegendBackground? legendBackground,
    TreeLegendSize? legendSize,
    double? legendFontSize,
    bool? legendBold,
    bool? legendItalic,
    Set<TreeLegendItem>? legendItems,
    TreeLegendLayout? legendLayout,
    TreeLegendNames? legendNames,
    TreeLegendTitle? legendTitle,
    String? legendTitleText,
    String? Function()? supportSource,
    bool? showSettings,
    bool? showTipNames,
    bool? showBranchLabels,
  }) {
    return TreeViewStyle(
      rowHeight: (rowHeight ?? this.rowHeight)
          .clamp(treeRowHeightFloor, treeRowHeightMax)
          .toDouble(),
      branchWidth: branchWidth ?? this.branchWidth,
      barColor: barColor ?? this.barColor,
      barOpacity: barOpacity ?? this.barOpacity,
      barThickness: barThickness ?? this.barThickness,
      showTopRuler: showTopRuler ?? this.showTopRuler,
      showBottomRuler: showBottomRuler ?? _showBottomRuler,
      showGrid: showGrid ?? this.showGrid,
      showScaleBar: showScaleBar ?? _showScaleBar,
      isDated: isDated ?? this.isDated,
      scaleBarEnds: scaleBarEnds ?? this.scaleBarEnds,
      scaleBarLabel: scaleBarLabel ?? this.scaleBarLabel,
      scaleBarLength:
          scaleBarLength == null ? this.scaleBarLength : scaleBarLength(),
      scaleBarTop: scaleBarTop ?? this.scaleBarTop,
      scaleBarAlign: scaleBarAlign ?? this.scaleBarAlign,
      axisUnit: axisUnit ?? this.axisUnit,
      densityColor: densityColor ?? this.densityColor,
      densityOpacity:
          (densityOpacity ?? this.densityOpacity).clamp(0.1, 4).toDouble(),
      densitySummary: densitySummary ?? this.densitySummary,
      densitySlanted: densitySlanted ?? this.densitySlanted,
      densityAxis: densityAxis ?? this.densityAxis,
      shape: shape ?? this.shape,
      openAngle: (openAngle ?? this.openAngle).clamp(30, 360).toDouble(),
      overview: overview ?? this.overview,
      ladder: ladder ?? this.ladder,
      showSelection: showSelection ?? this.showSelection,
      labelDecimals:
          labelDecimals == null ? this.labelDecimals : labelDecimals(),
      background: background == null ? this.background : background(),
      axisDecimals: axisDecimals == null ? this.axisDecimals : axisDecimals(),
      tipFontSize: tipFontSize == null
          ? this.tipFontSize
          : tipFontSize()?.clamp(treeTipFontMin, treeTipFontMax).toDouble(),
      boldTips: boldTips ?? this.boldTips,
      alignTips: alignTips ?? this.alignTips,
      tipSpaces: tipSpaces ?? this.tipSpaces,
      italicRule: italicRule ?? this.italicRule,
      italicWords: math.max(1, italicWords ?? this.italicWords),
      italicPattern: italicPattern ?? this.italicPattern,
      tipFind: tipFind ?? this.tipFind,
      tipReplace: tipReplace ?? this.tipReplace,
      tipRegex: tipRegex ?? this.tipRegex,
      tipAllMatches: tipAllMatches ?? this.tipAllMatches,
      supportPreset:
          supportPreset == null ? this.supportPreset : supportPreset(),
      supportWeak: supportWeak ?? this.supportWeak,
      supportStrong: supportStrong ?? this.supportStrong,
      supportPart: supportPart == null ? this.supportPart : supportPart(),
      supportNames: supportNames ?? this.supportNames,
      nodeShape: nodeShape ?? this.nodeShape,
      showLegend: showLegend ?? this.showLegend,
      legendCorner: legendCorner ?? this.legendCorner,
      legendBackground: legendBackground ?? this.legendBackground,
      legendSize: legendSize ?? this.legendSize,
      legendFontSize: (legendFontSize ?? this.legendFontSize)
          .clamp(treeLegendFontMin, treeLegendFontMax)
          .toDouble(),
      legendBold: legendBold ?? this.legendBold,
      legendItalic: legendItalic ?? this.legendItalic,
      legendItems: legendItems ?? this.legendItems,
      legendLayout: legendLayout ?? this.legendLayout,
      legendNames: legendNames ?? this.legendNames,
      legendTitle: legendTitle ?? this.legendTitle,
      legendTitleText: legendTitleText ?? this.legendTitleText,
      supportSource:
          supportSource == null ? this.supportSource : supportSource(),
      showSettings: showSettings ?? this.showSettings,
      showTipNames: showTipNames ?? this.showTipNames,
      showBranchLabels: showBranchLabels ?? this.showBranchLabels,
    );
  }
}

// Characters that mark text as a regex. A dot alone does not, so text such
// as `sp.` is found as written.
final RegExp _regexCharacters = RegExp(r'[\\^$|?*+()\[\]{}]');

/// [style] renaming tips by [find] and [replace], every match. [find] is
/// a regex when it uses regex characters other than a dot and [isValid]
/// accepts it as one,
/// so `(\w+)_(\w+)` with `$2 $1` swaps words; other text, such as `-` or
/// an unfinished pattern, is found as written. An empty [find] renames
/// nothing.
TreeViewStyle withTipRename(
  TreeViewStyle style,
  String find,
  String replace, {
  required bool Function(TreeTipFormat format) isValid,
}) {
  final TreeViewStyle text = style.copyWith(
    tipFind: find,
    tipReplace: replace,
    tipRegex: false,
    tipAllMatches: true,
  );
  if (!_regexCharacters.hasMatch(find)) return text;
  final TreeViewStyle regex = text.copyWith(tipRegex: true);
  return isValid(regex.copyWith(italicRule: TreeItalicRule.off).tipFormat)
      ? regex
      : text;
}

/// Holds the [TreeViewStyle] of the tree viewer.
class TreeViewStyleNotifier extends Notifier<TreeViewStyle> {
  @override
  TreeViewStyle build() => const TreeViewStyle();

  void update(TreeViewStyle style) => state = style;

  /// Sets the row height, kept within the allowed range.
  void setRowHeight(double height) => state = state.copyWith(rowHeight: height);

  /// Rows one step taller, or shorter with a negative [steps].
  void stepRowHeight(int steps) =>
      setRowHeight(state.rowHeight + steps * treeRowHeightStep);

  /// Shows or hides the display settings above the tree.
  void toggleSettings() =>
      state = state.copyWith(showSettings: !state.showSettings);
}

final treeViewStyleProvider =
    NotifierProvider<TreeViewStyleNotifier, TreeViewStyle>(
  TreeViewStyleNotifier.new,
);

/// Applies the view settings that changed from [previous] to [next] to
/// [tree]. Returns why support could not be read, if it could not.
String? applyTreeStyle(
  TreeViewController tree,
  TreeViewStyle? previous,
  TreeViewStyle next,
) {
  String? error;
  if (previous?.labelDecimals != next.labelDecimals) {
    tree.setLabelDecimals(next.labelDecimals);
  }
  if (previous?.ladder != next.ladder) tree.setLadder(next.ladder);
  if (previous?.tipFormat != next.tipFormat) {
    tree.setTipFormat(next.tipFormat);
  }
  if (!listEquals(previous?.supportNames, next.supportNames)) {
    tree.setSupportNames(next.supportNames);
  }
  if (previous?.supportSource != next.supportSource) {
    error = tree.setSupportSource(next.supportSource ?? 'auto');
  }
  if (previous?.supportPreset != next.supportPreset ||
      previous?.supportWeak != next.supportWeak ||
      previous?.supportStrong != next.supportStrong ||
      previous?.supportPart != next.supportPart ||
      !listEquals(previous?.supportNames, next.supportNames)) {
    tree.setSupportSymbols(
      next.supportPreset,
      weak: next.supportWeak,
      strong: next.supportStrong,
      part: next.supportPart,
    );
  }
  return error;
}
