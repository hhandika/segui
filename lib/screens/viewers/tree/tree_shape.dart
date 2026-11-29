import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

/// The whole tree drawn at once as a vertical, circular, or unrooted tree,
/// fit to the view. Ctrl or Cmd with the wheel zooms, the wheel and drags
/// pan, and pinching zooms. Clicking selects the nearest node.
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
  });

  final TreeViewController controller;

  /// One of the whole-tree shapes: vertical, circular, or unrooted.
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

  TreeViewController get controller => widget.controller;

  TreeShapeKind get _kind => switch (widget.shape) {
        TreeViewShape.circular => TreeShapeKind.circular,
        TreeViewShape.unrooted => TreeShapeKind.unrooted,
        _ => TreeShapeKind.vertical,
      };

  @override
  void initState() {
    super.initState();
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

  void _onChanged() => setState(() {});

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
    return LayoutBuilder(
      builder: (context, constraints) {
        final Size size = constraints.biggest;
        final TreeShapeFit fit = TreeShapeFit(
          points: points,
          shape: widget.shape,
          size: size,
          margin: widget.nameWidth,
          zoom: _zoom,
          pan: _pan,
        );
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
            onTapUp: (details) => _tap(fit, details.localPosition),
            child: CustomPaint(
              size: size,
              painter: TreeShapePainter(
                fit: fit,
                controller: controller,
                style: style,
                branchWidth: widget.branchWidth,
                showSelection: widget.showSelection,
                textScaler: MediaQuery.textScalerOf(context),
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

  // Selects the node nearest the tap; tapping the selected clade folds it.
  void _tap(TreeShapeFit fit, Offset position) {
    int? nearest;
    double best = SeguiTreeLayout.shapeTapRadius;
    for (final TreeShapePoint p in fit.points) {
      final double distance = (fit.toScreen(p) - position).distance;
      if (distance < best) {
        best = distance;
        nearest = p.node;
      }
    }
    if (nearest == null) {
      controller.clearSelection();
      return;
    }
    if (nearest == controller.cursor && controller.isSelected) {
      final TreeNodeInfo? info = controller.cursorInfo;
      if (info != null && !info.isLeaf) controller.toggleFold(nearest);
    } else {
      controller.select(nearest, reveal: false);
    }
  }
}

/// Places the points of a whole-tree layout on screen: fitted to [size]
/// with [margin] for tip names, then zoomed and panned.
class TreeShapeFit {
  TreeShapeFit({
    required this.points,
    required this.shape,
    required Size size,
    required double margin,
    required this.zoom,
    required this.pan,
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
    // Vertical trees put names below the tips; the others all around.
    final bool isVertical = shape == TreeViewShape.vertical;
    const double pad = SeguiTreeLayout.inset;
    final double left = pad + (isVertical ? 0 : margin);
    final double top = pad + (isVertical ? 0 : margin);
    final double width =
        math.max(1, size.width - left - pad - (isVertical ? 0 : margin));
    final double height = math.max(1, size.height - top - pad - margin);
    final double spanX = math.max(maxX - minX, 1e-9);
    final double spanY = math.max(maxY - minY, 1e-9);
    if (isVertical) {
      // Rows and depth stretch on their own axes.
      _scaleX = width / spanX;
      _scaleY = height / spanY;
    } else {
      _scaleX = _scaleY = math.min(width / spanX, height / spanY);
    }
    _origin = Offset(
      left + (width - spanX * _scaleX) / 2 - minX * _scaleX,
      top + (isVertical ? 0 : (height - spanY * _scaleY) / 2) - minY * _scaleY,
    );
  }

  final List<TreeShapePoint> points;
  final TreeViewShape shape;
  final double zoom;
  final Offset pan;
  late final double _scaleX;
  late final double _scaleY;
  late final Offset _origin;

  /// Screen position of tree position ([x], [y]).
  Offset toScreenXY(double x, double y) =>
      Offset(_origin.dx + x * _scaleX, _origin.dy + y * _scaleY) * zoom + pan;

  Offset toScreen(TreeShapePoint p) => toScreenXY(p.x, p.y);

  /// Screen length of [length] tree units, for circle radii.
  double toLength(double length) => length * _scaleX * zoom;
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
  });

  final TreeShapeFit fit;
  final TreeViewController controller;
  final TreeCanvasStyle style;
  final double branchWidth;
  final TextScaler textScaler;
  final bool showSelection;

  // The selected node, or -1 when none is shown.
  int get _cursor =>
      controller.isSelected && showSelection ? controller.cursor : -1;

  @override
  void paint(Canvas canvas, Size size) {
    final List<TreeShapePoint> points = fit.points;
    if (points.isEmpty) return;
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
        case TreeViewShape.vertical:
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
    _paintNames(canvas, points);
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
      final double angle =
          fit.shape == TreeViewShape.vertical ? math.pi / 2 : p.angle;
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
