import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_timescale.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

/// The whole tree drawn at once as a vertical, circular, or unrooted tree,
/// fit to the view, with a scale bar along its depth. Ctrl or Cmd with the
/// wheel zooms, the wheel and drags pan, and pinching zooms. Clicking
/// selects the nearest branch.
class TreeShapeView extends StatefulWidget {
  const TreeShapeView({
    super.key,
    required this.controller,
    required this.shape,
    required this.nameWidth,
    this.openAngle = 360,
    this.branchWidth = SeguiTreeLayout.branch,
    this.showSelection = true,
    this.viewStyle = const TreeViewStyle(),
    this.onRectangular,
    this.timescale,
    this.onNodeLongPress,
  });

  final TreeViewController controller;

  /// One of the whole-tree shapes: vertical (down or up), circular, or
  /// unrooted.
  final TreeViewShape shape;

  /// Room for the longest tip name.
  final double nameWidth;

  /// How far a circular tree goes around, in degrees.
  final double openAngle;
  final double branchWidth;

  /// Draws the selected node highlighted.
  final bool showSelection;

  /// Tip name size and weight.
  final TreeViewStyle viewStyle;

  /// Switches back to the rectangular tree, offered when the tree has too
  /// many rows for this shape.
  final VoidCallback? onRectangular;

  /// Geologic timescale of a dated tree: columns beside vertical trees and
  /// rings behind circular ones.
  final TimescaleLayer? timescale;

  /// Runs after a long press selects a node, such as to open its actions.
  final VoidCallback? onNodeLongPress;

  @override
  State<TreeShapeView> createState() => _TreeShapeViewState();
}

class _TreeShapeViewState extends State<TreeShapeView> {
  List<TreeShapePoint>? _points;
  String? _error;
  Object? _loadedFor;

  // View transform on top of the fitted drawing.
  double _zoom = 1;
  Offset _pan = Offset.zero;
  double _scaleStart = 1;
  Offset _panStart = Offset.zero;
  Offset _focalStart = Offset.zero;
  // Controller zoom last applied, so the zoom buttons and fit reach the
  // drawing too.
  double _syncedZoom = treeZoomMin;
  final TreeEmptyDoubleTap _doubleTap = TreeEmptyDoubleTap();

  TreeViewController get controller => widget.controller;

  TreeShapeKind get _kind => switch (widget.shape) {
        TreeViewShape.circular => TreeShapeKind.circular,
        TreeViewShape.unrooted => TreeShapeKind.unrooted,
        _ => TreeShapeKind.vertical,
      };

