/// Where marks beside the tip names and silhouettes at nodes are drawn, as
/// figures place them.
library;

import 'dart:math' as math;

import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

extension TreeSilhouetteSidePlace on TreeSilhouetteSide {
  /// Whether the silhouette sits at the marked node, not beside the names.
  bool get isAtNode => switch (this) {
        TreeSilhouetteSide.above ||
        TreeSilhouetteSide.below ||
        TreeSilhouetteSide.node =>
          true,
        TreeSilhouetteSide.before || TreeSilhouetteSide.after => false,
      };
}

extension TreeCladeMarkPlace on TreeCladeMark {
  bool get isSilhouette => style == TreeMarkStyle.silhouette;

  /// Whether the mark is a silhouette at the marked node.
  bool get isAtNode => isSilhouette && side.isAtNode;

  /// Whether the mark is a silhouette between the tips and their names.
  bool get isBeforeNames => isSilhouette && side == TreeSilhouetteSide.before;

  /// Whether the mark sits past the tip names.
  bool get isAfterNames =>
      style == TreeMarkStyle.label ||
      (isSilhouette && side == TreeSilhouetteSide.after);
}

/// One drawing of [mark], from edge [top] to [bottom] in rows and from left
/// edge [x] in pixels. A silhouette on every tip has one for each.
class TreeMarkSpot {
  const TreeMarkSpot(
    this.mark, {
    required this.top,
    required this.bottom,
    required this.x,
  });

  final TreeCladeMark mark;
  final double top;
  final double bottom;
  final double x;
}

/// Top and bottom in rows of what [mark] draws beside the names.
(double, double) treeMarkEdges(TreeCladeMark mark) => mark.isSilhouette
    ? (mark.drawTop, mark.drawBottom)
    : (mark.topY - 0.5, mark.bottomY + 0.5);

/// Whether two spans of rows overlap.
bool treeSpansOverlap((double, double) a, (double, double) b) =>
    a.$1 < b.$2 - 1e-9 && b.$1 < a.$2 - 1e-9;

// Heights are whole or half rows, so this names each.
int _rowKey(double y) => (y * 4).round();

// Positions given to one mark: the same for all its rows, or one for each
// tip when it repeats.
class _Placed {
  _Placed(this.mark, this.span, this.single) : byTip = null;

  _Placed.repeated(this.mark, this.byTip)
      : span = null,
        single = 0;

  final TreeCladeMark mark;
  final (double, double)? span;
  final double single;
  final Map<int, double>? byTip;

  // The largest position on the rows of [other], or null without any.
  double? on((double, double) other) {
    final (double, double)? own = span;
    if (own != null) return treeSpansOverlap(own, other) ? single : null;
    double? most;
    for (final TreeMarkTip tip in mark.tips) {
      if (!treeSpansOverlap((tip.y - 0.5, tip.y + 0.5), other)) continue;
      most = math.max(most ?? double.negativeInfinity, byTip![_rowKey(tip.y)]!);
    }
    return most;
  }

  // The position on the row of a tip at height [y].
  double? at(double y) {
    final (double, double)? own = span;
    if (own == null) return byTip![_rowKey(y)];
    return own.$1 < y && y < own.$2 ? single : null;
  }
}

/// Where tip names start with silhouettes between them and the tips, as
/// figures place them: past the silhouettes on their rows. Aligned names
/// keep one column, so all of them move.
class TreeNamePlaces {
  const TreeNamePlaces._(
      this.silhouettes, this._lefts, this._ends, this.column);

  factory TreeNamePlaces.of(
    List<TreeCladeMark> marks, {
    required TreeGeometry geometry,
    required TreeViewController controller,
    required TreeViewStyle viewStyle,
  }) {
    final TreeScaleMap scale = geometry.scale;
    double? column = viewStyle.alignTips && viewStyle.showTipNames
        ? scale.toPixel(controller.tipX) + SeguiSpacing.xs
        : null;
    double tipEnd(double x, double? foldHeight) =>
        scale.toPixel(x) +
        (foldHeight == null
            ? 0
            : treeFoldWidth(foldHeight, geometry.rowHeight)) +
        SeguiSpacing.xs;
    final List<TreeCladeMark> before = [
      for (final TreeCladeMark mark in marks)
        if (mark.isBeforeNames) mark,
    ]..sort((a, b) => a.column.compareTo(b.column));
    final List<TreeMarkSpot> spots = [];
    final List<_Placed> lefts = [];
    final List<_Placed> ends = [];
    double farthest = double.negativeInfinity;
    for (final TreeCladeMark mark in before) {
      final double room =
          treeSilhouetteWidth(mark, geometry.rowHeight) + SeguiSpacing.xs;
      if (mark.eachTip) {
        final double half = (mark.drawBottom - mark.drawTop) / 2;
        final Map<int, double> left = {};
        final Map<int, double> end = {};
        for (final TreeMarkTip tip in mark.tips) {
          double x = math.max(column ?? 0, tipEnd(tip.x, tip.foldHeight));
          for (final _Placed lower in ends) {
            x = math.max(x, lower.at(tip.y) ?? x);
          }
          left[_rowKey(tip.y)] = x;
          end[_rowKey(tip.y)] = x + room;
          farthest = math.max(farthest, x + room);
          spots.add(
            TreeMarkSpot(mark, top: tip.y - half, bottom: tip.y + half, x: x),
          );
        }
        lefts.add(_Placed.repeated(mark, left));
        ends.add(_Placed.repeated(mark, end));
        continue;
      }
      final (double, double) rows = (mark.topY - 0.5, mark.bottomY + 0.5);
      double x = column ?? 0;
      for (final TreeNameTip tip in mark.nameTips) {
        x = math.max(x, tipEnd(tip.x, tip.isFolded ? tip.foldHeight : null));
      }
      for (final _Placed lower in ends) {
        x = math.max(x, lower.on(rows) ?? x);
      }
      lefts.add(_Placed(mark, rows, x));
      ends.add(_Placed(mark, rows, x + room));
      farthest = math.max(farthest, x + room);
      spots.add(
        TreeMarkSpot(mark, top: mark.drawTop, bottom: mark.drawBottom, x: x),
      );
    }
    if (column != null) column = math.max(column, farthest);
    return TreeNamePlaces._(spots, lefts, ends, column);
  }

