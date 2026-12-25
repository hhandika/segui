import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_shape_marks.dart';
import 'package:segui/screens/viewers/tree/tree_timescale.dart';
import 'package:segui/services/phylopic/silhouette_pictures.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

/// The whole tree drawn at once as a circular or unrooted tree,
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
    this.onTipEdit,
  });

  final TreeViewController controller;

  /// One of the whole-tree shapes: circular or unrooted.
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

  /// Geologic timescale of a dated tree, drawn as rings behind circular
  /// trees.
  final TimescaleLayer? timescale;

  /// Runs after a long press selects a node, such as to open its actions.
  final VoidCallback? onNodeLongPress;

  /// Runs when the selected tip is clicked again, such as to edit its name.
  final VoidCallback? onTipEdit;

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
        _ => TreeShapeKind.unrooted,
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
        final TreeShapeFit fit = TreeShapeFit.withScaleBar(
          points: points,
          shape: widget.shape,
          size: size,
          margin: widget.nameWidth + _marksWidth(context, size),
          zoom: _zoom,
          pan: _pan,
          viewStyle: controller.cladogram ? null : widget.viewStyle,
          style: style,
          textScaler: textScaler,
        );
        final ShapeTimescale? bands = switch (timescale) {
          null => null,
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
                openAngle: widget.openAngle,
                textScaler: textScaler,
                timescale: bands,
              ),
            ),
          ),
        );
      },
    );
  }

  // Room for silhouettes beside the names. Large ones take a share of the
  // view at most, so the tree stays readable.
  double _marksWidth(BuildContext context, Size size) {
    if (!controller.hasCladeMarks) return 0;
    final TreeMarkRoom room = treeMarkColumns(
      context,
      [
        for (final TreeCladeMark mark in controller.cladeMarks)
          if (mark.isSilhouette) mark,
      ],
      widget.viewStyle,
    );
    return math.min(
      room.before + room.after,
      size.shortestSide * SeguiTreeLayout.shapeMarkShareMax,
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
      if (info == null) return;
      info.isLeaf ? widget.onTipEdit?.call() : controller.toggleFold(nearest);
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
    bool alignsTips = false,
  }) {
    double minX = double.infinity, maxX = -double.infinity;
    double minY = double.infinity, maxY = -double.infinity;
    void include(double x, double y) {
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minY = math.min(minY, y);
      maxY = math.max(maxY, y);
    }

    for (final TreeShapePoint p in points) {
      include(p.x, p.y);
    }
    // Aligned names start on the circle through the farthest tip, so every
    // tip's place on that circle must fit too.
    if (alignsTips) {
      TreeShapePoint? root;
      double outer = 0;
      for (final TreeShapePoint p in points) {
        if (p.parent == null) root = p;
      }
      if (root != null) {
        for (final TreeShapePoint p in points) {
          if (p.isLeaf) {
            outer =
                math.max(outer, Offset(p.x - root.x, p.y - root.y).distance);
          }
        }
        for (final TreeShapePoint p in points) {
          if (!p.isLeaf) continue;
          final Offset direction = Offset(p.x - root.x, p.y - root.y);
          final double length = direction.distance;
          if (length == 0) continue;
          final Offset at = direction / length * outer;
          include(root.x + at.dx, root.y + at.dy);
        }
      }
    }
    if (points.isEmpty) {
      minX = maxX = minY = maxY = 0;
    }
    // Names sit all around the tree.
    const double pad = SeguiTreeLayout.inset;
    final double left = pad + reserve.left + margin;
    final double top = pad + reserve.top + margin;
    final double width =
        math.max(1, size.width - left - pad - reserve.right - margin);
    final double height =
        math.max(1, size.height - top - pad - reserve.bottom - margin);
    final double spanX = math.max(maxX - minX, 1e-9);
    final double spanY = math.max(maxY - minY, 1e-9);
    _scale = math.min(width / spanX, height / spanY);
    _origin = Offset(
      left + (width - spanX * _scale) / 2 - minX * _scale,
      top + (height - spanY * _scale) / 2 - minY * _scale,
    );
  }

  /// A fit that leaves room below or above the tree for the scale bar of
  /// [viewStyle], or none when [viewStyle] is null or hides it.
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
  }) {
    final double space = viewStyle == null || !viewStyle.showScaleBar
        ? 0
        : scaleBarSpace(viewStyle, style, textScaler);
    return TreeShapeFit(
      points: points,
      shape: shape,
      size: size,
      margin: margin,
      zoom: zoom,
      pan: pan,
      reserve: space == 0
          ? EdgeInsets.zero
          : viewStyle!.scaleBarTop
              ? EdgeInsets.only(top: space)
              : EdgeInsets.only(bottom: space),
      alignsTips:
          viewStyle?.alignTips == true && shape == TreeViewShape.circular,
    );
  }

  final List<TreeShapePoint> points;
  final TreeViewShape shape;
  final double zoom;
  final Offset pan;

  /// Room kept for the scale bar on each side.
  final EdgeInsets reserve;
  // Screen pixels per tree unit at zoom 1, the same on both axes.
  late final double _scale;
  late final Offset _origin;

  /// Screen position of tree position ([x], [y]).
  Offset toScreenXY(double x, double y) =>
      Offset(_origin.dx + x * _scale, _origin.dy + y * _scale) * zoom + pan;

  Offset toScreen(TreeShapePoint p) => toScreenXY(p.x, p.y);

  /// Screen length of [length] tree units, for circle radii.
  double toLength(double length) => length * _scale * zoom;

  /// Screen pixels per tree unit along the depth of the tree.
  double get depthPixels => _scale * zoom;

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

  /// How far the triangle of a folded clade at [p] reaches out from its node
  /// in a circular tree; zero for other points.
  double foldWidth(TreeShapePoint p) {
    final double? from = p.arcFrom;
    final double? to = p.arcTo;
    if (!p.isLeaf || from == null || to == null) return 0;
    return math.min(
      (to - from) * toLength(p.depth) / 2,
      SeguiTreeLayout.row * 1.5,
    );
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
    final double length =
        viewStyle.scaleBarLength ?? niceStep(size.width / perUnit / 5);
    if (!length.isFinite || length <= 0) return null;
    final int decimals = viewStyle.axisDecimals ?? treeLengthDecimals(length);
    final TextPainter label = TextPainter(
      text: TextSpan(
        text: treeScaleBarText(length, decimals, viewStyle.axisUnit),
        style: style.valueStyle.copyWith(color: style.branch),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final double pixels = length * perUnit;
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
}

/// Draws a whole-tree layout: rays and arcs for circular trees and straight
/// lines for unrooted ones, with tip names.
class TreeShapePainter extends CustomPainter {
  TreeShapePainter({
    required this.fit,
    required this.controller,
    required this.style,
    required this.branchWidth,
    required this.textScaler,
    this.showSelection = true,
    this.viewStyle = const TreeViewStyle(),
    this.openAngle = 360,
    this.timescale,
  }) : super(repaint: SilhouettePictures.instance);

  final TreeShapeFit fit;
  final TreeViewController controller;
  final TreeCanvasStyle style;
  final double branchWidth;
  final TextScaler textScaler;
  final bool showSelection;

  /// Scale bar settings.
  final TreeViewStyle viewStyle;

  /// How far a circular tree goes around, in degrees.
  final double openAngle;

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
        if (p.isLeaf) {
          // A folded clade widens from its node to the angles of its arc.
          final Offset at = fit.toScreen(p);
          canvas.drawPath(
            Path()
              ..moveTo(at.dx, at.dy)
              ..arcTo(
                Rect.fromCircle(
                  center: center,
                  radius: radius + fit.foldWidth(p),
                ),
                from,
                to - from,
                false,
              )
              ..close(),
            Paint()..color = style.folded.withValues(alpha: 0.35),
          );
          continue;
        }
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
    final TreeShapeLayout layout = _layout(points);
    _paintNames(canvas, layout.leaves);
    final Rect view = Offset.zero & size;
    for (final (TreeCladeMark mark, Rect box) in layout.drawings) {
      // Too small to see until the tree is zoomed, or out of view.
      if (box.height < 1.5 || !box.overlaps(view)) continue;
      paintTreeSilhouette(canvas, mark, box, flip: mark.flip);
    }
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
      const Offset tick = Offset(0, scaleBarEnd);
      for (final Offset end in [bar.start, bar.end]) {
        canvas.drawLine(end - tick, end + tick, line);
      }
    }
    bar.label.paint(canvas, bar.labelAt);
    bar.label.dispose();
  }

  // Leaves with their names, and the silhouettes, placed for this fit.
  TreeShapeLayout _layout(List<TreeShapePoint> points) {
    final int cursor = _cursor;
    final bool isCircle = fit.shape == TreeViewShape.circular;
    final Offset center = fit.toScreenXY(0, 0);
    return TreeShapeLayout(
      fit: fit,
      marks: controller.hasCladeMarks ? controller.cladeMarks : const [],
      viewStyle: viewStyle,
      rowCount: controller.rowCount,
      openAngle: openAngle,
      leaves: [
        for (final TreeShapePoint p in points)
          if (p.isLeaf)
            TreeShapeLeaf(
              point: p,
              origin: isCircle ? center : fit.toScreen(p),
              angle: p.angle,
              tip: (isCircle ? fit.toLength(p.depth) : 0) + fit.foldWidth(p),
              name: viewStyle.showTipNames ? _name(p, cursor) : null,
            ),
      ],
    );
  }

  TextPainter? _name(TreeShapePoint p, int cursor) {
    final String name = controller.source.nodeInfo(p.node)?.label ?? '';
    if (name.isEmpty) return null;
    final TextStyle textStyle = p.node == cursor
        ? style.labelStyle.copyWith(
            color: style.cursor,
            fontWeight: FontWeight.bold,
          )
        : style.labelStyle;
    return TextPainter(
      text: tipTextSpan(controller.source.tipSpans(name), textStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
  }

  // Tip names along each tip's angle, flipped on the left so they read
  // upright.
  void _paintNames(Canvas canvas, List<TreeShapeLeaf> leaves) {
    final bool isAligned =
        viewStyle.alignTips && fit.shape == TreeViewShape.circular;
    final Paint leader = Paint()
      ..color = style.branch.withValues(alpha: 0.5)
      ..strokeWidth = SeguiStroke.thin;
    for (final TreeShapeLeaf leaf in leaves) {
      final TextPainter? name = leaf.name;
      if (name == null) continue;
      if (isAligned) {
        final double from = leaf.tip + SeguiSpacing.xs;
        final double to = (leaf.leaderEnd ?? leaf.nameStart) - SeguiSpacing.xs;
        if (to - from > SeguiSpacing.xxs) {
          paintDottedLine(canvas, leaf.at(from), leaf.at(to), leader);
        }
      }
      final double angle = leaf.angle;
      final bool isFlipped = math.cos(angle) < -1e-9;
      final Offset at = leaf.at(leaf.nameStart);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(isFlipped ? angle + math.pi : angle);
      name.paint(
        canvas,
        Offset(isFlipped ? -name.width : 0, -name.height / 2),
      );
      canvas.restore();
      name.dispose();
    }
  }

  @override
  bool shouldRepaint(TreeShapePainter oldDelegate) => true;
}

/// Geologic timescale placed on a whole-tree shape: rings behind a circular
/// tree.
class ShapeTimescale {
  const ShapeTimescale._({
    this.rings = const [],
    this.center = Offset.zero,
    this.startAngle = 0,
    this.sweep = 2 * math.pi,
    this.labelAngle = -math.pi / 2,
  });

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
            _fade(band, background),
          ),
      ],
      center: fit.toScreenXY(0, 0),
      startAngle: start,
      sweep: sweep,
      labelAngle: isFull ? -math.pi / 2 : maxAngle + gap / 2,
    );
  }

  /// Inner and outer radius, band, and fill of each ring.
  final List<(double, double, TimescaleBand, Color)> rings;
  final Offset center;
  final double startAngle;
  final double sweep;

  /// Direction from the center along which ring names sit.
  final double labelAngle;

  /// The band under [position], if any.
  TimescaleBand? bandAt(Offset position) {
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
        maxHeight: outer - inner,
      );
    }
  }

  // A ring color over the background. Rings are the only bands a circular
  // tree has, so they keep their full color on light backgrounds and fade
  // on dark ones, where branches are light.
  static Color _fade(TimescaleBand band, Color background) {
    final bool isDark = background.computeLuminance() < 0.5;
    return Color.lerp(background, Color(band.fill), isDark ? 0.45 : 1.0)!;
  }

  // Paints [text] centered on [at] when it fits in [maxHeight].
  static void _paintLabel(
    Canvas canvas,
    String text,
    TextStyle textStyle,
    TextScaler textScaler,
    Offset at, {
    required double maxHeight,
  }) {
    final TextPainter label = TextPainter(
      text: TextSpan(text: text, style: textStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout();
    if (label.height > maxHeight) {
      label.dispose();
      return;
    }
    label.paint(canvas, at - Offset(label.width / 2, label.height / 2));
    label.dispose();
  }
}
