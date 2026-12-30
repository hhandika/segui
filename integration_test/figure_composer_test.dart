import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/figure_composer/composer_page.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_compare_view.dart';
import 'package:segui/services/colors.dart';
import 'package:segui/services/figures/items.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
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
      palette: 'dark2',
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
      container.read(figureComposerProvider).currentLayout.copyWith(
            pageSize: FigurePageSize.a4,
            landscape: true,
            isDark: true,
            columnGutterMm: 10,
          ),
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

  test('Fit pages are as large as their panels', () async {
    final ProviderContainer container = await compose();
    addTearDown(container.dispose);
    container.read(figureComposerProvider.notifier)
      ..setAppliesToAllPages(false)
      ..setGrid(columns: 1);
    final subscription = container.listen(figureFitProvider, (_, __) {});
    addTearDown(subscription.close);
    await container.read(figureFitProvider.future);
    final FigureComposerState state = container.read(figureComposerProvider);
    // The chart alone is 720 by 450 points inside the margins.
    final (double width, double height) = state.pageSizeMm;
    expect(width, closeTo(254 + 24, 0.1));
    expect(height, closeTo(158.75 + 24, 0.1));
    final List<bridge.FigurePageBoxes> boxes =
        container.read(figurePageBoxesProvider).pages;
    expect(boxes.last.panels.single.widthPt, closeTo(720, 0.1));
    final List<Uint8List> pages = await bridge.renderFigurePreview(
      recipe: container.read(figureRecipeJsonProvider),
      scale: 1,
    );
    final ByteData png = ByteData.sublistView(pages.last);
    expect(png.getUint32(16), closeTo(width / 25.4 * 96, 2));
    expect(png.getUint32(20), closeTo(height / 25.4 * 96, 2));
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

    final String recipePath = bridge.figureReportPath(output: pdf);
    expect(File(recipePath).existsSync(), isTrue);
    final FigureRecipe saved =
        FigureRecipe.parse(await bridge.readFigureRecipe(path: recipePath));
    expect(saved.pages, hasLength(2));
    final String report = await File(recipePath).readAsString();
    expect(report, contains('"palette":"dark2"'));
    expect(report, contains('"color":"#1B9E77"'));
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
      await bridge.readFigureRecipe(path: bridge.figureReportPath(output: pdf)),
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

  test('A report opens, gives its styles, and draws the figure', () async {
    final ProviderContainer container = await compose();
    addTearDown(container.dispose);
    final FigureComposer composer =
        container.read(figureComposerProvider.notifier);
    composer.setLayout(
      container.read(figureComposerProvider).currentLayout.copyWith(
            isDark: true,
            margins: const FigureMargins.all(17),
          ),
    );
    final String recipe = container.read(figureRecipeJsonProvider);
    final String typ = p.join(dir.path, 'figure.typ');
    final ({List<String> paths, String? error}) result =
        await exportComposedFigure(
      recipe,
      typ,
      const bridge.FigureExportOptions(
        format: FigureFormat.typst,
        isArchival: false,
        pngScale: 1,
      ),
    );
    expect(result.error, isNull);
    final String report = bridge.figureReportPath(output: typ);
    expect(p.basename(report), 'figure_report.json');
    expect(result.paths, contains(report));
    expect(File(p.join(dir.path, 'figure.segul-figure.json')).existsSync(),
        isFalse);

    const FigureLibrary library = FigureLibrary();
    expect(await library.isReport(report), isTrue);
    final FigureRecipe opened = await library.read(report);
    final FigureRecipe drawn = FigureRecipe.parse(recipe);
    expect(opened.layout.sameAs(drawn.layout), isTrue);
    expect(
      [for (final FigurePage page in opened.pages) page.toJson()],
      [for (final FigurePage page in drawn.pages) page.toJson()],
    );
    for (final MapEntry(:key, :value) in drawn.sources.entries) {
      expect(opened.sources[key]!.sameAs(value), isTrue, reason: key);
    }

    // Another figure takes the looks and keeps its own content.
    final ProviderContainer other = await compose();
    addTearDown(other.dispose);
    final FigureRecipe plain = other.read(figureComposerProvider).recipe;
    final FigureRecipe styled = await library.importStyles(plain, report);
    expect(styled.layout.isDark, isTrue);
    expect(styled.layout.margins, const FigureMargins.all(17));
    expect(styled.sources.keys, unorderedEquals(plain.sources.keys));
    expect(styled.panelCount, plain.panelCount);

    // A saved figure is no report, and a report needs a figure.
    final String saved = p.join(dir.path, 'saved.segul-figure.json');
    expect(await library.write(saved, opened), isNull);
    expect(await library.isReport(saved), isFalse);
    final File empty = File(p.join(dir.path, 'other_report.json'));
    await empty.writeAsString('{}');
    await expectLater(
      library.importStyles(plain, empty.path),
      throwsA(isA<Exception>()),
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

  test('PNG pixels match the resolution', () async {
    final ProviderContainer container = await compose();
    addTearDown(container.dispose);
    final FigureComposer composer =
        container.read(figureComposerProvider.notifier);
    composer.setLayout(container
        .read(figureComposerProvider)
        .currentLayout
        .withPageSize(FigurePageSize.a4));
    for (final FigureResolution resolution in FigureResolution.values) {
      final String png = p.join(dir.path, 'a4-${resolution.dpi}.png');
      final ({List<String> paths, String? error}) result =
          await exportComposedFigure(
        container.read(figureRecipeJsonProvider),
        png,
        bridge.FigureExportOptions(
          format: FigureFormat.png,
          isArchival: false,
          pngScale: resolution.scale,
        ),
      );
      expect(result.error, isNull);
      final Uint8List bytes = await File(result.paths.first).readAsBytes();
      final ByteData header = ByteData.sublistView(bytes, 16, 24);
      expect(header.getUint32(0), closeTo(210 / 25.4 * resolution.dpi, 1));
      expect(header.getUint32(4), closeTo(297 / 25.4 * resolution.dpi, 1));
    }
  });

  testWidgets('A figure report opens in the composer as a new figure',
      (tester) async {
    final ProviderContainer container =
        await tester.runAsync(compose) as ProviderContainer;
    addTearDown(container.dispose);
    final String typ = p.join(dir.path, 'Bats.typ');
    await tester.runAsync(
      () => exportComposedFigure(
        container.read(figureRecipeJsonProvider),
        typ,
        const bridge.FigureExportOptions(
          format: FigureFormat.typst,
          isArchival: false,
          pngScale: 1,
        ),
      ),
    );
    container.read(figureComposerProvider.notifier).newFigure();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => loadReport(
                  context,
                  ref,
                  bridge.figureReportPath(output: typ),
                ),
                child: const Text('Load'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Load'));
    for (int i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(FigureComposerPage).evaluate().isNotEmpty) break;
    }
    expect(find.byType(FigureComposerPage), findsOneWidget);
    final FigureComposerState state = container.read(figureComposerProvider);
    expect(state.recipe.panelCount, 3);
    expect(state.name, 'Bats');
    // Saving must not replace the report.
    expect(state.path, isNull);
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

  // Pumps until [test] holds, as the bridge answers in real time.
  Future<void> pumpUntil(WidgetTester tester, bool Function() test) async {
    for (int i = 0; i < 80 && !test(); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(test(), isTrue);
    await tester.pumpAndSettle();
  }

  testWidgets('Edits in the tree viewer reach the composer', (tester) async {
    final ProviderContainer container =
        await tester.runAsync(compose) as ProviderContainer;
    addTearDown(container.dispose);
    container.read(figureComposerProvider.notifier).showPage(0);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FigureComposerPage()),
      ),
    );
    FigureSource tree() => container
        .read(figureComposerProvider)
        .recipe
        .sources
        .values
        .firstWhere((s) => s.kind == 'tree');
    Map<String, dynamic> view() =>
        tree().treeSettings!['view'] as Map<String, dynamic>;
    Future<List<Uint8List>> pages() => bridge.renderFigurePreview(
          recipe: container.read(figureRecipeJsonProvider),
          scale: 1,
        );
    final Finder canvas = find.byType(TreeCanvas);
    TreeViewController controller() =>
        tester.widget<TreeCanvas>(canvas).controller;
    Future<void> edit() async {
      final BuildContext composer =
          tester.element(find.byType(FigureComposerPage));
      editFigurePanelInViewer(
        composer,
        // The element of a consumer widget is its ref.
        composer as WidgetRef,
        page: 0,
        index: 0,
        source: tree(),
      );
      await pumpUntil(tester, () => canvas.evaluate().isNotEmpty);
      // What the panel draws is read once the tree shows.
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> leave() async {
      await tester.binding.handlePopRoute();
      await pumpUntil(tester, () => canvas.evaluate().isEmpty);
    }

    final List<Uint8List> before = await pages();
    // Folding a clade.
    await edit();
    final int clade = controller().source.nodeInfo(1)!.isLeaf ? 2 : 1;
    controller().toggleFold(clade);
    await tester.pumpAndSettle();
    final int rows = controller().rowCount;
    await leave();
    expect(view()['folded'], hasLength(1));
    final List<Uint8List> folded = await pages();
    expect(folded.first, isNot(before.first));

    // It opens folded again, and looking changes nothing.
    final FigureSource unchanged = tree();
    await edit();
    expect(controller().source.nodeInfo(clade)!.isFolded, isTrue);
    expect(controller().rowCount, rows);
    await leave();
    expect(tree().sameAs(unchanged), isTrue);

    // Saving a renamed tip over the file.
    await edit();
    controller().toggleFold(controller().source.rowNode(0));
    final int tip = [
      for (int row = 0; row < controller().rowCount; row++)
        controller().source.rowNode(row)!,
    ].firstWhere((node) => controller().source.nodeInfo(node)!.isLeaf);
    controller().source.setTipName(tip, 'Renamed');
    expect(
      await controller().save(
        treePath,
        TreeSaveFormat.newick,
        allTrees: false,
        isOverwrite: true,
      ),
      isNull,
    );
    await leave();
    expect(await File(treePath).readAsString(), contains('Renamed'));
    expect(tree().sha256, isNot(unchanged.sha256));
    expect((await pages()).first, isNot(folded.first));

    // A clade on its own.
    await edit();
    final List<int> nodes = [
      for (int node = 1; node < 8; node++)
        if (controller().source.nodeInfo(node)?.isLeaf == false) node,
    ];
    controller().select(nodes.first);
    await tester.pumpAndSettle();
    final ({String? source, String? error}) alone =
        await controller().figureSource(
      settings: treeFigureSettings(
        const TreeViewStyle(),
        colormap: defaultHeatmapColormap,
      ),
      clade: controller().selectedClade,
    );
    expect(alone.error, isNull);
    final FigureSource cladeSource = FigureSource.parse(alone.source!);
    expect(cladeSource.clade, hasLength(2));
    expect(cladeSource.name, 'genes.nwk · 2 tips');
    await leave();
    final List<Uint8List> whole = await pages();
    container
        .read(figureComposerProvider.notifier)
        .replacePanelSource(0, 0, cladeSource);
    await tester.pumpAndSettle();
    final List<Uint8List> open = await pages();
    expect(open.first, isNot(whole.first));

    // Folded in the viewer, the clade is folded in its panel too.
    await edit();
    final TreeViewController viewer = controller();
    viewer.select([
      for (int node = 1; node < 8; node++)
        if (viewer.source.cladeTips(node).length == 2 &&
            viewer.source.cladeTips(node).toSet().containsAll(tree().clade!))
          node,
    ].single);
    viewer.toggleSelectionFold();
    await tester.pumpAndSettle();
    await leave();
    expect(view()['folded'], hasLength(1));
    expect(tree().clade, hasLength(2));
    expect((await pages()).first, isNot(open.first));

    // A file changed elsewhere is read again on Refresh.
    final String? old = tree().sha256;
    await File(treePath).writeAsString(
      (await File(treePath).readAsString()).replaceAll('0.1', '0.9'),
    );
    final Finder refresh = find.byTooltip('Refresh');
    if (refresh.evaluate().isEmpty) {
      // Phones keep it in the menu.
      await tester.tap(find.byType(PopupMenuButton<FigureComposerMenu>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refresh'));
    } else {
      await tester.tap(refresh);
    }
    await pumpUntil(tester, () => tree().sha256 != old);
    await pumpUntil(
      tester,
      () => find.text('Figure updated').evaluate().isNotEmpty,
    );
    await pages();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Edits of two compared trees reach the composer', (tester) async {
    final String rightPath = p.join(dir.path, 'species.nwk');
    await File(rightPath)
        .writeAsString('((A:0.1,C:0.2):0.3,(B:0.15,D:0.25):0.2,E:0.4);');
    final TreeCompareController trees = TreeCompareController(
      primary: TreeViewController((await loadTreeView(treePath, 0)).source),
      secondary: TreeViewController((await loadTreeView(rightPath, 0)).source),
      secondaryName: 'species.nwk',
    );
    await trees.refresh();
    final ({String? source, String? error}) made = await trees.figureSource(
      settings: treeFigureSettings(
        const TreeViewStyle(),
        colormap: defaultHeatmapColormap,
        title: 'Both',
      ),
      colors: trees.linkColors(plain: figureLineColor, moved: figureLineColor),
    );
    trees.dispose();
    expect(made.error, isNull);

    SharedPreferences.setMockInitialValues({});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final ProviderContainer container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    container
        .read(figureComposerProvider.notifier)
        .addSource(FigureSource.parse(made.source!));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FigureComposerPage()),
      ),
    );
    FigureSource panel() =>
        container.read(figureComposerProvider).recipe.sources.values.single;
    final Finder compare = find.byType(TreeComparePanel);
    Future<void> edit() async {
      final BuildContext composer =
          tester.element(find.byType(FigureComposerPage));
      editFigurePanelInViewer(
        composer,
        // The element of a consumer widget is its ref.
        composer as WidgetRef,
        page: 0,
        index: 0,
        source: panel(),
      );
      await pumpUntil(
        tester,
        () =>
            compare.evaluate().isNotEmpty &&
            tester.widget<TreeComparePanel>(compare).compare.data != null,
      );
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> leave() async {
      await tester.binding.handlePopRoute();
      await pumpUntil(tester, () => compare.evaluate().isEmpty);
    }

    List<dynamic> folded(Map<String, dynamic>? tree) =>
        (tree!['view'] as Map<String, dynamic>)['folded'] as List<dynamic>;
    final FigureSource before = panel();
    await edit();
    await leave();
    expect(panel().sameAs(before), isTrue);

    await edit();
    final TreeViewController right =
        tester.widget<TreeComparePanel>(compare).compare.secondary;
    final int clade = [
      for (int node = 1; node < 8; node++)
        if (right.source.nodeInfo(node)?.isLeaf == false) node,
    ].first;
    right.toggleFold(clade);
    await tester.pumpAndSettle();
    await leave();
    expect(folded(panel().rightTreeSettings), hasLength(1));
    expect(folded(panel().treeSettings), isEmpty);
    expect(panel().treeTitle, 'Both');
    // The fold is there when it opens again.
    await edit();
    expect(
      tester
          .widget<TreeComparePanel>(compare)
          .compare
          .secondary
          .source
          .nodeInfo(clade)!
          .isFolded,
      isTrue,
    );
    await leave();
    expect(tester.takeException(), isNull);
  });
}
