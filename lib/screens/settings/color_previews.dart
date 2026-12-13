import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/report/data_bar.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

/// Sample alignments for residue previews: four taxa of twelve sites.
const List<String> sampleDna = [
  'ACGTACGTTAGC',
  'ACGTTCGTTAGC',
  'ACG-ACGATAGC',
  'ACGTACGTTNGC',
];

const List<String> sampleProtein = [
  'MKVLAAGIDEPS',
  'MKVLSAGIDEPC',
  'MRVL-AGWDEPS',
  'MKVIAAGHDYPS',
];

/// Values for the sample table, chart, and heatmap.
const List<double> _sampleValues = [0.92, 0.64, 0.31];
const List<String> _sampleNames = ['Sample A', 'Sample B', 'Sample C'];

/// A strip of palette fills, each with its line color drawn underneath.
class PaletteSwatch extends StatelessWidget {
  const PaletteSwatch({super.key, required this.fills, required this.lines});

  final List<Color> fills;
  final List<Color> lines;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(SeguiRadius.xs),
        child: Row(
          children: [
            for (int i = 0; i < fills.length; i++)
              Expanded(
                child: Column(
                  children: [
                    Container(
                      height: SeguiColorSettingsLayout.swatchHeight,
                      color: fills[i],
                    ),
                    Container(
                      height: SeguiColorSettingsLayout.swatchLine,
                      color: lines[i],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A colormap from low (left) to high (right).
class GradientBar extends StatelessWidget {
  const GradientBar({
    super.key,
    required this.stops,
    this.height = SeguiColorSettingsLayout.gradientHeight,
  });

  final List<Color> stops;
  final double height;

  @override
  Widget build(BuildContext context) {
    final List<Color> colors = stops.length > 1
        ? stops
        : [
            for (int i = 0; i < 2; i++)
              stops.isEmpty ? Theme.of(context).colorScheme.primary : stops[0],
          ];
    return ExcludeSemantics(
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(SeguiRadius.xs),
          gradient: LinearGradient(colors: colors),
        ),
      ),
    );
  }
}

/// Three numbers over data bars, drawn with the report tables' cell.
class MiniDataTable extends StatelessWidget {
  const MiniDataTable({super.key, required this.barColor});

  final Color barColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? style = theme.textTheme.bodySmall;
    return ExcludeSemantics(
      child: Column(
        children: [
          for (int i = 0; i < _sampleValues.length; i++)
            SizedBox(
              height: SeguiColorSettingsLayout.tableRow,
              child: Row(
                children: [
                  Expanded(child: Text(_sampleNames[i], style: style)),
                  Expanded(
                    child: DataBarCell(
                      fraction: _sampleValues[i],
                      color: barColor,
                      child: Text(
                        (_sampleValues[i] * 100).toStringAsFixed(1),
                        style: style,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Four taxa of a small alignment, colored like the alignment viewer.
class MiniAlignment extends StatelessWidget {
  const MiniAlignment({
    super.key,
    required this.palette,
    required this.rows,
    this.mode = AlignmentColorMode.base,
    this.cellSize = SeguiColorSettingsLayout.residueCell,
  });

  final ResiduePalette palette;
  final List<String> rows;
  final AlignmentColorMode mode;

  /// Side of a residue cell. Rows shrink to fit narrow screens.
  final double cellSize;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final ResiduePalette shown =
        mode == AlignmentColorMode.mono ? ResiduePalette.mono(colors) : palette;
    final TextTheme text = Theme.of(context).textTheme;
    final TextStyle style = (cellSize > SeguiColorSettingsLayout.residueCell
            ? text.labelLarge!
            : text.labelSmall!)
        .copyWith(fontFamily: 'monospace', height: 1);
    return ExcludeSemantics(
      child: FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int r = 0; r < rows.length; r++)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int s = 0; s < rows[r].length; s++)
                    _ResidueCell(
                      code: rows[r].codeUnitAt(s),
                      isIdentity: mode == AlignmentColorMode.reference &&
                          r > 0 &&
                          rows[r][s] != '-' &&
                          rows[r][s] == rows[0][s],
                      palette: shown,
                      style: style,
                      size: cellSize,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _ResidueCell extends StatelessWidget {
  const _ResidueCell({
    required this.code,
    required this.isIdentity,
    required this.palette,
    required this.style,
    required this.size,
  });

  final int code;
  final bool isIdentity;
  final ResiduePalette palette;
  final TextStyle style;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: isIdentity ? colors.surfaceContainer : palette.colorOf(code),
      child: Text(
        isIdentity ? '.' : String.fromCharCode(code),
        style: style.copyWith(
          color: isIdentity ? colors.onSurfaceVariant : palette.onResidue,
        ),
      ),
    );
  }
}

/// A sample bar chart and line chart in the palette's colors.
class MiniChart extends StatelessWidget {
  const MiniChart({
    super.key,
    required this.colors,
    this.series = 4,
    this.height = SeguiColorSettingsLayout.chartHeight,
  });

  final SeguiColors colors;

  /// Bars and lines drawn, one per palette color.
  final int series;

  /// Fixed height, or null to fill the parent.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Color> lines = [
      for (int i = 0; i < series; i++) colors.lineAt(i),
    ];
    final TextStyle text = theme.textTheme.labelSmall!.copyWith(
      color: theme.colorScheme.onSurface,
    );
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: SeguiSpacing.lg,
          children: [
            Expanded(
              flex: 2,
              child: CustomPaint(
                painter: PublicationBarPainter(
                  fills: [for (int i = 0; i < series; i++) colors.seriesAt(i)],
                  lines: lines,
                  axis: theme.colorScheme.onSurface,
                  text: text,
                ),
              ),
            ),
            Expanded(
              flex: 3,
              child: CustomPaint(
                painter: PublicationLinePainter(
                  lines: lines,
                  axis: theme.colorScheme.onSurface,
                  text: text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Draws a chart's frame like a figure in a paper: left and bottom axes,
/// outward ticks with numbered labels on the y-axis, and axis titles.
/// Subclasses draw the data inside [plotRect].
abstract class PublicationChartPainter extends CustomPainter {
  PublicationChartPainter({
    required this.axis,
    required this.text,
    required this.yTicks,
    required this.yTitle,
    required this.xTitle,
  });

  final Color axis;
  final TextStyle text;
  final List<double> yTicks;
  final String yTitle;
  final String xTitle;

  Paint get axisPaint => Paint()
    ..color = axis
    ..strokeWidth = SeguiStroke.thin
    ..style = PaintingStyle.stroke;

  /// Width kept right of the plot, such as for a legend.
  double get rightReserve => 0;

  /// The data area of a chart of [size], leaving room for the axes.
  Rect plotRect(Size size) {
    final double yLabelWidth =
        yTicks.map((v) => label(v.toStringAsFixed(0)).width).reduce(math.max);
    final double row = label(yTitle).height;
    return Rect.fromLTRB(
      row +
          SeguiSpacing.xs +
          yLabelWidth +
          SeguiSpacing.xs +
          SeguiColorSettingsLayout.chartTick,
      text.fontSize! / 2,
      size.width - SeguiSpacing.sm - rightReserve,
      size.height -
          SeguiColorSettingsLayout.chartTick -
          SeguiSpacing.xs -
          row * 2,
    );
  }

  /// Pixel height of [value] on the y-axis of [plot].
  double yAt(Rect plot, double value) =>
      plot.bottom -
      plot.height * (value - yTicks.first) / (yTicks.last - yTicks.first);

  /// Draws both axes, the y ticks and labels, and the axis titles.
  void paintFrame(Canvas canvas, Size size, Rect plot) {
    const double tick = SeguiColorSettingsLayout.chartTick;
    final Paint paint = axisPaint;
    canvas.drawLine(plot.bottomLeft, plot.topLeft, paint);
    canvas.drawLine(plot.bottomLeft, plot.bottomRight, paint);
    for (final double v in yTicks) {
      final Offset p = Offset(plot.left, yAt(plot, v));
      canvas.drawLine(p, p.translate(-tick, 0), paint);
      final TextPainter value = label(v.toStringAsFixed(0));
      value.paint(
        canvas,
        p.translate(-tick - SeguiSpacing.xs - value.width, -value.height / 2),
      );
    }
    final TextPainter x = label(xTitle);
    x.paint(
      canvas,
      Offset(plot.center.dx - x.width / 2, size.height - x.height),
    );
    final TextPainter y = label(yTitle);
    canvas
      ..save()
      ..translate(0, plot.center.dy + y.width / 2)
      ..rotate(-math.pi / 2);
    y.paint(canvas, Offset.zero);
    canvas.restore();
  }

  /// A tick below the x-axis at [x] with [value] under it.
  void paintXTick(Canvas canvas, Rect plot, double x, String value) {
    const double tick = SeguiColorSettingsLayout.chartTick;
    final Offset p = Offset(x, plot.bottom);
    canvas.drawLine(p, p.translate(0, tick), axisPaint);
    final TextPainter painter = label(value);
    painter.paint(canvas, p.translate(-painter.width / 2, tick));
  }

  TextPainter label(String value) => TextPainter(
        text: TextSpan(text: value, style: text),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  bool shouldRepaint(covariant PublicationChartPainter old) {
    return old.axis != axis || old.text != text;
  }
}

/// Sample read shares as bars, each fill outlined in its line color.
class PublicationBarPainter extends PublicationChartPainter {
  PublicationBarPainter({
    required this.fills,
    required this.lines,
    required super.axis,
    required super.text,
  }) : super(
          yTicks: const [0, 25, 50, 75, 100],
          yTitle: 'Reads (%)',
          xTitle: 'Sample',
        );

  final List<Color> fills;
  final List<Color> lines;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect plot = plotRect(size);
    final double slot = plot.width / fills.length;
    for (int i = 0; i < fills.length; i++) {
      final double value = 92 - 70 * i / fills.length;
      final Rect bar = Rect.fromLTRB(
        plot.left + slot * (i + 0.15),
        yAt(plot, value),
        plot.left + slot * (i + 0.85),
        plot.bottom,
      );
      canvas.drawRect(bar, Paint()..color = fills[i]);
      canvas.drawRect(
        bar,
        Paint()
          ..color = lines[i]
          ..style = PaintingStyle.stroke
          ..strokeWidth = SeguiStroke.thin,
      );
      paintXTick(canvas, plot, bar.center.dx, '${i + 1}');
    }
    paintFrame(canvas, size, plot);
  }

  @override
  bool shouldRepaint(covariant PublicationBarPainter old) {
    return super.shouldRepaint(old) || old.fills != fills || old.lines != lines;
  }
}

/// Marker shapes that tell series apart without color, in series order.
enum ChartMarker { circle, square, triangle, diamond, invertedTriangle, cross }

/// Sample read quality as lines, with a marker shape per series and a
/// legend without a frame.
class PublicationLinePainter extends PublicationChartPainter {
  PublicationLinePainter({
    required this.lines,
    required super.axis,
    required super.text,
  }) : super(
          yTicks: const [20, 25, 30, 35, 40],
          yTitle: 'Mean quality',
          xTitle: 'Position (bp)',
        );

  final List<Color> lines;

  static const List<double> _xTicks = [0, 50, 100, 150];
  static const int _points = 7;

  /// Sample mean quality along a 150 bp read, falling toward the end.
  static double sampleValue(int series, double x) {
    final double t = x / 150;
    return 38.5 - series * 0.8 - (5 + series * 1.6) * t * t;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Rect plot = plotRect(size);
    Offset at(double x, double y) =>
        Offset(plot.left + plot.width * x / _xTicks.last, yAt(plot, y));
    for (int i = 0; i < lines.length; i++) {
      final Path path = Path();
      for (int x = 0; x <= _xTicks.last; x += 5) {
        final Offset p = at(x.toDouble(), sampleValue(i, x.toDouble()));
        x == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = lines[i]
          ..strokeWidth = SeguiStroke.regular
          ..style = PaintingStyle.stroke,
      );
      for (int k = 0; k < _points; k++) {
        final double x = _xTicks.last * k / (_points - 1);
        _marker(canvas, at(x, sampleValue(i, x)), i, lines[i]);
      }
    }
    // Axes over the series, so lines never cover them.
    paintFrame(canvas, size, plot);
    for (final double v in _xTicks) {
      paintXTick(canvas, plot, at(v, yTicks.first).dx, v.toStringAsFixed(0));
    }
    _legend(canvas, plot);
  }

  @override
  bool shouldRepaint(covariant PublicationLinePainter old) {
    return super.shouldRepaint(old) || old.lines != lines;
  }

  @override
  double get rightReserve {
    if (lines.isEmpty) return 0;
    final double names = [
      for (int i = 0; i < lines.length; i++) label('Sample ${i + 1}').width,
    ].reduce(math.max);
    return SeguiSpacing.md +
        SeguiColorSettingsLayout.chartLegendKey +
        SeguiSpacing.xs +
        names;
  }

  /// One row per series right of the plot, from its top.
  void _legend(Canvas canvas, Rect plot) {
    const double key = SeguiColorSettingsLayout.chartLegendKey;
    final List<TextPainter> names = [
      for (int i = 0; i < lines.length; i++) label('Sample ${i + 1}'),
    ];
    if (names.isEmpty) return;
    final double row = names.first.height;
    final double left = plot.right + SeguiSpacing.md;
    for (int i = 0; i < names.length; i++) {
      final double y = plot.top + row * i + row / 2;
      canvas.drawLine(
        Offset(left, y),
        Offset(left + key, y),
        Paint()
          ..color = lines[i]
          ..strokeWidth = SeguiStroke.regular,
      );
      _marker(canvas, Offset(left + key / 2, y), i, lines[i]);
      names[i].paint(
        canvas,
        Offset(left + key + SeguiSpacing.xs, y - row / 2),
      );
    }
  }

  void _marker(Canvas canvas, Offset c, int series, Color color) {
    const double r = SeguiColorSettingsLayout.chartMarker;
    final Paint fill = Paint()..color = color;
    final ChartMarker shape =
        ChartMarker.values[series % ChartMarker.values.length];
    switch (shape) {
      case ChartMarker.circle:
        canvas.drawCircle(c, r, fill);
      case ChartMarker.square:
        canvas.drawRect(Rect.fromCircle(center: c, radius: r * 0.85), fill);
      case ChartMarker.triangle:
        canvas.drawPath(_polygon(c, r * 1.15, -math.pi / 2, 3), fill);
      case ChartMarker.diamond:
        canvas.drawPath(_polygon(c, r * 1.2, 0, 4), fill);
      case ChartMarker.invertedTriangle:
        canvas.drawPath(_polygon(c, r * 1.15, math.pi / 2, 3), fill);
      case ChartMarker.cross:
        final Paint stroke = Paint()
          ..color = color
          ..strokeWidth = SeguiStroke.regular;
        canvas
          ..drawLine(c.translate(-r, -r), c.translate(r, r), stroke)
          ..drawLine(c.translate(-r, r), c.translate(r, -r), stroke);
    }
  }

  Path _polygon(Offset c, double r, double start, int sides) {
    final Path path = Path();
    for (int k = 0; k < sides; k++) {
      final double a = start + 2 * math.pi * k / sides;
      final Offset p = c + Offset(math.cos(a), math.sin(a)) * r;
      k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }
}

/// A small heatmap of the colormap, as in the sample spread charts.
class MiniHeatmap extends StatelessWidget {
  const MiniHeatmap({
    super.key,
    required this.colors,
    this.rows = 4,
    this.columns = 16,
    this.height = SeguiColorSettingsLayout.heatmapHeight,
  });

  final SeguiColors colors;
  final int rows;
  final int columns;
  final double height;

  @override
  Widget build(BuildContext context) {
    final Color primary = Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            for (int r = 0; r < rows; r++)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (int c = 0; c < columns; c++)
                      Expanded(
                        child: ColoredBox(
                          color: _shade(
                            (math.sin(c / 3 + r) + 1) / 2,
                            primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Color _shade(double t, Color primary) {
    return colors.heatmapAt(t) ??
        primary.withValues(
          alpha: SeguiChartLayout.heatmapMinAlpha +
              (1 - SeguiChartLayout.heatmapMinAlpha) * t,
        );
  }
}

/// A contrast ratio with whether it meets its WCAG minimum. The pass or
/// fail is shown with an icon and words, not color alone.
class ContrastBadge extends StatelessWidget {
  const ContrastBadge({
    super.key,
    required this.label,
    required this.ratio,
    required this.minimum,
  });

  final String label;
  final double ratio;
  final double minimum;

  @override
  Widget build(BuildContext context) {
    final bool passes = ratio >= minimum;
    final String verdict = passes ? 'meets' : 'below';
    return Semantics(
      label: '$label contrast ${ratio.toStringAsFixed(1)} to 1, $verdict '
          'the ${minimum.toStringAsFixed(1)} to 1 minimum',
      excludeSemantics: true,
      child: Chip(
        avatar: Icon(passes ? Icons.check_circle_outline : Icons.error_outline),
        label: Text('$label ${ratio.toStringAsFixed(1)}:1'),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
