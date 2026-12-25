import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/src/rust/api/tree_compare.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

/// Two trees compared: side by side with lines between linked tips, or one
/// tree with conflicting clades colored and linked.
class TreeComparePanel extends StatefulWidget {
  const TreeComparePanel({
    super.key,
    required this.compare,
    required this.viewStyle,
  });

  final TreeCompareController compare;

  /// Row height, branch width, and names, shared by both trees.
  final TreeViewStyle viewStyle;

  @override
  State<TreeComparePanel> createState() => _TreeComparePanelState();
}

class _TreeComparePanelState extends State<TreeComparePanel> {
  final ScrollController _leftVertical = ScrollController();
  final ScrollController _leftHorizontal = ScrollController();
  final ScrollController _rightVertical = ScrollController();
  final ScrollController _rightHorizontal = ScrollController();
  // Its own, since both views are briefly built while switching.
  final ScrollController _conflictVertical = ScrollController();
  final ScrollController _conflictHorizontal = ScrollController();
  // Made in initState: a lazy field would never start listening.
  late final TreeScrollLink _scrollLink;
  late bool _scrollsTogether;

  @override
  void initState() {
    super.initState();
    _scrollLink = TreeScrollLink(
      leftVertical: _leftVertical,
      rightVertical: _rightVertical,
      leftHorizontal: _leftHorizontal,
      rightHorizontal: _rightHorizontal,
      isOn: () => widget.compare.scrollTogether,
    );
    _scrollsTogether = widget.compare.scrollTogether;
    widget.compare.addListener(_onCompareChanged);
  }

  @override
  void didUpdateWidget(TreeComparePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.compare != widget.compare) {
      oldWidget.compare.removeListener(_onCompareChanged);
      widget.compare.addListener(_onCompareChanged);
      _scrollsTogether = widget.compare.scrollTogether;
    }
  }

  @override
  void dispose() {
    widget.compare.removeListener(_onCompareChanged);
    _scrollLink.dispose();
    _leftVertical.dispose();
    _leftHorizontal.dispose();
    _rightVertical.dispose();
    _rightHorizontal.dispose();
    _conflictVertical.dispose();
    _conflictHorizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.compare,
      builder: (context, _) {
        final TreeCompareController compare = widget.compare;
        // The scale bar would sit between the lines; rulers stay outside.
        final TreeViewStyle viewStyle = widget.viewStyle.copyWith(
          showScaleBar: false,
          shape: TreeViewShape.rectangular,
        );
        return switch (compare.view) {
          TreeCompareView.sideBySide => TreeTangle(
              compare: compare,
              viewStyle: viewStyle,
              leftVertical: _leftVertical,
              leftHorizontal: _leftHorizontal,
              rightVertical: _rightVertical,
              rightHorizontal: _rightHorizontal,
            ),
          TreeCompareView.conflicts => TreeConflicts(
              compare: compare,
              viewStyle: viewStyle,
              vertical: _conflictVertical,
              horizontal: _conflictHorizontal,
            ),
        };
      },
    );
  }

  // Turning scroll together on brings the right tree to the left one.
  void _onCompareChanged() {
    final bool isOn = widget.compare.scrollTogether;
    if (isOn && !_scrollsTogether) _scrollLink.alignRight();
    _scrollsTogether = isOn;
  }
}

/// Keeps two trees side by side scrolled alike while [isOn] says so: down
/// in step, and across mirrored, since the right tree is drawn mirrored.
/// Trees of different lengths move by the same share of their scroll.
class TreeScrollLink {
  TreeScrollLink({
    required this.leftVertical,
    required this.rightVertical,
    required this.leftHorizontal,
    required this.rightHorizontal,
    required this.isOn,
  }) {
    leftVertical.addListener(_onLeftVertical);
    rightVertical.addListener(_onRightVertical);
    leftHorizontal.addListener(_onLeftHorizontal);
    rightHorizontal.addListener(_onRightHorizontal);
  }

  final ScrollController leftVertical;
  final ScrollController rightVertical;
  final ScrollController leftHorizontal;
  final ScrollController rightHorizontal;
  final bool Function() isOn;

  // Set while one controller moves the other, so it does not move back.
  bool _isFollowing = false;

