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
  return switch (mode) {
    AlignmentOverviewMode.occupancy ||
    AlignmentOverviewMode.variable ||
    AlignmentOverviewMode.stops =>
      true,
    AlignmentOverviewMode.residues || AlignmentOverviewMode.missing => false,
  };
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
      final List<AlignmentWindowStat> profile =
          await data.residues.siteProfile(bins);
      if (profile.isEmpty) return null;
      return siteProfileFigure(
        profile: profile,
        isOccupancy: mode == AlignmentOverviewMode.occupancy,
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

/// Taxa with data, or variable and informative sites, per run of sites,
/// as percentages at the middle site of each run.
FigureChart siteProfileFigure({
  required List<AlignmentWindowStat> profile,
  required bool isOccupancy,
  required String title,
  required List<int> colors,
}) {
  final List<double> x = [
    for (final AlignmentWindowStat s in profile) _middleSite(s.start, s.end),
  ];
  FigureLine line(String name, List<double> y, int color) => (
        name: name,
        x: x,
        y: y,
        color: color,
        visible: true,
        dashed: false,
      );
  return lineChartFigure(
    title: title,
    xLabel: 'Site',
    yLabel: isOccupancy ? 'Taxa with data (%)' : 'Sites (%)',
    lines: isOccupancy
        ? [
            line(
              'Taxa with data',
              [for (final s in profile) 100 * (1 - s.gapFraction)],
              colors.first,
            ),
          ]
        : [
            line(
              'Variable',
              [for (final s in profile) 100 * s.variableFraction],
              colors.first,
            ),
            line(
              'Informative',
              [for (final s in profile) 100 * s.informativeFraction],
              colors.length > 1 ? colors[1] : colors.first,
            ),
          ],
    minY: 0,
    maxY: 100,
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
