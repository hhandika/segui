import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:segui/services/viewers/tree_overview_figure.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/tree_view.dart';

void main() {
  TreeOverviewPlot plot(
    List<double> bars, {
    List<double> second = const [],
    double lo = 0,
    double hi = 4,
    String yLabel = 'Branches',
    double yHi = 10,
    bool yLog = false,
  }) {
    return TreeOverviewPlot(
      bars: Float64List.fromList(bars),
      second: Float64List.fromList(second),
      lo: lo,
      hi: hi,
      note: '',
      yLabel: yLabel,
      yHi: yHi,
      yLog: yLog,
      aligns: false,
    );
  }

  FigureChart? chartOf(
    TreeOverviewPlot data,
    TreeOverviewKind kind, {
    TreeLayoutScale scale = TreeLayoutScale.lengths,
  }) {
    return treeOverviewFigure(
      plot: data,
      kind: kind,
      scale: scale,
      title: 'Overview',
      color: 0xFF112233,
      secondColor: 0xFF445566,
    );
  }

  test('Tip depth along rows draws no chart', () {
    expect(isTreeOverviewGraph(TreeOverviewKind.profile), isFalse);
    expect(chartOf(plot([0.5, 1]), TreeOverviewKind.profile), isNull);
  });

  test('Empty plots draw no chart', () {
    expect(chartOf(plot([]), TreeOverviewKind.support), isNull);
    expect(chartOf(plot([0, 0], yHi: 0), TreeOverviewKind.support), isNull);
    expect(chartOf(plot([1], hi: 0), TreeOverviewKind.support), isNull);
  });

  test('Histograms are steps with counts and both branch series', () {
    final FigureChart chart = chartOf(
      plot([0.5, 0.5, 1, 0.2], second: [0.2, 0.2, 0.5, 0]),
      TreeOverviewKind.branchLengths,
    )!;
    expect(chart.kind, FigureChartKind.line);
    expect(chart.xLabel, 'Branch length');
    expect(chart.yLabel, 'Branches');
    expect(chart.yMin, 0);
    expect(chart.series.map((s) => s.name), [
      'All branches',
      'Internal branches',
    ]);
    // Equal bars join into one step.
    expect(chart.series[0].x, [0, 2, 2, 3, 3, 4]);
    expect(chart.series[0].y, [5, 5, 10, 10, 2, 2]);
    expect(chart.series[1].color, 0xFF445566);
  });

  test('Densities are curves through the middle of each bar', () {
    final FigureChart chart = chartOf(
      plot([0.5, 1], lo: 1, hi: 3, yLabel: 'Tip density', yHi: 2),
      TreeOverviewKind.tipDepths,
    )!;
    expect(chart.xLabel, 'Distance from root');
    expect(chart.series.single.name, 'Tip density');
    expect(chart.series.single.x, [1.5, 2.5]);
    expect(chart.series.single.y, [1, 2]);
  });

  test('Lineages undo the log scale', () {
    final double half = math.log(4) / math.log(16);
    final FigureChart chart = chartOf(
      plot([0, half, 1], yLabel: 'Lineages', yHi: 15, yLog: true),
      TreeOverviewKind.lineages,
      scale: TreeLayoutScale.heights,
    )!;
    expect(chart.xLabel, 'Time from root');
    final List<double> y = chart.series.single.y;
    expect(y[0], closeTo(0, 1e-9));
    expect(y[2], closeTo(3, 1e-9));
    expect(y[4], closeTo(15, 1e-9));
  });

  test('X axis titles follow the scale', () {
    expect(
      treeOverviewXLabel(TreeOverviewKind.lineages, TreeLayoutScale.cladogram),
      'Nodes from root',
    );
    expect(
      treeOverviewXLabel(TreeOverviewKind.nodeAges, TreeLayoutScale.lengths),
      'Node age',
    );
    expect(
      treeOverviewXLabel(TreeOverviewKind.support, TreeLayoutScale.lengths),
      'Support',
    );
  });
}
