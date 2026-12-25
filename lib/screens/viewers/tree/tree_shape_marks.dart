/// Where tip names and silhouettes go around circular and unrooted trees.
/// Circles follow the rules of circular figures.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_shape.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

/// Gap in rows between a silhouette at a node and its branch, as in figures.
const double _nodeGap = 0.12;

/// A tip or folded clade, with its name along the ray at [angle] from
/// [origin]: the middle of a circular tree, or the tip of an unrooted one.
class TreeShapeLeaf {
  TreeShapeLeaf({
    required this.point,
    required this.origin,
    required this.angle,
    required this.tip,
    required this.name,
  });

  final TreeShapePoint point;
  final Offset origin;
  final double angle;

  /// Distance of the end of the branch or folded clade from [origin].
  final double tip;
  final TextPainter? name;

  /// Distance at which the name starts.
  late double nameStart = tip + SeguiSpacing.xs;

  /// Distance at which a leader to an aligned name stops.
  double? leaderEnd;

  double get nameEnd => nameStart + (name?.width ?? -SeguiSpacing.xs);

  Offset at(double distance) =>
      origin + Offset(math.cos(angle), math.sin(angle)) * distance;
}

/// Leaves and silhouettes of a whole-tree shape, placed on screen.
class TreeShapeLayout {
  TreeShapeLayout({
    required this.fit,
    required List<TreeCladeMark> marks,
    required this.viewStyle,
    required this.leaves,
    required int rowCount,
    required double openAngle,
  }) {
    final double open = openAngle.clamp(1, 360) * math.pi / 180;
    _isFull = openAngle >= 360;
    // A full circle leaves a row between the last tip and the first.
    _step = open / math.max(1, _isFull ? rowCount : rowCount - 1);
    final List<TreeCladeMark> silhouettes = [
      for (final TreeCladeMark mark in marks)
        if (mark.isSilhouette && mark.ratio > 0) mark,
    ]..sort((a, b) => a.column.compareTo(b.column));
    _isCircle ? _placeCircle(silhouettes) : _placeUnrooted(silhouettes);
    for (final TreeCladeMark mark in silhouettes) {
      if (!mark.isAtNode) continue;
      for (final TreeShapePoint p in fit.points) {
        if (p.node == mark.node) drawings.add((mark, _atNode(mark, p)));
      }
    }
  }

  final TreeShapeFit fit;
  final TreeViewStyle viewStyle;

  /// From the first row to the last.
  final List<TreeShapeLeaf> leaves;

  /// Silhouettes with their boxes on screen.
  final List<(TreeCladeMark, Rect)> drawings = [];

  late final bool _isFull;

  /// Radians between two rows of a circular tree.
  late final double _step;

  late final Map<int, int> _byNode = {
    for (final (int i, TreeShapeLeaf leaf) in leaves.indexed)
      leaf.point.node: i,
  };

  bool get _isCircle => fit.shape == TreeViewShape.circular;

  // Leaves [mark] is on, from the first row to the last.
  List<int> _leavesOf(TreeCladeMark mark) => [
        for (final TreeMarkTip tip in mark.tips)
          if (_byNode[tip.node] case final int i) i,
      ];

  // Names start on one circle when aligned; unrooted trees have no outer
  // edge to line up on.
  void _placeCircle(List<TreeCladeMark> marks) {
    final bool isAligned = viewStyle.alignTips && viewStyle.showTipNames;
    if (isAligned) {
      final double outer = leaves.fold(
        0,
        (most, l) => math.max(most, fit.toLength(l.point.depth)),
      );
      for (final TreeShapeLeaf leaf in leaves) {
        leaf.nameStart = math.max(leaf.tip, outer) + SeguiSpacing.xs;
      }
    }
    for (final TreeCladeMark mark in marks) {
      if (!mark.isBeforeNames) continue;
      for (final List<int> on in _runs(mark)) {
        final double angle = _middle(on);
        final double start = _clear(on, angle, (l) => l.nameStart);
        final Rect box = _fitted(mark, start, angle, on);
        drawings.add((mark, box));
        final double inner = (box.center - leaves[on.first].origin).distance -
            _reach(angle, box.size);
        for (final int i in on) {
          final TreeShapeLeaf leaf = leaves[i];
          leaf
            ..leaderEnd = math.min(leaf.leaderEnd ?? inner, inner)
            ..nameStart =
                _end(box, leaf.origin, angle, leaf.angle) + SeguiSpacing.xs;
        }
      }
    }
    if (isAligned) {
      final double column =
          leaves.fold(0, (most, l) => math.max(most, l.nameStart));
      for (final TreeShapeLeaf leaf in leaves) {
        leaf.nameStart = column;
      }
    }
    final List<double> ends = [for (final TreeShapeLeaf l in leaves) l.nameEnd];
    final double farthest = ends.fold(0, math.max);
    for (final TreeCladeMark mark in marks) {
      if (!mark.isAfterNames) continue;
      final List<List<int>> runs = _runs(mark);
      // Drawings on every tip line up after the same names.
      final double line = mark.alignTo == TreeMarkAlign.tree
          ? farthest
          : mark.eachTip
              ? runs.expand((on) => on).fold<double>(
                    0,
                    (most, i) => math.max(most, leaves[i].nameEnd),
                  )
              : 0;
      for (final List<int> on in runs) {
        final double angle = _middle(on);
        double start = math.max(line, _clear(on, angle, (l) => l.nameEnd));
        final List<int> covered =
            mark.eachTip ? on : _covered(mark, on, angle, start);
        for (final int i in covered) {
          start = math.max(
            start,
            ends[i] * math.cos(leaves[i].angle - angle),
          );
        }
        start += SeguiTreeLayout.cladeBarGap;
        final Rect box = mark.eachTip
            ? _fitted(mark, start, angle, on)
            : _beyond(leaves[on.first].origin, start, angle, _size(mark));
        drawings.add((mark, box));
        for (final int i in covered) {
          ends[i] = math.max(
            ends[i],
            _end(box, leaves[i].origin, angle, leaves[i].angle),
          );
        }
      }
    }
  }

