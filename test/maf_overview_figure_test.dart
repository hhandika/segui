import 'package:flutter_test/flutter_test.dart';
import 'package:segui/services/providers/maf_view.dart';
import 'package:segui/services/viewers/maf_overview_figure.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/maf_view.dart';

void main() {
  MafOverviewBin bin({required int blocks, double? score, int reverse = 0}) {
    return MafOverviewBin(
      firstBlock: 0,
      blockCount: blocks,
      minScore: score,
      maxScore: score,
      maxSequences: blocks == 0 ? 0 : 3,
      alignedBases: BigInt.from(blocks * 100),
      gapFraction: blocks == 0 ? 0 : 0.25,
      reverseBlocks: reverse,
    );
  }

  final MafOverview byPosition = MafOverview(
    isByPosition: true,
    start: BigInt.from(100),
    end: BigInt.from(400),
    minScore: -5,
    maxScore: 20,
    bins: [
      bin(blocks: 2, score: -5, reverse: 1),
      bin(blocks: 0),
      bin(blocks: 1, score: 20),
    ],
  );

  FigureChart chartOf(
    MafOverviewMeasure measure, {
    MafOverview? overview,
    int blockCount = 3,
  }) {
    return mafOverviewFigure(
      overview: overview ?? byPosition,
      measure: measure,
      blockCount: blockCount,
      title: measure.label,
      color: 0xFF112233,
      reference: 'hg38.chr22',
    )!;
  }

  test('Species presence draws no chart', () {
    expect(isMafOverviewGraph(MafOverviewMeasure.presence), isFalse);
    expect(
      mafOverviewFigure(
        overview: byPosition,
        measure: MafOverviewMeasure.presence,
        blockCount: 3,
        title: 'Species presence',
        color: 0,
      ),
      isNull,
    );
  });

  test('Positions run along the reference', () {
    final FigureChart chart = chartOf(MafOverviewMeasure.density);
    expect(chart.kind, FigureChartKind.line);
    expect(chart.xLabel, 'Position on hg38.chr22');
    expect(chart.yLabel, 'Blocks');
    expect(chart.yMin, 0);
    // Empty bins hold no blocks, so they count as zero.
    expect(chart.series.single.x, [150.5, 250.5, 350.5]);
    expect(chart.series.single.y, [2, 0, 1]);
  });

  test('Measures without blocks leave empty bins out', () {
    final FigureChart score = chartOf(MafOverviewMeasure.score);
    expect(score.series.single.x, [150.5, 350.5]);
    expect(score.series.single.y, [-5, 20]);
    expect(score.yMin, isNull);
    final FigureChart reverse = chartOf(MafOverviewMeasure.inversions);
    expect(reverse.yLabel, 'Reverse strand blocks (%)');
    expect(reverse.series.single.y, [50, 0]);
    expect(reverse.yMax, 100);
  });

  test('Blocks in file order run along block numbers', () {
    final FigureChart chart = chartOf(
      MafOverviewMeasure.gaps,
      overview: MafOverview(
        isByPosition: false,
        start: BigInt.zero,
        end: BigInt.zero,
        bins: [bin(blocks: 2), bin(blocks: 2)],
      ),
      blockCount: 4,
    );
    expect(chart.xLabel, 'Block');
    expect(chart.series.single.x, [1.5, 3.5]);
    expect(chart.series.single.y, [25, 25]);
  });
}