  @override
  void initState() {
    super.initState();
    _syncedZoom = controller.zoom;
    controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(TreeShapeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, controller)) {
      oldWidget.controller.removeListener(_onChanged);
      controller.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() => setState(_syncZoom);

  // Applies zoom button changes around the middle of the view; fit shows
  // the whole drawing again.
  void _syncZoom() {
    final double next = controller.zoom;
    if (next == _syncedZoom) return;
    if (next == treeZoomMin) {
      _zoom = 1;
      _pan = Offset.zero;
    } else {
      final double ratio = next / _syncedZoom;
      final Size size = context.size ?? Size.zero;
      final Offset middle = size.center(Offset.zero);
      _zoom = (_zoom * ratio).clamp(0.2, 50).toDouble();
      _pan = middle - (middle - _pan) * ratio;
    }
    _syncedZoom = next;
  }

  // Loads the layout again when the rows, scale, or shape change.
  void _load() {
    final Object key = (
      controller.layoutVersion,
      controller.scale,
      widget.shape,
      widget.openAngle,
    );
    if (key == _loadedFor) return;
    _loadedFor = key;
    controller.source
        .shapeLayout(_kind, controller.scale, widget.openAngle)
        .then((points) {
      if (mounted && _loadedFor == key) {
        setState(() {
          _points = points;
          _error = null;
        });
      }
    }).catchError((Object e) {
      if (mounted && _loadedFor == key) {
        setState(() {
          _points = null;
          _error = 'Fold clades to draw this shape';
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _load();
    final String? error = _error;
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error),
            if (widget.onRectangular != null)
              TextButton(
                onPressed: widget.onRectangular,
                child: const Text('Show rectangular tree'),
              ),
          ],
        ),
      );
    }
    final List<TreeShapePoint>? points = _points;
    if (points == null) return const Center(child: CircularProgressIndicator());
    final TreeCanvasStyle style =
        TreeCanvasStyle.of(Theme.of(context)).withTips(widget.viewStyle);
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final Size size = constraints.biggest;
        final TimescaleLayer? timescale =
            controller.cladogram ? null : widget.timescale;
        final bool isVertical = widget.shape.isVertical;
        // Bands sit on the side away from the scale bar.
        final bool bandsOnLeft = widget.viewStyle.showScaleBar &&
            widget.viewStyle.scaleBarAlign == TreeScaleBarAlign.right;
        final int bandRows = isVertical && timescale != null
            ? shapeTimescaleRows(timescale, points, size.height)
            : 0;
        final double strip = ShapeTimescale.stripWidth(bandRows);
        final TreeShapeFit fit = TreeShapeFit.withScaleBar(
          points: points,
          shape: widget.shape,
          size: size,
          margin: widget.nameWidth,
          zoom: _zoom,
          pan: _pan,
          viewStyle: controller.cladogram ? null : widget.viewStyle,
          style: style,
          textScaler: textScaler,
          extra: bandRows == 0
              ? EdgeInsets.zero
              : bandsOnLeft
                  ? EdgeInsets.only(left: strip)
                  : EdgeInsets.only(right: strip),
        );
        final ShapeTimescale? bands = switch (timescale) {
          null => null,
          final TimescaleLayer layer when isVertical => ShapeTimescale.vertical(
              layer: layer,
              fit: fit,
              size: size,
              maxRows: bandRows,
              onLeft: bandsOnLeft,
              background: Theme.of(context).colorScheme.surface,
            ),
          final TimescaleLayer layer
              when widget.shape == TreeViewShape.circular =>
            ShapeTimescale.circular(
              layer: layer,
              fit: fit,
              openAngle: widget.openAngle,
              background: Theme.of(context).colorScheme.surface,
            ),
          _ => null,
        };
        return Listener(
          onPointerSignal: _onSignal,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: (details) {
              _scaleStart = _zoom;
              _panStart = _pan;
              _focalStart = details.localFocalPoint;
            },
            onScaleUpdate: (details) => setState(() {
              _zoom = (_scaleStart * details.scale).clamp(0.2, 50).toDouble();
              _pan = _panStart + details.localFocalPoint - _focalStart;
            }),
            onTapUp: (details) => _tap(fit, details.localPosition, bands),
            onLongPressStart: widget.onNodeLongPress == null
                ? null
                : (details) {
                    final int? node = fit.nodeAt(details.localPosition);
                    if (node == null) return;
                    controller.select(node, reveal: false);
                    widget.onNodeLongPress?.call();
                  },
            child: CustomPaint(
              size: size,
              painter: TreeShapePainter(
                fit: fit,
                controller: controller,
                style: style,
                branchWidth: widget.branchWidth,
                showSelection: widget.showSelection,
                viewStyle: widget.viewStyle,
                textScaler: textScaler,
                timescale: bands,
              ),
            ),
          ),
        );
      },
    );
  }

  // Ctrl or Cmd with the wheel zooms around the pointer; the wheel pans.
  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final PointerScrollEvent scroll = event as PointerScrollEvent;
      final HardwareKeyboard keys = HardwareKeyboard.instance;
      setState(() {
        if (keys.isControlPressed || keys.isMetaPressed) {
          final double next = (_zoom * math.exp(-scroll.scrollDelta.dy / 200))
              .clamp(0.2, 50)
              .toDouble();
          // Keeps the point under the pointer in place.
          final Offset at = scroll.localPosition;
          _pan = at - (at - _pan) * (next / _zoom);
          _zoom = next;
        } else {
          _pan -= scroll.scrollDelta;
        }
      });
    });
  }

  // Selects the node whose branch is nearest the tap; tapping the selected
  // clade folds it.
  void _tap(TreeShapeFit fit, Offset position, ShapeTimescale? bands) {
    final int? nearest = fit.nodeAt(position);
    if (nearest == null) {
      controller.clearSelection();
      // Double-tapping empty space shows the whole drawing again.
      if (_doubleTap.tap(position)) {
        setState(() {
          _zoom = 1;
          _pan = Offset.zero;
        });
        controller.fit();
        return;
      }
      if (bands?.bandAt(position) case final TimescaleBand band) {
        showTimescaleBand(context, band);
      }
      return;
    }
    _doubleTap.reset();
    if (nearest == controller.cursor && controller.isSelected) {
      final TreeNodeInfo? info = controller.cursorInfo;
      if (info != null && !info.isLeaf) controller.toggleFold(nearest);
    } else {
      controller.select(nearest, reveal: false);
    }
  }
}

