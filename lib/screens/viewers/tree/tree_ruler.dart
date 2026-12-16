import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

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
