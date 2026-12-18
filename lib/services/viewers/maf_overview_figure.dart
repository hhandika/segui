/// Turns the MAF viewer's overview bars into figures for the composer, with
/// reference positions or block numbers along the x axis and the measure up
/// the y axis.
library;

import 'dart:math' as math;

import 'package:segui/services/providers/maf_view.dart';
import 'package:segui/services/viewers/chart_figure.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/maf_view.dart';

/// Most points per line, enough to show the shape without a heavy figure.
const int mafOverviewFigureBins = 512;

/// Whether [measure] draws bars that can become a figure.
bool isMafOverviewGraph(MafOverviewMeasure measure) =>
    measure != MafOverviewMeasure.presence;

/// The overview of [overview] by [measure] as a line chart titled [title]
/// in [color] (`0xAARRGGBB`), or null when [measure] draws no bars or no
/// bin holds a block. [blockCount] numbers blocks when the overview is in
/// file order, and [reference] names the reference along the x axis.
FigureChart? mafOverviewFigure({
  required MafOverview overview,
  required MafOverviewMeasure measure,
  required int blockCount,
  required String title,
  required int color,
  String? reference,
}) {
  if (!isMafOverviewGraph(measure)) return null;
  final List<MafOverviewBin> bins = overview.bins;
  final int count = bins.length;
  final int first = overview.isByPosition ? overview.start.toInt() : 0;
  final int span = overview.isByPosition
      ? math.max(1, overview.end.toInt() - first)
      : math.max(1, blockCount);
  final List<double> x = [];
  final List<double> y = [];
  for (int i = 0; i < count; i++) {
    final MafOverviewBin bin = bins[i];
    final double? value = _value(bin, measure);
    if (value == null) continue;
    // One-based middle of the bin's positions or blocks.
    x.add(first + (i * span ~/ count + (i + 1) * span ~/ count) / 2 + 0.5);
    y.add(value);
  }
  if (x.isEmpty) return null;
  final bool isPercent = measure == MafOverviewMeasure.gaps ||
      measure == MafOverviewMeasure.inversions;
  return lineChartFigure(
    title: title,
    xLabel: overview.isByPosition
        ? (reference == null || reference.isEmpty
            ? 'Reference position'
            : 'Position on $reference')
        : 'Block',
    yLabel: mafOverviewAxisLabel(measure),
    lines: [
      (
        name: measure.label,
        x: x,
        y: y,
        color: color,
        visible: true,
        dashed: false,
      ),
    ],
    // Scores can be negative, so only counts and shares start at zero.
    minY: measure == MafOverviewMeasure.score ? null : 0,
    maxY: isPercent ? 100 : null,
  );
}

/// Y axis title of [measure].
String mafOverviewAxisLabel(MafOverviewMeasure measure) {
  return switch (measure) {
    MafOverviewMeasure.score => 'Highest block score',
    MafOverviewMeasure.species => 'Most sequences in a block',
    MafOverviewMeasure.coverage => 'Aligned bases',
    MafOverviewMeasure.density => 'Blocks',
    MafOverviewMeasure.gaps => 'Insertion ratio (%)',
    MafOverviewMeasure.inversions => 'Reverse strand blocks (%)',
    MafOverviewMeasure.presence => '',
  };
}

// Value of [bin], or null when it holds no block and the measure has no
// value without one. Counts are zero there.
double? _value(MafOverviewBin bin, MafOverviewMeasure measure) {
  final bool isEmpty = bin.blockCount == 0;
  return switch (measure) {
    MafOverviewMeasure.density => bin.blockCount.toDouble(),
    MafOverviewMeasure.coverage => bin.alignedBases.toDouble(),
    _ when isEmpty => null,
    MafOverviewMeasure.score => bin.maxScore,
    MafOverviewMeasure.species => bin.maxSequences.toDouble(),
    MafOverviewMeasure.gaps => 100 * bin.gapFraction,
    MafOverviewMeasure.inversions => 100 * bin.reverseBlocks / bin.blockCount,
    MafOverviewMeasure.presence => null,
  };
}
