/// Turns the report viewers' charts into figures SEGUL draws, so exported
/// charts show the same values, colors, and ranges as the screen.
library;

import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:segui/src/rust/api/figure.dart';

/// One bar series: its name, a value per category, and its `0xAARRGGBB`
/// color.
typedef FigureBarSeries = ({String name, List<double> values, int color});

/// One line: its points, `0xAARRGGBB` color, and look. Hidden lines only
/// bound bands.
typedef FigureLine = ({
  String name,
  List<double> x,
  List<double> y,
  int color,
  bool visible,
  bool dashed,
});

/// A shaded area between two lines, by index into the lines.
typedef FigureBand = ({int from, int to, int color});

/// A band behind the chart between two y values.
typedef FigureYRange = ({double from, double to, int color});

/// A grouped bar chart with one group per category.
FigureChart barChartFigure({
  required String title,
  required String xLabel,
  required String yLabel,
  required List<String> categories,
  required List<FigureBarSeries> series,
}) {
  return FigureChart(
    kind: FigureChartKind.bar,
    title: title,
    xLabel: xLabel,
    yLabel: yLabel,
    categories: categories,
    series: [
      for (final FigureBarSeries s in series)
        FigureSeries(
          name: s.name,
          x: Float64List(0),
          y: Float64List.fromList(s.values),
          color: s.color,
          dashed: false,
        ),
    ],
    zones: const [],
  );
}

/// A line chart. Each band becomes its own series named after its two
/// lines, such as `Q1–Q3`, drawn below the visible lines. Lines without
/// points are left out before [bands] index them, as on screen.
FigureChart lineChartFigure({
  required String title,
  required String xLabel,
  required String yLabel,
  required List<FigureLine> lines,
  List<FigureBand> bands = const [],
  List<FigureYRange> zones = const [],
  double? minY,
  double? maxY,
}) {
  final List<FigureLine> drawn = [
    for (final FigureLine line in lines)
      if (line.x.isNotEmpty) line,
  ];
  return FigureChart(
    kind: FigureChartKind.line,
    title: title,
    xLabel: xLabel,
    yLabel: yLabel,
    categories: const [],
    series: [
      for (final FigureBand band in bands)
        if (_bandSeries(drawn, band) case final FigureSeries series) series,
      for (final FigureLine line in drawn)
        if (line.visible)
          FigureSeries(
            name: line.name,
            x: Float64List.fromList(line.x),
            y: Float64List.fromList(line.y),
            color: line.color,
            dashed: line.dashed,
          ),
    ],
    yMin: minY,
    yMax: maxY,
    zones: [
      for (final FigureYRange zone in zones)
        FigureZone(from: zone.from, to: zone.to, color: zone.color),
    ],
  );
}

/// Whether a series of [chart] has one of [colors], whatever its opacity.
bool chartUsesColors(FigureChart chart, Iterable<Color> colors) {
  final Set<int> known = {
    for (final Color c in colors) c.toARGB32() & 0xFFFFFF,
  };
  return chart.series.any((s) => known.contains(s.color & 0xFFFFFF));
}

/// The band between two lines that share their x values, or null.
FigureSeries? _bandSeries(List<FigureLine> lines, FigureBand band) {
  if (band.from < 0 ||
      band.to < 0 ||
      band.from >= lines.length ||
      band.to >= lines.length) {
    return null;
  }
  final FigureLine lower = lines[band.from];
  final FigureLine upper = lines[band.to];
  if (lower.x.length != upper.x.length ||
      lower.y.length != lower.x.length ||
      upper.y.length != upper.x.length) {
    return null;
  }
  for (int i = 0; i < lower.x.length; i++) {
    if (lower.x[i] != upper.x[i]) return null;
  }
  return FigureSeries(
    name: '${lower.name}–${upper.name}',
    x: Float64List.fromList(lower.x),
    // The band has no line of its own.
    y: Float64List.fromList(List.filled(lower.x.length, double.nan)),
    lower: Float64List.fromList(lower.y),
    upper: Float64List.fromList(upper.y),
    // SEGUL shades bands itself, so the screen's transparency is dropped.
    color: band.color | 0xFF000000,
    dashed: false,
  );
}