  void _onLeftVertical() => _follow(leftVertical, rightVertical);
  void _onRightVertical() => _follow(rightVertical, leftVertical);
  void _onLeftHorizontal() =>
      _follow(leftHorizontal, rightHorizontal, isMirrored: true);
  void _onRightHorizontal() =>
      _follow(rightHorizontal, leftHorizontal, isMirrored: true);

  void _follow(
    ScrollController from,
    ScrollController to, {
    bool isMirrored = false,
  }) {
    if (_isFollowing || !isOn() || !from.hasClients || !to.hasClients) return;
    final ScrollPosition fromPosition = from.shownPosition!;
    final ScrollPosition toPosition = to.shownPosition!;
    final double fromMax = fromPosition.maxScrollExtent;
    final double toMax = toPosition.maxScrollExtent;
    double share =
        fromMax <= 0 ? 0 : (fromPosition.pixels / fromMax).clamp(0, 1);
    if (isMirrored) {
      // Without room to scroll across, either tree stays where it is.
      if (fromMax <= 0) return;
      share = 1 - share;
    }
    final double target = share * math.max(0, toMax);
    if ((toPosition.pixels - target).abs() < 0.5) return;
    _isFollowing = true;
    try {
      to.jumpTo(target);
    } finally {
      _isFollowing = false;
    }
  }

  /// Scrolls the right tree to match the left one.
  void alignRight() {
    _onLeftVertical();
    _onLeftHorizontal();
  }

  void dispose() {
    leftVertical.removeListener(_onLeftVertical);
    rightVertical.removeListener(_onRightVertical);
    leftHorizontal.removeListener(_onLeftHorizontal);
    rightHorizontal.removeListener(_onRightHorizontal);
  }
}

/// Both trees side by side, the right one mirrored, with lines from each
/// linked tip to its match.
class TreeTangle extends StatelessWidget {
  const TreeTangle({
    super.key,
    required this.compare,
    required this.viewStyle,
    required this.leftVertical,
    required this.leftHorizontal,
    required this.rightVertical,
    required this.rightHorizontal,
  });

  final TreeCompareController compare;
  final TreeViewStyle viewStyle;
  final ScrollController leftVertical;
  final ScrollController leftHorizontal;
  final ScrollController rightVertical;
  final ScrollController rightHorizontal;

  @override
  Widget build(BuildContext context) {
    final TreeViewController left = compare.left;
    final TreeViewController right = compare.right;
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TreeCanvasStyle style = TreeCanvasStyle.of(theme).withTips(viewStyle);
    final double leftNames =
        treeNameWidth(context, left.source.summary, viewStyle);
    final double rightNames =
        treeNameWidth(context, right.source.summary, viewStyle);
    final TangleLinkPainter lines = TangleLinkPainter(
      compare: compare,
      leftVertical: leftVertical,
      rightVertical: rightVertical,
      leftHorizontal: leftHorizontal,
      rightHorizontal: rightHorizontal,
      viewStyle: viewStyle,
      labelStyle: style.labelStyle,
      valueStyle: style.valueStyle,
      textScaler: MediaQuery.textScalerOf(context),
      leftNames: leftNames,
      rightNames: rightNames,
      plain: scheme.outline,
      moved: style.conflict,
      highlight: scheme.primary,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        // Behind the trees, so lines run up to the names without covering
        // them.
        IgnorePointer(
          child: ClipRect(child: CustomPaint(painter: lines)),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: TreeCanvas(
                key: ValueKey(left),
                controller: left,
                vertical: leftVertical,
                horizontal: leftHorizontal,
                nameWidth: leftNames,
                viewStyle: viewStyle,
                onEmptyTap: compare.clearLinks,
              ),
            ),
            GestureDetector(
              key: const ValueKey('tree-tangle-gutter'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (!_isAdding) compare.clearSelection();
              },
              child: const SizedBox(width: SeguiTreeLayout.tangleGutter),
            ),
            Expanded(
              child: TreeCanvas(
                key: ValueKey(right),
                controller: right,
                vertical: rightVertical,
                horizontal: rightHorizontal,
                nameWidth: rightNames,
                viewStyle: viewStyle,
                mirrored: true,
                onEmptyTap: compare.clearLinks,
              ),
            ),
          ],
        ),
        // Over the trees, but only where a line runs.
        TangleLinkTarget(
          lines: lines,
          reach: switch (theme.platform) {
            TargetPlatform.android ||
            TargetPlatform.iOS =>
              SeguiTreeLayout.lineReachTouch,
            _ => SeguiTreeLayout.lineReach,
          },
          onTap: _tapLines,
        ),
      ],
    );
  }

  // Whether taps add to the selection instead of replacing it.
  bool get _isAdding {
    final HardwareKeyboard keys = HardwareKeyboard.instance;
    return compare.primary.isMultiSelect ||
        compare.secondary.isMultiSelect ||
        keys.isControlPressed ||
        keys.isMetaPressed;
  }

  void _tapLines(List<int> links) =>
      _isAdding ? compare.toggleLinks(links) : compare.selectLinks(links);
}

