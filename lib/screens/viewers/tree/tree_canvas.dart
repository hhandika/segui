import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

/// Pixel layout of the tree for a viewport [viewportWidth] wide.
class TreeGeometry {
  TreeGeometry({
    required TreeViewController controller,
    required double viewportWidth,
    required this.nameWidth,
  })  : treeWidth = math.max(
              0.0,
              viewportWidth - nameWidth - SeguiTreeLayout.inset * 2,
            ) *
            controller.zoom,
        rowCount = controller.rowCount {
    final (double min, double max) = controller.xRange;
    scale = TreeScaleMap(
      min: min,
      max: max,
      width: treeWidth,
      inset: SeguiTreeLayout.inset,
    );
  }

  final double nameWidth;
  final double treeWidth;
  final int rowCount;
  late final TreeScaleMap scale;

  double get width => treeWidth + SeguiTreeLayout.inset * 2 + nameWidth;
  double get height => rowCount * SeguiTreeLayout.row;

  /// Vertical center of [row].
  static double rowCenter(int row) =>
      row * SeguiTreeLayout.row + SeguiTreeLayout.row / 2;
}

/// Branches, layer values, and tip names of the rows in view. Scrolls both
/// ways; only the visible rows are drawn.
class TreeCanvas extends StatelessWidget {
  const TreeCanvas({
    super.key,
    required this.controller,
    required this.vertical,
    required this.horizontal,
    required this.nameWidth,
    this.matches = const {},
  });

  final TreeViewController controller;
  final ScrollController vertical;
  final ScrollController horizontal;
  final double nameWidth;

