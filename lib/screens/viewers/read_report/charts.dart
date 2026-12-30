import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/screens/viewers/report/layout.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/viewers/chart_figure.dart';
import 'package:segui/services/viewers/read_report.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/reads.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:segui/styles/segui_icons.dart';

/// FastQC quality zones: poor below 20, reasonable below 28, good above.
const double _poorQuality = 20;
const double _goodQuality = 28;

/// One line in a [ReadLineChart].
class ChartLine {
  const ChartLine({
    required this.points,
    required this.color,
    this.visible = true,
    this.dashed = false,
    this.width = SeguiStroke.regular,
  });

  final ChartPoints points;
  final Color color;

  /// Hidden lines still bound bands drawn between lines.
  final bool visible;
  final bool dashed;
  final double width;
}

/// Area filled between two lines of a [ReadLineChart], by index.
class ChartBand {
  const ChartBand({required this.from, required this.to, required this.color});

  final int from;
  final int to;
  final Color color;
}

/// Horizontal zone behind a chart, such as a quality range.
class ChartZone {
  const ChartZone({required this.from, required this.to, required this.color});

  final double from;
  final double to;
  final Color color;
}

/// Text for the tooltip of one point, or null to leave the point out.
typedef ChartTooltipText = String? Function(int line, int index);

/// Line chart with tooltips and horizontal zoom and pan.
class ReadLineChart extends StatelessWidget {
  const ReadLineChart({
    super.key,
    required this.lines,
    required this.xLabel,
    required this.yLabel,
    this.bands = const [],
    this.zones = const [],
    this.minY,
    this.maxY,
    this.tooltipText,
    this.legend,
  });

  final List<ChartLine> lines;
  final String xLabel;
  final String yLabel;
  final List<ChartBand> bands;
  final List<ChartZone> zones;
  final double? minY;
  final double? maxY;

  /// Tooltip text. By default each visible line shows its name and value.
  final ChartTooltipText? tooltipText;