/// Takes taps on the lines of [lines], and lets the trees below have every
/// other event, such as scrolling over a line.
class TangleLinkTarget extends StatefulWidget {
  const TangleLinkTarget({
    super.key,
    required this.lines,
    required this.reach,
    required this.onTap,
  });

  final TangleLinkPainter lines;

  /// How far a tap may land from a line.
  final double reach;

  /// Runs with the line tapped, and any drawn exactly over it.
  final ValueChanged<List<int>> onTap;

  @override
  State<TangleLinkTarget> createState() => _TangleLinkTargetState();
}

class _TangleLinkTargetState extends State<TangleLinkTarget> {
  // Lines under the pointer when it went down, before anything moves.
  List<int> _pressed = const [];

  @override
  Widget build(BuildContext context) {
    return _TangleHitArea(
      isHit: (position) => _linesAt(position).isNotEmpty,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => _pressed = _linesAt(details.localPosition),
          onTap: () {
            if (_pressed.isNotEmpty) widget.onTap(_pressed);
          },
        ),
      ),
    );
  }

  List<int> _linesAt(Offset position) =>
      widget.lines.linesAt(position, widget.reach);
}

// Hits its child only where [isHit] says so, and never keeps what is below
// from being hit too.
class _TangleHitArea extends SingleChildRenderObjectWidget {
  const _TangleHitArea({required this.isHit, required Widget super.child});

  final bool Function(Offset position) isHit;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTangleHitArea(isHit);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTangleHitArea renderObject,
  ) =>
      renderObject.isHit = isHit;
}

class _RenderTangleHitArea extends RenderProxyBox {
  _RenderTangleHitArea(this.isHit);

  bool Function(Offset position) isHit;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position) && isHit(position)) {
      hitTestChildren(result, position: position);
    }
    return false;
  }
}

/// A line between two linked tips as drawn: level from the left name to the
/// gutter, a curve across it, and level to the right name.
class TangleLine {
  const TangleLine({
    required this.link,
    required this.from,
    required this.to,
    required this.leftEdge,
    required this.rightEdge,
  });

  /// Index of the link.
  final int link;

  /// Ends at the left and right names.
  final Offset from;
  final Offset to;

  /// Sides of the gutter.
  final double leftEdge;
  final double rightEdge;

  // Straight pieces the curve is measured as.
  static const int _pieces = 24;

  double get _mid => (leftEdge + rightEdge) / 2;

  Path get path => Path()
    ..moveTo(from.dx, from.dy)
    ..lineTo(leftEdge, from.dy)
    ..cubicTo(_mid, from.dy, _mid, to.dy, rightEdge, to.dy)
    ..lineTo(to.dx, to.dy);

  /// Whether both run between the same heights, so one hides the other.
  bool isOver(TangleLine other) =>
      (from.dy - other.from.dy).abs() < 0.5 &&
      (to.dy - other.to.dy).abs() < 0.5;

  /// Distance of [position] from the line, or infinity beyond [reach].
  /// Beside names, only [levelReach] counts, so the next name keeps its
  /// taps.
  double distanceTo(Offset position, double reach, double levelReach) {
    if (position.dx < from.dx - reach ||
        position.dx > to.dx + reach ||
        position.dy < math.min(from.dy, to.dy) - reach ||
        position.dy > math.max(from.dy, to.dy) + reach) {
      return double.infinity;
    }
    double best = double.infinity;
    if (position.dx <= leftEdge || position.dx >= rightEdge) {
      final bool isLeft = position.dx <= leftEdge;
      best = isLeft
          ? _toSegment(position, from, Offset(leftEdge, from.dy))
          : _toSegment(position, Offset(rightEdge, to.dy), to);
      return best <= math.min(reach, levelReach) ? best : double.infinity;
    }
    Offset last = Offset(leftEdge, from.dy);
    for (int i = 1; i <= _pieces; i++) {
      final Offset next = _curveAt(i / _pieces);
      best = math.min(best, _toSegment(position, last, next));
      last = next;
    }
    return best <= reach ? best : double.infinity;
  }

