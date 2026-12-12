import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/screens/viewers/read_report/charts.dart';
import 'package:segui/screens/viewers/report/layout.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/chart_figure.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/styles/themes.dart';

MemoryTreeSource _simple() => MemoryTreeSource(const [
      MemoryTreeNode(),
      MemoryTreeNode(parent: 0, length: 0.56, support: 98),
      MemoryTreeNode(parent: 1, label: 'Taxon_A', length: 0.12),
      MemoryTreeNode(parent: 1, label: 'Taxon_B', length: 0.34),
      MemoryTreeNode(parent: 0, label: 'Taxon_C', length: 0.4),
    ]);

void main() {
  group('Figure files', () {
    test('Paths get the format extension once', () {
      final String base = p.join('out', 'tree');
      expect(figureSavePath(base, FigureFormat.pdf), '$base.pdf');
      expect(figureSavePath('$base.PDF', FigureFormat.pdf), '$base.PDF');
      expect(figureSavePath('$base.pdf', FigureFormat.png), '$base.pdf.png');
      expect(figureSavePath(base, FigureFormat.typst), '$base.typ');
    });

    test('New figures never replace an existing file', () {
      final String path = p.join('out', 'tree.pdf');
      final Set<String> taken = {path, p.join('out', 'tree-1.pdf')};
      expect(unusedFigurePath(path, exists: (_) => false), path);
      expect(
        unusedFigurePath(path, exists: taken.contains),
        p.join('out', 'tree-2.pdf'),
      );
    });

    test('File names follow the source, past .gz', () {
      final String source = p.join('data', 'trees.nwk.gz');
      expect(figureFileName(source, FigureFormat.svg), 'trees.svg');
      expect(
        figureFileName(p.join('data', 'rax.tre'), FigureFormat.pdf),
        'rax.pdf',
      );
    });

    test('Chart names join the report and the title', () {
      expect(
        chartFigureName(p.join('out', 'summary.json'), 'Site types'),
        'summary-site-types',
      );
      expect(chartFigureName(null, 'Q1–Q3 (%)'), 'q1-q3');
      expect(chartFigureName(null, '  '), 'chart');
    });

    test('Every format has a name and an extension', () {
      for (final FigureFormat format in FigureFormat.values) {
        expect(figureFormatNames[format], isNotNull);
        expect(figureFormatExtensions[format], isNotNull);
      }
    });
  });

  group('Tree figure settings', () {
    test('Follow the viewer style', () {
      const TreeViewStyle style = TreeViewStyle(
        tipFontSize: 14,
        boldTips: true,
        alignTips: true,
        showBottomRuler: true,
        showGrid: true,
        axisUnit: 'subs/site',
        showBranchLabels: false,
      );
      final TreeFigureSettings settings = treeFigureSettings(
        style,
        colormap: 'viridis',
        title: '  ',
        axisLabel: ' Substitutions ',
      );
      expect(settings.tipFontSize, 14);
      expect(settings.boldTips, isTrue);
      expect(settings.alignTips, isTrue);
      expect(settings.axis, TreeFigureAxis.ruler);
      expect(settings.grid, isTrue);
      expect(settings.axisUnit, 'subs/site');
      expect(settings.showNodeLabels, isFalse);
      expect(settings.title, isNull);
      expect(settings.axisLabel, 'Substitutions');
    });

    test('Scale bar or no axis without rulers', () {
      expect(
        treeFigureSettings(const TreeViewStyle(), colormap: 'viridis').axis,
        TreeFigureAxis.scaleBar,
      );
      expect(
        treeFigureSettings(
          const TreeViewStyle(showScaleBar: false),
          colormap: 'viridis',
        ).axis,
        TreeFigureAxis.none,
      );
      expect(
        treeFigureSettings(const TreeViewStyle(), colormap: 'viridis')
            .tipFontSize,
        treeFigureTipFontSize,
      );
    });
  });

  test('The controller exports with the rows on screen', () async {
    final MemoryTreeSource source = _simple();
    final TreeViewController controller = TreeViewController(source);
    addTearDown(controller.dispose);
    final String path = p.join('out', 'tree.pdf');
    const FigureOptions options = FigureOptions(
      format: FigureFormat.pdf,
      theme: FigureTheme.light,
      widthMm: 85,
      isArchival: false,
      pngScale: 2,
    );
    final String? error = await controller.exportFigure(
      path,
      settings: treeFigureSettings(const TreeViewStyle(), colormap: 'viridis'),
      options: options,
    );
    expect(error, isNull);
    expect(source.figures[path], options);
  });

  group('Export sheet', () {
    final String source = p.join('data', 'trees.nwk');

    Future<List<FigureRequest?>> pumpSheet(
      WidgetTester tester, {
      String? picked,
      List<String>? asked,
      bool showAxisLabel = true,
      String initialTitle = '',
    }) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final List<FigureRequest?> results = [];
      await tester.pumpWidget(
        MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  results.add(
                    await showDialog<FigureRequest>(
                      context: context,
                      builder: (context) => Dialog(
                        child: FigureSheet(
                          name: figureStem(source),
                          showAxisLabel: showAxisLabel,
                          initialTitle: initialTitle,
                          pickLocation: ({
                            required String suggestedName,
                            required FigureFormat format,
                            String? directory,
                          }) async {
                            asked?.add(suggestedName);
                            return picked;
                          },
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      return results;
    }

    testWidgets('Exports a single-column PDF with titles', (tester) async {
      final String picked = p.join('data', 'figure.pdf');
      final List<String> asked = [];
      final List<FigureRequest?> results =
          await pumpSheet(tester, picked: picked, asked: asked);
      expect(find.text('Export figure'), findsOneWidget);
      expect(find.text('Archival PDF'), findsOneWidget);
      // Resolution is for PNG only.
      expect(find.text('Resolution'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('figure-title')),
        'Species tree',
      );
      await tester.tap(find.byKey(const ValueKey('figure-archival')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Choose file…'));
      await tester.pumpAndSettle();
      expect(asked, ['trees.pdf']);
      final FigureRequest request = results.single!;
      expect(request.path, picked);
      expect(request.title, 'Species tree');
      expect(request.options.format, FigureFormat.pdf);
      expect(request.options.widthMm, 85);
      expect(request.options.isArchival, isTrue);
    });

    testWidgets('PNG shows the resolution', (tester) async {
      await pumpSheet(tester);
      await tester.tap(find.byKey(const ValueKey('figure-format')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PNG').last);
      await tester.pumpAndSettle();
      expect(find.text('Resolution'), findsOneWidget);
      expect(find.text('Archival PDF'), findsNothing);
    });

    testWidgets('Charts start with their title and no axis title',
        (tester) async {
      final List<FigureRequest?> results = await pumpSheet(
        tester,
        picked: p.join('data', 'chart.pdf'),
        showAxisLabel: false,
        initialTitle: 'Site types',
      );
      expect(find.byKey(const ValueKey('figure-axis-label')), findsNothing);
      expect(find.text('Site types'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Choose file…'));
      await tester.pumpAndSettle();
      expect(results.single!.title, 'Site types');
      expect(results.single!.axisLabel, isNull);
    });

    testWidgets('Cancelling the file picker keeps the sheet', (tester) async {
      final List<FigureRequest?> results = await pumpSheet(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Choose file…'));
      await tester.pumpAndSettle();
      expect(results, isEmpty);
      expect(find.text('Export figure'), findsOneWidget);
    });
  });

  group('Chart figures', () {
    test('Bars keep categories, values, and colors', () {
      final FigureChart chart = barChartFigure(
        title: 'Site types',
        xLabel: 'Site type',
        yLabel: 'Share (%)',
        categories: const ['Conserved', 'Variable'],
        series: const [
          (name: 'Sites (%)', values: [60, 40], color: 0xFF1B9E77),
          (name: 'Loci (%)', values: [10, 90], color: 0xFFD95F02),
        ],
      );
      expect(chart.kind, FigureChartKind.bar);
      expect(chart.categories, ['Conserved', 'Variable']);
      expect(chart.series.map((s) => s.name), ['Sites (%)', 'Loci (%)']);
      expect(chart.series[1].y, [10, 90]);
      expect(chart.series[1].color, 0xFFD95F02);
      expect(chart.series[0].x, isEmpty);
    });

    test('Lines turn bands into shaded series and drop hidden lines', () {
      FigureLine line(String name, List<double> y,
              {bool visible = true, bool dashed = false}) =>
          (
            name: name,
            x: const [1, 2],
            y: y,
            color: 0xFF336699,
            visible: visible,
            dashed: dashed,
          );
      final FigureChart chart = lineChartFigure(
        title: 'Quality',
        xLabel: 'Position (bp)',
        yLabel: 'Quality score',
        minY: 0,
        maxY: 42,
        lines: [
          (
            name: 'Empty',
            x: const [],
            y: const [],
            color: 0xFF336699,
            visible: true,
            dashed: false,
          ),
          line('Q1', const [20, 22], visible: false),
          line('Q3', const [34, 36], visible: false),
          line('Median', const [30, 31]),
          line('Mean', const [29, 30], dashed: true),
        ],
        // Index into lines with points, as on screen.
        bands: const [
          (from: 0, to: 1, color: 0x33336699),
          (from: 0, to: 9, color: 0x33336699),
        ],
        zones: const [(from: 0, to: 20, color: 0x1FFF0000)],
      );
      expect(chart.series.map((s) => s.name), ['Q1–Q3', 'Median', 'Mean']);
      final FigureSeries band = chart.series.first;
      expect(band.lower, [20, 22]);
      expect(band.upper, [34, 36]);
      expect(band.y.every((v) => v.isNaN), isTrue);
      expect(band.color, 0xFF336699);
      expect(chart.series.last.dashed, isTrue);
      expect(chart.yMin, 0);
      expect(chart.yMax, 42);
      expect(chart.zones.single.color, 0x1FFF0000);
    });
  });

  group('Chart export button', () {
    Widget chart({required bool inReport}) {
      const Widget bars = ReadBarChart(
        categories: ['A', 'B'],
        series: [
          BarSeries(name: 'Loci', values: [1, 2], color: Colors.teal),
        ],
        xLabel: 'Group',
        yLabel: 'Loci',
      );
      return MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: inReport
                ? ReportSectionView(
                    section: ReportSection(title: 'Loci', child: bars),
                  )
                : bars,
          ),
        ),
      );
    }

    testWidgets('Shows in report sections only', (tester) async {
      await tester.pumpWidget(chart(inReport: false));
      expect(find.byTooltip('Export chart'), findsNothing);
      await tester.pumpWidget(chart(inReport: true));
      expect(find.byTooltip('Export chart'), findsOneWidget);
    });

    testWidgets('Lines up with the right edge of the plot', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(chart(inReport: true));
      final double icon =
          tester.getRect(find.byIcon(Icons.ios_share_outlined)).right;
      final double plot = tester.getRect(find.byType(BarChart)).right;
      expect(icon, moreOrLessEquals(plot, epsilon: 0.5));
    });

    testWidgets('Opens the export sheet with the section title',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(chart(inReport: true));
      await tester.tap(find.byTooltip('Export chart'));
      await tester.pumpAndSettle();
      expect(find.text('Export figure'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('figure-title')))
            .controller!
            .text,
        'Loci',
      );
    });
  });
}