  /// Legend entries. By default each visible line, by name.
  final List<(String, Color)>? legend;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle tooltipStyle = theme.textTheme.bodySmall!.copyWith(
      color: colors.onInverseSurface,
    );
    final List<ChartLine> drawn =
        lines.where((l) => !l.points.isEmpty).toList();
    if (drawn.isEmpty) {
      return const ChartPlaceholder(message: 'No data to plot.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChartExportButton(figure: _figure),
        MinWidthScroll(
          minWidth: chartMinWidth(context),
          child: Container(
            height: SeguiChartLayout.height,
            padding: const EdgeInsets.only(right: SeguiChartLayout.rightInset),
            child: ZoomResetFrame(
              builder: (controller) => LineChart(
                LineChartData(
                  minY: minY,
                  maxY: maxY,
                  lineBarsData: [
                    for (final ChartLine line in drawn)
                      _barData(line, SeguiColors.of(context)),
                  ],
                  betweenBarsData: [
                    for (final ChartBand band in bands)
                      BetweenBarsData(
                        fromIndex: band.from,
                        toIndex: band.to,
                        color: band.color,
                      ),
                  ],
                  rangeAnnotations: RangeAnnotations(
                    horizontalRangeAnnotations: [
                      for (final ChartZone zone in zones)
                        HorizontalRangeAnnotation(
                          y1: zone.from,
                          y2: zone.to,
                          color: zone.color,
                        ),
                    ],
                  ),
                  titlesData:
                      chartTitles(context, xLabel: xLabel, yLabel: yLabel),
                  gridData: chartGrid(colors),
                  borderData: chartBorder(colors),
                  clipData: const FlClipData.all(),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipColor: (_) => colors.inverseSurface,
                      maxContentWidth: SeguiChartLayout.tooltipWidth,
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      getTooltipItems: (spots) => [
                        for (final LineBarSpot spot in spots)
                          _tooltipItem(drawn, spot, tooltipStyle),
                      ],
                    ),
                  ),
                ),
                transformationConfig: FlTransformationConfig(
                  scaleAxis: FlScaleAxis.horizontal,
                  maxScale: SeguiChartLayout.maxZoom,
                  transformationController: controller,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: SeguiSpacing.md),
        ChartLegend(
          entries: legend ??
              [
                for (final ChartLine line in drawn)
                  if (line.visible) (line.points.name, line.color),
              ],
        ),
      ],
    );
  }

  FigureChart _figure(String title) {
    return lineChartFigure(
      title: title,
      xLabel: xLabel,
      yLabel: yLabel,
      minY: minY,
      maxY: maxY,
      lines: [
        for (final ChartLine line in lines)
          (
            name: line.points.name,
            x: line.points.x,
            y: line.points.y,
            color: line.color.toARGB32(),
            visible: line.visible,
            dashed: line.dashed,
          ),
      ],
      bands: [
        for (final ChartBand band in bands)
          (from: band.from, to: band.to, color: band.color.toARGB32()),
      ],
      zones: [
        for (final ChartZone zone in zones)
          (from: zone.from, to: zone.to, color: zone.color.toARGB32()),
      ],
    );
  }

  /// Lines use the palette's line colors, which reach 3:1 on the surface.
  LineChartBarData _barData(ChartLine line, SeguiColors palette) {
    final ChartPoints points = line.points;
    return LineChartBarData(
      spots: [
        for (int i = 0; i < points.x.length; i++)
          FlSpot(points.x[i], points.y[i]),
      ],
      color: line.visible ? palette.lineFor(line.color) : Colors.transparent,
      barWidth: line.visible ? line.width : SeguiStroke.none,
      dashArray: line.dashed ? SeguiChartLayout.dash : null,
      // A few points are easier to see as dots.
      dotData: FlDotData(show: line.visible && points.x.length <= 3),
    );
  }

  LineTooltipItem? _tooltipItem(
    List<ChartLine> drawn,
    LineBarSpot spot,
    TextStyle style,
  ) {
    final String? text = tooltipText != null
        ? tooltipText!(spot.barIndex, spot.spotIndex)
        : drawn[spot.barIndex].visible
            ? '${drawn[spot.barIndex].points.name}\n'
                '$xLabel: ${formatValue(spot.x)}, ${formatValue(spot.y)}'
            : null;
    if (text == null) return null;
    return LineTooltipItem(text, style, textAlign: TextAlign.start);
  }
}

/// A zoomable chart with a button that resets the zoom and centers the
/// chart again. The button shows only while the chart is zoomed or
/// panned.
class ZoomResetFrame extends StatefulWidget {
  const ZoomResetFrame({super.key, required this.builder});

  /// Builds the chart with the controller of its zoom and pan.
  final Widget Function(TransformationController controller) builder;