/// Places the points of a whole-tree layout on screen: fitted to [size]
/// with [margin] for tip names and [reserve] for the scale bar, then zoomed
/// and panned.
class TreeShapeFit {
  TreeShapeFit({
    required this.points,
    required this.shape,
    required Size size,
    required double margin,
    required this.zoom,
    required this.pan,
    this.reserve = EdgeInsets.zero,
  }) {
    double minX = double.infinity, maxX = -double.infinity;
    double minY = double.infinity, maxY = -double.infinity;
    for (final TreeShapePoint p in points) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    if (points.isEmpty) {
      minX = maxX = minY = maxY = 0;
    }
    // Vertical trees put names past the tips; the others all around.
    final bool isVertical = shape.isVertical;
    final bool isUp = shape == TreeViewShape.verticalUp;
    const double pad = SeguiTreeLayout.inset;
    final double left = pad + reserve.left + (isVertical ? 0 : margin);
    final double top = pad + reserve.top + (isVertical && !isUp ? 0 : margin);
    final double width = math.max(
      1,
      size.width - left - pad - reserve.right - (isVertical ? 0 : margin),
    );
    final double bottomMargin = isUp ? 0 : margin;
    final double height = math.max(
      1,
      size.height - top - pad - reserve.bottom - bottomMargin,
    );
    final double spanX = math.max(maxX - minX, 1e-9);
    final double spanY = math.max(maxY - minY, 1e-9);
    if (isVertical) {
      // Rows and depth stretch on their own axes.
      _scaleX = width / spanX;
      _scaleY = height / spanY;
    } else {
      _scaleX = _scaleY = math.min(width / spanX, height / spanY);
    }
    // Upward trees mirror depth, so the root sits at the bottom.
    _flipY = isUp ? minY + maxY : null;
    _depthTop = minY;
    _depthBottom = maxY;
    _origin = Offset(
      left + (width - spanX * _scaleX) / 2 - minX * _scaleX,
      top + (isVertical ? 0 : (height - spanY * _scaleY) / 2) - minY * _scaleY,
    );
  }

  /// A fit that leaves room for the scale bar of [viewStyle], or none when
  /// [viewStyle] is null or hides it: below or above circular and unrooted
  /// trees, and in a side gutter for vertical ones.
  factory TreeShapeFit.withScaleBar({
    required List<TreeShapePoint> points,
    required TreeViewShape shape,
    required Size size,
    required double margin,
    required double zoom,
    required Offset pan,
    required TreeViewStyle? viewStyle,
    required TreeCanvasStyle style,
    required TextScaler textScaler,
    EdgeInsets extra = EdgeInsets.zero,
  }) {
    TreeShapeFit fit({EdgeInsets reserve = EdgeInsets.zero, double z = 1}) =>
        TreeShapeFit(
          points: points,
          shape: shape,
          size: size,
          margin: margin,
          zoom: z,
          pan: z == 1 ? Offset.zero : pan,
          reserve: reserve + extra,
        );
    if (viewStyle == null || !viewStyle.showScaleBar) {
      return fit(z: zoom);
    }
    if (!shape.isVertical) {
      final double space = scaleBarSpace(viewStyle, style, textScaler);
      return fit(
        reserve: viewStyle.scaleBarTop
            ? EdgeInsets.only(top: space)
            : EdgeInsets.only(bottom: space),
        z: zoom,
      );
    }
    // The gutter fits the bar's length at the fitted zoom, so it holds still
    // while zooming. Depth runs down the view, so the gutter leaves it as is.
    final TreeShapeFit fitted = fit();
    final ShapeScaleBar? bar =
        fitted.scaleBar(size, viewStyle, style, textScaler);
    if (bar == null) return fit(z: zoom);
    final double gutter = verticalScaleBarGutter(bar.label.size);
    bar.label.dispose();
    final bool isRight = viewStyle.scaleBarAlign == TreeScaleBarAlign.right;
    return fit(
      reserve: isRight
          ? EdgeInsets.only(right: gutter)
          : EdgeInsets.only(left: gutter),
      z: zoom,
    );
  }

  final List<TreeShapePoint> points;
  final TreeViewShape shape;
  final double zoom;
  final Offset pan;

  /// Room kept for the scale bar on each side.
  final EdgeInsets reserve;
  late final double _scaleX;
  late final double _scaleY;
  late final Offset _origin;
  late final double? _flipY;
  late final double _depthTop;
  late final double _depthBottom;