  // Each tip of an unrooted tree has its own direction, so drawings follow
  // it. One drawing for a clade goes past all its names.
  void _placeUnrooted(List<TreeCladeMark> marks) {
    bool isOnTips(TreeCladeMark mark) => mark.eachTip || mark.tips.length == 1;
    for (final TreeCladeMark mark in marks) {
      if (!mark.isBeforeNames || !isOnTips(mark)) continue;
      for (final int i in _leavesOf(mark)) {
        final TreeShapeLeaf leaf = leaves[i];
        final Rect box =
            _beyond(leaf.origin, leaf.nameStart, leaf.angle, _size(mark));
        drawings.add((mark, box));
        leaf.nameStart =
            _end(box, leaf.origin, leaf.angle, leaf.angle) + SeguiSpacing.xs;
      }
    }
    final List<double> ends = [for (final TreeShapeLeaf l in leaves) l.nameEnd];
    for (final TreeCladeMark mark in marks) {
      if (!mark.isAfterNames || !isOnTips(mark)) continue;
      for (final int i in _leavesOf(mark)) {
        final TreeShapeLeaf leaf = leaves[i];
        final Rect box = _beyond(
          leaf.origin,
          ends[i] + SeguiTreeLayout.cladeBarGap,
          leaf.angle,
          _size(mark),
        );
        drawings.add((mark, box));
        ends[i] = _end(box, leaf.origin, leaf.angle, leaf.angle);
      }
    }
    for (final TreeCladeMark mark in marks) {
      if (mark.isAtNode || isOnTips(mark)) continue;
      final List<int> on = _leavesOf(mark);
      if (on.isEmpty) continue;
      Offset? node;
      for (final TreeShapePoint p in fit.points) {
        if (p.node == mark.node) node = fit.toScreen(p);
      }
      final List<Offset> tips = [for (final int i in on) leaves[i].at(ends[i])];
      final Offset middle =
          tips.reduce((a, b) => a + b) / tips.length.toDouble();
      final Offset origin = node ?? middle;
      final Offset out = middle - origin;
      final double angle = out.distance < 1e-6 ? 0 : out.direction;
      final Offset direction = Offset(math.cos(angle), math.sin(angle));
      final double start = tips.fold(
        0,
        (most, t) => math.max(
          most,
          (t - origin).dx * direction.dx + (t - origin).dy * direction.dy,
        ),
      );
      drawings.add((
        mark,
        _beyond(
          origin,
          start + SeguiTreeLayout.cladeBarGap,
          angle,
          _size(mark),
        ),
      ));
    }
  }

  // The leaves of each drawing of [mark]: every one when it repeats.
  List<List<int>> _runs(TreeCladeMark mark) {
    final List<int> on = _leavesOf(mark);
    if (on.isEmpty) return const [];
    return mark.eachTip
        ? [
            for (final int i in on) [i],
          ]
        : [
            [for (int i = on.first; i <= on.last; i++) i],
          ];
  }

  double _middle(List<int> on) =>
      (leaves[on.first].angle + leaves[on.last].angle) / 2;

