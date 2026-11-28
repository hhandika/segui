import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/viewers/tree.dart';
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
    final TreeViewData loaded = await loadTreeView(args.path, args.index);
    if (isDisposed) {
      loaded.dispose();
    } else {
      data = loaded;
    }
    return loaded;
  },
);

/// Trees in the file at a path, counted without building them.
final treeCountProvider = FutureProvider.autoDispose.family<int, String>(
  (ref, path) => countTreeFile(path: path),
);

/// Color of node bars: a theme color, or the branch color of the layer
/// coloring the branches.
enum TreeBarColor { primary, secondary, tertiary, error, branch }

/// How the length axis is drawn.
enum TreeAxisStyle {
  /// Rulers above and below the tree.
  ticks,

  /// Rulers plus faint lines through the tree at each tick.
  grid,

  /// One short bar of a round length at the bottom left, without rulers.
  scaleBar,
}

/// Row heights, in pixels, the tree viewer allows.
const double treeRowHeightMin = 12;
const double treeRowHeightMax = 60;

/// Pixels added or removed per taller or shorter step.
const double treeRowHeightStep = 4;

/// Most decimals the viewer offers for values and axis labels.
const int treeDecimalsMax = 6;

/// How the tree viewer draws a tree. It carries over when the viewer opens
/// another tree or file.
class TreeViewStyle {
  const TreeViewStyle({
    this.rowHeight = SeguiTreeLayout.row,
    this.branchWidth = SeguiTreeLayout.branch,
    this.barColor = TreeBarColor.primary,
    this.barOpacity = 0.28,
    this.barThickness = 0.6,
    this.axisStyle = TreeAxisStyle.ticks,
    this.labelDecimals,
    this.axisDecimals,
  });

  /// Height of one tip row.
  final double rowHeight;
  final double branchWidth;
  final TreeBarColor barColor;

  /// Opacity of node bars, from 0.1 to 1.
  final double barOpacity;

  /// Node bar height as a share of the row, from 0.2 to 1.
  final double barThickness;
  final TreeAxisStyle axisStyle;

  /// Decimals of layer values and of axis labels; null picks them.
  final int? labelDecimals;
  final int? axisDecimals;

  TreeViewStyle copyWith({
    double? rowHeight,
    double? branchWidth,
    TreeBarColor? barColor,
    double? barOpacity,
    double? barThickness,
    TreeAxisStyle? axisStyle,
    int? Function()? labelDecimals,
    int? Function()? axisDecimals,
  }) {
    return TreeViewStyle(
      rowHeight: (rowHeight ?? this.rowHeight)
          .clamp(treeRowHeightMin, treeRowHeightMax)
          .toDouble(),
      branchWidth: branchWidth ?? this.branchWidth,
      barColor: barColor ?? this.barColor,
      barOpacity: barOpacity ?? this.barOpacity,
      barThickness: barThickness ?? this.barThickness,
      axisStyle: axisStyle ?? this.axisStyle,
      labelDecimals:
          labelDecimals == null ? this.labelDecimals : labelDecimals(),
      axisDecimals: axisDecimals == null ? this.axisDecimals : axisDecimals(),
    );
  }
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
}

final treeViewStyleProvider =
    NotifierProvider<TreeViewStyleNotifier, TreeViewStyle>(
  TreeViewStyleNotifier.new,
);
