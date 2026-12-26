import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/alignment_report.dart';
import 'package:segui/screens/viewers/alignment_report/items.dart';
import 'package:segui/screens/viewers/report/data_bar.dart';
import 'package:segui/screens/viewers/report/heatmap_cell.dart';
import 'package:segui/screens/viewers/report/layout.dart';
import 'package:segui/screens/viewers/report/metric_bars.dart';
import 'package:segui/screens/viewers/report/paged_table.dart';
import 'package:segui/screens/viewers/tabulated.dart';
import 'package:segui/services/providers/alignment_report.dart';
import 'package:segui/services/viewers/alignment_report.dart';
import 'package:segui/services/viewers/natural_sort.dart';
import 'package:segui/src/rust/api/alignment_report.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

Float64List _values(List<double> values) => Float64List.fromList(values);

const SiteTypeData _sites = SiteTypeData(
  loci: 3,
  propLoci: 1,
  sites: 30,
  propSites: 0.5,
  min: 5,
  max: 15,
  mean: 10,
);

/// A DNA report of [count] loci named locus_000, locus_001, ... and three
/// taxa.
AlignReportData _report({int count = 3}) {
  final List<double> index = [for (int i = 0; i < count; i++) i.toDouble()];
  return AlignReportData(
    datatype: 'dna',
    summary: AlignOverviewData(
      taxa: 3,
      loci: count.toDouble(),
      sites: 600,
      chars: 1800,
      missing: 90,
      propMissing: 0.05,
      gc: 0.42,
      at: 0.58,
      minSites: 100,
      maxSites: 300,
      meanSites: 200,
      minTaxa: 2,
      maxTaxa: 3,
      meanTaxa: 2.7,
      conserved: _sites,
      variable: _sites,
      informative: _sites,
    ),
    completenessPercent: _values([100, 95, 90]),
    completenessLoci: _values([1, 2, count.toDouble()]),
    charNames: const ['-', 'A', 'C', 'G', 'T'],
    charCounts: _values([90, 500, 400, 380, 430]),
    loci: AlignLociData(
      names: [for (int i = 0; i < count; i++) 'locus_${'$i'.padLeft(3, '0')}'],
      paths: [for (int i = 0; i < count; i++) 'aln/locus_$i.fas'],
      ntax: _values([for (final double i in index) 2 + i % 2]),
      chars: _values([for (final double i in index) 300 + i]),
      sites: _values([for (final double i in index) 100 + 10 * i]),
      conserved: _values([for (final double i in index) 50 + i]),
      variable: _values([for (final double i in index) 20 + i]),
      informative: _values([for (final double i in index) 5 + i]),
      missing: _values([for (final double i in index) i]),
      propMissing: _values([for (final double i in index) i / 1000]),
      gc: _values([for (final double _ in index) 0.42]),
    ),
    taxa: AlignTaxaData(
      names: const ['alpha', 'beta', 'gamma'],
      loci: _values([3, 2, 3]),
      chars: _values([600, 500, 700]),
      missing: _values([10, 50, 30]),
      propMissing: _values([0.02, 0.1, 0.04]),
      gc: _values([0.4, 0.43, 0.44]),
      locusLength: LocusLengthData(
        min: _values([90, 200, 100]),
        max: _values([1300, 250, 300]),
        mean: _values([196.7, 225, 223.3]),
        median: _values([200, 225, 270]),
      ),
    ),
  );
}

Future<void> _pumpReport(WidgetTester tester, AlignReportData report) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        alignReportLoaderProvider.overrideWithValue((_) async => report),
      ],
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const Scaffold(
          body: AlignmentReportBody(path: 'alignment-report.json'),
        ),
      ),
    ),
  );
}