  // How far in the direction of [angle] the leaves [on] reach, which an
  // upright drawing may sit right past.
  double _clear(
    List<int> on,
    double angle,
    double Function(TreeShapeLeaf) reach,
  ) =>
      on.fold(
        0,
        (most, i) => math.max(
          most,
          reach(leaves[i]) * math.cos(leaves[i].angle - angle),
        ),
      );

  // The leaves a drawing [start] from the middle covers.
  List<int> _covered(
    TreeCladeMark mark,
    List<int> on,
    double angle,
    double start,
  ) {
    final double half = _reach(angle + math.pi / 2, _size(mark));
    final double around = math.max(
      math.asin(half / math.max(start, half)),
      (leaves[on.last].angle - leaves[on.first].angle) / 2,
    );
    return [
      for (int i = 0; i < leaves.length; i++)
        if (_apart(leaves[i].angle, angle) <= around + 1e-6) i,
    ];
  }

  double _apart(double a, double b) {
    final double off = (a - b).abs() % (2 * math.pi);
    return _isFull ? math.min(off, 2 * math.pi - off) : (a - b).abs();
  }

  // Size of [mark] as asked for.
  Size _size(TreeCladeMark mark) {
    final double percent =
        (mark.eachTip ? math.min(mark.size, 100) : mark.size).toDouble();
    final double height = percent / 100 * viewStyle.rowHeight;
    return Size(height * mark.ratio, height);
  }

  // A drawing past [start], no wider around the circle than its rows.
  Rect _fitted(TreeCladeMark mark, double start, double angle, List<int> on) {
    final Size size = _size(mark);
    final TreeShapeLeaf first = leaves[on.first];
    final TreeShapeLeaf last = leaves[on.last];
    // Folded clades take the rows between their edges.
    final double from = first.point.arcFrom ?? first.angle;
    final double to = last.point.arcTo ?? last.angle;
    final double span = math.max(0, to - from) + _step;
    final double room = start * math.sin(math.min(span / 2, math.pi / 2));
    final double half = _reach(angle + math.pi / 2, size);
    return _beyond(first.origin, start, angle, size * math.min(1, room / half));
  }

  // An upright box whose nearest side is [start] from [origin].
  static Rect _beyond(Offset origin, double start, double angle, Size size) {
    final double middle = start + _reach(angle, size);
    return Rect.fromCenter(
      center: origin + Offset(math.cos(angle), math.sin(angle)) * middle,
      width: size.width,
      height: size.height,
    );
  }

  // Where what follows [box] in the direction [leaf] may start.
  static double _end(Rect box, Offset origin, double angle, double leaf) {
    final Offset middle = box.center - origin;
    final double across = middle.distance + _reach(angle, box.size);
    final double corner = Offset(
      middle.dx.abs() + box.width / 2,
      middle.dy.abs() + box.height / 2,
    ).distance;
    final double bent = math.cos(leaf - angle);
    return bent > 1e-3 ? math.min(across / bent, corner) : corner;
  }

  // How far an upright box reaches from its middle in the direction [angle].
  static double _reach(double angle, Size size) =>
      (math.cos(angle).abs() * size.width +
          math.sin(angle).abs() * size.height) /
      2;

  // A drawing on its node, or beside the branch that leads to it, on the
  // side that is up or down on screen.
  Rect _atNode(TreeCladeMark mark, TreeShapePoint p) {
    final Size size = _size(mark);
    final Offset node = fit.toScreen(p);
    Rect box = Rect.fromCenter(
      center: node,
      width: size.width,
      height: size.height,
    );
    if (mark.side == TreeSilhouetteSide.node) return box;
    final double angle = p.angle;
    final double gap = _nodeGap * viewStyle.rowHeight;
    final double up = math.cos(angle) >= -1e-9 ? -1 : 1;
    final double side = mark.side == TreeSilhouetteSide.above ? up : -up;
    final double across = angle + math.pi / 2;
    final Offset along = Offset(math.cos(angle), math.sin(angle));
    box = box.shift(
      Offset(math.cos(across), math.sin(across)) *
              (side * (_reach(across, size) + gap)) -
          along * _reach(angle, size),
    );
    if (!_isCircle) return box;
    // The arc past the node bends toward it, so a little farther back.
    final Offset center = fit.toScreenXY(0, 0);
    final double radius = fit.toLength(p.depth);
    Rect inside = box;
    for (int i = 0; i < 8; i++) {
      final Offset middle = inside.center - center;
      final double over = Offset(
            middle.dx.abs() + size.width / 2,
            middle.dy.abs() + size.height / 2,
          ).distance +
          gap -
          radius;
      if (over <= gap / 2) return inside;
      inside = inside.shift(-along * over);
    }
    // No room inside the arc, such as near the middle.
    return box;
  }
}
