import 'dart:async';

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
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/themes.dart';

MemoryTreeSource _simple() => MemoryTreeSource(const [
      MemoryTreeNode(),
      MemoryTreeNode(parent: 0, length: 0.56, support: 98),
      MemoryTreeNode(parent: 1, label: 'Taxon_A', length: 0.12),
      MemoryTreeNode(parent: 1, label: 'Taxon_B', length: 0.34),
      MemoryTreeNode(parent: 0, label: 'Taxon_C', length: 0.4),
    ]);

void main() {
  test('Finds charts drawn in the palette', () {
    final FigureChart chart = barChartFigure(
      title: 'Sites',
      xLabel: 'Type',
      yLabel: 'Count',
      categories: const ['A'],
      series: const [
        (name: 'One', values: [1], color: 0x801B9E77),
      ],
    );
    expect(chartUsesColors(chart, ChartPalette.series), isTrue);
    expect(chartUsesColors(chart, const [ChartPalette.fail]), isFalse);
  });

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

    test('Dated trees draw the ruler until the user picks', () {
      TreeFigureAxis axis(TreeViewStyle style) =>
          treeFigureSettings(style, colormap: 'viridis').axis;
      const TreeViewStyle dated = TreeViewStyle(isDated: true);
      expect(axis(dated), TreeFigureAxis.ruler);
      expect(axis(dated.forDated(false)), TreeFigureAxis.scaleBar);
      expect(
        axis(dated.copyWith(showBottomRuler: false, showScaleBar: true)),
        TreeFigureAxis.scaleBar,
      );
      // Circular trees have no ruler on screen.
      final TreeViewStyle circular =
          dated.copyWith(shape: TreeViewShape.circular);
      expect(circular.showBottomRuler, isFalse);
      expect(circular.showScaleBar, isTrue);
    });

    test('Keep the timescale', () {
      const TreeFigureTimescale timescale = TreeFigureTimescale(
        ranks: [],
        unit: TimescaleAgeUnit.ma,
        tipAgeMa: 0,
        isShaded: false,
        bands: [],
      );
      expect(
        treeFigureSettings(
          const TreeViewStyle(isDated: true),
          colormap: 'viridis',
          timescale: timescale,
        ).timescale,
        timescale,
      );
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

  group('Tree figure legend', () {
    const TreeSupportInfo support = TreeSupportInfo(
      hasSupport: true,
      isFraction: false,
      weak: 70,
      strong: 95,
      strongText: '≥95',
      weakText: '70–95',
      label: 'UFboot',
      parts: ['UFboot'],
      partIndex: 0,
      partName: 'UFboot',
    );

    TreeFigureLegend? legendFor(TreeViewStyle style) => treeFigureLegend(
          style,
          support: support,
          colors: (layer: 'rate', min: 0.1, max: 2.5),
          barLayer: 'height_95%_HPD',
          collapseCutoff: 50,
          fileName: 'tree.nwk',
        );

    test('Left out when the legend is off', () {
      expect(legendFor(const TreeViewStyle()), isNull);
      final TreeFigureLegend? legend =
          legendFor(const TreeViewStyle(showLegend: true));
      expect(
        treeFigureSettings(
          const TreeViewStyle(),
          colormap: 'viridis',
          legend: legend,
        ).legend,
        isNull,
      );
      expect(
        treeFigureSettings(const TreeViewStyle(), colormap: 'viridis').legend,
        isNull,
      );
    });

    test('Carries the rows the viewer legend shows', () {
      const TreeViewStyle style = TreeViewStyle(
        showLegend: true,
        legendCorner: TreeLegendCorner.topRight,
        legendBackground: TreeLegendBackground.outline,
        legendSize: TreeLegendSize.large,
        legendLayout: TreeLegendLayout.row,
        legendTitle: TreeLegendTitle.fileName,
      );
      final TreeFigureLegend? legend = legendFor(style);
      final TreeFigureSettings settings = treeFigureSettings(
        style,
        colormap: 'viridis',
        legend: legend,
      );
      expect(settings.legend, isNotNull);
      expect(settings.legend, legend);
      expect(legend!.entries, const [
        TreeFigureLegendEntry.symbols(
          strong: '≥95',
          weak: '70–95',
          label: 'UFboot',
        ),
        TreeFigureLegendEntry.note(label: 'Collapsed', value: '< 50'),
        TreeFigureLegendEntry.colors(label: 'rate', min: '0.1', max: '2.5'),
        TreeFigureLegendEntry.bars(label: 'height_95%_HPD'),
      ]);
      expect(legend.title, 'tree.nwk');
      expect(legend.corner, TreeFigureLegendCorner.topRight);
      expect(legend.background, TreeFigureLegendBackground.outline);
      expect(legend.isRow, isTrue);
      expect(legend.namesLast, isFalse);
      expect(legend.namesHidden, isFalse);
      expect(legend.fontSize, treeFigureLegendFontSize * 1.5);
      expect((legend.bold, legend.italic), (false, false));
      // A custom size scales from the small legend; bold and italic carry.
      final TreeFigureLegend custom = legendFor(style.copyWith(
        legendSize: TreeLegendSize.custom,
        legendFontSize: 24,
        legendBold: true,
        legendItalic: true,
      ))!;
      expect(
        custom.fontSize,
        treeFigureLegendFontSize * 24 / treeLegendBaseFont,
      );
      expect((custom.bold, custom.italic), (true, true));
      expect(
        style.copyWith(legendFontSize: 99).legendFontSize,
        treeLegendFontMax,
      );
      expect(
        legendFor(style.copyWith(legendNames: TreeLegendNames.last))!.namesLast,
        isTrue,
      );
      expect(
        legendFor(style.copyWith(legendNames: TreeLegendNames.none))!
            .namesHidden,
        isTrue,
      );
    });

    test('Places the scale bar where the viewer does', () {
      for (final (TreeScaleBarAlign align, TreeFigureScaleBarAlign figure)
          in const [
        (TreeScaleBarAlign.left, TreeFigureScaleBarAlign.left),
        (TreeScaleBarAlign.center, TreeFigureScaleBarAlign.center),
        (TreeScaleBarAlign.right, TreeFigureScaleBarAlign.right),
      ]) {
        expect(
          treeFigureSettings(
            TreeViewStyle(scaleBarAlign: align),
            colormap: 'viridis',
          ).scaleBarAlign,
          figure,
        );
      }
    });

    test('Keeps only the chosen rows, with a custom title', () {
      final TreeFigureLegend? legend = legendFor(const TreeViewStyle(
        showLegend: true,
        legendItems: {TreeLegendItem.bars},
        legendTitle: TreeLegendTitle.custom,
        legendTitleText: '  Key ',
      ));
      expect(legend!.entries, const [
        TreeFigureLegendEntry.bars(label: 'height_95%_HPD'),
      ]);
      expect(legend.title, 'Key');
      expect(
        legendFor(const TreeViewStyle(
          showLegend: true,
          legendItems: {TreeLegendItem.compare},
        )),
        isNull,
      );
    });

    test('Follows the open tree', () {
      final TreeViewController controller = TreeViewController(_simple());
      addTearDown(controller.dispose);
      const TreeViewStyle style = TreeViewStyle(showLegend: true);
      // Nothing to explain until symbols are on.
      expect(treeViewFigureLegend(controller, style), isNull);
      controller.setSupportSymbols(TreeSupportPreset.ufBoot);
      final TreeFigureLegend? legend = treeViewFigureLegend(controller, style);
      expect(legend!.entries, hasLength(1));
      expect(
        legend.entries.single,
        isA<TreeFigureLegendEntry_Symbols>()
            .having((e) => e.label, 'label', 'UFboot'),
      );
      expect(
        treeViewFigureLegend(controller, const TreeViewStyle()),
        isNull,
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
      FigureSize? size,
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
                          size: size,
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

    testWidgets('Exports a fitted PDF with titles', (tester) async {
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
      // Fit by default: as wide as the figure needs.
      expect(request.options.widthMm, isNull);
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

    testWidgets('Tall PNGs offer only resolutions that fit', (tester) async {
      final List<FigureRequest?> results = await pumpSheet(
        tester,
        picked: p.join('data', 'figure.png'),
        size: const FigureSize(widthPt: 300, heightPt: 9000),
      );
      await tester.tap(find.byKey(const ValueKey('figure-format')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PNG').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('× 18,000 px'), findsOneWidget);
      final SegmentedButton<FigureResolution> resolutions = tester.widget(
        find.byType(SegmentedButton<FigureResolution>),
      );
      expect(resolutions.selected, {FigureResolution.screen});
      expect(
        resolutions.segments.where((s) => s.enabled).map((s) => s.value),
        [FigureResolution.draft, FigureResolution.screen],
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Choose file…'));
      await tester.pumpAndSettle();
      expect(results.single!.options.pngScale, FigureResolution.screen.scale);
    });

    testWidgets('Figures too large for PNG cannot pick it', (tester) async {
      await pumpSheet(
        tester,
        size: const FigureSize(widthPt: 300, heightPt: 75000),
      );
      await tester.tap(find.byKey(const ValueKey('figure-format')));
      await tester.pumpAndSettle();
      final DropdownMenuItem<FigureFormat> png = tester.widget(
        find.widgetWithText(DropdownMenuItem<FigureFormat>, 'PNG').last,
      );
      expect(png.enabled, isFalse);
    });

    testWidgets('Trees over the limit cannot export', (tester) async {
      const String limit = 'Tree too large for a figure: 3,676,264 tips. '
          'Figures fit about 230,000 tips of this tree. '
          'Fold clades or hide labels first';
      await pumpSheet(
        tester,
        size: const FigureSize(widthPt: 300, heightPt: 900, limitError: limit),
      );
      expect(find.text(limit), findsOneWidget);
      final FilledButton export = tester.widget(
        find.widgetWithText(FilledButton, 'Choose file…'),
      );
      expect(export.onPressed, isNull);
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

  group('Export jobs', () {
    test('Return the export result', () async {
      final FigureExportJob job = FigureExportJob(stop: (_) {});
      expect(await job.run((id) async => 'done $id'), 'done ${job.id}');
    });

    test('Cancel stops waiting and asks the export to stop', () async {
      final List<int> stopped = [];
      final FigureExportJob job = FigureExportJob(stop: stopped.add);
      final Completer<String> never = Completer<String>();
      final Future<String?> result = job.run((_) => never.future);
      job.cancel();
      job.cancel();
      expect(await result, isNull);
      expect(stopped, [job.id]);
      // A late error from the stopped export goes unheard.
      never.completeError(StateError('late'));
    });
  });

  testWidgets('Slow exports show Cancel', (tester) async {
    final List<int> stopped = [];
    final Completer<({String path, String? error})> slow = Completer();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Builder(
        builder: (context) => TextButton(
          onPressed: () => runFigureExport(
            ScaffoldMessenger.of(context),
            p.join('out', 'tree.pdf'),
            (_) => slow.future,
            job: FigureExportJob(stop: stopped.add),
          ),
          child: const Text('Export'),
        ),
      )),
    ));
    await tester.tap(find.text('Export'));
    await tester.pump(figureExportNoticeDelay);
    await tester.pumpAndSettle();
    expect(find.text('Exporting tree.pdf…'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(stopped, hasLength(1));
    expect(find.text('Export cancelled'), findsOneWidget);
  });

  testWidgets('Quick exports skip the progress message', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Builder(
        builder: (context) => TextButton(
          onPressed: () => runFigureExport(
            ScaffoldMessenger.of(context),
            p.join('out', 'tree.pdf'),
            (_) async => (path: p.join('out', 'tree.pdf'), error: null),
            job: FigureExportJob(stop: (_) {}),
          ),
          child: const Text('Export'),
        ),
      )),
    ));
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Exporting'), findsNothing);
    expect(find.text('Exported tree.pdf'), findsOneWidget);
  });

  group('PNG size', () {
    test('Pixels follow the resolution', () {
      expect(
        [for (final r in FigureResolution.values) r.label],
        ['72 dpi', '144 dpi', '300 dpi', '600 dpi'],
      );
      // One by two inches.
      for (final FigureResolution r in FigureResolution.values) {
        expect(pngSize(72, 144, r), (width: r.dpi, height: 2 * r.dpi));
      }
    });

    test('Widths other than fit use their millimeters', () {
      expect(
        figureSizeAt(FigureWidth.fit, fitWidthPt: 300, heightPt: 900),
        (width: 300.0, height: 900.0),
      );
      final ({double width, double height}) single =
          figureSizeAt(FigureWidth.single, fitWidthPt: 300, heightPt: 900);
      expect(single.width, closeTo(85 * 72 / 25.4, 1e-9));
      expect(single.height, 900);
    });

    test('Limits pixels and side length', () {
      expect(isPngTooLarge((width: 10000, height: 10000)), isFalse);
      expect(isPngTooLarge((width: 10000, height: 10001)), isTrue);
      expect(isPngTooLarge((width: 100, height: maxPngSide + 1)), isTrue);
    });

    test('Large trees allow fewer resolutions', () {
      expect(pngResolutionsFor(300, 900), FigureResolution.values);
      expect(
        pngResolutionsFor(300, 9000),
        [FigureResolution.draft, FigureResolution.screen],
      );
      // About 5,000 tips of 15 pt rows.
      expect(pngResolutionsFor(300, 75000), isEmpty);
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
      expect(find.byTooltip('Add to composer'), findsNothing);
      await tester.pumpWidget(chart(inReport: true));
      expect(find.byTooltip('Export chart'), findsOneWidget);
      expect(find.byTooltip('Add to composer'), findsOneWidget);
    });

    testWidgets('Lines up with the right edge of the plot', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(chart(inReport: true));
      final double icon =
          tester.getRect(find.byIcon(Icons.save_alt_rounded)).right;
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
