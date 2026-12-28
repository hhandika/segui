import 'dart:io';
import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/read_report.dart';
import 'package:segui/screens/viewers/read_report/charts.dart';
import 'package:segui/screens/viewers/report/data_bar.dart';
import 'package:segui/screens/viewers/report/heatmap_cell.dart';
import 'package:segui/screens/viewers/report/metric_bars.dart';
import 'package:segui/screens/viewers/report/paged_table.dart';
import 'package:segui/screens/viewers/read_report/sample_list.dart';
import 'package:segui/screens/viewers/read_report/spread.dart';
import 'package:segui/screens/viewers/report/layout.dart';
import 'package:segui/services/providers/read_report.dart';
import 'package:segui/services/viewers/read_report.dart';
import 'package:segui/src/rust/api/reads.dart';
import 'package:segui/styles/themes.dart';

ReadMetricsData _metrics({
  double readCount = 100,
  double q30Pct = 92,
  double meanQscore = 35,
  double nContent = 0.001,
  double? duplicatePct = 12,
  double? adapterReadsPct = 7,
}) {
  return ReadMetricsData(
    readCount: readCount,
    baseCount: readCount * 4,
    minReadLength: 4,
    maxReadLength: 4,
    meanReadLength: 4,
    medianReadLength: 4,
    stdevReadLength: 0,
    n50ReadLength: 4,
    n90ReadLength: 4,
    l50ReadLength: readCount / 2,
    aunReadLength: 4,
    emptyReads: 0,
    otherCount: 0,
    gcContent: 0.5,
    nContent: nContent,
    atSkew: 0,
    gcSkew: 0,
    gcStdev: 5,
    gcNormalDivergencePct: 2.5,
    gcPeaks: 1,
    meanQscore: meanQscore,
    effectiveMeanQscore: meanQscore - 2,
    meanErrorRate: 0.001,
    q10Pct: 100,
    q15Pct: 99,
    q20Pct: 98,
    q30Pct: q30Pct,
    q40Pct: 50,
    distinctQscores: 4,
    meanReadQscore: meanQscore,
    lowQualityReads: 0,
    meanExpectedErrors: 0.05,
    expectedErrorsPer100Bp: 1.25,
    expectedErrorFreeReadsPct: 95,
    readsEeLt1Pct: 99,
    q10ReadBasesPct: 100,
    q20ReadBasesPct: 98,
    q30ReadBasesPct: q30Pct,
    meanComplexity: 0.92,
    lowComplexityReadsPct: 1.5,
    homopolymerBasesPct: 0.5,
    maxHomopolymerLength: 4,
    homopolymerMeanQscore: 34,
    nonHomopolymerMeanQscore: 35,
    homopolymerQscoreGap: 1,
    polyGTailReadsPct: 0,
    polyATailReadsPct: 0,
    polyTTailReadsPct: 0,
    polyCTailReadsPct: 0,
    platform: 'Illumina',
    chastityFailedReads: 0,
    chastityFailedPct: 0,
    runGroupCount: 1,
    phredOffset: 33,
    duplicatePct: duplicatePct,
    adapterReadsPct: adapterReadsPct,
    polyGReadsPct: duplicatePct == null ? null : 0,
    overrepresentedCount: duplicatePct == null ? null : 1,
    qscoreTailDrop: duplicatePct == null ? null : 1.0,
    effectiveQ20Span: duplicatePct == null ? null : 4,
    effectiveQ30Span: duplicatePct == null ? null : 4,
    headBiasBp: duplicatePct == null ? null : 0,
  );
}

Float64List _values(List<double> values) => Float64List.fromList(values);

ReadQcCheckData _check(
  String name,
  String value,
  ReadQcStatus status, {
  List<String> ranges = const ['Below 5%', '5% to below 10%', '10% or higher'],
}) {
  return ReadQcCheckData(
    name: name,
    value: value,
    status: status,
    description: 'What $name measures.',
    ranges: [
      for (int i = 0; i < ReadQcStatus.values.length; i++)
        ReadQcRangeData(status: ReadQcStatus.values[i], range: ranges[i]),
    ],
  );
}

