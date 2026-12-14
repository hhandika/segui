import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

/// Timescale columns for tree positions `xMin..xMax` of a tree `treeWidth`
/// pixels wide: from and to positions, and color.
typedef TreeShadeBuilder = List<(double, double, Color)> Function(
  double xMin,
  double xMax,
  double treeWidth,
);

/// Pixel layout of the tree for a viewport [viewportWidth] wide.
///
/// The name column fits the longest tip name ([nameWidth]), up to a share
/// of the view; clade bars ([markColumns]) come after it, and branches
/// fill the rest, spread by the zoom.
class TreeGeometry {
  TreeGeometry({
    required TreeViewController controller,
    required double viewportWidth,
    required double nameWidth,
    double rowHeight = SeguiTreeLayout.row,
    double bottomSpace = 0,
    double topSpace = 0,
    List<double> markColumns = const [],
  }) : this._(
          controller,
          viewportWidth,
          math.min(nameWidth, viewportWidth * SeguiTreeLayout.nameShareMax),
          rowHeight,
          bottomSpace,
          topSpace,
          markColumns,
        );

  TreeGeometry._(
    TreeViewController controller,
    double viewportWidth,
    this.namesWidth,
    this.rowHeight,
    this.bottomSpace,
    this.topSpace,
    this.markColumns,
  )   : marksWidth = markColumns.fold(0.0, (sum, w) => sum + w),
        treeWidth = math.max(
              0.0,
              viewportWidth -
                  namesWidth -
                  markColumns.fold(0.0, (sum, w) => sum + w) -
                  SeguiTreeLayout.inset * 2,
            ) *
            controller.stretch,
        rowCount = controller.rowCount {
    final (double min, double max) = controller.xRange;
    scale = TreeScaleMap(
      min: min,
      max: max,
      width: treeWidth,
      inset: SeguiTreeLayout.inset,
    );
  }

  final double treeWidth;

  /// Width of the name column.
  final double namesWidth;

  /// Width of each clade bar column after the names, with its gap and
  /// widest label, and of all of them.
  final List<double> markColumns;
  final double marksWidth;
  final int rowCount;

  /// Height of one tip row.
  final double rowHeight;

  /// Room below the last row and above the first, so a scale bar there
  /// never covers a branch.
  final double bottomSpace;
  final double topSpace;
  late final TreeScaleMap scale;

  double get width =>
      treeWidth + SeguiTreeLayout.inset * 2 + namesWidth + marksWidth;
  double get height => topSpace + rowCount * rowHeight + bottomSpace;

  /// Row at content y [dy], which may be outside the rows.
  double rowAt(double dy) => (dy - topSpace) / rowHeight;

  /// Vertical center of [row].
  double rowCenter(int row) => yCenter(row.toDouble());

  /// Vertical center of exact height [y] in rows, which may fall between
  /// rows for internal nodes.
  double yCenter(double y) => topSpace + y * rowHeight + rowHeight / 2;
}

/// Quarter turns that draw [shape] with the rectangular canvas: vertical
/// trees turn it so the root sits at the top, or at the bottom for
/// [TreeViewShape.verticalUp].
int treeQuarterTurns(TreeViewShape shape) => switch (shape) {
      TreeViewShape.vertical => 1,
      TreeViewShape.verticalUp => 3,
      _ => 0,
    };

