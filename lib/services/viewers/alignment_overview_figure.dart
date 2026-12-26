/// Turns the alignment viewer's overview graphs into figures for the
/// composer, with sites along the x axis and the measure up the y axis.
library;

import 'dart:typed_data';

import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/chart_figure.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/src/rust/api/figure.dart';

/// Most points per line, enough to show the shape without a heavy figure.
const int alignmentOverviewFigureBins = 512;

/// Whether [mode] draws a graph that can become a figure.
bool isAlignmentOverviewGraph(AlignmentOverviewMode mode) {
  return mode.isSiteGraph || mode == AlignmentOverviewMode.stops;
}

/// The overview graph of [data] in [mode] as a line chart titled [title],
/// or null when [mode] draws no graph or there is nothing to plot.
/// [colors] are `0xAARRGGBB` colors for the first and second lines.
Future<FigureChart?> alignmentOverviewFigure({
  required AlignmentViewData data,
  required AlignmentOverviewMode mode,
  required String title,
  required List<int> colors,
  AlignmentCodonSettings? codonSettings,
}) async {
  if (data.length == 0) return null;
  final int bins = data.length < alignmentOverviewFigureBins
      ? data.length
      : alignmentOverviewFigureBins;
  switch (mode) {
    case AlignmentOverviewMode.occupancy:
    case AlignmentOverviewMode.variable:
    case AlignmentOverviewMode.entropy:
    case AlignmentOverviewMode.gc:
    case AlignmentOverviewMode.ambiguous:
      if (mode.needsDna && !data.isDna) return null;
      final List<AlignmentWindowStat> profile =
          await data.residues.siteProfile(bins);
      if (profile.isEmpty) return null;
      return siteProfileFigure(
        profile: profile,
        mode: mode,
        title: title,
        colors: colors,
      );
    case AlignmentOverviewMode.stops:
      if (codonSettings == null || !data.isDna) return null;
      final Uint32List stops =
          await data.residues.stopProfile(codonSettings, bins);
      if (stops.isEmpty) return null;
      return stopProfileFigure(
        stops: stops,
        length: data.length,
        title: title,
        color: colors.first,
      );
    case AlignmentOverviewMode.residues:
    case AlignmentOverviewMode.missing:
      return null;
  }
}

/// The statistic [mode] graphs, per run of sites at the middle site of each
/// run. Entropy is in bits and the others are percentages. Variable sites
/// come with a second line for the informative ones.
FigureChart siteProfileFigure({
  required List<AlignmentWindowStat> profile,
  required AlignmentOverviewMode mode,
  required String title,
  required List<int> colors,
}) {
  final bool isEntropy = mode == AlignmentOverviewMode.entropy;
  final bool isVariable = mode == AlignmentOverviewMode.variable;
  final double unit = isEntropy ? 1 : 100;
  FigureLine line(
    String name,
    double? Function(AlignmentWindowStat stat) valueOf,
    int color,
  ) {
    // Runs without a value, such as GC content of gaps, are left out.
    final List<(double, double)> points = [
      for (final AlignmentWindowStat s in profile)
        if (valueOf(s) case final double value)
          (_middleSite(s.start, s.end), unit * value),
    ];
    return (
      name: name,
      x: [for (final (double x, _) in points) x],
      y: [for (final (_, double y) in points) y],
      color: color,
      visible: true,
      dashed: false,
    );
  }

  final String name = switch (mode) {
    AlignmentOverviewMode.occupancy => 'Taxa with data',
    AlignmentOverviewMode.variable => 'Variable',
    _ => mode.label,
  };
  return lineChartFigure(
    title: title,
    xLabel: 'Site',
    yLabel: isVariable
        ? 'Sites (%)'
        : isEntropy
            ? 'Entropy (bits)'
            : '$name (%)',
    lines: [
      line(name, mode.valueOf, colors.first),
      if (isVariable)
        line(
          'Informative',
          (s) => s.informativeFraction,
          colors.length > 1 ? colors[1] : colors.first,
        ),
    ],
    minY: 0,
    // Entropy and ambiguity codes are often far below their highest.
    maxY: isEntropy || mode == AlignmentOverviewMode.ambiguous ? null : 100,
  );
}

/// Stop codons per run of sites, at the middle site of each run.
/// [stops] splits [length] sites into equal runs.
FigureChart stopProfileFigure({
  required Uint32List stops,
  required int length,
  required String title,
  required int color,
}) {
  final int bins = stops.length;
  return lineChartFigure(
    title: title,
    xLabel: 'Site',
    yLabel: 'Stop codons',
    lines: [
      (
        name: 'Stop codons',
        x: [
          for (int i = 0; i < bins; i++)
            _middleSite(i * length ~/ bins, (i + 1) * length ~/ bins),
        ],
        y: [for (final int count in stops) count.toDouble()],
        color: color,
        visible: true,
        dashed: false,
      ),
    ],
    minY: 0,
  );
}

// One-based middle of the zero-based sites from [start] to [end].
double _middleSite(int start, int end) => (start + end) / 2 + 0.5;
