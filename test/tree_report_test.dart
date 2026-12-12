import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/io/workbench_view.dart';
import 'package:segui/screens/shared/report_gull.dart';
import 'package:segui/screens/viewers/tree_report.dart';
import 'package:segui/screens/viewers/tree_report/range_strip.dart';
import 'package:segui/services/providers/tree_report.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/services/viewers/tree_report.dart';
import 'package:segui/src/rust/api/tree_report.dart';
import 'package:segui/styles/themes.dart';

Float64List _values(List<double> values) => Float64List.fromList(values);

HistogramData _histogram(double start, double width, List<double> counts) {
  return HistogramData(start: start, binWidth: width, counts: _values(counts));
}

TreeReportData _summary() {
  return TreeReportData(
    kind: 'tree.summary',
    kindLabel: 'Tree summary',
    treePaths: [p.join('out', 'tree_summary.nwk')],
    summary: TreeSummaryReportData(
      method: 'mcc',
      files: 1,
      treesRead: 10,
      treesBurnedIn: 2,
      treesSummarized: 8,
      uniqueTopologies: 3,
      credibleSet95: 3,
      mapFrequency: 0.625,
      ntax: 4,
      unionNtax: 4,
      rooted: true,
      internalNodes: 2,
      meanSupport: 0.75,
      medianSupport: 0.75,
      treeLength: 9.06,
      treeHeight: 3,
      mccLogScore: -0.6,
      fileNames: const ['posterior.trees'],
      fileRead: _values([10]),
      fileBurnedIn: _values([2]),
      fileRetained: _values([8]),
      support: _histogram(0, 0.1, [0, 0, 0, 0, 0, 0, 1, 0, 1, 0]),
      topologyFrequency: _values([0.625, 0.25, 0.125]),
      topologyCumulative: _values([0.625, 0.875, 1]),
    ),
  );
}

TreeReportData _infer() {
  return TreeReportData(
    kind: 'tree.infer',
    kindLabel: 'Tree inference',
    treePaths: [p.join('out', 'locus_1.nwk'), p.join('out', 'locus_2.nwk')],
    infer: TreeInferReportData(
      method: 'parsimony',
      files: 2,
      treesWritten: 2,
      loci: const ['locus_1', 'locus_2'],
      ntax: _values([6, 4]),
      nchar: _values([32, 24]),
      parsimonyScore: _values([60, 25]),
      ci: _values([0.97, 0.96]),
      ri: _values([0.97, 0.96]),
      treeLength: _values([1.9, 1.0]),
      bootstrap: _values([10, 10]),
      undefinedPairs: _values([0, 0]),
      rooted: const [false, false],
    ),
  );
}

TreeReportData _distance() {
  return TreeReportData(
    kind: 'tree.distance',
    kindLabel: 'Tree distance',
    treePaths: const [],
    distance: TreeDistanceReportData(
      mode: 'all-vs-all',
      filesA: 1,
      filesB: 0,
      treesA: 10,
      treesB: 0,
      treesBurnedIn: 0,
      treesThinned: 0,
      ntax: 6,
      unionNtax: 6,
      rooted: false,
      allowPartialTaxa: false,
      meanSharedTaxa: 6,
      metrics: [
        TreeDistanceMetricData(
          metric: 'rf',
          pairs: 45,
          undefinedPairs: 0,
          min: 0,
          max: 4,
          mean: 2.7,
          median: 4,
          sd: 1.8,
          histogram: _histogram(0, 0.5, [12, 0, 0, 0, 5, 0, 0, 0, 28]),
        ),
        const TreeDistanceMetricData(
          metric: 'kf',
          pairs: 45,
          undefinedPairs: 45,
          min: double.nan,
          max: double.nan,
          mean: double.nan,
          median: double.nan,
          sd: double.nan,
        ),
      ],
    ),
  );
}

