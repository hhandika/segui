/// Turns the tree viewer's overview plots into figures for the composer,
/// with the plot's range along the x axis and its measure up the y axis.
library;

import 'dart:math' as math;

import 'package:segui/services/viewers/chart_figure.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/tree_view.dart';

/// Bars asked of the tree for a figure, enough to show the shape without a
/// heavy figure.
const int treeOverviewFigureBins = 512;

/// Whether [kind] plots values that can become a figure. Tip depth along
/// rows only guides scrolling.
bool isTreeOverviewGraph(TreeOverviewKind kind) =>
    kind != TreeOverviewKind.profile;

/// The overview [plot] of [kind] as a line chart titled [title] in [color]
/// and, for internal branches, [secondColor] (`0xAARRGGBB`). Densities are
/// curves; lineages and histograms are steps. Null when [kind] plots no
/// values or [plot] is empty.
FigureChart? treeOverviewFigure({
  required TreeOverviewPlot plot,
  required TreeOverviewKind kind,
  required TreeLayoutScale scale,
  required String title,
  required int color,
  required int secondColor,
}) {
  if (!isTreeOverviewGraph(kind) || plot.bars.isEmpty) return null;
  if (!(plot.hi > plot.lo) || plot.yHi <= 0) return null;
  final bool isCurve =
      kind == TreeOverviewKind.tipDepths || kind == TreeOverviewKind.nodeAges;
  ({List<double> x, List<double> y}) points(List<double> bars) =>
      isCurve ? _curve(plot, bars) : _steps(plot, bars);
  final ({List<double> x, List<double> y}) first = points(plot.bars);
  final ({List<double> x, List<double> y})? second =
      plot.second.isEmpty ? null : points(plot.second);
  return lineChartFigure(
    title: title,
    xLabel: treeOverviewXLabel(kind, scale),
    yLabel: plot.yLabel,
    lines: [
      (
        name: second != null ? 'All branches' : plot.yLabel,
        x: first.x,
        y: first.y,
        color: color,
        visible: true,
        dashed: false,
      ),
      if (second != null)
        (
          name: 'Internal branches',
          x: second.x,
          y: second.y,
          color: secondColor,
          visible: true,
          dashed: false,
        ),
    ],
    minY: 0,
  );
}

/// X axis title of the overview of [kind] in [scale].
String treeOverviewXLabel(TreeOverviewKind kind, TreeLayoutScale scale) {
  final String along = switch (scale) {
    TreeLayoutScale.lengths => 'Distance from root',
    TreeLayoutScale.heights => 'Time from root',
    TreeLayoutScale.cladogram => 'Nodes from root',
  };
  return switch (kind) {
    TreeOverviewKind.profile => 'Tip',
    TreeOverviewKind.lineages || TreeOverviewKind.tipDepths => along,
    // Node ages line up with the tree only in the time scale.
    TreeOverviewKind.nodeAges =>
      scale == TreeLayoutScale.heights ? along : 'Node age',
    TreeOverviewKind.branchLengths => 'Branch length',
    TreeOverviewKind.support => 'Support',
  };
}

/// Value of a bar [height] from 0 to 1 in [plot], undoing the log scale of
/// lineages.
double treeOverviewValue(TreeOverviewPlot plot, double height) {
  if (!plot.yLog) return height * plot.yHi;
  // Lineages are drawn as ln(count + 1) over ln(max + 1).
  return math.exp(height * math.log(plot.yHi + 1)) - 1;
}

// One point at the middle of each bar.
({List<double> x, List<double> y}) _curve(
  TreeOverviewPlot plot,
  List<double> bars,
) {
  final double width = (plot.hi - plot.lo) / bars.length;
  return (
    x: [for (int i = 0; i < bars.length; i++) plot.lo + (i + 0.5) * width],
    y: [for (final double bar in bars) treeOverviewValue(plot, bar)],
  );
}

// A flat line across each run of equal bars, rising or falling at their
// edges, as counts change in steps.
({List<double> x, List<double> y}) _steps(
  TreeOverviewPlot plot,
  List<double> bars,
) {
  final double width = (plot.hi - plot.lo) / bars.length;
  final List<double> x = [];
  final List<double> y = [];
  int start = 0;
  for (int i = 1; i <= bars.length; i++) {
    if (i < bars.length && bars[i] == bars[start]) continue;
    final double value = treeOverviewValue(plot, bars[start]);
    x
      ..add(plot.lo + start * width)
      ..add(plot.lo + i * width);
    y
      ..add(value)
      ..add(value);
    start = i;
  }
  return (x: x, y: y);
}
