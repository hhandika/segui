import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/composer_page.dart';
import 'package:segui/services/colors.dart';
import 'package:segui/services/figures/items.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as bridge;
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/src/rust/frb_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _newick = '((A:0.1,B:0.2)90:0.3,(C:0.15,D:0.25)75:0.2,E:0.4);';

// Bar values are typed data, so the chart is built at run time.
FigureChart _chart() => FigureChart(
      kind: FigureChartKind.bar,
      title: 'Sites',
      xLabel: 'Locus',
      yLabel: 'Count',
      categories: const ['uce-1', 'uce-2', 'uce-3'],
      series: [
        FigureSeries(
          name: 'Sites',
          x: Float64List(0),
          y: Float64List.fromList([120, 340, 210]),
          color: 0xFF1B9E77,
          dashed: false,
        ),
      ],
      zones: const [],
    );

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late String treePath;

  setUpAll(() async => RustLibraryService.init());

  tearDownAll(RustLib.dispose);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('segui-figure-');
    treePath = p.join(dir.path, 'genes.nwk');
    await File(treePath).writeAsString(_newick);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  // Composes a tree and a chart on page one and the chart again on page two.
  Future<ProviderContainer> compose() async {
    final TreeHandle tree = await TreeHandle.open(path: treePath, index: 0);
    final String treeSource = await tree.figureSource(
      rows: TreeFigureRows(
        scale: TreeLayoutScale.lengths,
        layers: Uint32List(0),
      ),
      settings: treeFigureSettings(
        const TreeViewStyle(),
        colormap: defaultHeatmapColormap,
      ),
    );
    final String chartSource = await bridge.chartFigureSource(
      report: 'align-summary',
      chart: 'sites',
      data: _chart(),
    );

    // The composer remembers its side panels in the preferences.
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final ProviderContainer container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(prefs)],
    );
    final FigureComposer composer =
        container.read(figureComposerProvider.notifier);
    composer.setGrid(columns: 2);
    composer.addSource(FigureSource.parse(treeSource));
    composer.addSource(FigureSource.parse(chartSource));
    composer.addPage();
    composer.addSource(FigureSource.parse(chartSource));
    return container;
  }

  test('A page with its own settings draws at its own size', () async {
    final ProviderContainer container = await compose();
    addTearDown(container.dispose);
    final FigureComposer composer =
        container.read(figureComposerProvider.notifier);
    composer.setAppliesToAllPages(false);
    composer.setLayout(
      container
          .read(figureComposerProvider)
          .currentLayout
          .copyWith(landscape: true, isDark: true, columnGutterMm: 10),
    );
    final String recipe = container.read(figureRecipeJsonProvider);
    final List<bridge.FigurePageBoxes> boxes =
        bridge.figureRecipeBoxes(recipe: recipe);
    expect(boxes.first.widthPt, lessThan(boxes.first.heightPt));
    expect(boxes.last.widthPt, greaterThan(boxes.last.heightPt));
    final List<Uint8List> pages =
        await bridge.renderFigurePreview(recipe: recipe, scale: 1);
    // PNG width and height sit at bytes 16 and 20.
    final ByteData png = ByteData.sublistView(pages.last);
    expect(png.getUint32(16), greaterThan(png.getUint32(20)));
  });

  test('Previews and exports a two-page figure with its recipe', () async {
    final ProviderContainer container = await compose();
    addTearDown(container.dispose);
    final String recipe = container.read(figureRecipeJsonProvider);

    final List<bridge.FigurePageBoxes> boxes =
        bridge.figureRecipeBoxes(recipe: recipe);
    expect(boxes, hasLength(2));
    expect(boxes.first.panels, hasLength(2));

    final List<Uint8List> pages =
        await bridge.renderFigurePreview(recipe: recipe, scale: 1);
    expect(pages, hasLength(2));
    for (final Uint8List png in pages) {
      expect(png.sublist(1, 4), utf8.encode('PNG'));
    }

    final String pdf = p.join(dir.path, 'figure.pdf');
    final ({List<String> paths, String? error}) result =
        await exportComposedFigure(
      recipe,
      pdf,
      const bridge.FigureExportOptions(
        format: FigureFormat.pdf,
        isArchival: false,
        pngScale: 2,
      ),
    );
    expect(result.error, isNull);
    expect(result.paths, contains(pdf));
    expect(await File(pdf).readAsString(encoding: latin1), startsWith('%PDF'));

    final String recipePath = bridge.figureRecipePath(output: pdf);
    expect(File(recipePath).existsSync(), isTrue);
    final FigureRecipe saved =
        FigureRecipe.parse(await bridge.readFigureRecipe(path: recipePath));
    expect(saved.pages, hasLength(2));
    final List<bridge.FigureSourceCheck> checks =
        await bridge.checkFigureSources(recipe: saved.encode());
    final Map<String, bridge.FigureSourceStatus> status = {
      for (final bridge.FigureSourceCheck c in checks) c.id: c.status,
    };
    expect(status.values, contains(bridge.FigureSourceStatus.ok));

    await File(treePath).writeAsString('$_newick\n');
    final List<bridge.FigureSourceCheck> changed =
        await bridge.checkFigureSources(recipe: saved.encode());
    expect(
      changed.map((c) => c.status),
      contains(bridge.FigureSourceStatus.changed),
    );
  });

  test('Draws text, a line, shapes, images, and a panel border', () async {
    final ProviderContainer container = await compose();
    addTearDown(container.dispose);
    final FigureComposer composer =
        container.read(figureComposerProvider.notifier);
    composer.showPage(0);
    List<bridge.FigurePanelBox> panels() => bridge
        .figureRecipeBoxes(recipe: container.read(figureRecipeJsonProvider))
        .first
        .panels;
    final List<bridge.FigurePanelBox> plain = panels();
    composer.select(0);
    composer.setPanelBorder(const FigurePanelBorder(radiusPt: 6));
    // The border sits where the panel was.
    expect(panels().first.xPt, closeTo(plain.first.xPt, 0.01));
    expect(panels().first.widthPt, closeTo(plain.first.widthPt, 0.01));

    final String image = p.join(dir.path, 'mark.svg');
    await File(image).writeAsString(
      '<svg xmlns="http://www.w3.org/2000/svg" width="80" height="40">'
      '<rect width="80" height="40" fill="#d95f02"/></svg>',
    );
    final bridge.FigureImageSource source =
        await bridge.imageFigureSource(path: image);
    expect(source.widthPx / source.heightPx, closeTo(2, 0.01));
    composer
      ..addText()
      ..addLine();
    FigureShape.values.forEach(composer.addShape);
    composer.addImage(
      FigureSource.parse(source.source),
      Size(source.widthPx, source.heightPx),
    );
    final String recipe = container.read(figureRecipeJsonProvider);
    expect(
      await bridge.renderFigurePreview(recipe: recipe, scale: 1),
      hasLength(2),
    );
    final String pdf = p.join(dir.path, 'items.pdf');
    final ({List<String> paths, String? error}) result =
        await exportComposedFigure(
      recipe,
      pdf,
      const bridge.FigureExportOptions(
        format: FigureFormat.pdf,
        isArchival: false,
        pngScale: 2,
      ),
    );
    expect(result.error, isNull);
    final FigureRecipe saved = FigureRecipe.parse(
      await bridge.readFigureRecipe(path: bridge.figureRecipePath(output: pdf)),
    );
    expect(saved.pages.first.items.map((item) => item.label), [
      'Text',
      'Line',
      for (final FigureShape _ in FigureShape.values) 'Shape',
      'Image',
    ]);
    expect(saved.pages.first.panels.first.border?.radiusPt, 6);
    await File(image).delete();
    final List<bridge.FigureSourceCheck> checks =
        await bridge.checkFigureSources(recipe: saved.encode());
    expect(
      checks.map((c) => c.status),
      contains(bridge.FigureSourceStatus.missing),
    );
  });

  test('Exports one PNG per page', () async {
    final ProviderContainer container = await compose();
    addTearDown(container.dispose);
    final String png = p.join(dir.path, 'figure.png');
    final ({List<String> paths, String? error}) result =
        await exportComposedFigure(
      container.read(figureRecipeJsonProvider),
      png,
      const bridge.FigureExportOptions(
        format: FigureFormat.png,
        isArchival: false,
        pngScale: 1,
      ),
    );
    expect(result.error, isNull);
    expect(
      result.paths.map(p.basename),
      containsAll(['figure-1.png', 'figure-2.png']),
    );
  });

  testWidgets('Composer shows the rendered pages', (tester) async {
    final ProviderContainer container =
        await tester.runAsync(compose) as ProviderContainer;
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FigureComposerPage()),
      ),
    );
    // The preview waits for edits to settle, then renders in Rust.
    for (int i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump();
      if (find.byType(Image).evaluate().isNotEmpty) break;
    }
    expect(find.byType(Image), findsWidgets);
    // Phones show export as an icon button; larger screens add a label.
    expect(
      find.byTooltip('Export').evaluate().isNotEmpty ||
          find.text('Export').evaluate().isNotEmpty,
      isTrue,
    );
  });
}