/// Room for the longest tip name of [summary] in bold, as at the cursor,
/// with the gap after the tip and the padding before the edge.
double treeNameWidth(
  BuildContext context,
  TreeSummary summary, [
  TreeViewStyle viewStyle = const TreeViewStyle(),
]) {
  // Without names, the branches take the whole width.
  if (!viewStyle.showTipNames) return 0;
  final TreeCanvasStyle style =
      TreeCanvasStyle.of(Theme.of(context)).withTips(viewStyle);
  final TextPainter painter = TextPainter(
    text: TextSpan(
      text: summary.longestTip,
      // Italic text can run a little wider.
      style: style.labelStyle.copyWith(
        fontWeight: FontWeight.bold,
        fontStyle: viewStyle.italicRule == TreeItalicRule.off
            ? null
            : FontStyle.italic,
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final double width = painter.width + SeguiSpacing.xs * 2;
  painter.dispose();
  return width;
}

/// Width of each clade bar column of [marks], counted outward from the tip
/// names: the gap before it, the bar, and its widest label.
List<double> treeMarkColumns(
  BuildContext context,
  List<TreeCladeMark> marks, [
  TreeViewStyle viewStyle = const TreeViewStyle(),
]) {
  final List<double> columns = [];
  final TextStyle labelStyle =
      TreeCanvasStyle.of(Theme.of(context)).withTips(viewStyle).labelStyle;
  final TextScaler scaler = MediaQuery.textScalerOf(context);
  for (final TreeCladeMark mark in marks) {
    if (mark.style != TreeMarkStyle.label) continue;
    while (columns.length <= mark.column) {
      columns.add(SeguiTreeLayout.cladeBarGap + SeguiTreeLayout.cladeBar);
    }
    double label = 0;
    if (mark.label.isNotEmpty) {
      final TextPainter painter = TextPainter(
        text: TextSpan(text: mark.label, style: labelStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      label = SeguiSpacing.xs + painter.width;
      painter.dispose();
    }
    columns[mark.column] = math.max(
      columns[mark.column],
      SeguiTreeLayout.cladeBarGap + SeguiTreeLayout.cladeBar + label,
    );
  }
  return columns;
}

/// Branches, layer values, and tip names of the rows in view. Scrolls both
/// ways; only the visible rows are drawn. Ctrl or Cmd with the wheel, and
/// pinching, zoom around the pointer.
class TreeCanvas extends StatefulWidget {
  const TreeCanvas({
    super.key,
    required this.controller,
    required this.vertical,
    required this.horizontal,
    required this.nameWidth,
    this.markColumns = const [],
    this.matches = const {},
    this.viewStyle = const TreeViewStyle(),
    this.onRowHeight,
    this.shades,
    this.onNodeLongPress,
    this.onTipEdit,
    this.mirrored = false,
    this.branchColors = const {},
    this.arcs = const [],
  });

  final TreeViewController controller;
  final ScrollController vertical;
  final ScrollController horizontal;

  /// Draws the tree with the root on the right, for the second of two
  /// trees side by side.
  final bool mirrored;

  /// Branch colors by node, such as clades the other tree groups
  /// differently.
  final Map<int, Color> branchColors;

  /// Lines from moved clades to where the other tree puts them.
  final List<TreeArc> arcs;

  /// Room for the longest tip name, from [treeNameWidth].
  final double nameWidth;

  /// Clade bar columns after the names, as [treeMarkColumns] gives them.
  final List<double> markColumns;

  /// Row height, branch width, node bars, and axis style.
  final TreeViewStyle viewStyle;

  /// Asks for a new row height, keeping viewport y [anchorY] in place.
  final void Function(double height, double anchorY)? onRowHeight;

  /// Tips matching the find text.
  final Set<int> matches;

  /// Timescale columns behind the tree for positions `xMin..xMax` of a
  /// tree `treeWidth` pixels wide: from and to positions, and color.
  final TreeShadeBuilder? shades;

  /// Runs after a long press selects a node, such as to open its actions.
  final VoidCallback? onNodeLongPress;

  /// Runs when the selected tip is clicked again, such as to edit its name.
  final VoidCallback? onTipEdit;

  @override
  State<TreeCanvas> createState() => _TreeCanvasState();
}

class _TreeCanvasState extends State<TreeCanvas> {
  // Touch points in view, for two-finger pinches.
  final Map<int, Offset> _touches = {};
  double? _pinchDistance;
  double _pinchZoom = treeZoomMin;
  double _panZoomStart = treeZoomMin;
  // Fingers set further apart up and down than across pinch row height.
  bool _isRowPinch = false;
  double _pinchRowHeight = SeguiTreeLayout.row;
  final TreeEmptyDoubleTap _doubleTap = TreeEmptyDoubleTap();

  TreeViewController get controller => widget.controller;

  bool get _isPinching => _touches.length >= 2;

  // Viewport x of a point on the scrolled content.
  double _viewportX(Offset local) => local.dx - widget.horizontal.shownOffset;

  // Viewport y of a point on the scrolled content.
  double _viewportY(Offset local) => local.dy - widget.vertical.shownOffset;

  // Ctrl or Cmd with the wheel zooms across; with Shift too, it makes rows
  // taller or shorter.
  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final HardwareKeyboard keys = HardwareKeyboard.instance;
    if (!keys.isControlPressed && !keys.isMetaPressed) return;
    final bool isRows = keys.isShiftPressed;
    // Registered before the scroll views, so they do not scroll as well.
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final PointerScrollEvent scroll = event as PointerScrollEvent;
      // Some platforms turn Shift with the wheel into sideways scrolling.
      final double delta = scroll.scrollDelta.dy != 0
          ? scroll.scrollDelta.dy
          : scroll.scrollDelta.dx;
      if (delta == 0) return;
      final double factor = math.exp(-delta / 200);
      if (isRows) {
        widget.onRowHeight?.call(
          widget.viewStyle.rowHeight * factor,
          _viewportY(scroll.localPosition),
        );
        return;
      }
      controller.setZoom(
        controller.zoom * factor,
        anchorX: _viewportX(scroll.localPosition),
      );
    });
  }

  void _onDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) return;
    final bool wasPinching = _isPinching;
    _touches[event.pointer] = event.position;
    if (_isPinching != wasPinching) setState(_startPinch);
  }

  void _onMove(PointerMoveEvent event) {
    if (!_touches.containsKey(event.pointer)) return;
    _touches[event.pointer] = event.position;
    final double? start = _pinchDistance;
    if (!_isPinching || start == null || start == 0) return;
    final (double distance, Offset middle) = _pinchSpan();
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    final Offset? at = box?.globalToLocal(middle);
    if (_isRowPinch) {
      widget.onRowHeight?.call(
        _pinchRowHeight * distance / start,
        at?.dy ?? 0,
      );
      return;
    }
    controller.setZoom(_pinchZoom * distance / start, anchorX: at?.dx);
  }

  void _onUp(PointerEvent event) {
    if (_touches.remove(event.pointer) == null) return;
    if (!_isPinching) setState(() => _pinchDistance = null);
  }

  void _startPinch() {
    _pinchDistance = _pinchSpan().$1;
    _pinchZoom = controller.zoom;
    _pinchRowHeight = widget.viewStyle.rowHeight;
    // Measured in the canvas's own axes, which turn with vertical trees.
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    final List<Offset> points = [
      for (final Offset point in _touches.values.take(2))
        box?.globalToLocal(point) ?? point,
    ];
    final Offset span = points[0] - points[1];
    _isRowPinch = widget.onRowHeight != null && span.dy.abs() > span.dx.abs();
  }

  // Distance between the first two touches and the point between them.
  (double, Offset) _pinchSpan() {
    final List<Offset> points = _touches.values.take(2).toList();
    return ((points[0] - points[1]).distance, (points[0] + points[1]) / 2);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TreeCanvasStyle style =
        TreeCanvasStyle.of(theme).withTips(widget.viewStyle);
    return LayoutBuilder(
      builder: (context, constraints) {
        final double barSpace = controller.cladogram
            ? 0
            : scaleBarSpace(
                widget.viewStyle,
                style,
                MediaQuery.textScalerOf(context),
              );
        final TreeGeometry geometry = TreeGeometry(
          controller: controller,
          viewportWidth: constraints.maxWidth,
          nameWidth: widget.nameWidth,
          markColumns: widget.markColumns,
          rowHeight: widget.viewStyle.rowHeight,
          bottomSpace: widget.viewStyle.scaleBarTop ? 0 : barSpace,
          topSpace: widget.viewStyle.scaleBarTop ? barSpace : 0,
        );
        // Scrolling would fight a two-finger pinch.
        final ScrollPhysics? physics =
            _isPinching ? const NeverScrollableScrollPhysics() : null;
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          // The vertical scroll view sits inside the horizontal one, so its
          // scrollbar listens one level down and stays at the viewport edge.
          child: Scrollbar(
            controller: widget.vertical,
            notificationPredicate: (notification) => notification.depth == 1,
            child: Scrollbar(
              controller: widget.horizontal,
              child: SingleChildScrollView(
                controller: widget.horizontal,
                scrollDirection: Axis.horizontal,
                physics: physics,
                child: SizedBox(
                  width: math.max(geometry.width, constraints.maxWidth),
                  child: SingleChildScrollView(
                    controller: widget.vertical,
                    physics: physics,
                    // Inside the scroll views, so wheel zoom claims the
                    // event before they scroll.
                    child: Listener(
                      onPointerSignal: _onSignal,
                      onPointerDown: _onDown,
                      onPointerMove: _onMove,
                      onPointerUp: _onUp,
                      onPointerCancel: _onUp,
                      onPointerPanZoomStart: (_) =>
                          _panZoomStart = controller.zoom,
                      onPointerPanZoomUpdate: (event) {
                        if (event.scale == 1) return;
                        controller.setZoom(
                          _panZoomStart * event.scale,
                          anchorX: _viewportX(event.localPosition),
                        );
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) =>
                            _tap(geometry, details.localPosition),
                        onLongPressStart: widget.onNodeLongPress == null
                            ? null
                            : (details) =>
                                _longPress(geometry, details.localPosition),
                        child: CustomPaint(
                          // At least the view tall, so gestures below a
                          // short tree still reach the canvas.
                          size: Size(
                            geometry.width,
                            math.max(geometry.height, constraints.maxHeight),
                          ),
                          painter: TreePainter(
                            controller: controller,
                            geometry: geometry,
                            vertical: widget.vertical,
                            horizontal: widget.horizontal,
                            viewportHeight: constraints.maxHeight,
                            viewportWidth: constraints.maxWidth,
                            style: style,
                            viewStyle: widget.viewStyle,
                            matches: widget.matches,
                            textScaler: MediaQuery.textScalerOf(context),
                            shades: widget.shades,
                            mirrored: widget.mirrored,
                            branchColors: widget.branchColors,
                            arcs: widget.arcs,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // A point on a mirrored canvas as it would be on an unmirrored one.
  Offset _unmirror(TreeGeometry geometry, Offset position) {
    if (!widget.mirrored) return position;
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    final double viewport = box?.size.width ?? geometry.width;
    final double width = math.max(geometry.width, viewport);
    return Offset(width - position.dx, position.dy);
  }

  // Selects the node nearest the tap on its row. Tapping the selected node
  // again folds or unfolds it; tapping away from every node clears the
  // selection.
  void _tap(TreeGeometry geometry, Offset position) {
    position = _unmirror(geometry, position);
    final int? node = nodeAt(
      controller,
      geometry,
      position,
      shape: widget.viewStyle.shape,
    );
    final HardwareKeyboard keys = HardwareKeyboard.instance;
    // Ctrl or Cmd, or Select multiple, add nodes to the selection.
    final bool isAdding =
        controller.isMultiSelect || keys.isControlPressed || keys.isMetaPressed;
    if (node == null) {
      if (!isAdding) controller.clearSelection();
      // Double-tapping empty space fits the tree; taps on nodes keep
      // selecting and folding.
      if (_doubleTap.tap(position)) controller.fit();
      return;
    }
    _doubleTap.reset();
    if (isAdding) {
      controller.toggleSelected(node);
    } else if (node == controller.cursor && controller.isSelected) {
      final TreeNodeInfo? info = controller.cursorInfo;
      if (info == null) return;
      info.isLeaf ? widget.onTipEdit?.call() : controller.toggleFold(node);
    } else {
      controller.select(node, reveal: false);
    }
  }

  // Selects the pressed node and opens its actions.
  void _longPress(TreeGeometry geometry, Offset position) {
    position = _unmirror(geometry, position);
    final int? node = nodeAt(
      controller,
      geometry,
      position,
      shape: widget.viewStyle.shape,
    );
    if (node == null) return;
    controller.select(node, reveal: false);
    widget.onNodeLongPress?.call();
  }
}

/// Tells when a tap on empty space follows another one close by in time
/// and place, as a double tap, without delaying single taps on nodes.
class TreeEmptyDoubleTap {
  DateTime? _at;
  Offset? _where;

  /// Records a tap at [position], returning whether it completes a double
  /// tap.
  bool tap(Offset position, {DateTime? now}) {
    final DateTime time = now ?? DateTime.now();
    final DateTime? at = _at;
    final Offset? where = _where;
    final bool isDouble = at != null &&
        where != null &&
        time.difference(at) <= kDoubleTapTimeout &&
        (position - where).distance <= kDoubleTapSlop;
    if (isDouble) {
      reset();
    } else {
      _at = time;
      _where = position;
    }
    return isDouble;
  }

  /// Forgets the last tap.
  void reset() {
    _at = null;
    _where = null;
  }
}

/// Node whose branch is drawn nearest [position], within a tap radius,
/// or null when none is that close or the rows have not loaded. A tap on a
/// branch picks the node it leads to, one on the line joining clades picks
/// their parent, and one on a tip's name picks the tip.
int? nodeAt(
  TreeViewController controller,
  TreeGeometry geometry,
  Offset position, {
  TreeViewShape shape = TreeViewShape.rectangular,
}) {
  final int row = geometry.rowAt(position.dy).floor();
  if (row < 0 || row >= controller.rowCount) return null;
  final int center = row ~/ TreeRowCache.pageRows;
  // Neighbor pages hold branches that end just past the tapped page.
  final List<TreeRowPage> pages = [
    for (int page = math.max(0, center - 1); page <= center + 1; page++)
      if (controller.rows.pageAt(page) case final TreeRowPage rows) rows,
  ];
  if (pages.isEmpty) return null;
  final bool isAngled =
      shape == TreeViewShape.slanted || shape == TreeViewShape.curved;
  final TreeScaleMap scale = geometry.scale;
  int? nearest;
  double best = SeguiTreeLayout.shapeTapRadius;
  double bestEnd = double.infinity;
  // Ties go to the node drawn nearest, so a tap on a node picks it rather
  // than the branches starting there.
  void consider(int node, double distance, Offset end) {
    final double toEnd = (position - end).distance;
    final bool isTie = (distance - best).abs() < 0.5;
    if (distance > best + 0.5 || (isTie && toEnd >= bestEnd)) return;
    if (distance > SeguiTreeLayout.shapeTapRadius) return;
    best = math.min(best, distance);
    bestEnd = toEnd;
    nearest = node;
  }

  for (final TreeRowPage page in pages) {
    final Set<int> tips = {
      for (final TreeRowItem item in page.items) item.node
    };
    for (final TreeBranch branch in page.branches) {
      final double y = geometry.yCenter(branch.y);
      final double x2 = scale.toPixel(branch.to);
      final double x1 = branch.isRoot
          ? x2 - SeguiTreeLayout.inset / 2
          : scale.toPixel(branch.from);
      final double? parentY = branch.parentY;
      final Offset start = isAngled && parentY != null
          ? Offset(x1, geometry.yCenter(parentY))
          : Offset(x1, y);
      final bool isOnName = tips.contains(branch.node) &&
          position.dx > x2 &&
          (position.dy - y).abs() <= geometry.rowHeight / 2;
      final Offset end = Offset(x2, y);
      consider(
        branch.node,
        isOnName ? 0 : segmentDistance(position, start, end),
        isOnName ? position : end,
      );
    }
    if (isAngled) continue;
    for (final TreeConnector c in page.connectors) {
      final double x = scale.toPixel(c.x);
      final Offset top = Offset(x, geometry.yCenter(c.topY));
      final Offset bottom = Offset(x, geometry.yCenter(c.bottomY));
      // The connector's node sits midway along it.
      consider(
          c.node, segmentDistance(position, top, bottom), (top + bottom) / 2);
    }
  }
  return nearest;
}

/// Distance from [point] to the line segment from [a] to [b].
double segmentDistance(Offset point, Offset a, Offset b) {
  final Offset ab = b - a;
  final double length = ab.distanceSquared;
  if (length == 0) return (point - a).distance;
  final Offset ap = point - a;
  final double t = ((ap.dx * ab.dx + ap.dy * ab.dy) / length).clamp(0.0, 1.0);
  return (point - (a + ab * t)).distance;
}

/// Tip name [spans] in [style], with italic runs.
TextSpan tipTextSpan(List<TreeTipSpan> spans, TextStyle style) => TextSpan(
      style: style,
      children: [
        for (final TreeTipSpan span in spans)
          TextSpan(
            text: span.text,
            style: span.isItalic
                ? const TextStyle(fontStyle: FontStyle.italic)
                : null,
          ),
      ],
    );

/// A line on one tree from a moved clade, at height [fromY] in rows, to
/// where the other tree puts it, at [toY].
class TreeArc {
  const TreeArc({required this.fromY, required this.toY});

  final double fromY;
  final double toY;
}

/// Colors for drawing a tree, from the theme.
class TreeCanvasStyle {
  const TreeCanvasStyle({
    required this.branch,
    required this.cursor,
    required this.cursorRow,
    required this.layerText,
    required this.text,
    required this.folded,
    required this.match,
    required this.scheme,
    required this.conflict,
    required this.unresolved,
    required this.colors,
    required this.labelStyle,
    required this.valueStyle,
  });

  factory TreeCanvasStyle.of(ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle base = theme.textTheme.bodySmall!;
    return TreeCanvasStyle(
      branch: scheme.onSurfaceVariant,
      cursor: scheme.primary,
      cursorRow: scheme.primary.withValues(alpha: 0.12),
      layerText: scheme.tertiary,
      text: scheme.onSurface,
      folded: scheme.primary,
      match: scheme.tertiaryContainer,
      scheme: scheme,
      conflict: scheme.error,
      unresolved: scheme.outline,
      colors: SeguiColors.fromTheme(theme),
      labelStyle: base.copyWith(color: scheme.onSurface),
      valueStyle: theme.textTheme.labelSmall!.copyWith(color: scheme.tertiary),
    );
  }

  final Color branch;
  final Color cursor;
  final Color cursorRow;
  final Color layerText;
  final Color text;
  final Color folded;
  final Color match;

  /// Clades the other tree groups differently, and those it leaves
  /// unresolved.
  final Color conflict;
  final Color unresolved;

  /// Theme colors node bars can take.
  final ColorScheme scheme;
  final SeguiColors colors;
  final TextStyle labelStyle;
  final TextStyle valueStyle;

  /// The same colors with tip names sized and weighted by [viewStyle].
  TreeCanvasStyle withTips(TreeViewStyle viewStyle) => TreeCanvasStyle(
        branch: branch,
        cursor: cursor,
        cursorRow: cursorRow,
        layerText: layerText,
        text: text,
        folded: folded,
        match: match,
        scheme: scheme,
        conflict: conflict,
        unresolved: unresolved,
        colors: colors,
        labelStyle: labelStyle.copyWith(
          fontSize: viewStyle.tipFontSize,
          fontWeight: viewStyle.boldTips ? FontWeight.bold : null,
        ),
        valueStyle: valueStyle,
      );

  /// Branch color for a layer value from 0 to 1.
  Color branchColor(double t) =>
      colors.heatmapAt(t) ?? Color.lerp(branch, cursor, t)!;

  /// Node bar fill for [color], with the branch color value [t] when bars
  /// follow the branch colors.
  Color barColor(TreeBarColor color, double? t) => switch (color) {
        TreeBarColor.primary => scheme.primary,
        TreeBarColor.secondary => scheme.secondary,
        TreeBarColor.tertiary => scheme.tertiary,
        TreeBarColor.error => scheme.error,
        TreeBarColor.branch => t == null ? scheme.primary : branchColor(t),
      };
}

/// Draws a node support symbol of [shape] centered on [center], [size]
/// pixels wide: filled for strong support, an outline over [background]
/// for weak support, so branches do not show through.
void paintNodeSymbol(
  Canvas canvas,
  Offset center,
  TreeNodeShape shape, {
  required bool isStrong,
  required Color color,
  required Color background,
  double size = SeguiTreeLayout.nodeSymbol,
}) {
  final double r = size / 2;
  final Path path = switch (shape) {
    TreeNodeShape.circle => Path()
      ..addOval(Rect.fromCircle(center: center, radius: r)),
    TreeNodeShape.square => Path()
      ..addRect(Rect.fromCenter(center: center, width: size, height: size)),
    TreeNodeShape.diamond => Path()
      ..moveTo(center.dx, center.dy - r)
      ..lineTo(center.dx + r, center.dy)
      ..lineTo(center.dx, center.dy + r)
      ..lineTo(center.dx - r, center.dy)
      ..close(),
    TreeNodeShape.triangle => Path()
      ..moveTo(center.dx, center.dy - r)
      ..lineTo(center.dx + r, center.dy + r)
      ..lineTo(center.dx - r, center.dy + r)
      ..close(),
  };
  canvas.drawPath(path, Paint()..color = isStrong ? color : background);
  if (!isStrong) {
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = SeguiTreeLayout.branch,
    );
  }
}

/// Draws the rows in view of a tree, from pages read through the
/// controller's row cache.
class TreePainter extends CustomPainter {
  TreePainter({
    required this.controller,
    required this.geometry,
    required this.vertical,
    required this.horizontal,
    required this.viewportHeight,
    required this.viewportWidth,
    required this.style,
    required this.viewStyle,
    required this.matches,
    required this.textScaler,
    this.shades,
    this.mirrored = false,
    this.branchColors = const {},
    this.arcs = const [],
  }) : super(
          repaint: Listenable.merge([vertical, horizontal, controller.rows]),
        );

  final TreeViewController controller;
  final TreeGeometry geometry;
  final ScrollController vertical;
  final ScrollController horizontal;
  final double viewportHeight;
  final double viewportWidth;
  final TreeCanvasStyle style;
  final TreeViewStyle viewStyle;
  final Set<int> matches;
  final TextScaler textScaler;

  /// Timescale columns behind the tree, for the positions in view.
  final TreeShadeBuilder? shades;

  /// Draws the root on the right, with names still reading left to right.
  final bool mirrored;

  /// Branch colors by node, over layer colors.
  final Map<int, Color> branchColors;

  /// Lines from moved clades to where the other tree puts them.
  final List<TreeArc> arcs;

  @override
  void paint(Canvas canvas, Size size) {
    if (!mirrored) {
      _paintTree(canvas, size);
      return;
    }
    canvas
      ..save()
      ..translate(size.width, 0)
      ..scale(-1, 1);
    _paintTree(canvas, size);
    canvas.restore();
  }

  void _paintTree(Canvas canvas, Size size) {
    final double rowHeight = geometry.rowHeight;
    final double top = vertical.shownOffset;
    final int rowCount = geometry.rowCount;
    if (rowCount == 0) return;
    final int first = geometry.rowAt(top).floor().clamp(0, rowCount - 1);
    final int last =
        geometry.rowAt(top + viewportHeight).ceil().clamp(0, rowCount - 1);
    final TreeScaleMap scale = geometry.scale;
    final bool hasAxis = !controller.cladogram;

    // Timescale shading, behind everything.
    final double left = horizontal.shownOffset;
    for (final (double from, double to, Color color) in shades?.call(
          scale.toValue(left),
          scale.toValue(left + viewportWidth),
          geometry.treeWidth,
        ) ??
        const <(double, double, Color)>[]) {
      canvas.drawRect(
        Rect.fromLTRB(
          scale.toPixel(from),
          top,
          scale.toPixel(to),
          top + viewportHeight,
        ),
        Paint()..color = color,
      );
    }

    // Grid lines at the axis steps, behind everything.
    if (hasAxis && viewStyle.showGrid) {
      final Paint grid = Paint()
        ..color = style.scheme.outlineVariant
        ..strokeWidth = SeguiStroke.thin;
      for (final (double value, String _) in treeAxisTicks(
        scale,
        ageTop: treeAgeTop(controller),
      )) {
        final double x = scale.toPixel(value);
        canvas.drawLine(
          Offset(x, top),
          Offset(x, top + viewportHeight),
          grid,
        );
      }
    }

    // Centered on each selected node, which may sit between rows.
    // Selection highlights only while a node is selected and shown.
    final bool showCursor = controller.isSelected && viewStyle.showSelection;
    final Set<int> selected =
        showCursor ? controller.selectedNodes.toSet() : const {};
    for (final int node in selected) {
      final double? y = node == controller.cursor
          ? controller.cursorInfo?.y
          : controller.source.nodeInfo(node)?.y;
      if (y == null || y < first - 1 || y > last + 1) continue;
      canvas.drawRect(
        Rect.fromLTWH(
          0,
          geometry.yCenter(y) - rowHeight / 2,
          size.width,
          rowHeight,
        ),
        Paint()..color = style.cursorRow,
      );
    }

    // Labels stop short of the right edge, cut with an ellipsis, and short
    // of clade bars and conflict lines.
    final double arcRoom = arcs.isEmpty ? 0 : SeguiTreeLayout.arcRoom;
    final double barsLeft = size.width - arcRoom - geometry.marksWidth;
    final double right = barsLeft - SeguiSpacing.xs;
    final List<TreeCladeMark> cladeMarks =
        controller.hasCladeMarks ? controller.cladeMarks : const [];
    // Marks past the names end after the tree's longest name, or their
    // own rows' longest name, never past the room kept for clade bars.
    final double treeNamesEnd = cladeMarks.isEmpty
        ? right
        : math.min(_namesEnd(controller.tipNameFrontier), right);
    double namesEndOf(TreeCladeMark mark) => mark.alignTo == TreeMarkAlign.tree
        ? treeNamesEnd
        : math.min(_namesEnd(mark.nameTips), right);
    // Shaded boxes behind boxed clades, from the node to the farthest tip
    // or past the names.
    final double boxPad = rowHeight * SeguiTreeLayout.cladeBoxPad;
    for (final TreeCladeMark mark in cladeMarks) {
      if (mark.style != TreeMarkStyle.box) continue;
      if (mark.bottomY < first - 1 || mark.topY > last + 1) continue;
      final double boxLeft = scale.toPixel(mark.x) - boxPad;
      final double boxRight = mark.reach == TreeBoxReach.tips
          ? scale.toPixel(mark.tipsX) + boxPad
          : namesEndOf(mark);
      final double boxTop = geometry.yCenter(mark.topY) - rowHeight / 2;
      final double boxBottom = geometry.yCenter(mark.bottomY) + rowHeight / 2;
      final double corner = math.min(boxRight - boxLeft, boxBottom - boxTop) /
          2 *
          mark.radius.clamp(0, 100) /
          100;
      canvas.drawRRect(
        RRect.fromLTRBR(
          boxLeft,
          boxTop,
          boxRight,
          boxBottom,
          Radius.circular(math.max(0, corner)),
        ),
        Paint()
          ..color = Color(mark.color)
              .withValues(alpha: SeguiTreeLayout.cladeBoxOpacity),
      );
    }
    // Branch colors of highlighted clades, later marks over earlier ones.
    final Map<int, Color> highlights = {
      for (final TreeCladeMark mark in cladeMarks)
        if (mark.style == TreeMarkStyle.branches)
          for (final int node in mark.nodes) node: Color(mark.color),
    };

    final List<TreeRowPage> pages = [
      for (int page = first ~/ TreeRowCache.pageRows;
          page <= last ~/ TreeRowCache.pageRows;
          page++)
        if (controller.rows.pageAt(page) case final TreeRowPage rows) rows,
    ];
    final Map<int, TreeNodeMark> marks = {
      for (final TreeRowPage page in pages)
        for (final TreeNodeMark mark in page.marks) mark.node: mark,
    };
    Paint paintFor(int node) {
      final bool isSelected = selected.contains(node);
      final Color? highlight = highlights[node];
      final double? t = marks[node]?.color;
      return Paint()
        ..color = isSelected
            ? style.cursor
            : (highlight ??
                branchColors[node] ??
                (t == null ? style.branch : style.branchColor(t)))
        ..strokeWidth = isSelected
            ? viewStyle.branchWidth + SeguiTreeLayout.branchSelectedExtra
            : highlight != null
                ? viewStyle.branchWidth + SeguiTreeLayout.branchMarkedExtra
                : viewStyle.branchWidth
        ..strokeCap = StrokeCap.square;
    }

    // Node bars, such as 95% HPD intervals, behind the branches.
    final double half = rowHeight * viewStyle.barThickness / 2;
    for (final TreeRowPage page in pages) {
      for (final TreeBranch b in page.branches) {
        if (b.row < first || b.row > last) continue;
        final TreeNodeMark? mark = marks[b.node];
        final double? from = mark?.barFrom;
        final double? to = mark?.barTo;
        if (from == null || to == null) continue;
        final double y = geometry.yCenter(b.y);
        final Color color = style.barColor(viewStyle.barColor, mark?.color);
        canvas.drawRRect(
          RRect.fromLTRBR(
            scale.toPixel(from),
            y - half,
            math.max(scale.toPixel(to), scale.toPixel(from) + 2),
            y + half,
            Radius.circular(half / 2),
          ),
          Paint()..color = color.withValues(alpha: viewStyle.barOpacity),
        );
      }
    }

    // Connectors may reach far past the view; draw only the visible part.
    final double clipTop = geometry.yCenter(first - 1.5);
    final double clipBottom = geometry.yCenter(last + 1.5);
    // Slanted and curved trees join each node to its parent directly.
    final bool isAngled = viewStyle.shape == TreeViewShape.slanted ||
        viewStyle.shape == TreeViewShape.curved;
    for (final TreeRowPage page in isAngled ? const <TreeRowPage>[] : pages) {
      for (final TreeConnector c in page.connectors) {
        final double x = scale.toPixel(c.x);
        final double y1 = math.max(geometry.yCenter(c.topY), clipTop);
        final double y2 = math.min(geometry.yCenter(c.bottomY), clipBottom);
        if (y1 < y2) {
          canvas.drawLine(Offset(x, y1), Offset(x, y2), paintFor(c.node));
        }
      }
    }
    for (final TreeRowPage page in pages) {
      for (final TreeBranch b in page.branches) {
        // An angled branch from a row in view can start far above or below.
        if (!isAngled && (b.row < first || b.row > last)) continue;
        final double y = geometry.yCenter(b.y);
        final double x2 = scale.toPixel(b.to);
        final double x1 =
            b.isRoot ? x2 - SeguiTreeLayout.inset / 2 : scale.toPixel(b.from);
        final double? parentY = b.parentY;
        if (isAngled && parentY != null) {
          final double y1 = geometry.yCenter(parentY);
          final Path path = Path()..moveTo(x1, y1);
          if (viewStyle.shape == TreeViewShape.curved) {
            // Leaves the parent upright and bends into the branch.
            path.quadraticBezierTo(x1, y, x2, y);
          } else {
            path.lineTo(x2, y);
          }
          canvas.drawPath(
            path,
            paintFor(b.node)..style = PaintingStyle.stroke,
          );
        } else {
          canvas.drawLine(Offset(x1, y), Offset(x2, y), paintFor(b.node));
        }
        final String? text =
            viewStyle.showBranchLabels ? marks[b.node]?.text : null;
        final bool isTip = page.items.any((i) => i.node == b.node);
        if (text != null && !isTip) {
          // Above the branch, right before the node and its symbol, when
          // it fits.
          final double end = marks[b.node]?.support == null
              ? x2
              : x2 - SeguiTreeLayout.nodeSymbol / 2;
          final TextPainter value = _text(text, style.valueStyle);
          if (value.width + SeguiSpacing.xs < end - x1) {
            _paintText(
              canvas,
              value,
              Offset(end - value.width - SeguiSpacing.xxs, y - value.height),
            );
          }
        }
      }
    }
    // Support symbols on internal nodes, over the branches.
    for (final TreeRowPage page in pages) {
      for (final TreeBranch b in page.branches) {
        if (b.row < first || b.row > last) continue;
        final TreeSupportClass? support = marks[b.node]?.support;
        if (support == null) continue;
        if (page.items.any((i) => i.node == b.node)) continue;
        paintNodeSymbol(
          canvas,
          Offset(scale.toPixel(b.to), geometry.yCenter(b.y)),
          viewStyle.nodeShape,
          isStrong: support == TreeSupportClass.strong,
          color: paintFor(b.node).color,
          background: style.scheme.surface,
        );
      }
    }
    // Aligned names start after the farthest tip, with dotted leaders.
    final double? alignedX = viewStyle.alignTips
        ? scale.toPixel(controller.tipX) + SeguiSpacing.xs
        : null;
    final Paint leader = Paint()
      ..color = style.branch.withValues(alpha: 0.5)
      ..strokeWidth = SeguiStroke.thin;
    for (final TreeRowPage page in pages) {
      for (final TreeRowItem item in page.items) {
        if (item.row < first || item.row > last) continue;
        final double y = geometry.rowCenter(item.row);
        double x = scale.toPixel(item.x) + SeguiSpacing.xs;
        final bool isCursor = selected.contains(item.node);
        TextStyle labelStyle = style.labelStyle;
        if (isCursor) {
          labelStyle = labelStyle.copyWith(
            color: style.cursor,
            fontWeight: FontWeight.bold,
          );
        }
        if (item.isFolded) {
          const double half = SeguiTreeLayout.row / 3;
          final Path wedge = Path()
            ..moveTo(x - SeguiSpacing.xs, y)
            ..lineTo(x + half * 1.5, y - half)
            ..lineTo(x + half * 1.5, y + half)
            ..close();
          canvas.drawPath(
            wedge,
            Paint()..color = style.folded.withValues(alpha: 0.35),
          );
          x += half * 1.5 + SeguiSpacing.xs;
          if (!viewStyle.showTipNames) continue;
          final String tips = '${item.tips} tips';
          labelStyle = labelStyle.copyWith(color: style.folded);
          final String text =
              item.label.isEmpty ? tips : '${item.label} · $tips';
          _label(
            canvas,
            TextSpan(text: text, style: labelStyle),
            x,
            y,
            right,
            false,
          );
          continue;
        }
        if (!viewStyle.showTipNames) {
          // Without names, matches still show as a mark at the tip.
          if (matches.contains(item.node)) {
            canvas.drawCircle(
              Offset(x, y),
              SeguiTreeLayout.nodeSymbol / 2,
              Paint()..color = style.match,
            );
          }
          continue;
        }
        if (alignedX != null && x < alignedX) {
          paintDottedLine(
            canvas,
            Offset(x, y),
            Offset(alignedX - SeguiSpacing.xs, y),
            leader,
          );
          x = alignedX;
        }
        final double end = _label(
          canvas,
          tipTextSpan(controller.source.tipSpans(item.label), labelStyle),
          x,
          y,
          right,
          matches.contains(item.node),
        );
        final String? values =
            viewStyle.showBranchLabels ? marks[item.node]?.text : null;
        final double valueX = end + SeguiSpacing.md;
        if (values != null && valueX < right) {
          final TextPainter value =
              _text(values, style.valueStyle, maxWidth: right - valueX);
          _paintText(canvas, value, Offset(valueX, y - value.height / 2));
        }
      }
    }
    _paintCladeBars(canvas, cladeMarks, namesEndOf, barsLeft, first, last);
    if (hasAxis && viewStyle.showScaleBar) {
      _paintScaleBar(canvas, top);
    }
    if (arcs.isNotEmpty) _paintArcs(canvas, size, arcRoom);
  }

  // Bars beside the names of labeled clades, after the names [namesEnd]
  // gives and no farther than [maxLeft], in columns outward, with their
  // labels after them. A bar sits past bars of lower columns on rows it
  // shares, so bars never cross.
  void _paintCladeBars(
    Canvas canvas,
    List<TreeCladeMark> cladeMarks,
    double Function(TreeCladeMark) namesEnd,
    double maxLeft,
    int first,
    int last,
  ) {
    final List<double> columns = geometry.markColumns;
    final double rowHeight = geometry.rowHeight;
    final double inset = rowHeight * SeguiTreeLayout.cladeBarInset;
    final List<TreeCladeMark> bars = [
      for (final TreeCladeMark mark in cladeMarks)
        if (mark.style == TreeMarkStyle.label && mark.column < columns.length)
          mark,
    ]..sort((a, b) => a.column.compareTo(b.column));
    final List<double> anchors = [];
    for (int i = 0; i < bars.length; i++) {
      final TreeCladeMark bar = bars[i];
      double anchor = math.min(namesEnd(bar), maxLeft);
      for (int j = 0; j < i; j++) {
        final TreeCladeMark lower = bars[j];
        final bool overlaps = lower.column < bar.column &&
            !(lower.bottomY < bar.topY || lower.topY > bar.bottomY);
        if (overlaps) anchor = math.max(anchor, anchors[j]);
      }
      anchors.add(anchor);
    }
    for (int b = 0; b < bars.length; b++) {
      final TreeCladeMark mark = bars[b];
      if (mark.bottomY < first - 1 || mark.topY > last + 1) continue;
      double x = anchors[b] + SeguiTreeLayout.cladeBarGap;
      for (int i = 0; i < mark.column; i++) {
        x += columns[i];
      }
      final double y1 = geometry.yCenter(mark.topY) - rowHeight / 2 + inset;
      final double y2 = geometry.yCenter(mark.bottomY) + rowHeight / 2 - inset;
      canvas.drawRect(
        Rect.fromLTRB(x, y1, x + SeguiTreeLayout.cladeBar, y2),
        Paint()..color = Color(mark.color),
      );
      if (mark.label.isEmpty) continue;
      final TextPainter label = _text(mark.label, style.labelStyle);
      _paintText(
        canvas,
        label,
        Offset(
          x + SeguiTreeLayout.cladeBar + SeguiSpacing.xs,
          switch (mark.align) {
            TreeLabelAlign.top => y1,
            TreeLabelAlign.center => (y1 + y2) / 2 - label.height / 2,
            TreeLabelAlign.bottom => y2 - label.height,
          },
        ),
      );
    }
  }

  // Lines from each moved clade to where the other tree puts it, in lanes
  // at the right edge so they do not overlap, with an arrow at the target.
  void _paintArcs(Canvas canvas, Size size, double room) {
    final List<TreeArc> sorted = [...arcs]..sort(
        (a, b) => (a.fromY - a.toY).abs().compareTo((b.fromY - b.toY).abs()));
    final List<List<(double, double)>> lanes = [];
    final Paint line = Paint()
      ..color = style.conflict
      ..strokeWidth = SeguiStroke.regular
      ..style = PaintingStyle.stroke;
    final double edge = size.width - room;
    for (final TreeArc arc in sorted) {
      final double a = geometry.yCenter(arc.fromY);
      final double b = geometry.yCenter(arc.toY);
      final double lo = math.min(a, b);
      final double hi = math.max(a, b);
      int lane = lanes.indexWhere(
        (used) => used.every((span) => hi < span.$1 || lo > span.$2),
      );
      if (lane < 0) {
        lanes.add([]);
        lane = lanes.length - 1;
      }
      lanes[lane].add((lo, hi));
      final double reach = math.min(
        room - SeguiSpacing.xs,
        SeguiSpacing.md * (lane + 1),
      );
      final Path path = Path()
        ..moveTo(edge, a)
        ..cubicTo(edge + reach, a, edge + reach, b, edge, b);
      canvas.drawPath(path, line);
      final Path head = Path()
        ..moveTo(edge, b)
        ..lineTo(edge + SeguiSpacing.sm, b - SeguiSpacing.xs)
        ..lineTo(edge + SeguiSpacing.sm, b + SeguiSpacing.xs)
        ..close();
      canvas.drawPath(head, Paint()..color = style.conflict);
    }
  }

  // Paints text at [at], turned back to read left to right on a mirrored
  // canvas.
  void _paintText(Canvas canvas, TextPainter painter, Offset at) {
    if (!mirrored) {
      painter.paint(canvas, at);
      return;
    }
    final double center = at.dx + painter.width / 2;
    canvas
      ..save()
      ..translate(center, 0)
      ..scale(-1, 1)
      ..translate(-center, 0);
    painter.paint(canvas, at);
    canvas.restore();
  }

  // A bar of a round length about a fifth of the view wide, with its
  // length, at the bottom left of the view.
  void _paintScaleBar(Canvas canvas, double top) {
    final TreeScaleMap scale = geometry.scale;
    if (scale.width <= 0 || scale.max <= scale.min) return;
    final double perPixel = (scale.max - scale.min) / scale.width;
    final double length =
        viewStyle.scaleBarLength ?? niceStep(perPixel * viewportWidth / 5);
    final double pixels = length / perPixel;
    final int decimals = viewStyle.axisDecimals ?? treeLengthDecimals(length);
    final TextPainter label = _text(
      treeScaleBarText(length, decimals, viewStyle.axisUnit),
      style.valueStyle.copyWith(color: style.branch),
    );
    final double left = scaleBarLeft(
      viewLeft: horizontal.shownOffset,
      viewWidth: viewportWidth,
      pixels: pixels,
      label: label.size,
      style: viewStyle,
    );
    // At the top, the bar takes the reserved room above the first row.
    final double space = geometry.topSpace;
    final ({double lineY, Offset label}) at = scaleBarLayout(
      left: left,
      bottom: viewStyle.scaleBarTop
          ? top + space - SeguiSpacing.sm + SeguiSpacing.md
          : top + viewportHeight,
      pixels: pixels,
      label: label.size,
      position: viewStyle.scaleBarLabel,
    );
    final double y = at.lineY;
    final Paint line = Paint()
      ..color = style.branch
      ..strokeWidth = viewStyle.branchWidth;
    canvas.drawLine(Offset(left, y), Offset(left + pixels, y), line);
    if (viewStyle.scaleBarEnds) {
      const double end = scaleBarEnd;
      canvas
        ..drawLine(Offset(left, y - end), Offset(left, y + end), line)
        ..drawLine(
          Offset(left + pixels, y - end),
          Offset(left + pixels, y + end),
          line,
        );
    }
    _paintText(canvas, label, at.label);
  }

  // Paints [span] centered on [y] from [x], cut to end by [right]; returns
  // where it ends.
  double _label(
    Canvas canvas,
    InlineSpan span,
    double x,
    double y,
    double right,
    bool isMatch,
  ) {
    if (x >= right) return x;
    final TextPainter painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: right - x);
    final Offset at = Offset(x, y - painter.height / 2);
    if (isMatch) {
      canvas.drawRect(
        (at & painter.size).inflate(SeguiSpacing.xxs),
        Paint()..color = style.match,
      );
    }
    _paintText(canvas, painter, at);
    return x + painter.width;
  }

  // Short dashes from [from] to [to] at [y].
  // Right end of [names] as drawn, or of the tips without names. Widths
  // are measured once per painter.
  double _namesEnd(List<TreeNameTip> names) {
    double end = double.negativeInfinity;
    for (final TreeNameTip name in names) {
      end = math.max(
        end,
        treeTipNameEnd(
          controller: controller,
          geometry: geometry,
          viewStyle: viewStyle,
          labelStyle: style.labelStyle,
          measure: _spanWidth,
          x: name.x,
          label: name.label,
          isFolded: name.isFolded,
          tips: name.tips,
        ),
      );
    }
    if (!end.isFinite) return geometry.scale.toPixel(controller.tipX);
    return end + SeguiSpacing.xs;
  }

  final Map<InlineSpan, double> _widths = {};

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

  TextPainter _text(
    String text,
    TextStyle textStyle, {
    double maxWidth = double.infinity,
  }) {
    return TextPainter(
      text: TextSpan(text: text, style: textStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
  }

  @override
  bool shouldRepaint(TreePainter oldDelegate) => true;
}

/// Scroll offsets of the newest scroll view on a controller. A scroll view
/// being replaced, such as when trees swap sides, stays attached until the
/// end of its frame, and reading `offset` then fails.
extension TreeScrollOffset on ScrollController {
  /// The newest position, or null without a scroll view.
  ScrollPosition? get shownPosition => hasClients ? positions.last : null;

  /// The newest offset, or 0 without a scroll view.
  double get shownOffset => shownPosition?.pixels ?? 0;
}

/// Right end, in canvas pixels, of the name of a tip at position [x]
/// across as [TreePainter] draws it, or of the tip itself without names.
/// [measure] gives the width of a name. Selected names draw [isBold];
/// [values] follow the name; and the name and values are cut at [right].
double treeTipNameEnd({
  required TreeViewController controller,
  required TreeGeometry geometry,
  required TreeViewStyle viewStyle,
  required TextStyle labelStyle,
  required double Function(InlineSpan span) measure,
  required double x,
  required String label,
  required bool isFolded,
  required int tips,
  bool isBold = false,
  String? values,
  TextStyle? valueStyle,
  double right = double.infinity,
}) {
  final TreeScaleMap scale = geometry.scale;
  double start = scale.toPixel(x);
  if (!viewStyle.showTipNames) return start;
  start += SeguiSpacing.xs;
  final TextStyle style =
      isBold ? labelStyle.copyWith(fontWeight: FontWeight.bold) : labelStyle;
  final InlineSpan span;
  if (isFolded) {
    start += SeguiTreeLayout.row / 3 * 1.5 + SeguiSpacing.xs;
    final String count = '$tips tips';
    span = TextSpan(
      text: label.isEmpty ? count : '$label · $count',
      style: style,
    );
  } else {
    // Aligned names start after the farthest tip.
    if (viewStyle.alignTips) {
      start = math.max(start, scale.toPixel(controller.tipX) + SeguiSpacing.xs);
    }
    span = tipTextSpan(controller.source.tipSpans(label), style);
  }
  if (start >= right) return start;
  final double nameEnd = math.min(start + measure(span), right);
  // Folded clades draw no values.
  if (isFolded || values == null || values.isEmpty || valueStyle == null) {
    return nameEnd;
  }
  final double valueX = nameEnd + SeguiSpacing.md;
  if (valueX >= right) return nameEnd;
  return math.min(
    valueX + measure(TextSpan(text: values, style: valueStyle)),
    right,
  );
}

/// Dotted line from [from] to [to], such as a leader to an aligned name.
void paintDottedLine(Canvas canvas, Offset from, Offset to, Paint paint) {
  const double dash = 2;
  const double gap = 3;
  final Offset delta = to - from;
  final double length = delta.distance;
  if (length <= 0) return;
  final Offset unit = delta / length;
  for (double d = 0; d < length; d += dash + gap) {
    canvas.drawLine(
      from + unit * d,
      from + unit * math.min(d + dash, length),
      paint,
    );
  }
}

/// Side of the canvas a [TreeRuler] sits on.
enum TreeRulerEdge { top, bottom }

/// Branch length scale above or below the canvas, following its horizontal
/// scroll. Ticks point at the canvas.
class TreeRuler extends StatelessWidget {
  const TreeRuler({
    super.key,
    required this.controller,
    required this.horizontal,
    required this.nameWidth,
    this.markColumns = const [],
    this.edge = TreeRulerEdge.top,
    this.decimals,
    this.unit = '',
  });

  final TreeViewController controller;
  final ScrollController horizontal;
  final double nameWidth;

  /// Clade bar columns after the names, as [treeMarkColumns] gives them.
  final List<double> markColumns;
  final TreeRulerEdge edge;

  /// Decimals of tick labels; null picks them from the step.
  final int? decimals;

  /// Unit shown at the right end of the ruler; empty for none.
  final String unit;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle textStyle = theme.textTheme.labelSmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (controller.cladogram) {
      return SizedBox(
        height: SeguiTreeLayout.ruler,
        child: Padding(
          padding: const EdgeInsets.only(left: SeguiTreeLayout.inset),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Cladogram', style: textStyle),
          ),
        ),
      );
    }
    return SizedBox(
      height: SeguiTreeLayout.ruler,
      child: LayoutBuilder(
        builder: (context, constraints) => CustomPaint(
          size: Size(constraints.maxWidth, SeguiTreeLayout.ruler),
          painter: _RulerPainter(
            geometry: TreeGeometry(
              controller: controller,
              viewportWidth: constraints.maxWidth,
              nameWidth: nameWidth,
              markColumns: markColumns,
            ),
            horizontal: horizontal,
            edge: edge,
            ageTop: treeAgeTop(controller),
            decimals: decimals,
            unit: unit.trim(),
            textStyle: textStyle,
            tickColor: theme.colorScheme.outline,
            textScaler: MediaQuery.textScalerOf(context),
          ),
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.geometry,
    required this.horizontal,
    required this.edge,
    required this.textStyle,
    required this.tickColor,
    required this.textScaler,
    this.ageTop,
    this.decimals,
    this.unit = '',
  }) : super(repaint: horizontal);

  final TreeGeometry geometry;
  final ScrollController horizontal;
  final TreeRulerEdge edge;

  /// Root age when the axis shows ages, counted back from the tips.
  final double? ageTop;
  final int? decimals;
  final String unit;
  final TextStyle textStyle;
  final Color tickColor;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    final TreeScaleMap scale = geometry.scale;
    final double left = horizontal.shownOffset;
    final bool isTop = edge == TreeRulerEdge.top;
    final Paint tick = Paint()
      ..color = tickColor
      ..strokeWidth = SeguiStroke.thin;
    // The unit sits at the right end; tick labels stop short of it.
    double labelEnd = size.width;
    if (unit.isNotEmpty) {
      final TextPainter unitLabel = TextPainter(
        text: TextSpan(
          text: unit,
          style: textStyle.copyWith(fontStyle: FontStyle.italic),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      labelEnd = size.width - unitLabel.width - SeguiSpacing.sm;
      unitLabel.paint(
        canvas,
        Offset(
          size.width - unitLabel.width,
          isTop ? 0 : size.height - unitLabel.height,
        ),
      );
      unitLabel.dispose();
    }
    for (final (double value, String text) in treeAxisTicks(
      scale,
      ageTop: ageTop,
      decimals: decimals,
    )) {
      final double x = scale.toPixel(value) - left;
      if (x < 0 || x > size.width) continue;
      canvas.drawLine(
        Offset(x, isTop ? size.height - SeguiSpacing.sm : 0),
        Offset(x, isTop ? size.height : SeguiSpacing.sm),
        tick,
      );
      final TextPainter label = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      if (x + SeguiSpacing.xxs + label.width > labelEnd) {
        label.dispose();
        continue;
      }
      final double y = isTop ? 0 : size.height - label.height;
      label.paint(canvas, Offset(x + SeguiSpacing.xxs, y));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_RulerPainter oldDelegate) => true;
}

/// Pixels between axis ticks, at least.
const double treeAxisGap = 80;

/// Root age when [controller] shows node heights, for axes that count ages
/// back from the tips; null otherwise.
double? treeAgeTop(TreeViewController controller) =>
    controller.scale == TreeLayoutScale.heights && controller.summary.hasHeights
        ? controller.summary.heightTop
        : null;

/// Decimals that show a step of [step] without trailing noise.
int treeAutoDecimals(double step) =>
    step > 0 ? math.max(0, -(math.log(step) / math.ln10).floor()) : 0;

/// Round axis steps of [scale], as a position in scale units and its
/// label. With [ageTop], labels count ages back from the tips.
List<(double, String)> treeAxisTicks(
  TreeScaleMap scale, {
  double? ageTop,
  int? decimals,
}) {
  if (scale.width <= 0 || scale.max <= scale.min) return const [];
  final double perPixel = (scale.max - scale.min) / scale.width;
  final double step = niceStep(perPixel * treeAxisGap);
  final int digits = decimals ?? treeAutoDecimals(step);
  final double? top = ageTop;
  final double from = top == null ? scale.min : top - scale.max;
  final double to = top == null ? scale.max : top - scale.min;
  return [
    for (double value = (from / step).ceil() * step;
        value <= to + step * 1e-9;
        value += step)
      (
        top == null ? value : top - value,
        // Rounding can leave -0.0 at the tips.
        (value.abs() < step * 1e-9 ? 0.0 : value).toStringAsFixed(digits),
      ),
  ];
}

/// Fewest decimals, up to [treeDecimalsMax], that show [value] exactly.
int treeLengthDecimals(double value) {
  for (int d = 0; d < treeDecimalsMax; d++) {
    final num scale = math.pow(10, d);
    if (((value * scale).round() / scale - value).abs() <
        value.abs() * 1e-9 + 1e-12) {
      return d;
    }
  }
  return treeDecimalsMax;
}

/// Left end of a scale bar [pixels] long with a [label], aligned in the
/// view from [viewLeft], [viewWidth] wide, with the tree inset from the
/// edges. A centered length can reach past the bar, so the pair is aligned.
double scaleBarLeft({
  required double viewLeft,
  required double viewWidth,
  required double pixels,
  required Size label,
  required TreeViewStyle style,
}) {
  final bool isRight = style.scaleBarLabel == TreeScaleBarLabel.right;
  final double drawn = isRight
      ? pixels + SeguiSpacing.sm + label.width
      : math.max(pixels, label.width);
  // Where the bar starts within what is drawn.
  final double barStart = isRight ? 0 : (drawn - pixels) / 2;
  const double inset = SeguiTreeLayout.inset;
  final double start = switch (style.scaleBarAlign) {
    TreeScaleBarAlign.left => inset,
    TreeScaleBarAlign.center => (viewWidth - drawn) / 2,
    TreeScaleBarAlign.right => viewWidth - inset - drawn,
  };
  return viewLeft + math.max(inset, start) + barStart;
}

/// The scale bar's length with [decimals], followed by [unit] when set,
/// such as `0.05 subs/site`.
String treeScaleBarText(double length, int decimals, String unit) {
  final String value = length.toStringAsFixed(decimals);
  final String trimmed = unit.trim();
  return trimmed.isEmpty ? value : '$value $trimmed';
}

/// Half the height of the scale bar's end marks.
const double scaleBarEnd = SeguiSpacing.xs;

/// Where the scale bar's line and length go when the bar starts at [left]
/// and the view ends at [bottom]. The length sits after the bar, or centered
/// above or below it.
({double lineY, Offset label}) scaleBarLayout({
  required double left,
  required double bottom,
  required double pixels,
  required Size label,
  required TreeScaleBarLabel position,
}) {
  const double pad = SeguiSpacing.md;
  const double gap = SeguiSpacing.xxs;
  final double centered = left + (pixels - label.width) / 2;
  switch (position) {
    case TreeScaleBarLabel.right:
      final double y = bottom - pad - math.max(label.height / 2, scaleBarEnd);
      return (
        lineY: y,
        label: Offset(left + pixels + SeguiSpacing.sm, y - label.height / 2),
      );
    case TreeScaleBarLabel.above:
      final double y = bottom - pad - scaleBarEnd;
      return (
        lineY: y,
        label: Offset(centered, y - scaleBarEnd - gap - label.height),
      );
    case TreeScaleBarLabel.below:
      final double labelTop = bottom - pad - label.height;
      return (
        lineY: labelTop - gap - scaleBarEnd,
        label: Offset(centered, labelTop),
      );
  }
}

/// Height at the bottom of the view that the scale bar of [viewStyle]
/// takes, with a margin above it, or 0 when it is off.
double scaleBarSpace(
  TreeViewStyle viewStyle,
  TreeCanvasStyle style,
  TextScaler textScaler,
) {
  if (!viewStyle.showScaleBar) return 0;
  final TextPainter sample = TextPainter(
    text: TextSpan(text: '0.5', style: style.valueStyle),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
    maxLines: 1,
  )..layout();
  final Size label = sample.size;
  sample.dispose();
  final ({double lineY, Offset label}) at = scaleBarLayout(
    left: 0,
    bottom: 0,
    pixels: 0,
    label: label,
    position: viewStyle.scaleBarLabel,
  );
  final double highest = math.min(at.lineY - scaleBarEnd, at.label.dy);
  return -highest + SeguiSpacing.sm;
}