  /// Tips matching the find text.
  final Set<int> matches;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TreeCanvasStyle style = TreeCanvasStyle.of(theme);
    return LayoutBuilder(
      builder: (context, constraints) {
        final TreeGeometry geometry = TreeGeometry(
          controller: controller,
          viewportWidth: constraints.maxWidth,
          nameWidth: nameWidth,
        );
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          // The vertical scroll view sits inside the horizontal one, so its
          // scrollbar listens one level down and stays at the viewport edge.
          child: Scrollbar(
            controller: vertical,
            notificationPredicate: (notification) => notification.depth == 1,
            child: Scrollbar(
              controller: horizontal,
              child: SingleChildScrollView(
                controller: horizontal,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: math.max(geometry.width, constraints.maxWidth),
                  child: SingleChildScrollView(
                    controller: vertical,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) =>
                          _tap(geometry, details.localPosition),
                      child: CustomPaint(
                        size: Size(geometry.width, geometry.height),
                        painter: TreePainter(
                          controller: controller,
                          geometry: geometry,
                          vertical: vertical,
                          viewportHeight: constraints.maxHeight,
                          style: style,
                          matches: matches,
                          textScaler: MediaQuery.textScalerOf(context),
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

  // Selects the node nearest the tap on its row. Tapping the cursor again
  // folds or unfolds it.
  void _tap(TreeGeometry geometry, Offset position) {
    final int? node = nodeAt(controller, geometry, position);
    if (node == null) return;
    if (node == controller.cursor) {
      final TreeNodeInfo? info = controller.cursorInfo;
      if (info != null && !info.isLeaf) controller.toggleFold(node);
    } else {
      controller.select(node, reveal: false);
    }
  }
}

/// Node drawn nearest [position] on its row, or null when the row has not
/// loaded. A tap on a tip's name picks the tip.
int? nodeAt(
  TreeViewController controller,
  TreeGeometry geometry,
  Offset position,
) {
  final int row = (position.dy / SeguiTreeLayout.row).floor();
  if (row < 0 || row >= controller.rowCount) return null;
  final TreeRowPage? page =
      controller.rows.pageAt(row ~/ TreeRowCache.pageRows);
  if (page == null) return null;
  final Set<int> tips = {for (final TreeRowItem item in page.items) item.node};
  int? nearest;
  double best = double.infinity;
  for (final TreeBranch branch in page.branches) {
    if (branch.row != row) continue;
    final double x = geometry.scale.toPixel(branch.to);
    final bool isOnName = tips.contains(branch.node) && position.dx > x;
    final double distance = isOnName ? 0 : (position.dx - x).abs();
    if (distance < best) {
      best = distance;
      nearest = branch.node;
    }
  }
  return nearest;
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
  final SeguiColors colors;
  final TextStyle labelStyle;
  final TextStyle valueStyle;

  /// Branch color for a layer value from 0 to 1.
  Color branchColor(double t) =>
      colors.heatmapAt(t) ?? Color.lerp(branch, cursor, t)!;
}

/// Draws the rows in view of a tree, from pages read through the
/// controller's row cache.
class TreePainter extends CustomPainter {
  TreePainter({
    required this.controller,
    required this.geometry,
    required this.vertical,
    required this.viewportHeight,
    required this.style,
    required this.matches,
    required this.textScaler,
  }) : super(repaint: Listenable.merge([vertical, controller.rows]));

  final TreeViewController controller;
  final TreeGeometry geometry;
  final ScrollController vertical;
  final double viewportHeight;
  final TreeCanvasStyle style;
  final Set<int> matches;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    const double rowHeight = SeguiTreeLayout.row;
    final double top = vertical.hasClients ? vertical.offset : 0;
    final int rowCount = geometry.rowCount;
    if (rowCount == 0) return;
    final int first = (top / rowHeight).floor().clamp(0, rowCount - 1);
    final int last =
        ((top + viewportHeight) / rowHeight).ceil().clamp(0, rowCount - 1);
    final TreeScaleMap scale = geometry.scale;

    final int cursorRow = controller.cursorRow;
    if (cursorRow >= first && cursorRow <= last) {
      canvas.drawRect(
        Rect.fromLTWH(0, cursorRow * rowHeight, size.width, rowHeight),
        Paint()..color = style.cursorRow,
      );
    }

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
      final bool isCursor = node == controller.cursor;
      final double? t = marks[node]?.color;
      return Paint()
        ..color = isCursor
            ? style.cursor
            : (t == null ? style.branch : style.branchColor(t))
        ..strokeWidth =
            isCursor ? SeguiTreeLayout.branchSelected : SeguiTreeLayout.branch
        ..strokeCap = StrokeCap.square;
    }

    // Connectors may reach far past the view; draw only the visible part.
    final double clipTop = first * rowHeight - rowHeight;
    final double clipBottom = (last + 2) * rowHeight;
    for (final TreeRowPage page in pages) {
      for (final TreeConnector c in page.connectors) {
        final double x = scale.toPixel(c.x);
        final double y1 = math.max(TreeGeometry.rowCenter(c.top), clipTop);
        final double y2 =
            math.min(TreeGeometry.rowCenter(c.bottom), clipBottom);
        if (y1 < y2) {
          canvas.drawLine(Offset(x, y1), Offset(x, y2), paintFor(c.node));
        }
      }
    }
    for (final TreeRowPage page in pages) {
      for (final TreeBranch b in page.branches) {
        if (b.row < first || b.row > last) continue;
        final double y = TreeGeometry.rowCenter(b.row);
        final double x2 = scale.toPixel(b.to);
        final double x1 =
            b.isRoot ? x2 - SeguiTreeLayout.inset / 2 : scale.toPixel(b.from);
        canvas.drawLine(Offset(x1, y), Offset(x2, y), paintFor(b.node));
        final String? text = marks[b.node]?.text;
        final bool isTip = page.items.any((i) => i.node == b.node);
        if (text != null && !isTip) {
          // Above the branch, right before the node, when it fits.
          final TextPainter value = _text(text, style.valueStyle);
          if (value.width + SeguiSpacing.xs < x2 - x1) {
            value.paint(
              canvas,
              Offset(x2 - value.width - SeguiSpacing.xxs, y - value.height),
            );
          }
        }
      }
    }
    for (final TreeRowPage page in pages) {
      for (final TreeRowItem item in page.items) {
        if (item.row < first || item.row > last) continue;
        final double y = TreeGeometry.rowCenter(item.row);
        double x = scale.toPixel(item.x) + SeguiSpacing.xs;
        final bool isCursor = item.node == controller.cursor;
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
          final String tips = '${item.tips} tips';
          labelStyle = labelStyle.copyWith(color: style.folded);
          final String text =
              item.label.isEmpty ? tips : '${item.label} · $tips';
          _label(canvas, text, labelStyle, x, y, false);
          continue;
        }
        final double end = _label(
          canvas,
          item.label,
          labelStyle,
          x,
          y,
          matches.contains(item.node),
        );
        final String? values = marks[item.node]?.text;
        if (values != null) {
          final TextPainter value = _text(values, style.valueStyle);
          value.paint(
            canvas,
            Offset(end + SeguiSpacing.md, y - value.height / 2),
          );
        }
      }
    }
  }

  // Paints [text] centered on [y] from [x]; returns where it ends.
  double _label(
    Canvas canvas,
    String text,
    TextStyle textStyle,
    double x,
    double y,
    bool isMatch,
  ) {
    final TextPainter painter = _text(text, textStyle);
    final Offset at = Offset(x, y - painter.height / 2);
    if (isMatch) {
      canvas.drawRect(
        (at & painter.size).inflate(SeguiSpacing.xxs),
        Paint()..color = style.match,
      );
    }
    painter.paint(canvas, at);
    return x + painter.width;
  }

  TextPainter _text(String text, TextStyle textStyle) {
    return TextPainter(
      text: TextSpan(text: text, style: textStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
  }

  @override
  bool shouldRepaint(TreePainter oldDelegate) => true;
}

/// Branch length scale above the canvas, following its horizontal scroll.
class TreeRuler extends StatelessWidget {
  const TreeRuler({
    super.key,
    required this.controller,
    required this.horizontal,
    required this.nameWidth,
  });

  final TreeViewController controller;
  final ScrollController horizontal;
  final double nameWidth;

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
            ),
            horizontal: horizontal,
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
    required this.textStyle,
    required this.tickColor,
    required this.textScaler,
  }) : super(repaint: horizontal);

  final TreeGeometry geometry;
  final ScrollController horizontal;
  final TextStyle textStyle;
  final Color tickColor;
  final TextScaler textScaler;

  /// Pixels between ticks, at least.
  static const double gap = 80;

  @override
  void paint(Canvas canvas, Size size) {
    final TreeScaleMap scale = geometry.scale;
    final double left = horizontal.hasClients ? horizontal.offset : 0;
    if (scale.width <= 0 || scale.max <= scale.min) return;
    final double perPixel = (scale.max - scale.min) / scale.width;
    final double step = niceStep(perPixel * gap);
    final int decimals = math.max(0, -(math.log(step) / math.ln10).floor());
    final Paint tick = Paint()
      ..color = tickColor
      ..strokeWidth = SeguiStroke.thin;
    for (double value = (scale.min / step).ceil() * step;
        value <= scale.max + step * 1e-9;
        value += step) {
      final double x = scale.toPixel(value) - left;
      if (x < 0) continue;
      if (x > size.width) break;
      canvas.drawLine(
        Offset(x, size.height - SeguiSpacing.sm),
        Offset(x, size.height),
        tick,
      );
      final TextPainter label = TextPainter(
        text: TextSpan(text: value.toStringAsFixed(decimals), style: textStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      label.paint(canvas, Offset(x + SeguiSpacing.xxs, 0));
    }
  }

  @override
  bool shouldRepaint(_RulerPainter oldDelegate) => true;
}