  @override
  State<ZoomResetFrame> createState() => _ZoomResetFrameState();
}

class _ZoomResetFrameState extends State<ZoomResetFrame> {
  final TransformationController _controller = TransformationController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: widget.builder(_controller)),
        Positioned(
          top: 0,
          right: 0,
          child: ValueListenableBuilder<Matrix4>(
            valueListenable: _controller,
            builder: (context, matrix, _) => matrix.isIdentity()
                ? const SizedBox.shrink()
                : IconButton.filledTonal(
                    tooltip: 'Reset zoom',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.center_focus_strong_outlined),
                    onPressed: () => _controller.value = Matrix4.identity(),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Quality by read position: the median, mean, and effective quality, with
/// the interquartile range and the 10th to 90th percentile range as bands.
class PositionQualityChart extends StatelessWidget {
  const PositionQualityChart({super.key, required this.positions});

  final ReadPositionData positions;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final List<double> x = positions.start;
    ChartPoints points(String name, List<double> y) =>
        ChartPoints(name: name, x: x, y: y);
    final double top = math.max(
          41,
          positions.p90Qscore.fold<double>(0, math.max),
        ) +
        1;
    final Color band = colors.primary;
    final SeguiColors palette = SeguiColors.of(context);
    final bool hasEffective =
        positions.effectiveMeanQscore.any((double v) => v > 0);
    return ReadLineChart(
      xLabel: 'Position (bp)',
      yLabel: 'Quality score',
      minY: 0,
      maxY: top,
      lines: [
        ChartLine(
            points: points('P10', positions.p10Qscore),
            color: band,
            visible: false),
        ChartLine(
            points: points('P90', positions.p90Qscore),
            color: band,
            visible: false),
        ChartLine(
            points: points('Q1', positions.q1Qscore),
            color: band,
            visible: false),
        ChartLine(
            points: points('Q3', positions.q3Qscore),
            color: band,
            visible: false),
        ChartLine(
            points: points('Median', positions.medianQscore),
            color: colors.primary),
        ChartLine(
          points: points('Mean', positions.meanQscore),
          color: colors.tertiary,
          dashed: true,
        ),
        if (hasEffective)
          ChartLine(
            points: points('Effective Q', positions.effectiveMeanQscore),
            color: palette.seriesAt(2),
          ),
      ],
      bands: [
        ChartBand(
          from: 0,
          to: 1,
          color: band.withValues(alpha: ChartPalette.outerBandAlpha),
        ),
        ChartBand(
          from: 2,
          to: 3,
          color: band.withValues(alpha: ChartPalette.innerBandAlpha),
        ),
      ],
      zones: [
        ChartZone(
          from: 0,
          to: _poorQuality,
          color: palette.fail.withValues(alpha: ChartPalette.zoneAlpha),
        ),
        ChartZone(
          from: _poorQuality,
          to: _goodQuality,
          color: palette.warn.withValues(alpha: ChartPalette.zoneAlpha),
        ),
        ChartZone(
          from: _goodQuality,
          to: top,
          color: palette.pass.withValues(alpha: ChartPalette.zoneAlpha),
        ),
      ],
      // One tooltip per position, shown on the median line.
      tooltipText: (line, i) {
        if (line != 4) return null;
        final String range = positions.start[i] == positions.end[i]
            ? formatValue(positions.start[i])
            : '${formatValue(positions.start[i])}-${formatValue(positions.end[i])}';
        final String effLine = hasEffective
            ? '\nEffective Q: ${positions.effectiveMeanQscore[i].toStringAsFixed(1)}'
            : '';
        final String survivalLine = i < positions.readSurvivalPct.length &&
                positions.readSurvivalPct[i] > 0
            ? '\nRead survival: ${positions.readSurvivalPct[i].toStringAsFixed(1)}%'
            : '';
        return 'Position $range\n'
            'Median: ${formatValue(positions.medianQscore[i])}\n'
            'Mean: ${positions.meanQscore[i].toStringAsFixed(1)}'
            '$effLine\n'
            'Q1-Q3: ${formatValue(positions.q1Qscore[i])}-'
            '${formatValue(positions.q3Qscore[i])}\n'
            'P10-P90: ${formatValue(positions.p10Qscore[i])}-'
            '${formatValue(positions.p90Qscore[i])}'
            '$survivalLine';
      },
    );
  }
}

/// Quality across normalized relative read position (0-100%).
class RelativePositionQualityChart extends StatelessWidget {
  const RelativePositionQualityChart({super.key, required this.positions});

  final ReadRelativePositionData positions;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final SeguiColors palette = SeguiColors.of(context);
    final List<double> x = [
      for (int i = 0; i < positions.startPct.length; i++)
        (positions.startPct[i] + positions.endPct[i]) / 2,
    ];
    ChartPoints points(String name, List<double> y) =>
        ChartPoints(name: name, x: x, y: y);
    final double top = math.max(
          41,
          positions.p90Qscore.fold<double>(0, math.max),
        ) +
        1;
    final Color band = colors.primary;
    return ReadLineChart(
      xLabel: 'Relative position (%)',
      yLabel: 'Quality score',
      minY: 0,
      maxY: top,
      lines: [
        ChartLine(
            points: points('P10', positions.p10Qscore),
            color: band,
            visible: false),
        ChartLine(
            points: points('P90', positions.p90Qscore),
            color: band,
            visible: false),
        ChartLine(
            points: points('Q1', positions.q1Qscore),
            color: band,
            visible: false),
        ChartLine(
            points: points('Q3', positions.q3Qscore),
            color: band,
            visible: false),
        ChartLine(
            points: points('Median', positions.medianQscore),
            color: colors.primary),
        ChartLine(
          points: points('Mean', positions.meanQscore),
          color: colors.tertiary,
          dashed: true,
        ),
        ChartLine(
          points: points('Effective Q', positions.effectiveMeanQscore),
          color: palette.seriesAt(2),
        ),
      ],
      bands: [
        ChartBand(
          from: 0,
          to: 1,
          color: band.withValues(alpha: ChartPalette.outerBandAlpha),
        ),
        ChartBand(
          from: 2,
          to: 3,
          color: band.withValues(alpha: ChartPalette.innerBandAlpha),
        ),
      ],
      zones: [
        ChartZone(
          from: 0,
          to: _poorQuality,
          color: palette.fail.withValues(alpha: ChartPalette.zoneAlpha),
        ),
        ChartZone(
          from: _poorQuality,
          to: _goodQuality,
          color: palette.warn.withValues(alpha: ChartPalette.zoneAlpha),
        ),
        ChartZone(
          from: _goodQuality,
          to: top,
          color: palette.pass.withValues(alpha: ChartPalette.zoneAlpha),
        ),
      ],
      tooltipText: (line, i) {
        if (line != 4) return null;
        return '${formatValue(positions.startPct[i])}–${formatValue(positions.endPct[i])}%\n'
            'Median: ${formatValue(positions.medianQscore[i])}\n'
            'Mean: ${positions.meanQscore[i].toStringAsFixed(1)}\n'
            'Effective Q: ${positions.effectiveMeanQscore[i].toStringAsFixed(1)}\n'
            'Q1-Q3: ${formatValue(positions.q1Qscore[i])}-'
            '${formatValue(positions.q3Qscore[i])}';
      },
    );
  }
}

/// One series in a [ReadBarChart].
class BarSeries {
  const BarSeries(
      {required this.name, required this.values, required this.color});