/// Checks as the bridge sends them. Statuses are given, since the
/// thresholds live in SEGUL; every check passes except Q30 bases.
List<ReadQcCheckData> _checks(ReadMetricsData metrics, ReadQcStatus q30) {
  const ReadQcStatus pass = ReadQcStatus.pass;
  return [
    _check('Q30 bases', formatPercent(metrics.q30Pct), q30,
        ranges: const ['80% or higher', '70% to below 80%', 'Below 70%']),
    _check('Mean quality', metrics.meanQscore.toStringAsFixed(1), pass,
        ranges: const ['28 or higher', '20 to below 28', 'Below 20']),
    _check('N content', formatPercent(100 * metrics.nContent), pass),
    if (metrics.duplicatePct != null)
      _check('Duplication', formatPercent(metrics.duplicatePct!), pass),
    if (metrics.adapterReadsPct != null)
      _check('Adapters', formatPercent(metrics.adapterReadsPct!), pass),
  ];
}

ReadSampleData _sample(
  String name,
  ReadMetricsData metrics, {
  ReadQcStatus q30 = ReadQcStatus.pass,
  List<AdapterContentData>? adapters,
}) {
  final Float64List positions = _values([1, 2, 3, 4]);
  final Float64List quality = _values([30, 32, 34, 36]);
  final Float64List share = _values([25, 25, 25, 25]);
  return ReadSampleData(
    sample: name,
    fileName: '$name.fastq',
    filePath: '$name.fastq',
    metrics: metrics,
    lengthValues: _values([4]),
    lengthCounts: _values([metrics.readCount]),
    readQualityCounts: _values([0, 10, 90]),
    gcCounts: _values([0, 50, 50]),
    gcTheoretical: _values([10, 40, 40]),
    positions: ReadPositionData(
      start: positions,
      end: positions,
      meanQscore: quality,
      effectiveMeanQscore: quality,
      readSurvivalPct: _values([100, 100, 100, 100]),
      p10Qscore: quality,
      q1Qscore: quality,
      medianQscore: quality,
      q3Qscore: quality,
      p90Qscore: quality,
      aPct: share,
      cPct: share,
      gPct: share,
      tPct: share,
      nPct: _values([0, 0, 0, 0]),
    ),
    relativePositions: ReadRelativePositionData(
      startPct: _values([0, 50]),
      endPct: _values([50, 100]),
      meanQscore: _values([34, 32]),
      effectiveMeanQscore: _values([33, 30]),
      p10Qscore: _values([30, 28]),
      q1Qscore: _values([32, 30]),
      medianQscore: _values([34, 32]),
      q3Qscore: _values([36, 34]),
      p90Qscore: _values([38, 36]),
      aPct: _values([25, 25]),
      cPct: _values([25, 25]),
      gPct: _values([25, 25]),
      tPct: _values([25, 25]),
      nPct: _values([0, 0]),
    ),
    lengthQuality: const [
      ReadLengthQualityData(
        label: '1-49',
        reads: 100,
        bases: 400,
        meanQscore: 35,
        effectiveMeanQscore: 33,
        q1Qscore: 32,
        medianQscore: 35,
        q3Qscore: 38,
        meanExpectedErrors: 0.05,
      ),
    ],
    expectedErrors: const [
      ReadExpectedErrorData(label: '<0.1', reads: 90, readsPct: 90),
      ReadExpectedErrorData(label: '0.1-0.25', reads: 10, readsPct: 10),
    ],
    complexityCounts: _values([0, 10, 90]),
    duplication: ReadDuplicationData(
      reads: metrics.readCount,
      distinctSequences: metrics.readCount * 0.9,
      duplicatePct: metrics.duplicatePct ?? 0,
      sketchSize: 100000,
      exact: true,
      labels: const ['1', '2'],
      distinctPct: _values([90, 10]),
      readsPct: _values([80, 20]),
    ),
    overrepresented: const [
      OverrepresentedData(
        sequence: 'AGATCGGAAGAG',
        count: 5,
        percent: 5,
        maxErrorPct: 0,
        source: 'Illumina Universal',
        matched: SequenceMatchData(
          strand: 'reverse',
          overlap: 32,
          mismatches: 1,
        ),
      ),
    ],
    adapters: adapters ??
        [
          AdapterContentData(
            name: 'Illumina Universal',
            sequence: 'AGATCGGAAGAG',
            cumulativePct: _values([0, 1, 2, 3]),
          ),
        ],
    checks: _checks(metrics, q30),
    status: q30,
    qcProfile: 'Short (WGS)',
  );
}

