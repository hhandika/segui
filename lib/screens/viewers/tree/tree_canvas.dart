import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_mark_places.dart';
import 'package:segui/screens/viewers/tree/tree_painter.dart';
import 'package:segui/screens/viewers/tree/tree_ruler.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

export 'package:segui/screens/viewers/tree/tree_mark_places.dart';
export 'package:segui/screens/viewers/tree/tree_painter.dart';
export 'package:segui/screens/viewers/tree/tree_ruler.dart';

/// Room clade marks take beside the tip names.
class TreeMarkRoom {
  const TreeMarkRoom({this.columns = const [], this.before = 0});

  /// Width of each column of clade bars and silhouettes after the names,
  /// with its gap and widest label.
  final List<double> columns;

  /// Width of the silhouettes between the tips and their names.
  final double before;

  double get after => columns.fold(0, (sum, w) => sum + w);
}

/// Pixel layout of the tree for a viewport [viewportWidth] wide.
///
/// The name column fits the longest tip name ([nameWidth]), up to a share
/// of the view; clade marks ([markColumns]) sit beside it, and branches
/// fill the rest, spread by the zoom.
class TreeGeometry {
  TreeGeometry({
    required TreeViewController controller,
    required double viewportWidth,
    required double nameWidth,
    double rowHeight = SeguiTreeLayout.row,
    double bottomSpace = 0,
    double topSpace = 0,
    TreeMarkRoom markColumns = const TreeMarkRoom(),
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
  )   : marksWidth = markColumns.after,
        treeWidth = math.max(
              // Large silhouettes scroll into view rather than hide the tree.
              markColumns.before + markColumns.after == 0
                  ? 0.0
                  : viewportWidth * SeguiTreeLayout.treeShareMin,
              viewportWidth -
                  namesWidth -
                  markColumns.before -
                  markColumns.after -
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

  /// Room of the clade marks beside the names, and the width of those
  /// after them.
  final TreeMarkRoom markColumns;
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
      treeWidth +
      SeguiTreeLayout.inset * 2 +
      markColumns.before +
      namesWidth +
      marksWidth;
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

/// Width of the bar of clade label [mark], scaled from the usual bar.
double treeCladeBarWidth(TreeCladeMark mark) =>
    SeguiTreeLayout.cladeBar * mark.barWidth.clamp(25, 400) / 100;

/// Text of the label of [mark]: the tip label [base] scaled to the mark's
/// size, bold and italic only when the mark says.
TextStyle treeCladeLabelStyle(TextStyle base, TreeCladeMark mark) {
  final double? size = base.fontSize;
  // Bold and italic come from the mark alone, as in exported figures.
  return base.copyWith(
    fontSize: size == null ? null : size * mark.textSize.clamp(25, 400) / 100,
    fontWeight: mark.bold ? FontWeight.bold : FontWeight.normal,
    fontStyle: mark.italic ? FontStyle.italic : FontStyle.normal,
  );
}

/// Whether the label of [mark], [textWidth] long, reads along its bar on
/// rows [rowHeight] high. Text longer than the bar reads horizontally.
bool treeCladeLabelIsVertical(
  TreeCladeMark mark, {
  required double textWidth,
  required double rowHeight,
}) =>
    mark.direction == TreeLabelDirection.vertical &&
    textWidth <=
        (mark.bottomY - mark.topY + 1 - SeguiTreeLayout.cladeBarInset * 2) *
            rowHeight;

/// Width of the silhouette of [mark] on rows [rowHeight] high.
double treeSilhouetteWidth(TreeCladeMark mark, double rowHeight) =>
    (mark.drawBottom - mark.drawTop) * rowHeight * mark.ratio;

/// Room of [marks] beside the tip names: the columns after them, each with
/// the gap before it and its widest bar and label or silhouette, and the
/// silhouettes before them.
TreeMarkRoom treeMarkColumns(
  BuildContext context,
  List<TreeCladeMark> marks, [
  TreeViewStyle viewStyle = const TreeViewStyle(),
]) {
  final List<double> columns = [];
  final List<double> before = [];
  final TextStyle labelStyle =
      TreeCanvasStyle.of(Theme.of(context)).withTips(viewStyle).labelStyle;
  final TextScaler scaler = MediaQuery.textScalerOf(context);
  for (final TreeCladeMark mark in marks) {
    if (mark.isBeforeNames) {
      while (before.length <= mark.column) {
        before.add(0);
      }
      before[mark.column] = math.max(
        before[mark.column],
        treeSilhouetteWidth(mark, viewStyle.rowHeight) + SeguiSpacing.xs,
      );
      continue;
    }
    if (!mark.isAfterNames) continue;
    while (columns.length <= mark.column) {
      columns.add(SeguiTreeLayout.cladeBarGap + SeguiTreeLayout.cladeBar);
    }
    if (mark.isSilhouette) {
      columns[mark.column] = math.max(
        columns[mark.column],
        SeguiTreeLayout.cladeBarGap +
            treeSilhouetteWidth(mark, viewStyle.rowHeight),
      );
      continue;
    }
    double label = 0;
    if (mark.label.isNotEmpty) {
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: mark.label,
          style: treeCladeLabelStyle(labelStyle, mark),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      label = SeguiSpacing.xs +
          (treeCladeLabelIsVertical(
            mark,
            textWidth: painter.width,
            rowHeight: viewStyle.rowHeight,
          )
              ? painter.height
              : painter.width);
      painter.dispose();
    }
    columns[mark.column] = math.max(
      columns[mark.column],
      SeguiTreeLayout.cladeBarGap + treeCladeBarWidth(mark) + label,
    );
  }
  return TreeMarkRoom(
    columns: columns,
    before: before.fold(0, (sum, w) => sum + w),
  );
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
    this.markColumns = const TreeMarkRoom(),
    this.matches = const {},
    this.viewStyle = const TreeViewStyle(),
    this.onRowHeight,
    this.shades,
    this.onNodeLongPress,
    this.onTipEdit,
    this.onEmptyTap,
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

  /// Room of clade marks beside the names, from [treeMarkColumns].
  final TreeMarkRoom markColumns;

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

  /// Runs when a tap away from every node clears the selection.
  final VoidCallback? onEmptyTap;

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
      if (!isAdding) {
        controller.clearSelection();
        widget.onEmptyTap?.call();
      }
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
    // A tap in the triangle of a folded clade picks the clade.
    for (final TreeRowItem item in page.items) {
      final double? top = item.foldTop;
      final double? bottom = item.foldBottom;
      if (top == null || bottom == null) continue;
      final double x = scale.toPixel(item.x);
      final Rect triangle = Rect.fromLTRB(
        x,
        geometry.yCenter(top),
        x + treeFoldWidth(bottom - top, geometry.rowHeight),
        geometry.yCenter(bottom),
      );
      if (triangle.contains(position)) consider(item.node, 0, position);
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

/// Scroll offsets of the newest scroll view on a controller. A scroll view
/// being replaced, such as when trees swap sides, stays attached until the
/// end of its frame, and reading `offset` then fails.
extension TreeScrollOffset on ScrollController {
  /// The newest position, or null without a scroll view.
  ScrollPosition? get shownPosition => hasClients ? positions.last : null;

  /// The newest offset, or 0 without a scroll view.
  double get shownOffset => shownPosition?.pixels ?? 0;
}