  final String name;
  final List<double> values;
  final Color color;
}

/// Grouped bar chart with one group per category.
class ReadBarChart extends StatelessWidget {
  const ReadBarChart({
    super.key,
    required this.categories,
    required this.series,
    required this.xLabel,
    required this.yLabel,
    this.barWidth = SeguiChartLayout.barWidth,
  });

  final List<String> categories;
  final List<BarSeries> series;
  final String xLabel;
  final String yLabel;

  /// Width of each bar. Single series, such as histograms, read better
  /// with wider bars.
  final double barWidth;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final SeguiColors palette = SeguiColors.fromTheme(theme);
    final TextStyle tooltipStyle = theme.textTheme.bodySmall!.copyWith(
      color: colors.onInverseSurface,
    );
    if (categories.isEmpty || series.isEmpty) {
      return const ChartPlaceholder(message: 'No data to plot.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChartExportButton(figure: _figure),
        MinWidthScroll(
          minWidth: _minWidth(
            chartMinWidth(context),
            theme.textTheme.labelSmall,
            MediaQuery.textScalerOf(context),
          ),
          child: Container(
            height: SeguiChartLayout.height,
            padding: const EdgeInsets.only(right: SeguiChartLayout.rightInset),
            child: BarChart(
              BarChartData(
                barGroups: [
                  for (int i = 0; i < categories.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        for (final BarSeries s in series)
                          BarChartRodData(
                            toY: s.values[i],
                            color: s.color,
                            width: barWidth,
                            // Rounded tops like the metric and table bars;
                            // the base stays flat on the axis.
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(SeguiRadius.xs),
                            ),
                            // Outlined so pale fills reach 3:1 on the surface.
                            borderSide: BorderSide(
                              color: palette.lineFor(s.color),
                              width: SeguiStroke.thin,
                            ),
                          ),
                      ],
                    ),
                ],
                titlesData: chartTitles(
                  context,
                  xLabel: xLabel,
                  yLabel: yLabel,
                  bottomLabel: (value) {
                    final int i = value.toInt();
                    return i >= 0 && i < categories.length ? categories[i] : '';
                  },
                ),
                gridData: chartGrid(colors),
                borderData: chartBorder(colors),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => colors.inverseSurface,
                    maxContentWidth: SeguiChartLayout.tooltipWidth,
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipItem: (group, groupIndex, rod, rodIndex) =>
                        BarTooltipItem(
                      '${categories[group.x]}\n'
                      '${series[rodIndex].name}: ${formatValue(rod.toY)}',
                      tooltipStyle,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: SeguiSpacing.md),
        ChartLegend(
          entries: [for (final BarSeries s in series) (s.name, s.color)],
        ),
      ],
    );
  }

  FigureChart _figure(String title) {
    return barChartFigure(
      title: title,
      xLabel: xLabel,
      yLabel: yLabel,
      categories: categories,
      series: [
        for (final BarSeries s in series)
          (name: s.name, values: s.values, color: s.color.toARGB32()),
      ],
    );
  }

  /// Narrowest width that keeps every bar group and its label apart.
  double _minWidth(double floor, TextStyle? style, TextScaler scaler) {
    double label = 0;
    for (final String category in categories) {
      final TextPainter painter = TextPainter(
        text: TextSpan(text: category, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      label = math.max(label, painter.width);
      painter.dispose();
    }
    final double group = math.max(
      series.length * barWidth + SeguiChartLayout.barGroupGap,
      label + SeguiChartLayout.labelGap,
    );
    return math.max(
      floor,
      SeguiChartLayout.axisName +
          SeguiChartLayout.leftAxis +
          SeguiChartLayout.rightInset +
          categories.length * group,
    );
  }
}

/// Buttons above a chart, on the right, that add the chart to the composer
/// or export it as a figure. They show only when the chart is in a report
/// section.
class ChartExportButton extends ConsumerWidget {
  const ChartExportButton({super.key, required this.figure});

  /// The chart as a figure with the given title.
  final FigureChart Function(String title) figure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ChartExportScope? scope = ChartExportScope.maybeOf(context);
    if (scope == null) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        // A gap below keeps the buttons off the plot's top edge.
        padding: const EdgeInsets.only(
          right: SeguiChartLayout.actionInset,
          bottom: SeguiSpacing.sm,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: const ValueKey('chart-add-to-composer'),
              tooltip: 'Add to composer',
              visualDensity: VisualDensity.compact,
              icon: const Icon(SeguiIcons.composerAddOutlined),
              onPressed: () => _addToFigure(context, ref, scope, scope.title),
            ),
            IconButton(
              tooltip: 'Export chart',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.save_alt_rounded),
              onPressed: () => _export(context, ref, scope),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _export(
    BuildContext context,
    WidgetRef ref,
    ChartExportScope scope,
  ) async {
    final String? source = scope.source;
    final FigureRequest? request = await showFigureSheet(
      context,
      name: chartFigureName(source, scope.title),
      directory: source == null ? null : p.dirname(source),
      isDark: Theme.of(context).brightness == Brightness.dark,
      initialTitle: scope.title,
      onAddToFigure: (title, _) => _addToFigure(context, ref, scope, title),
    );
    if (request == null) return;
    final String? error = await exportChartFigure(
      request.path,
      figure(request.title?.trim() ?? ''),
      request.options,
    );
    if (!context.mounted) return;
    showFigureExportResult(
      ScaffoldMessenger.maybeOf(context),
      request.path,
      error,
    );
  }

  // Adds the chart to the figure tray.
  Future<void> _addToFigure(
    BuildContext context,
    WidgetRef ref,
    ChartExportScope scope,
    String title,
  ) async {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final NavigatorState navigator = Navigator.of(context);
    final ({String? source, String? error}) result = await chartFigureSourceFor(
      reportPath: scope.source,
      report: scope.report,
      chart: figure(title.trim()),
      palette: ref.read(chartPaletteProvider),
      colors: SeguiColors.of(context),
    );
    if (!context.mounted) return;
    addToFigureTray(
      ref,
      messenger: messenger,
      navigator: navigator,
      json: result.source,
      error: result.error,
    );
  }
}

/// Color key for the series of a chart.
class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key, required this.entries});