  /// Screen position of tree position ([x], [y]).
  Offset toScreenXY(double x, double y) {
    final double? flip = _flipY;
    final double shown = flip == null ? y : flip - y;
    return Offset(_origin.dx + x * _scaleX, _origin.dy + shown * _scaleY) *
            zoom +
        pan;
  }

  Offset toScreen(TreeShapePoint p) => toScreenXY(p.x, p.y);

  /// Screen length of [length] tree units, for circle radii.
  double toLength(double length) => length * _scaleX * zoom;

  /// Depth of a vertical tree at screen y [y].
  double depthAtScreenY(double y) {
    final double shown = ((y - pan.dy) / zoom - _origin.dy) / _scaleY;
    final double? flip = _flipY;
    return flip == null ? shown : flip - shown;
  }

  /// Screen pixels per tree unit along the depth of the tree.
  double get depthPixels => (shape.isVertical ? _scaleY : _scaleX) * zoom;

  /// Screen y of the root and the deepest tip of a vertical tree, smallest
  /// first.
  (double, double) get depthRange {
    final double a = toScreenXY(0, _depthTop).dy;
    final double b = toScreenXY(0, _depthBottom).dy;
    return (math.min(a, b), math.max(a, b));
  }

  /// The node whose drawn branch is nearest [position] within a tap radius,
  /// or null. Branches lead to the node they end at; lines joining clades,
  /// such as circular arcs, pick their parent.
  int? nodeAt(Offset position) {
    int? nearest;
    double best = SeguiTreeLayout.shapeTapRadius;
    // Ties keep the first, so nodes win over the branches meeting there.
    void consider(int node, double distance) {
      if (distance < best || (nearest == null && distance <= best)) {
        best = distance;
        nearest = node;
      }
    }

    for (final TreeShapePoint p in points) {
      consider(p.node, (toScreen(p) - position).distance);
    }
    final Offset center = toScreenXY(0, 0);
    for (final TreeShapePoint p in points) {
      final int? parentIndex = p.parent;
      final Offset at = toScreen(p);
      if (parentIndex != null) {
        final TreeShapePoint parent = points[parentIndex];
        final Offset from = toScreen(parent);
        switch (shape) {
          case TreeViewShape.vertical || TreeViewShape.verticalUp:
            final Offset corner = Offset(at.dx, from.dy);
            consider(p.node, segmentDistance(position, corner, at));
            consider(parent.node, segmentDistance(position, from, corner));
          case TreeViewShape.circular:
            final Offset start = center +
                Offset(math.cos(p.angle), math.sin(p.angle)) *
                    toLength(parent.depth);
            consider(p.node, segmentDistance(position, start, at));
          default:
            consider(p.node, segmentDistance(position, from, at));
        }
      }
      final double? arcFrom = p.arcFrom;
      final double? arcTo = p.arcTo;
      if (shape == TreeViewShape.circular &&
          arcFrom != null &&
          arcTo != null &&
          arcTo > arcFrom) {
        final Offset d = position - center;
        final double angle =
            arcFrom + (math.atan2(d.dy, d.dx) - arcFrom) % (2 * math.pi);
        if (angle <= arcTo) {
          consider(p.node, (d.distance - toLength(p.depth)).abs());
        }
      }
    }
    return nearest;
  }