ReadReportData _report(
  List<ReadSampleData> samples, {
  List<ReadPairData> pairs = const [],
  ReadCohortData? cohort,
}) {
  return ReadReportData(
    samples: samples,
    qcProfile: 'Auto',
    pairs: pairs,
    cohort: cohort,
  );
}

void main() {
  test('Checks come with the sample', () {
    final ReadSampleData sample =
        _sample('a', _metrics(q30Pct: 60), q30: ReadQcStatus.fail);
    expect(checkStatus(sample, 'Q30 bases'), ReadQcStatus.fail);
    expect(checkStatus(sample, 'Adapters'), ReadQcStatus.pass);
    expect(checkStatus(sample, 'Poly-G'), isNull);
    expect(ReadMetric.q30.checkName, 'Q30 bases');
    expect(ReadMetric.reads.checkName, isNull);
    expect(ReadQcStatus.warn.label, 'Warn');
  });

  test('Matches are described by strand, overlap, and mismatches', () {
    SequenceMatchData match(String strand, int mismatches) => SequenceMatchData(
          strand: strand,
          overlap: 24,
          mismatches: mismatches,
        );
    expect(sequenceMatchText(null), '');
    expect(sequenceMatchText(match('forward', 0)), 'Forward · 24 bp');
    expect(
      sequenceMatchText(match('reverse', 2)),
      'Reverse · 24 bp · 2 mismatches',
    );
  });

  test('Only adapters found in the reads are charted', () {
    final ReadSampleData sample = _sample('a', _metrics(), adapters: [
      AdapterContentData(
        name: 'Illumina Universal',
        sequence: 'AGATCGGAAGAG',
        cumulativePct: _values([0, 0, 0, 0]),
      ),
      AdapterContentData(
        name: 'Nextera',
        sequence: 'CTGTCTCTTATA',
        cumulativePct: _values([0, 0, 1, 2]),
      ),
    ]);
    final List<(int, AdapterContentData)> found = detectedAdapters(sample);
    expect(found.map((a) => a.$1), [1]);
    expect(found.map((a) => a.$2.name), ['Nextera']);
  });

  test('Read reports are found by name', () {
    expect(isReadReport(File('qc_read-report.json')), isTrue);
    expect(isReadReport(File('read-report.json')), isTrue);
    expect(isReadReport(File('report.json')), isFalse);
  });

  test('Empty samples have no charts', () {
    final ReadReportData report = _report([
      _sample('a', _metrics()),
      _sample('empty', _metrics(readCount: 0)),
    ]);
    expect(samplesWithReads(report).map((s) => s.sample), ['a']);
    final ChartPoints points = indexedPoints('a', [3, 4]);
    expect(points.x, [0, 1]);
  });

  group('Sample list', () {
    final List<ReadSampleData> samples = [
      _sample('s10', _metrics(readCount: 50)),
      _sample('s2', _metrics(readCount: 300, q30Pct: 60)),
      _sample('s1', _metrics(readCount: 100)),
    ];

    test('Names sort naturally', () {
      expect(compareNatural('s2', 's10'), lessThan(0));
      expect(compareNatural('S1', 's1'), 0);
      expect(readSampleView(samples), [2, 1, 0]);
      expect(readSampleView(samples, ascending: false), [0, 1, 2]);
    });

    test('Filters and sorts by metric and status', () {
      expect(readSampleView(samples, query: '1'), [2, 0]);
      expect(
        readSampleView(samples, sort: ReadSampleSort.reads, ascending: false),
        [1, 2, 0],
      );
      // s2 fails Q30, so it goes last when passing samples come first.
      final List<ReadSampleData> statuses = [
        _sample('s1', _metrics(duplicatePct: null, adapterReadsPct: null)),
        _sample(
          's2',
          _metrics(q30Pct: 60, duplicatePct: null, adapterReadsPct: null),
          q30: ReadQcStatus.fail,
        ),
        _sample('s3', _metrics(duplicatePct: null, adapterReadsPct: null)),
      ];
      expect(readSampleView(statuses, sort: ReadSampleSort.status), [0, 2, 1]);
      expect(
        readSampleView(statuses, sort: ReadSampleSort.status, ascending: false)
            .first,
        1,
      );
    });

    test('Steps through the listed samples', () {
      final List<int> view = [2, 1, 0];
      expect(stepThrough(view, 2, 1), 1);
      expect(stepThrough(view, 0, 1), 2);
      expect(stepThrough(view, 2, -1), 0);
      // A filtered-out sample starts at either end.
      expect(stepThrough([1, 0], 2, 1), 1);
      expect(stepThrough([1, 0], 2, -1), 0);
    });

    test('Metrics need every sample', () {
      final List<ReadMetric> complete = ReadMetric.availableFor(samples);
      expect(complete, contains(ReadMetric.duplication));
      final List<ReadMetric> defaults = ReadMetric.availableFor([
        _sample('a', _metrics(duplicatePct: null, adapterReadsPct: null)),
      ]);
      expect(defaults, isNot(contains(ReadMetric.duplication)));
      expect(formatCompact(4100000), '4.1M');
      expect(formatCompact(950), '950');
    });
  });

  testWidgets('Report switches samples like the file list', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ReadReportData report = _report([
      _sample('alpha', _metrics()),
      _sample('beta', _metrics(q30Pct: 60), q30: ReadQcStatus.fail),
      _sample('gamma', _metrics(readCount: 50)),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readReportLoaderProvider.overrideWithValue((_) async => report),
        ],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const Scaffold(body: ReadReportBody(path: 'read-report.json')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The rail lists every sample and the summary has one bar each.
    expect(find.byType(ReadSampleTile), findsNWidgets(3));
    expect(find.byType(MetricBar), findsNWidgets(3));
    expect(find.text('Checks for alpha · Short (WGS)'), findsOneWidget);
    expect(find.text('1 of 3'), findsWidgets);

    // A check opens the ranges of each status in a dialog.
    await tester.tap(find.text('Q30 bases: 92.0%'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('80% or higher'), findsOneWidget);
    expect(find.text('alpha: 92.0% (pass)'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);

    // A bar opens its sample.
    await tester.tap(find.widgetWithText(MetricBar, 'beta'));
    await tester.pumpAndSettle();
    expect(find.text('Checks for beta · Short (WGS)'), findsOneWidget);

    // Keyboard and switcher arrows step through the list.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(find.text('Checks for gamma · Short (WGS)'), findsOneWidget);
    await tester.tap(find.byTooltip(RegExp('^Next sample \\(')).first);
    await tester.pumpAndSettle();
    expect(find.text('Checks for alpha · Short (WGS)'), findsOneWidget);

    // The table lists the same samples.
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    expect(find.byType(PagedTable<int>), findsOneWidget);
    expect(find.text('Mean length'), findsOneWidget);
    // Bars span each column, colored by status where a check applies.
    final List<DataBarCell> bars =
        tester.widgetList<DataBarCell>(find.byType(DataBarCell)).toList();
    expect(bars.where((bar) => bar.color == ChartPalette.fail), isNotEmpty);
    expect(bars.map((bar) => bar.fraction), containsAll([0.0, 1.0]));
    // Three rows fit on one page, so there is no pager.
    expect(find.byTooltip('Next page'), findsNothing);
    await tester.tap(find.text('gamma').last);
    await tester.pumpAndSettle();
    expect(find.text('Checks for gamma · Short (WGS)'), findsOneWidget);
    await tester.tap(find.text('alpha').last);
    await tester.pumpAndSettle();
    expect(find.text('Checks for alpha · Short (WGS)'), findsOneWidget);

    // The heatmap colors the same table, scaled per column.
    await tester.tap(find.text('Heatmap'));
    await tester.pumpAndSettle();
    expect(find.byType(DataBarCell), findsNothing);
    final List<HeatmapCell> cells =
        tester.widgetList<HeatmapCell>(find.byType(HeatmapCell)).toList();
    expect(cells.map((cell) => cell.fraction), containsAll([0.0, 1.0]));
    expect(find.byType(HeatmapLegend), findsOneWidget);
    await tester.tap(find.text('Bars'));
    await tester.pumpAndSettle();

    // The rail filter narrows the list.
    await tester.enterText(find.byType(TextField).first, 'gam');
    await tester.pumpAndSettle();
    expect(find.byType(ReadSampleTile), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Quality'));
    await tester.pumpAndSettle();
    expect(find.text('Per-base quality: alpha'), findsOneWidget);
    // Zooming a chart shows a button that resets it.
    expect(find.byTooltip('Reset zoom'), findsNothing);
    final TestPointer mouse = TestPointer(1, PointerDeviceKind.mouse);
    final Offset chart = tester.getCenter(find.byType(LineChart).first);
    await tester.sendEventToBinding(mouse.hover(chart));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -200)));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Reset zoom'), findsOneWidget);
    await tester.tap(find.byTooltip('Reset zoom'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Reset zoom'), findsNothing);
    // A few samples compare with chips.
    expect(find.widgetWithText(FilterChip, 'beta'), findsOneWidget);
    expect(find.byType(SampleCompareMenu), findsNothing);

    await tester.tap(find.text('Duplication'));
    await tester.pumpAndSettle();
    expect(find.textContaining('counted exactly'), findsOneWidget);

    await tester.tap(find.text('Overrepresented'));
    await tester.pumpAndSettle();
    expect(find.text('AGATCGGAAGAG'), findsOneWidget);
    expect(find.byTooltip('Copy sequence'), findsOneWidget);
    expect(find.text('Reverse · 32 bp · 1 mismatch'), findsOneWidget);

    // Hiding the list leaves the switcher.
    await tester.tap(find.byTooltip('Hide sample list'));
    await tester.pumpAndSettle();
    expect(find.byType(ReadSampleRail), findsNothing);
    expect(find.byType(ReadSampleSwitcher), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Phones show the sample list as a sheet', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ReadReportData report = _report([
      _sample('alpha', _metrics()),
      _sample('beta', _metrics()),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readReportLoaderProvider.overrideWithValue((_) async => report),
        ],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const Scaffold(body: ReadReportBody(path: 'read-report.json')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ReadSampleRail), findsNothing);
    expect(find.byType(ReadSampleSwitcher), findsOneWidget);
    await tester.tap(find.byTooltip('Show sample list'));
    await tester.pumpAndSettle();
    expect(find.byType(ReadSampleRail), findsOneWidget);
    await tester.tap(find.widgetWithText(ReadSampleTile, 'beta'));
    await tester.pumpAndSettle();
    expect(find.byType(ReadSampleRail), findsNothing);
    expect(find.text('Checks for beta · Short (WGS)'), findsOneWidget);

    // Phones show check ranges in a bottom sheet.
    final Finder panelScroll = find.descendant(
      of: find.byType(ReportPanel),
      matching: find.byType(Scrollable),
    );
    await tester.drag(panelScroll.first, const Offset(0, -800));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mean quality: 35.0'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Below 20'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Legends fit long sample names on phones', (tester) async {
    tester.view.physicalSize = const Size(200, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const String name = 'Bunomys_chrysocomus_LSUMZ39565_Torompupu_READ1.fq';
    await tester.pumpWidget(
      MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const Scaffold(
          body: ChartLegend(entries: [(name, Colors.green)]),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final Text text = tester.widget(find.text(name));
    expect(text.overflow, TextOverflow.ellipsis);
  });

  testWidgets('The table pages through many samples',
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ReadReportData report = _report([
      for (int i = 0; i < 120; i++)
        _sample('s${i.toString().padLeft(3, '0')}', _metrics()),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readReportLoaderProvider.overrideWithValue((_) async => report),
        ],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const Scaffold(body: ReadReportBody(path: 'read-report.json')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    expect(find.text('1–50 of 120'), findsOneWidget);
    expect(find.text('Checks for s000 · Short (WGS)'), findsOneWidget);
    // One scrollbar for rows and one for columns, even on desktop, where
    // scroll views add their own.
    expect(
      find.descendant(
        of: find.byType(PagedTable<int>),
        matching: find.byType(Scrollbar),
      ),
      findsNWidgets(2),
    );

    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('51–100 of 120'), findsOneWidget);
    await tester.tap(find.byTooltip('Last page'));
    await tester.pumpAndSettle();
    expect(find.text('101–120 of 120'), findsOneWidget);

    // Opening a sample from the switcher turns to its page.
    await tester.tap(find.byTooltip(RegExp('^Previous sample \\(')).first);
    await tester.pumpAndSettle();
    expect(find.text('Checks for s119 · Short (WGS)'), findsOneWidget);
    expect(find.text('101–120 of 120'), findsOneWidget);
    await tester.tap(find.byTooltip(RegExp('^Next sample \\(')).first);
    await tester.pumpAndSettle();
    expect(find.text('1–50 of 120'), findsOneWidget);

    // The tab keeps its title and the checks while the rows scroll.
    await tester.drag(find.byType(PagedTable<int>), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text('Samples'), findsOneWidget);
    expect(find.text('Checks for s000 · Short (WGS)'), findsOneWidget);

    // Many samples are summarized rather than drawn one line each.
    await tester.tap(find.text('Quality'));
    await tester.pumpAndSettle();
    expect(find.byType(SampleCompareMenu), findsNothing);
    expect(find.byType(SpreadViewToggle), findsOneWidget);
    expect(find.text('Median of 120 samples'), findsOneWidget);

    // The heatmap opens the sample of a row.
    await tester.tap(find.text('Heatmap'));
    await tester.pumpAndSettle();
    final Finder heatmap = find.byType(SampleHeatmap);
    expect(heatmap, findsOneWidget);
    final Finder cells = find.descendant(
      of: heatmap,
      matching: find.byType(CustomPaint),
    );
    final Offset topLeft = tester.getTopLeft(cells.first);
    // 120 rows share the chart height, 3 px each.
    await tester.tapAt(topLeft + const Offset(200, 50 * 3 + 1));
    await tester.pumpAndSettle();
    expect(find.text('51 of 120'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mid-size reports compare from a menu', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ReadReportData report = _report([
      for (int i = 0; i < maxOverlaidSamples; i++)
        _sample('s${i.toString().padLeft(3, '0')}', _metrics()),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readReportLoaderProvider.overrideWithValue((_) async => report),
        ],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const Scaffold(body: ReadReportBody(path: 'read-report.json')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quality'));
    await tester.pumpAndSettle();
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byType(SpreadViewToggle), findsNothing);
    await tester.tap(find.text('Compared: 8 of 10 samples'));
    await tester.pumpAndSettle();
    final Finder menuList = find.ancestor(
      of: find.text('Select all'),
      matching: find.byType(Scrollable),
    );
    expect(tester.getSize(menuList.first).height, lessThanOrEqualTo(420));
    await tester.tap(find.widgetWithText(CheckboxMenuButton, 's000'));
    await tester.pumpAndSettle();
    expect(find.text('Compared: 7 of 10 samples'), findsOneWidget);
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('Compared: 10 of 10 samples'), findsOneWidget);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Compared: 0 of 10 samples'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Cohort tab, relative position toggle, and new charts render',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ReadReportData report = _report(
      [
        _sample('taxA_R1', _metrics()),
        _sample('taxA_R2', _metrics(q30Pct: 86)),
      ],
      pairs: const [
        ReadPairData(
          pairName: 'taxA',
          r1Sample: 'taxA_R1',
          r2Sample: 'taxA_R2',
          r1Reads: 100,
          r2Reads: 100,
          readCountDiff: 0,
          inSync: true,
          q30DropPct: 6,
          effectiveQDrop: 2,
          meanLengthDiff: 0,
          gcDiffPct: 0.2,
          status: ReadQcStatus.pass,
        ),
      ],
      cohort: const ReadCohortData(
        sampleCount: 2,
        emptySampleCount: 0,
        totalReads: 200,
        totalBases: 800,
        medianReads: 100,
        p10Reads: 100,
        p90Reads: 100,
        depthP90P10Ratio: 1,
        depthCv: 0,
        depthGini: 0,
        lowYieldSamples: ['low_sample'],
        outliers: [
          ReadCohortOutlierData(
            sample: 'taxA_R2',
            metric: 'GC (%)',
            value: 68,
            cohortMedian: 45,
            modifiedZ: 5.2,
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readReportLoaderProvider.overrideWithValue((_) async => report),
        ],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const Scaffold(body: ReadReportBody(path: 'read-report.json')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Quality'));
    await tester.pumpAndSettle();
    expect(find.text('Per-base quality: taxA_R1'), findsOneWidget);
    await tester.tap(find.text('Relative (%)'));
    await tester.pumpAndSettle();
    expect(find.text('Relative-position quality: taxA_R1'), findsOneWidget);
    final Finder tabScroll = find.descendant(
      of: find.byType(ReportPanel),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Expected errors per read: taxA_R1'),
      300,
      scrollable: tabScroll.first,
    );
    expect(find.text('Expected errors per read: taxA_R1'), findsOneWidget);

    await tester.tap(find.text('Length'));
    await tester.pumpAndSettle();
    expect(find.text('Quality by read length: taxA_R1'), findsOneWidget);

    await tester.tap(find.text('Cohort'));
    await tester.pumpAndSettle();
    expect(find.text('Pooling depth balance'), findsOneWidget);
    expect(find.text('low_sample'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Paired-end R1/R2 consistency'),
      300,
      scrollable: tabScroll.first,
    );
    expect(find.text('In sync'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Cohort-relative outliers'),
      300,
      scrollable: tabScroll.first,
    );
    expect(find.text('Cohort-relative outliers'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('Sample spread', () {
    test('Counts become shares of reads', () {
      final ChartPoints shares = sharePoints(
        const ChartPoints(name: 'a', x: [0, 1], y: [1, 3]),
      );
      expect(shares.y, [25, 75]);
    });

    test('Samples align on every x value', () {
      const List<ChartPoints> rows = [
        ChartPoints(name: 'a', x: [1, 2], y: [10, 20]),
        ChartPoints(name: 'b', x: [2, 3], y: [5, 7]),
      ];
      final SampleMatrix zeros = SampleMatrix.of(rows, missingIsZero: true);
      expect(zeros.x, [1, 2, 3]);
      expect(zeros.values, [
        [10, 20, 0],
        [0, 5, 7],
      ]);
      expect(zeros.maxValue, 20);
      final SampleMatrix gaps = SampleMatrix.of(rows, missingIsZero: false);
      expect(gaps.values[0], [10, 20, null]);
    });

    test('Percentiles and outliers follow the samples', () {
      final List<ChartPoints> rows = [
        for (int i = 0; i < 10; i++)
          ChartPoints(name: 's$i', x: const [0, 1], y: [i.toDouble(), 5]),
        const ChartPoints(name: 'odd', x: [0, 1], y: [60, 90]),
      ];
      final SampleSpread spread = SampleSpread.of(
        SampleMatrix.of(rows, missingIsZero: false),
      );
      expect(spread.x, [0, 1]);
      expect(spread.median, [5, 5]);
      expect(spread.q1[0], 2.5);
      expect(spread.q3[0], 7.5);
      expect(spread.outliers, [10]);
    });

    test('Empty columns are left out', () {
      final SampleSpread spread = SampleSpread.of(const SampleMatrix(
        x: [0, 1],
        values: [
          [1, null],
          [3, null],
        ],
      ));
      expect(spread.x, [0]);
      expect(spread.median, [2]);
      expect(spread.outliers, isEmpty);
    });
  });
}