  final List<(String, Color)> entries;

  @override
  Widget build(BuildContext context) {
    final TextStyle? style = Theme.of(context).textTheme.bodySmall;
    return Wrap(
      spacing: SeguiSpacing.lg,
      runSpacing: SeguiSpacing.xs,
      children: [
        for (final (String name, Color color) in entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: SeguiControlSize.indicator,
                height: SeguiControlSize.indicator,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: SeguiSpacing.xs),
              // Long sample names would overflow a narrow screen.
              Flexible(
                child: Text(
                  name,
                  style: style,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Message shown in place of a chart.
class ChartPlaceholder extends StatelessWidget {
  const ChartPlaceholder({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: SeguiChartLayout.height,
      child: Center(
        child: Text(
          message,
          style: Theme.of(context).textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

/// Narrowest width of a chart before it scrolls sideways: less on phones.
double chartMinWidth(BuildContext context) {
  return isPhoneScreen(context)
      ? SeguiChartLayout.compactMinWidth
      : SeguiChartLayout.minWidth;
}

/// Axis titles with tick labels on the left and bottom.
FlTitlesData chartTitles(
  BuildContext context, {
  required String xLabel,
  required String yLabel,
  String Function(double value)? bottomLabel,
}) {
  final TextStyle? style = Theme.of(context).textTheme.labelSmall;
  const AxisTitles hidden =
      AxisTitles(sideTitles: SideTitles(showTitles: false));
  return FlTitlesData(
    topTitles: hidden,
    rightTitles: hidden,
    leftTitles: AxisTitles(
      axisNameWidget: Text(yLabel, style: style),
      axisNameSize: SeguiChartLayout.axisName,
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: SeguiChartLayout.leftAxis,
        // The top of the axis is often between ticks, so its label overlaps.
        maxIncluded: false,
        getTitlesWidget: (value, meta) => SideTitleWidget(
          meta: meta,
          child: Text(meta.formattedValue, style: style),
        ),
      ),
    ),
    bottomTitles: AxisTitles(
      axisNameWidget: Text(xLabel, style: style),
      axisNameSize: SeguiChartLayout.axisName,
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: SeguiChartLayout.bottomAxis,
        interval: bottomLabel != null ? 1 : null,
        // Like the left axis, the end is often between ticks, so its label
        // overlaps the last one. Categories always land on ticks.
        maxIncluded: bottomLabel != null,
        getTitlesWidget: (value, meta) => SideTitleWidget(
          meta: meta,
          child: Text(
            bottomLabel != null ? bottomLabel(value) : meta.formattedValue,
            style: style,
          ),
        ),
      ),
    ),
  );
}

FlGridData chartGrid(ColorScheme colors) {
  return FlGridData(
    drawVerticalLine: false,
    getDrawingHorizontalLine: (_) => FlLine(
      color: colors.outlineVariant,
      strokeWidth: SeguiStroke.thin,
    ),
  );
}

FlBorderData chartBorder(ColorScheme colors) {
  final BorderSide side = BorderSide(color: colors.outline);
  return FlBorderData(show: true, border: Border(left: side, bottom: side));
}

/// A number for a tooltip: whole numbers without decimals.
String formatValue(double value) {
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toStringAsFixed(2);
}