  /// The scale bar for this fit in a view of [size], or null when the tree
  /// has no depth to measure. The caller disposes of its label.
  ShapeScaleBar? scaleBar(
    Size size,
    TreeViewStyle viewStyle,
    TreeCanvasStyle style,
    TextScaler textScaler,
  ) {
    final double perUnit = depthPixels;
    if (!perUnit.isFinite || perUnit <= 0 || points.length < 2) return null;
    final bool isVertical = shape.isVertical;
    final double view = isVertical ? size.height : size.width;
    final double length =
        viewStyle.scaleBarLength ?? niceStep(view / perUnit / 5);
    if (!length.isFinite || length <= 0) return null;
    final int decimals = viewStyle.axisDecimals ?? treeLengthDecimals(length);
    final TextPainter label = TextPainter(
      text: TextSpan(
        text: length.toStringAsFixed(decimals),
        style: style.valueStyle.copyWith(color: style.branch),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final double pixels = length * perUnit;
    if (!isVertical) {
      final double left = scaleBarLeft(
        viewLeft: 0,
        viewWidth: size.width,
        pixels: pixels,
        label: label.size,
        style: viewStyle,
      );
      final ({double lineY, Offset label}) at = scaleBarLayout(
        left: left,
        bottom: viewStyle.scaleBarTop
            ? reserve.top - SeguiSpacing.sm + SeguiSpacing.md
            : size.height,
        pixels: pixels,
        label: label.size,
        position: viewStyle.scaleBarLabel,
      );
      return ShapeScaleBar(
        start: Offset(left, at.lineY),
        end: Offset(left + pixels, at.lineY),
        labelAt: at.label,
        label: label,
      );
    }
    final (double rootTop, double tipBottom) = depthRange;
    final ({Offset start, Offset end, Offset label}) at =
        verticalScaleBarLayout(
      viewSize: size,
      pixels: pixels,
      label: label.size,
      style: viewStyle,
      top: viewStyle.scaleBarTop ? rootTop : tipBottom - pixels,
    );
    return ShapeScaleBar(
      start: at.start,
      end: at.end,
      labelAt: at.label,
      label: label,
    );
  }
}

/// A scale bar placed on screen, from [start] to [end], with its length
/// [label] painted at [labelAt].
class ShapeScaleBar {
  const ShapeScaleBar({
    required this.start,
    required this.end,
    required this.labelAt,
    required this.label,
  });

  final Offset start;
  final Offset end;
  final Offset labelAt;
  final TextPainter label;

  /// Whether the bar runs up and down the view.
  bool get isVertical => start.dx == end.dx;
}

/// Width of the side gutter a vertical scale bar with a [label] takes.
double verticalScaleBarGutter(Size label) =>
    label.width + SeguiSpacing.sm + scaleBarEnd + SeguiTreeLayout.inset;

/// Where a vertical scale bar [pixels] tall with a [label] goes in a view
/// of [viewSize]: in a gutter on the left, or on the right when aligned
/// right, starting at [top] but kept in view. The length sits beside the
/// bar: outside it when placed above, inside it otherwise.
({Offset start, Offset end, Offset label}) verticalScaleBarLayout({
  required Size viewSize,
  required double pixels,
  required Size label,
  required TreeViewStyle style,
  required double top,
}) {
  const double inset = SeguiTreeLayout.inset;
  final bool isRight = style.scaleBarAlign == TreeScaleBarAlign.right;
  final bool isOuter = style.scaleBarLabel == TreeScaleBarLabel.above;
  const double gap = SeguiSpacing.sm;
  // Bar x within the gutter, measured from the view edge it sits on.
  final double fromEdge =
      isOuter ? inset + label.width + gap : inset + scaleBarEnd;
  final double x = isRight ? viewSize.width - fromEdge : fromEdge;
  final double maxTop = math.max(inset, viewSize.height - inset - pixels);
  final double y = top.clamp(inset, maxTop).toDouble();
  // Label on the side away from the edge when inside, toward it when
  // outside.
  final bool labelLeft = isRight != isOuter;
  final double labelX = labelLeft ? x - gap - label.width : x + gap;
  return (
    start: Offset(x, y),
    end: Offset(x, y + pixels),
    label: Offset(labelX, y + (pixels - label.height) / 2),
  );
}

/// Draws a whole-tree layout: elbows for vertical trees, rays and arcs for
/// circular ones, and straight lines for unrooted ones, with tip names.
class TreeShapePainter extends CustomPainter {
  TreeShapePainter({
    required this.fit,
    required this.controller,
    required this.style,
    required this.branchWidth,
    required this.textScaler,
    this.showSelection = true,
    this.viewStyle = const TreeViewStyle(),
    this.timescale,
  });

  final TreeShapeFit fit;
  final TreeViewController controller;
  final TreeCanvasStyle style;
  final double branchWidth;
  final TextScaler textScaler;
  final bool showSelection;

  /// Scale bar settings.
  final TreeViewStyle viewStyle;

  /// Timescale bands, drawn behind the tree.
  final ShapeTimescale? timescale;

  // The selected node, or -1 when none is shown.
  int get _cursor =>
      controller.isSelected && showSelection ? controller.cursor : -1;

  @override
  void paint(Canvas canvas, Size size) {
    final List<TreeShapePoint> points = fit.points;
    if (points.isEmpty) return;
    timescale?.paint(canvas, style, textScaler);
    final int cursor = _cursor;
    Paint paintFor(int node) => Paint()
      ..color = node == cursor ? style.cursor : style.branch
      ..strokeWidth = node == cursor
          ? branchWidth + SeguiTreeLayout.branchSelectedExtra
          : branchWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.square;
    final Offset center = fit.toScreenXY(0, 0);
    for (final TreeShapePoint p in points) {
      final int? parentIndex = p.parent;
      final Offset at = fit.toScreen(p);
      if (parentIndex == null) continue;
      final TreeShapePoint parent = points[parentIndex];
      final Offset from = fit.toScreen(parent);
      switch (fit.shape) {
        case TreeViewShape.vertical || TreeViewShape.verticalUp:
          final Path path = Path()
            ..moveTo(from.dx, from.dy)
            ..lineTo(at.dx, from.dy)
            ..lineTo(at.dx, at.dy);
          canvas.drawPath(path, paintFor(p.node));
        case TreeViewShape.circular:
          // From the parent's circle out to the node, along its angle.
          final Offset start = center +
              Offset(math.cos(p.angle), math.sin(p.angle)) *
                  fit.toLength(parent.depth);
          canvas.drawLine(start, at, paintFor(p.node));
        default:
          canvas.drawLine(from, at, paintFor(p.node));
      }
    }
    // Arcs join the children of each node in circular trees.
    if (fit.shape == TreeViewShape.circular) {
      for (final TreeShapePoint p in points) {
        final double? from = p.arcFrom;
        final double? to = p.arcTo;
        if (from == null || to == null || to <= from) continue;
        final double radius = fit.toLength(p.depth);
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          from,
          to - from,
          false,
          paintFor(p.node),
        );
      }
    }
    // Support symbols on internal nodes, over the branches.
    for (final TreeShapePoint p in points) {
      final TreeSupportClass? support = p.support;
      if (support == null) continue;
      paintNodeSymbol(
        canvas,
        fit.toScreen(p),
        viewStyle.nodeShape,
        isStrong: support == TreeSupportClass.strong,
        color: paintFor(p.node).color,
        background: style.scheme.surface,
      );
    }
    if (viewStyle.showTipNames) _paintNames(canvas, points);
    if (viewStyle.showScaleBar && !controller.cladogram) {
      _paintScaleBar(canvas, size);
    }
  }

  void _paintScaleBar(Canvas canvas, Size size) {
    final ShapeScaleBar? bar = fit.scaleBar(size, viewStyle, style, textScaler);
    if (bar == null) return;
    final Paint line = Paint()
      ..color = style.branch
      ..strokeWidth = branchWidth;
    canvas.drawLine(bar.start, bar.end, line);
    if (viewStyle.scaleBarEnds) {
      // Ticks across the bar at both ends.
      final Offset tick = bar.isVertical
          ? const Offset(scaleBarEnd, 0)
          : const Offset(0, scaleBarEnd);
      for (final Offset end in [bar.start, bar.end]) {
        canvas.drawLine(end - tick, end + tick, line);
      }
    }
    bar.label.paint(canvas, bar.labelAt);
    bar.label.dispose();
  }

  // Tip names: below vertical tips, turned 90 degrees; along the angle in
  // circular and unrooted trees, flipped on the left so they read upright.
  void _paintNames(Canvas canvas, List<TreeShapePoint> points) {
    final int cursor = _cursor;
    for (final TreeShapePoint p in points) {
      if (!p.isLeaf) continue;
      final String name = controller.source.nodeInfo(p.node)?.label ?? '';
      if (name.isEmpty) continue;
      final TextStyle textStyle = p.node == cursor
          ? style.labelStyle.copyWith(
              color: style.cursor,
              fontWeight: FontWeight.bold,
            )
          : style.labelStyle;
      final TextPainter text = TextPainter(
        text: tipTextSpan(controller.source.tipSpans(name), textStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      final Offset at = fit.toScreen(p);
      // Down past the tips of vertical trees, up past those of upward ones.
      final double angle = switch (fit.shape) {
        TreeViewShape.vertical => math.pi / 2,
        TreeViewShape.verticalUp => -math.pi / 2,
        _ => p.angle,
      };
      final bool isFlipped = math.cos(angle) < -1e-9;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(isFlipped ? angle + math.pi : angle);
      final double gap = SeguiSpacing.xs;
      text.paint(
        canvas,
        Offset(isFlipped ? -gap - text.width : gap, -text.height / 2),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(TreeShapePainter oldDelegate) => true;
}

/// Band rows a vertical tree needs for its whole depth drawn [length]
/// pixels long, used to keep room beside the tree.
int shapeTimescaleRows(
  TimescaleLayer layer,
  List<TreeShapePoint> points,
  double length,
) {
  final double maxDepth = points.fold(0.0, (m, p) => math.max(m, p.depth));
  if (maxDepth <= 0) return 0;
  return layer.rows(xMin: 0, xMax: maxDepth, width: length).length;
}

/// Geologic timescale placed on a whole-tree shape: band columns beside a
/// vertical tree, with optional shading across it, or rings behind a
/// circular tree.
class ShapeTimescale {
  const ShapeTimescale._({
    this.cells = const [],
    this.shades = const [],
    this.rings = const [],
    this.center = Offset.zero,
    this.startAngle = 0,
    this.sweep = 2 * math.pi,
    this.labelAngle = -math.pi / 2,
  });

  /// Columns beside a vertical tree, coarse divisions nearest the tree.
  factory ShapeTimescale.vertical({
    required TimescaleLayer layer,
    required TreeShapeFit fit,
    required Size size,
    required int maxRows,
    required bool onLeft,
    required Color background,
  }) {
    final double a = fit.depthAtScreenY(0);
    final double b = fit.depthAtScreenY(size.height);
    final List<List<TimescaleBand>> rows = layer.rows(
      xMin: math.min(a, b),
      xMax: math.max(a, b),
      width: size.height,
    );
    final int count = math.min(rows.length, maxRows);
    if (count == 0) return const ShapeTimescale._();
    const double rowWidth = SeguiTreeLayout.timescaleRow;
    const double inset = SeguiTreeLayout.inset;
    final List<(Rect, TimescaleBand)> cells = [];
    for (int i = 0; i < count; i++) {
      final double x = onLeft
          ? inset + (count - 1 - i) * rowWidth
          : size.width - inset - (count - i) * rowWidth;
      for (final TimescaleBand band in rows[i]) {
        cells.add((_verticalRect(fit, band, x, x + rowWidth), band));
      }
    }
    final List<(Rect, Color)> shades = [];
    if (layer.settings.shading) {
      final double stripWidth = stripWidthOf(count);
      final double left = onLeft ? stripWidth : 0;
      final double right = onLeft ? size.width : size.width - stripWidth;
      for (final TimescaleBand band in rows[count - 1]) {
        shades.add((
          _verticalRect(fit, band, left, right),
          _fade(band, background, isRing: false),
        ));
      }
    }
    return ShapeTimescale._(cells: cells, shades: shades);
  }

  /// Rings of the finest division behind a circular tree, labeled along the
  /// opening, or straight up for full circles.
  factory ShapeTimescale.circular({
    required TimescaleLayer layer,
    required TreeShapeFit fit,
    required double openAngle,
    required Color background,
  }) {
    final List<TreeShapePoint> points = fit.points;
    final double maxDepth = points.fold(0.0, (m, p) => math.max(m, p.depth));
    if (maxDepth <= 0) return const ShapeTimescale._();
    final List<List<TimescaleBand>> rows = layer.rows(
      xMin: 0,
      xMax: maxDepth,
      width: fit.toLength(maxDepth),
    );
    if (rows.isEmpty) return const ShapeTimescale._();
    double minAngle = double.infinity, maxAngle = -double.infinity;
    for (final TreeShapePoint p in points) {
      if (!p.isLeaf) continue;
      minAngle = math.min(minAngle, p.angle);
      maxAngle = math.max(maxAngle, p.angle);
    }
    if (!minAngle.isFinite) minAngle = maxAngle = 0;
    final bool isFull = openAngle >= 360;
    // Rings reach a little past the outer tips of an open circle.
    const double pad = 0.05;
    final double start = isFull ? 0 : minAngle - pad;
    final double sweep = isFull ? 2 * math.pi : maxAngle - minAngle + pad * 2;
    final double gap = 2 * math.pi - (maxAngle - minAngle);
    return ShapeTimescale._(
      rings: [
        for (final TimescaleBand band in rows.last)
          (
            fit.toLength(band.fromX),
            fit.toLength(band.toX),
            band,
            _fade(band, background, isRing: true),
          ),
      ],
      center: fit.toScreenXY(0, 0),
      startAngle: start,
      sweep: sweep,
      labelAngle: isFull ? -math.pi / 2 : maxAngle + gap / 2,
    );
  }

  /// Width of the band columns beside a vertical tree with [rows] rows.
  static double stripWidth(int rows) => stripWidthOf(rows);

  static double stripWidthOf(int rows) =>
      rows == 0 ? 0 : rows * SeguiTreeLayout.timescaleRow + SeguiSpacing.sm;

  final List<(Rect, TimescaleBand)> cells;
  final List<(Rect, Color)> shades;

  /// Inner and outer radius, band, and fill of each ring.
  final List<(double, double, TimescaleBand, Color)> rings;
  final Offset center;
  final double startAngle;
  final double sweep;

  /// Direction from the center along which ring names sit.
  final double labelAngle;

  /// The band under [position], if any.
  TimescaleBand? bandAt(Offset position) {
    for (final (Rect rect, TimescaleBand band) in cells) {
      if (rect.contains(position)) return band;
    }
    final Offset d = position - center;
    final double distance = d.distance;
    final double angle =
        startAngle + (math.atan2(d.dy, d.dx) - startAngle) % (2 * math.pi);
    if (angle > startAngle + sweep) return null;
    for (final (double inner, double outer, TimescaleBand band, Color _)
        in rings) {
      if (distance >= inner && distance <= outer) return band;
    }
    return null;
  }

  void paint(Canvas canvas, TreeCanvasStyle style, TextScaler textScaler) {
    for (final (Rect rect, Color color) in shades) {
      canvas.drawRect(rect, Paint()..color = color);
    }
    for (final (Rect rect, TimescaleBand band) in cells) {
      canvas.drawRect(rect, Paint()..color = Color(band.fill));
      _paintLabel(
        canvas,
        band.name,
        style.valueStyle.copyWith(color: Color(band.text)),
        textScaler,
        rect.center,
        // Turned to read bottom to top, along the column.
        maxWidth: rect.height - SeguiSpacing.xs,
        angle: -math.pi / 2,
      );
    }
    for (final (double inner, double outer, TimescaleBand _, Color color)
        in rings) {
      final Rect outerRect = Rect.fromCircle(center: center, radius: outer);
      final Rect innerRect = Rect.fromCircle(center: center, radius: inner);
      // A full turn of arcTo draws nothing, so full rings are two circles.
      final Path ring = sweep >= 2 * math.pi - 1e-9
          ? (Path()
            ..fillType = PathFillType.evenOdd
            ..addOval(outerRect)
            ..addOval(innerRect))
          : (Path()
            ..arcTo(outerRect, startAngle, sweep, true)
            ..arcTo(innerRect, startAngle + sweep, -sweep, false)
            ..close());
      canvas.drawPath(ring, Paint()..color = color);
    }
    final Offset direction = Offset(math.cos(labelAngle), math.sin(labelAngle));
    for (final (double inner, double outer, TimescaleBand band, Color _)
        in rings) {
      _paintLabel(
        canvas,
        band.name,
        style.valueStyle.copyWith(color: style.branch),
        textScaler,
        center + direction * ((inner + outer) / 2),
        maxWidth: double.infinity,
        maxHeight: outer - inner,
      );
    }
  }

  static Rect _verticalRect(
    TreeShapeFit fit,
    TimescaleBand band,
    double left,
    double right,
  ) {
    final double a = fit.toScreenXY(0, band.fromX).dy;
    final double b = fit.toScreenXY(0, band.toX).dy;
    return Rect.fromLTRB(left, math.min(a, b), right, math.max(a, b));
  }

  // A band color faded into the background for shading. Rings are the only
  // bands a circular tree has, so they keep their full color on light
  // backgrounds and fade less on dark ones, where branches are light.
  static Color _fade(TimescaleBand band, Color background,
      {required bool isRing}) {
    final bool isDark = background.computeLuminance() < 0.5;
    final double alpha = switch ((isRing, isDark)) {
      (true, true) => 0.45,
      (true, false) => 1.0,
      (false, true) => 0.22,
      (false, false) => 0.4,
    };
    return Color.lerp(background, Color(band.fill), alpha)!;
  }

  // Paints [text] centered on [at], turned by [angle], when it fits.
  static void _paintLabel(
    Canvas canvas,
    String text,
    TextStyle textStyle,
    TextScaler textScaler,
    Offset at, {
    required double maxWidth,
    double angle = 0,
    double maxHeight = double.infinity,
  }) {
    if (maxWidth < SeguiSpacing.md) return;
    final TextPainter label = TextPainter(
      text: TextSpan(text: text, style: textStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth.isFinite ? maxWidth : double.infinity);
    if (label.height > maxHeight) {
      label.dispose();
      return;
    }
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(angle);
    label.paint(canvas, Offset(-label.width / 2, -label.height / 2));
    canvas.restore();
    label.dispose();
  }
}