  Offset _curveAt(double t) {
    final double u = 1 - t;
    final double a = u * u * u;
    final double b = 3 * u * u * t;
    final double c = 3 * u * t * t;
    final double d = t * t * t;
    return Offset(
      a * leftEdge + (b + c) * _mid + d * rightEdge,
      (a + b) * from.dy + (c + d) * to.dy,
    );
  }

  static double _toSegment(Offset p, Offset a, Offset b) {
    final Offset ab = b - a;
    final double length = ab.distanceSquared;
    if (length == 0) return (p - a).distance;
    final Offset ap = p - a;
    final double t = ((ap.dx * ab.dx + ap.dy * ab.dy) / length).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }
}

/// The opened tree, with clades the other tree groups differently colored
/// and lines from moved clades to where the other tree puts them.
class TreeConflicts extends StatelessWidget {
  const TreeConflicts({
    super.key,
    required this.compare,
    required this.viewStyle,
    required this.vertical,
    required this.horizontal,
  });

  final TreeCompareController compare;
  final TreeViewStyle viewStyle;
  final ScrollController vertical;
  final ScrollController horizontal;

  @override
  Widget build(BuildContext context) {
    final TreeViewController tree = compare.primary;
    final TreeCanvasStyle style = TreeCanvasStyle.of(Theme.of(context));
    final Map<int, Color> colors = {
      for (final MapEntry<int, TreeCladeStatus> entry
          in compare.statusOf(tree).entries)
        entry.key: switch (entry.value) {
          TreeCladeStatus.conflict => style.conflict,
          TreeCladeStatus.unresolved => style.unresolved,
        },
    };
    final List<TreeConflictArc> moved = compare.arcsOf(tree);
    final List<double> ys = compare.nodeYs(tree, [
      for (final TreeConflictArc arc in moved) ...[arc.from, arc.to],
    ]);
    final List<TreeArc> arcs = [
      for (int i = 0; i < moved.length; i++)
        if (ys[2 * i] >= 0 && ys[2 * i + 1] >= 0)
          TreeArc(fromY: ys[2 * i], toY: ys[2 * i + 1]),
    ];
    return TreeCanvas(
      controller: tree,
      vertical: vertical,
      horizontal: horizontal,
      nameWidth: treeNameWidth(context, tree.source.summary, viewStyle),
      viewStyle: viewStyle,
      branchColors: colors,
      arcs: arcs,
    );
  }
}

/// Lines between linked tips of two trees side by side, from the end of
/// each left name to the start of the matching right name, following both
/// trees as they scroll and zoom. Selected lines, and those of selected
/// clades, get a halo.
class TangleLinkPainter extends CustomPainter {
  TangleLinkPainter({
    required this.compare,
    required this.leftVertical,
    required this.rightVertical,
    required this.leftHorizontal,
    required this.rightHorizontal,
    required this.viewStyle,
    required this.labelStyle,
    required this.valueStyle,
    required this.textScaler,
    required this.leftNames,
    required this.rightNames,
    required this.plain,
    required this.moved,
    required this.highlight,
  }) : super(
          repaint: Listenable.merge([
            compare,
            leftVertical,
            rightVertical,
            leftHorizontal,
            rightHorizontal,
            compare.left,
            compare.right,
            compare.left.rows,
            compare.right.rows,
          ]),
        );

  final TreeCompareController compare;
  final ScrollController leftVertical;
  final ScrollController rightVertical;
  final ScrollController leftHorizontal;
  final ScrollController rightHorizontal;
  final TreeViewStyle viewStyle;
  final TextStyle labelStyle;

  /// Style of values drawn after tip names.
  final TextStyle valueStyle;
  final TextScaler textScaler;

