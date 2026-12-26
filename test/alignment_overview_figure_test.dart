import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/alignment_overview_figure.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/src/rust/api/figure.dart';

void main() {
  const List<AlignmentWindowStat> profile = [
    AlignmentWindowStat(
      start: 0,
      end: 10,
      gapFraction: 0.25,
      variableFraction: 0.5,
      informativeFraction: 0.2,
      meanEntropy: 0.8,
      gcFraction: 0.4,
      ambiguousFraction: 0.05,
    ),
    AlignmentWindowStat(
      start: 10,
      end: 20,
      gapFraction: 0,
      variableFraction: 0.1,
      informativeFraction: 0,
      meanEntropy: 0.1,
      ambiguousFraction: 0,
    ),
  ];

  test('Only graph overviews become figures', () {
    expect(isAlignmentOverviewGraph(AlignmentOverviewMode.occupancy), isTrue);
    expect(isAlignmentOverviewGraph(AlignmentOverviewMode.variable), isTrue);
    expect(isAlignmentOverviewGraph(AlignmentOverviewMode.stops), isTrue);
    expect(isAlignmentOverviewGraph(AlignmentOverviewMode.residues), isFalse);
    expect(isAlignmentOverviewGraph(AlignmentOverviewMode.missing), isFalse);
  });

  test('Site occupancy plots taxa with data along the sites', () {
    final FigureChart chart = siteProfileFigure(
      profile: profile,
      mode: AlignmentOverviewMode.occupancy,
      title: 'Site occupancy',
      colors: const [0xFF112233],
    );
    expect(chart.kind, FigureChartKind.line);
    expect(chart.xLabel, 'Site');
    expect(chart.yLabel, 'Taxa with data (%)');
    expect(chart.yMin, 0);
    expect(chart.yMax, 100);
    expect(chart.series, hasLength(1));
    expect(chart.series.first.x, [5.5, 15.5]);
    expect(chart.series.first.y, [75, 100]);
    expect(chart.series.first.color, 0xFF112233);
  });

  test('Variable sites plot variable and informative lines', () {
    final FigureChart chart = siteProfileFigure(
      profile: profile,
      mode: AlignmentOverviewMode.variable,
      title: 'Variable sites',
      colors: const [0xFF112233, 0xFF445566],
    );
    expect(chart.yLabel, 'Sites (%)');
    expect([for (final s in chart.series) s.name], ['Variable', 'Informative']);
    expect(chart.series[0].y, [50, 10]);
    expect(chart.series[1].y, [20, 0]);
    expect(chart.series[1].color, 0xFF445566);
  });

  FigureChart figureOf(AlignmentOverviewMode mode) => siteProfileFigure(
        profile: profile,
        mode: mode,
        title: mode.label,
        colors: const [0xFF112233],
      );

  test('Entropy plots bits', () {
    final FigureChart chart = figureOf(AlignmentOverviewMode.entropy);
    expect(chart.yLabel, 'Entropy (bits)');
    expect(chart.series.single.y, [0.8, 0.1]);
  });

  test('GC content leaves out runs without bases', () {
    final FigureChart chart = figureOf(AlignmentOverviewMode.gc);
    expect(chart.yLabel, 'GC content (%)');
    expect(chart.yMax, 100);
    expect(chart.series.single.x, [5.5]);
    expect(chart.series.single.y, [40]);
  });

  test('Ambiguous residues plot percentages', () {
    final FigureChart chart = figureOf(AlignmentOverviewMode.ambiguous);
    expect(chart.yLabel, 'Ambiguous residues (%)');
    expect(chart.series.single.y, [5, 0]);
  });

  test('Amino acids have no GC content or stop codons', () {
    for (final AlignmentOverviewMode mode in AlignmentOverviewMode.values) {
      final bool isDnaOnly = mode == AlignmentOverviewMode.gc ||
          mode == AlignmentOverviewMode.stops;
      expect(
        mode.supported(isDna: false),
        isDnaOnly ? AlignmentOverviewMode.residues : mode,
      );
      expect(mode.supported(isDna: true), mode);
    }
  });

  test('Stop codons plot counts at the middle of each run', () {
    final FigureChart chart = stopProfileFigure(
      stops: Uint32List.fromList([0, 3]),
      length: 20,
      title: 'Stop codons',
      color: 0xFFFF0000,
    );
    expect(chart.xLabel, 'Site');
    expect(chart.yLabel, 'Stop codons');
    expect(chart.yMin, 0);
    expect(chart.series.single.x, [5.5, 15.5]);
    expect(chart.series.single.y, [0, 3]);
  });
}