Future<void> _pumpReport(WidgetTester tester, TreeReportData report) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        treeReportLoaderProvider.overrideWithValue((_) async => report),
      ],
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const Scaffold(body: TreeReportBody(path: 'report.json')),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Tree report data', () {
    test('Histogram bars name each range', () {
      final HistogramBars bars = HistogramBars.of(
        _histogram(0, 0.5, [1, 2]),
        shortNumber,
      );
      expect(bars.labels, ['0-0.5', '0.5-1']);
      expect(bars.counts, [1, 2]);
    });

    test('Numbers drop trailing zeros', () {
      expect(shortNumber(0.05), '0.05');
      expect(shortNumber(2), '2');
      expect(shortNumber(-0.00001), '0');
      expect(formatStat(double.nan), '–');
      expect(formatStat(0.12345), '0.123');
    });

    test('Locus trees are matched by file name', () {
      final List<String> paths = [
        p.join('out', 'locus_1.nwk'),
        p.join('out', 'locus_10.nwk'),
      ];
      expect(locusTreePath(paths, 'locus_1'), paths.first);
      expect(locusTreePath(paths, 'locus_2'), isNull);
    });

    test('Tree reports open in the tree report viewer', () async {
      final Directory dir =
          await Directory.systemTemp.createTemp('segui-tree-report-');
      addTearDown(() => dir.delete(recursive: true));
      final File report = File(p.join(dir.path, 'tree_summary_report.json'));
      await report.writeAsString(
        '{"schema_version":2,"kind":"tree.summary",'
        '"run":{"frontend":{"name":"segul-cli","version":"0.25.0"},'
        '"checksum_mode":"none"},"inputs":{"primary":[]},'
        '"outputs":{"files":[]},'
        '"statistics":{"trees_summarized":8,"method":"mcc"}}',
      );
      expect(await contentKindOf(report), FileContentKind.treeReport);
    });
  });

  group('Run details helpers', () {
    test('Sizes, run times, and parameters read as short text', () {
      expect(formatBytes(BigInt.from(512)), '512 B');
      expect(formatBytes(BigInt.from(1536)), '1.5 KB');
      expect(formatRuntime(BigInt.from(12)), '12 ms');
      expect(formatRuntime(BigInt.from(1500)), '1.5 s');
      expect(formatRuntime(BigInt.from(125000)), '2 min 5 s');
      expect(formatParameter(true), 'Yes');
      expect(formatParameter(['rf', 'kf']), 'rf, kf');
      expect(formatParameter(null), '–');
      expect(parseReportParameters('{"burnin":"20%"}'), {'burnin': '20%'});
      expect(parseReportParameters('not json'), isEmpty);
    });

    test('Check results count problems apart', () {
      final VerifyCounts counts =
          VerifyCounts.of(['ok', 'ok', 'unchecked', 'missing', null]);
      expect(counts.ok, 2);
      expect(counts.unchecked, 1);
      expect(counts.problems, 1);
      expect(isVerifyProblem('size_mismatch'), isTrue);
      expect(verifyStatusLabel('mismatch'), 'Checksum differs');
    });
  });

  group('Tree report view', () {
    testWidgets('Summary shows support and topologies', (tester) async {
      await _pumpReport(tester, _summary());
      expect(find.text('Trees summarized'), findsOneWidget);
      expect(find.text('62.5%'), findsOneWidget);
      expect(find.text('Clade support'), findsWidgets);
      expect(find.text('Open summary tree'), findsOneWidget);
      expect(find.text('Files'), findsOneWidget);
      // Below the charts, past what the list builds at first.
      await tester.dragUntilVisible(
        find.text('Top topologies'),
        find.byType(ListView).first,
        const Offset(0, -300),
      );
      expect(find.text('Top topologies'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Inference lists loci and their trees', (tester) async {
      await _pumpReport(tester, _infer());
      expect(find.text('Trees written'), findsOneWidget);
      await tester.tap(find.text('Loci'));
      await tester.pumpAndSettle();
      expect(find.text('Open locus_1 tree'), findsOneWidget);
      await tester.tap(find.text('Distributions'));
      await tester.pumpAndSettle();
      expect(find.text('Parsimony score'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Distance shows each metric spread', (tester) async {
      await _pumpReport(tester, _distance());
      expect(find.text('Robinson-Foulds'), findsOneWidget);
      expect(find.byType(MetricRangeStrip), findsNWidgets(2));
      expect(find.text('No defined pairs.'), findsOneWidget);
      expect(find.text('45 pairs undefined.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Workbench report card', () {
    Future<void> pumpCard(WidgetTester tester, {bool still = false}) {
      return tester.pumpWidget(MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Scaffold(
            body: RunReportCard(
              report: File(p.join('out', 'tree_summary_report.json')),
            ),
          ),
        ),
      ));
    }

    testWidgets('The gull lands, then the card settles', (tester) async {
      await pumpCard(tester);
      expect(find.byType(ReportGull), findsOneWidget);
      expect(find.text('Report ready'), findsOneWidget);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('Reduced motion shows the final pose', (tester) async {
      await pumpCard(tester, still: true);
      expect(find.byType(ReportGull), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