  /// Name column widths of the left and right trees.
  final double leftNames;
  final double rightNames;

  /// Plain lines, lines of moved tips, and the halo of selected lines.
  final Color plain;
  final Color moved;
  final Color highlight;

  final Map<InlineSpan, double> _widths = {};

  // Lines in view as last painted, to find the one under a tap.
  List<TangleLine> _lines = const [];
  double _rowHeight = 0;

  /// Links of the line nearest [position] within [reach], with those drawn
  /// exactly over it.
  List<int> linesAt(Offset position, double reach) {
    TangleLine? nearest;
    double best = double.infinity;
    for (final TangleLine line in _lines) {
      final double distance = line.distanceTo(position, reach, _rowHeight / 2);
      // Later lines are drawn over earlier ones.
      if (distance.isFinite && distance <= best) {
        best = distance;
        nearest = line;
      }
    }
    final TangleLine? found = nearest;
    if (found == null) return const [];
    return [
      for (final TangleLine line in _lines)
        if (line.isOver(found)) line.link,
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    _lines = const [];
    final TreeCompareData? data = compare.data;
    if (data == null) return;
    const double gutter = SeguiTreeLayout.tangleGutter;
    final double side = math.max(0, (size.width - gutter) / 2);
    final TreeViewController left = compare.left;
    final TreeViewController right = compare.right;
    final _Side l = _Side(
      tree: left,
      vertical: leftVertical,
      horizontal: leftHorizontal,
      geometry: _geometry(left, side, leftNames),
      height: size.height,
    );
    final _Side r = _Side(
      tree: right,
      vertical: rightVertical,
      horizontal: rightHorizontal,
      geometry: _geometry(right, side, rightNames),
      height: size.height,
    );
    final List<double> leftYs = compare.tipYs(left);
    final List<double> rightYs = compare.tipYs(right);
    final List<int> colors = compare.linkColors(
      plain: plain.toARGB32(),
      moved: moved.toARGB32(),
    );
    final List<double> widths = compare.linkWidths;
    final Set<int> selected = compare.highlightedLinks;
    final Map<int, TreeRowItem> leftItems = l.visibleItems();
    final Map<int, TreeRowItem> rightItems = r.visibleItems();
    final Map<int, String> leftValues =
        viewStyle.showBranchLabels ? l.visibleValues() : const {};
    final Map<int, String> rightValues =
        viewStyle.showBranchLabels ? r.visibleValues() : const {};
    final double leftEdge = side;
    final double rightEdge = side + gutter;
    final List<TangleLine> lines = [];
    _rowHeight = l.geometry.yCenter(1) - l.geometry.yCenter(0);
    for (int i = 0; i < data.links.length; i++) {
      if (i >= leftYs.length || i >= rightYs.length) break;
      final double a = leftYs[i];
      final double b = rightYs[i];
      if (a < 0 || b < 0) continue;
      final double y1 = l.geometry.yCenter(a) - l.top;
      final double y2 = r.geometry.yCenter(b) - r.top;
      if ((y1 < 0 && y2 < 0) || (y1 > size.height && y2 > size.height)) {
        continue;
      }
      // Names on screen anchor the line; tips out of view anchor at the
      // gutter.
      final double x1 = switch (leftItems[a.round()]) {
        final TreeRowItem item =>
          (_nameEnd(l, side, item, leftValues) - l.left).clamp(0, leftEdge),
        null => leftEdge,
      };
      final double x2 = switch (rightItems[b.round()]) {
        final TreeRowItem item => (rightEdge +
                r.contentWidth(side) -
                _nameEnd(r, side, item, rightValues) -
                r.left)
            .clamp(rightEdge, size.width),
        null => rightEdge,
      };
      lines.add(
        TangleLine(
          link: i,
          from: Offset(x1.toDouble(), y1),
          to: Offset(x2.toDouble(), y2),
          leftEdge: leftEdge,
          rightEdge: rightEdge,
        ),
      );
    }
    // Selected lines last, over the rest.
    _lines = [
      ...lines.where((line) => !selected.contains(line.link)),
      ...lines.where((line) => selected.contains(line.link)),
    ];
    for (final TangleLine line in _lines) {
      final int i = line.link;
      final double width = i < widths.length ? widths[i] : SeguiStroke.thin;
      final Path path = line.path;
      final Paint paint = Paint()..style = PaintingStyle.stroke;
      if (selected.contains(i)) {
        canvas.drawPath(
          path,
          paint
            ..color = highlight.withValues(alpha: SeguiTreeLayout.lineHalo)
            ..strokeWidth = width + SeguiTreeLayout.lineHaloWidth,
        );
      }
      canvas.drawPath(
        path,
        paint
          ..color = i < colors.length ? Color(colors[i]) : plain
          ..strokeWidth = width,
      );
    }
  }

  TreeGeometry _geometry(TreeViewController tree, double width, double names) =>
      TreeGeometry(
        controller: tree,
        viewportWidth: width,
        nameWidth: names,
        rowHeight: viewStyle.rowHeight,
      );

  // End of the name of [item] and the values after it in canvas pixels on
  // [tree] in a view [viewport] wide, cut where the canvas cuts them, with
  // a gap so lines stop short of the text.
  double _nameEnd(
    _Side tree,
    double viewport,
    TreeRowItem item,
    Map<int, String> values,
  ) {
    final TreeViewController controller = tree.tree;
    final bool isBold = controller.isSelected &&
        viewStyle.showSelection &&
        controller.selectedNodes.contains(item.node);
    final double right = tree.contentWidth(viewport) -
        tree.geometry.marksWidth -
        SeguiSpacing.xs;
    final double end = treeTipNameEnd(
      controller: controller,
      geometry: tree.geometry,
      viewStyle: viewStyle,
      labelStyle: labelStyle,
      measure: _spanWidth,
      x: item.x,
      label: item.label,
      isFolded: item.isFolded,
      foldHeight: (item.foldBottom ?? 0) - (item.foldTop ?? 0),
      tips: item.tips,
      isBold: isBold,
      values: values[item.node],
      valueStyle: valueStyle,
      right: right,
    );
    return end + SeguiSpacing.sm;
  }

  double _spanWidth(InlineSpan span) => _widths.putIfAbsent(span, () {
        final TextPainter painter = TextPainter(
          text: span,
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
          maxLines: 1,
        )..layout();
        final double width = painter.width;
        painter.dispose();
        return width;
      });

  @override
  bool shouldRepaint(TangleLinkPainter oldDelegate) => true;
}

// One tree of a tangle as scrolled now.
class _Side {
  _Side({
    required this.tree,
    required ScrollController vertical,
    required ScrollController horizontal,
    required this.geometry,
    required this.height,
  })  : top = vertical.shownOffset,
        left = horizontal.shownOffset;