  /// Silhouettes before the names.
  final List<TreeMarkSpot> silhouettes;
  final List<_Placed> _lefts;
  final List<_Placed> _ends;

  /// Where aligned names start, or null when names follow their tips.
  final double? column;

  /// Where the name at height [y] in rows starts past silhouettes, or null
  /// without one there.
  double? start(double y) {
    double? end;
    for (final _Placed placed in _ends) {
      if (placed.at(y) case final double x) {
        end = math.max(end ?? 0, column ?? x);
      }
    }
    return end;
  }

  /// Left edge of the first silhouette at height [y] in rows, if any.
  double? silhouetteAt(double y) {
    double? left;
    for (final _Placed placed in _lefts) {
      if (placed.at(y) case final double x) left = math.min(left ?? x, x);
    }
    return left;
  }
}

/// Labels and silhouettes after the names, past the names [namesEnd] gives
/// and no farther than [maxLeft], in columns outward. A mark sits past marks
/// of lower columns on rows it shares, so marks never cross.
List<TreeMarkSpot> placeTreeMarksAfter(
  List<TreeCladeMark> marks, {
  required TreeGeometry geometry,
  required double Function(TreeCladeMark) namesEnd,
  required double maxLeft,
}) {
  final List<double> columns = geometry.markColumns.columns;
  final List<TreeCladeMark> after = [
    for (final TreeCladeMark mark in marks)
      if (mark.isAfterNames && mark.column < columns.length) mark,
  ]..sort((a, b) => a.column.compareTo(b.column));
  final List<_Placed> anchors = [];
  final List<TreeMarkSpot> spots = [];
  for (final TreeCladeMark mark in after) {
    final double start = math.min(namesEnd(mark), maxLeft);
    final double offset = SeguiTreeLayout.cladeBarGap +
        columns.take(mark.column).fold(0.0, (sum, w) => sum + w);
    final Iterable<_Placed> lower =
        anchors.where((a) => a.mark.column < mark.column);
    if (mark.eachTip) {
      final double half = (mark.drawBottom - mark.drawTop) / 2;
      final Map<int, double> byTip = {};
      for (final TreeMarkTip tip in mark.tips) {
        double anchor = start;
        for (final _Placed other in lower) {
          anchor = math.max(anchor, other.at(tip.y) ?? anchor);
        }
        byTip[_rowKey(tip.y)] = anchor;
        spots.add(TreeMarkSpot(
          mark,
          top: tip.y - half,
          bottom: tip.y + half,
          x: anchor + offset,
        ));
      }
      anchors.add(_Placed.repeated(mark, byTip));
      continue;
    }
    final (double, double) edges = treeMarkEdges(mark);
    double anchor = start;
    for (final _Placed other in lower) {
      anchor = math.max(anchor, other.on(edges) ?? anchor);
    }
    anchors.add(_Placed(mark, edges, anchor));
    spots.add(TreeMarkSpot(
      mark,
      top: edges.$1,
      bottom: edges.$2,
      x: anchor + offset,
    ));
  }
  return spots;
}

/// Silhouettes at their nodes, kept inside the left edge of the tree. Those
/// above and below the branch end at the node.
List<TreeMarkSpot> placeTreeMarksAtNodes(
  List<TreeCladeMark> marks, {
  required TreeGeometry geometry,
}) {
  return [
    for (final TreeCladeMark mark in marks)
      if (mark.isAtNode)
        TreeMarkSpot(
          mark,
          top: mark.drawTop,
          bottom: mark.drawBottom,
          x: math.max(
            SeguiTreeLayout.inset,
            geometry.scale.toPixel(mark.x) -
                treeSilhouetteWidth(mark, geometry.rowHeight) /
                    (mark.side == TreeSilhouetteSide.node ? 2 : 1),
          ),
        ),
  ];
}