void main() {
  test('Gaps and missing data are labeled', () {
    expect(characterLabel('-'), '- (gap)');
    expect(characterLabel('?'), '? (missing)');
    expect(characterLabel('A'), 'A');
  });

  testWidgets('Statistics missing from older reports are left out',
      (tester) async {
    await _pumpReport(tester, _report());
    await tester.pumpAndSettle();
    expect(find.text('Missing data'), findsWidgets);
    expect(find.text('Mean entropy'), findsNothing);
    expect(find.text('Complete sites'), findsNothing);
  });

  testWidgets('Taxa list their locus lengths', (tester) async {
    await _pumpReport(tester, _report());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Taxa').first);
    await tester.pumpAndSettle();
    expect(find.text('Min length: 90'), findsOneWidget);
    expect(find.text('Max length: 1,300'), findsOneWidget);
    expect(find.text('Mean length: 196.7'), findsOneWidget);
    expect(find.text('Median length: 200.0'), findsOneWidget);

    final AlignTaxaData older = AlignTaxaData(
      names: const ['a'],
      loci: _values([1]),
      chars: _values([1]),
      missing: _values([0]),
      propMissing: _values([0]),
    );
    expect(
      [for (final ReportMetric m in taxaMetrics(older)) m.label],
      isNot(contains('Min length')),
    );
  });

  testWidgets('Name widths last across views and tabs', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpReport(tester, _report());
    await tester.pumpAndSettle();
    Future<void> open(String label) async {
      await tester.tap(find.text(label).first);
      await tester.pumpAndSettle();
    }

    double bars() =>
        tester.widget<MetricBar>(find.byType(MetricBar).first).labelWidth;
    await open('Taxa');
    final double before = bars();
    await tester.drag(
      find.bySemanticsLabel('Resize name column'),
      const Offset(150, 0),
    );
    await tester.pumpAndSettle();
    final double resized = bars();
    expect(resized, greaterThan(before + 100));

    // The table keeps its own name width.
    await open('Table');
    final Finder handle = find.bySemanticsLabel('Resize Taxon column');
    await tester.drag(handle, const Offset(100, 0));
    await tester.pumpAndSettle();
    final double table = tester.getCenter(handle).dx;
    await open('Bars');
    expect(bars(), resized);
    await open('Table');
    expect(tester.getCenter(handle).dx, table);

    // Loci have a width of their own, and taxa keep theirs.
    await open('Loci');
    expect(bars(), before);
    await open('Overview');
    await open('Taxa');
    expect(bars(), resized);

    // A reset lasts too.
    final Finder name = find.bySemanticsLabel('Resize name column');
    await tester.tap(name);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(name);
    await tester.pumpAndSettle();
    await open('Heatmap');
    await open('Bars');
    expect(bars(), before);
  });

  test('Loci columns include newer statistics when reported', () {
    final AlignLociData older = AlignLociData(
      names: const ['a'],
      paths: const ['a.fas'],
      ntax: _values([]),
      chars: _values([]),
      sites: _values([]),
      conserved: _values([]),
      variable: _values([]),
      informative: _values([]),
      missing: _values([]),
      propMissing: _values([]),
    );
    List<String> labels(AlignLociData loci) =>
        [for (final ReportMetric m in lociMetrics(loci)) m.label];
    expect(labels(older), isNot(contains('Entropy')));
    final AlignLociData newer = AlignLociData(
      names: older.names,
      paths: older.paths,
      ntax: older.ntax,
      chars: older.chars,
      sites: older.sites,
      conserved: older.conserved,
      variable: older.variable,
      informative: older.informative,
      missing: older.missing,
      propMissing: older.propMissing,
      propComplete: _values([0.5]),
      meanEntropy: _values([0.25]),
      propAmbiguous: _values([0.01]),
    );
    expect(
      labels(newer),
      containsAll(['Ambiguous (%)', 'Complete (%)', 'Entropy']),
    );
  });

  group('Alignment report data', () {
    test('Reports are found by name', () {
      expect(isAlignmentReport(File('out/alignment-report.json')), isTrue);
      expect(isAlignmentReport(File('out/x_alignment-report.json')), isTrue);
      expect(isAlignmentReport(File('out/read-report.json')), isFalse);
    });

    test('Whole numbers with few values get one bin each', () {
      final Histogram bins = Histogram.of([2, 3, 3, 4]);
      expect(bins.labels, ['2', '3', '4']);
      expect(bins.counts, [1, 2, 1]);
    });

    test('Wide ranges use round bins', () {
      final Histogram bins = Histogram.of(
        [for (int i = 100; i < 300; i++) i.toDouble()],
        maxBins: 10,
      );
      expect(bins.labels.first, '100-119');
      expect(bins.counts.length, 10);
      expect(bins.counts.reduce((a, b) => a + b), 200);
      final Histogram shares = Histogram.of([0.5, 1.2, 9.9], maxBins: 5);
      expect(shares.labels.first, '0-2');
      expect(shares.counts.reduce((a, b) => a + b), 3);
    });

    test('Items filter by name and sort by value', () {
      const List<String> names = ['gene_a', 'gene_b', 'other'];
      expect(reportItemView(names, query: 'GENE'), [0, 1]);
      final ReportMetric metric = ReportMetric(
        label: 'Sites',
        values: const [1, 3, 2],
        format: (v) => '$v',
      );
      expect(
        reportItemView(names, metric: metric, highestFirst: true),
        [1, 2, 0],
      );
      expect(medianOf([3, 1, 2]), 2);
      expect(medianOf([4, 1, 2, 3]), 2.5);
    });
  });

  testWidgets('Report shows every tab', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpReport(tester, _report());
    await tester.pumpAndSettle();

    expect(find.text('Dataset'), findsOneWidget);
    expect(find.text('42.0%'), findsOneWidget);
    expect(find.widgetWithText(StatTile, 'Loci'), findsOneWidget);
    // Dataset and site type tiles share one height, with or without detail.
    final Set<double> heights = {
      for (final Element tile in find.byType(StatTile).evaluate())
        tile.size!.height,
    };
    expect(heights, hasLength(1));

    // Loci as bars, then as a table, and selecting one shows its values.
    await tester.tap(find.text('Loci').first);
    await tester.pumpAndSettle();
    expect(find.byType(MetricBar), findsNWidgets(3));
    expect(find.text('Locus: locus_000'), findsOneWidget);
    await tester.tap(find.widgetWithText(MetricBar, 'locus_002'));
    await tester.pumpAndSettle();
    expect(find.text('Locus: locus_002'), findsOneWidget);
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    expect(find.byType(PagedTable<int>), findsOneWidget);
    expect(find.text('Informative'), findsOneWidget);
    await tester.tap(find.text('Heatmap'));
    await tester.pumpAndSettle();
    expect(find.byType(HeatmapCell), findsWidgets);
    // Only the open locus is outlined, one cell per metric.
    final Iterable<HeatmapCell> outlined = tester
        .widgetList<HeatmapCell>(find.byType(HeatmapCell))
        .where((cell) => cell.selected);
    expect(outlined, hasLength(7));
    expect(find.byType(HeatmapLegend), findsOneWidget);
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();

    // The filter narrows the table.
    await tester.enterText(find.byType(TextField), '001');
    await tester.pumpAndSettle();
    expect(find.text('locus_001'), findsOneWidget);
    expect(find.text('locus_000'), findsNothing);

    await tester.tap(find.text('Taxa').first);
    await tester.pumpAndSettle();
    expect(find.text('Taxon: alpha'), findsOneWidget);
    expect(find.byType(MetricBar), findsNWidgets(3));

    await tester.tap(find.text('Distributions'));
    await tester.pumpAndSettle();
    expect(find.text('Locus length'), findsOneWidget);
    expect(find.textContaining('Median 110 across 3 loci'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Large reports page the loci table', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpReport(tester, _report(count: 120));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Loci').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    expect(find.text('1–50 of 120'), findsOneWidget);
    // Sorting by sites, highest first, puts the longest locus on top.
    await tester.tap(find.text('Sites'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sites'));
    await tester.pumpAndSettle();
    final double top = tester.getTopLeft(find.text('locus_119')).dy;
    final double next = tester.getTopLeft(find.text('locus_118')).dy;
    expect(top, lessThan(next));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Phones scroll the whole tab', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpReport(tester, _report());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Loci').first);
    await tester.pumpAndSettle();
    expect(find.byType(ReportItemPanel), findsOneWidget);
    // Phones keep the view and metric pickers in a settings sheet.
    expect(find.text('Table'), findsNothing);
    await tester.tap(find.byTooltip('View settings'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    // Bottom sheets have no Done; close it as a swipe would.
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(PagedTable<int>), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Phones change tabs only on tap', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpReport(tester, _report());
    await tester.pumpAndSettle();

    // A sideways swipe stays on the overview.
    await tester.fling(find.byType(TabBarView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Dataset'), findsOneWidget);

    // Charts keep their width and scroll sideways.
    await tester.ensureVisible(find.text('Distributions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Distributions'));
    await tester.pumpAndSettle();
    expect(find.text('Locus length'), findsOneWidget);
    expect(find.byType(MinWidthScroll), findsWidgets);
    final double chartWidth = tester
        .getSize(find
            .descendant(
              of: find.byType(MinWidthScroll).first,
              matching: find.byType(SizedBox),
            )
            .first)
        .width;
    expect(chartWidth, greaterThanOrEqualTo(480));
    expect(tester.takeException(), isNull);
  });

  group('CSV table', () {
    test('Names sort naturally', () {
      final List<NaturalText> names = [
        const NaturalText('gene_10'),
        const NaturalText('Gene_2'),
        const NaturalText('gene_1'),
      ]..sort();
      expect(names.map((n) => n.text), ['gene_1', 'Gene_2', 'gene_10']);
    });

    for (final (Size size, TargetPlatform platform) in const [
      (Size(1200, 900), TargetPlatform.linux),
      (Size(390, 844), TargetPlatform.android),
    ]) {
      testWidgets('Bar names resize at ${size.width.toInt()} px wide',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        int? tapped;
        await tester.pumpWidget(MaterialApp(
          theme: SeguiTheme.lightTheme().copyWith(platform: platform),
          home: Scaffold(
            body: MetricBars(
              nameLabel: 'Taxon',
              view: [for (int i = 0; i < 60; i++) i],
              open: 0,
              name: (i) => 'Genus_species_subspecies_voucher_number_$i',
              value: (i) => i.toDouble(),
              label: 'Sites',
              format: (v) => v.toStringAsFixed(0),
              leading: (_) => const SizedBox(),
              onSelected: (i) => tapped = i,
            ),
          ),
        ));
        final Finder handle = find.bySemanticsLabel('Resize name column');
        double width() =>
            tester.widget<MetricBar>(find.byType(MetricBar).first).labelWidth;
        final double before = width();
        // The grip sits in the gap between the names and the bars.
        final Finder name =
            find.text('Genus_species_subspecies_voucher_number_0');
        expect(
          tester.getCenter(handle).dx,
          closeTo(
            tester.getTopLeft(name).dx + before + SeguiSpacing.md / 2,
            0.5,
          ),
        );

        await tester.drag(handle, const Offset(2000, 0));
        await tester.pumpAndSettle();
        expect(width(), greaterThan(before + 30));
        await tester.drag(handle, const Offset(-2000, 0));
        await tester.pumpAndSettle();
        expect(width(), SeguiChartLayout.barLabelMin);

        await tester.tap(handle);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(handle);
        await tester.pumpAndSettle();
        expect(width(), before);
        expect(tapped, isNull);

        // Rows under the handle still open and scroll.
        await tester.tap(handle);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tapped, isNotNull);
        await tester.drag(handle, const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(name, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Name columns sort naturally and resize', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const Scaffold(
            body: CsvTable(
              content: [
                ['locus', 'sites'],
                ['gene_10', 20],
                ['gene_2', 1500],
                ['gene_1', 7],
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('locus'));
      await tester.pumpAndSettle();
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('gene_1'), lessThan(top('gene_2')));
      expect(top('gene_2'), lessThan(top('gene_10')));

      // Dragging the handle widens the column, and a double tap resets it.
      final Finder handle = find.bySemanticsLabel('Resize locus column');
      final double before = tester.getTopLeft(find.text('sites')).dx;
      await tester.drag(handle, const Offset(120, 0));
      await tester.pumpAndSettle();
      final double after = tester.getTopLeft(find.text('sites')).dx;
      expect(after, closeTo(before + 120, 20));
      await tester.tap(handle);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(handle);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('sites')).dx, closeTo(before, 1));
      // Numeric columns resize too.
      expect(find.bySemanticsLabel('Resize sites column'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Columns resize by touch in a table that scrolls sideways',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: SeguiTheme.lightTheme(),
            home: Scaffold(
              body: PagedTable<int>(
                rows: const [1],
                columns: [
                  for (final String name in ['a', 'b', 'c', 'd'])
                    PagedTableColumn(
                      label: name,
                      width: 160,
                      cell: (row) => Text('$name$row'),
                    ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Labels sit in the middle of the header.
        expect(
          tester.getCenter(find.text('a')).dy,
          closeTo(SeguiTableLayout.heading / 2, 1),
        );
        final Finder handle = find.bySemanticsLabel('Resize a column');
        final double left = tester.getTopLeft(find.text('a1')).dx;
        final double before = tester.getTopLeft(find.text('b1')).dx;
        expect(
            tester.getSize(handle).width, SeguiTableLayout.touchResizeHandle);
        await tester.drag(handle, const Offset(80, 0));
        await tester.pumpAndSettle();
        // The column grows and the table does not scroll.
        expect(tester.getTopLeft(find.text('a1')).dx, left);
        expect(
          tester.getTopLeft(find.text('b1')).dx,
          closeTo(before + 80, 20),
        );
        expect(tester.takeException(), isNull);
      },
    );

    test('Numeric columns hold only numbers', () {
      final CsvColumnStats numbers = CsvColumnStats.of([3, null, 1.5, '']);
      expect(numbers.isNumeric, isTrue);
      expect(numbers.low, 1.5);
      expect(numbers.high, 3);
      expect(CsvColumnStats.of([1, 'a']).isNumeric, isFalse);
      expect(CsvColumnStats.of([null, '']).isNumeric, isFalse);
    });

    testWidgets('Numbers get data bars and sort', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const Scaffold(
            body: CsvTable(
              content: [
                ['locus', 'sites'],
                ['b', 20],
                ['a', 1500],
                ['c', 7],
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1,500'), findsOneWidget);
      expect(find.byType(DataBarCell), findsNWidgets(3));
      await tester.tap(find.text('sites'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('c')).dy,
        lessThan(tester.getTopLeft(find.text('a')).dy),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