  final TreeViewController tree;
  final TreeGeometry geometry;
  final double height;

  /// Scroll offsets down and across.
  final double top;
  final double left;

  /// Width of the scrolled content in a view [viewport] wide.
  double contentWidth(double viewport) => math.max(geometry.width, viewport);

  /// Tips and folded clades on the rows in view, by row.
  Map<int, TreeRowItem> visibleItems() {
    final int count = geometry.rowCount;
    if (count == 0) return const {};
    final int first = geometry.rowAt(top).floor().clamp(0, count - 1);
    final int last = geometry.rowAt(top + height).ceil().clamp(0, count - 1);
    final Map<int, TreeRowItem> items = {};
    for (int page = first ~/ TreeRowCache.pageRows;
        page <= last ~/ TreeRowCache.pageRows;
        page++) {
      final TreeRowPage? rows = tree.rows.pageAt(page);
      if (rows == null) continue;
      for (final TreeRowItem item in rows.items) {
        if (item.row >= first && item.row <= last) items[item.row] = item;
      }
    }
    return items;
  }

  /// Values drawn after the names of nodes on the rows in view, by node.
  Map<int, String> visibleValues() {
    final int count = geometry.rowCount;
    if (count == 0) return const {};
    final int first = geometry.rowAt(top).floor().clamp(0, count - 1);
    final int last = geometry.rowAt(top + height).ceil().clamp(0, count - 1);
    return {
      for (int page = first ~/ TreeRowCache.pageRows;
          page <= last ~/ TreeRowCache.pageRows;
          page++)
        if (tree.rows.pageAt(page) case final TreeRowPage rows)
          for (final TreeNodeMark mark in rows.marks)
            if (mark.text case final String text) mark.node: text,
    };
  }
}
