// Silhouettes on a native target: they are picked in the tree viewer, follow
// their clades when the tree is rerooted, and draw again from the recipe
// alone.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/phylopic/phylopic_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/phylopic.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as bridge;
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/src/rust/frb_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/phylopic_fake.dart';

const String _newick = '((Rattus_norvegicus:0.1,Mus_musculus:0.2)90:0.3,'
    '(Homo_sapiens:0.15,Pan_troglodytes:0.25)75:0.2,Gallus_gallus:0.4);';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late String treePath;

  setUpAll(() async => RustLibraryService.init());

  tearDownAll(RustLib.dispose);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('segui-phylopic-');
    treePath = p.join(dir.path, 'mammals.nwk');
    await File(treePath).writeAsString(_newick);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  // Pumps until [finder] shows, as the bridge answers in real time.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (int i = 0; i < 150 && finder.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets);
    await tester.pumpAndSettle();
  }

  testWidgets('Silhouettes go from the tree to a figure', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final TreeViewData data = await loadTreeView(treePath, 0);
    addTearDown(data.dispose);
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingProvider.overrideWithValue(preferences),
          phyloPicClientProvider.overrideWithValue(fakePhyloPic()),
        ],
        child: MaterialApp(
          theme: ThemeData.light(),
          home: Scaffold(
            body: TreeExplorer(
              fileName: p.basename(treePath),
              path: treePath,
              data: data,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
    final TreeViewController controller =
        tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;

    // Tips have no clade of their own, so they answer with their name.
    // Rerooting may add a node.
    Set<String> tipsOf(int node) {
      final TreeNodeInfo? info = controller.source.nodeInfo(node);
      if (info == null) return const {};
      return info.isLeaf
          ? {info.label!.replaceAll(' ', '_')}
          : controller.source.cladeTips(node).toSet();
    }

    int cladeOf(Set<String> tips) => [
          for (int node = 0; node < 10; node++)
            if (tipsOf(node) case final Set names
                when names.length == tips.length && names.containsAll(tips))
              node,
        ].first;

    // Adds the first silhouette found for the clade of [tips].
    Future<void> add(Set<String> tips, String side, {String? query}) async {
      controller.select(cladeOf(tips), reveal: false);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tree-mark-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tree-silhouette-item')));
      await tester.pumpAndSettle();
      if (query != null) {
        await tester.enterText(
          find.byKey(const ValueKey('phylopic-query')),
          query,
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
      }
      await waitFor(tester, find.byType(PhyloPicTile));
      await tester.tap(find.byType(PhyloPicTile).first);
      await tester.pumpAndSettle();
      //SHOT picker
      await tester.tap(find.byKey(const ValueKey('phylopic-use')));
      await waitFor(tester, find.text(side));
      await tester.tap(find.text(side));
      await tester.pumpAndSettle();
      //SHOT sheet
      await tester.tap(find.byKey(const ValueKey('tree-mark-apply')));
      await tester.pumpAndSettle();
    }

    // A tip starts the search with its species, then its genus.
    await add({'Rattus_norvegicus'}, 'Before names');
    await add(
      {'Homo_sapiens', 'Pan_troglodytes'},
      'After names',
      query: 'rattus', //QUERY
    );
    controller.clearSelection();
    await tester.pumpAndSettle();
    //SHOT tree
    List<(TreeSilhouetteSide, Set<String>)> marks() => [
          for (final TreeCladeMark mark in controller.cladeMarks)
            (mark.side, tipsOf(mark.node)),
        ];
    final List<(TreeSilhouetteSide, Set<String>)> added = [
      (TreeSilhouetteSide.before, {'Rattus_norvegicus'}),
      (TreeSilhouetteSide.after, {'Homo_sapiens', 'Pan_troglodytes'}),
    ];
    expect(marks(), unorderedEquals(added.map(_sameMark)));

    // Rerooting keeps them on their clades.
    controller.select(cladeOf({'Gallus_gallus'}), reveal: false);
    controller.root(TreeRootAction.branch);
    controller.clearSelection();
    await tester.pumpAndSettle();
    //SHOT rerooted
    expect(marks(), unorderedEquals(added.map(_sameMark)));

    // The figure draws the tree with a silhouette and credits on the page.
    final ({String? source, String? error}) source =
        await controller.figureSource(
      settings: treeFigureSettings(
        container.read(treeViewStyleProvider),
        colormap: 'viridis',
      ),
    );
    expect(source.error, isNull);
    final FigureComposer composer =
        container.read(figureComposerProvider.notifier);
    composer.addSource(FigureSource.parse(source.source!));
    FigureRecipe recipe() => container.read(figureComposerProvider).recipe;
    expect(recipe().hasSilhouettes, isTrue);
    final SilhouetteTools tools = container.read(silhouetteToolsProvider);
    final FigureSilhouette silhouette = controller.source.silhouettes.first;
    composer.addSilhouette(silhouette, tools.ratio(silhouette));
    final String credits = tools.figureCredits(recipe().encode())!;
    expect(credits, contains('PhyloPic'));
    composer.addCredits(credits);
    await tester.pumpAndSettle();

    Future<Uint8List> export(String name, String recipe) async {
      final String path = p.join(dir.path, name);
      final ({List<String> paths, String? error}) result =
          await exportComposedFigure(
        recipe,
        path,
        const bridge.FigureExportOptions(
          format: FigureFormat.png,
          isArchival: false,
          pngScale: 2,
        ),
      );
      expect(result.error, isNull);
      return File(result.paths.firstWhere((f) => p.extension(f) == '.png'))
          .readAsBytes();
    }

    // The saved recipe draws the same page on its own.
    final Uint8List first = await export('first.png', recipe().encode());
    //PAGE
    final String saved = await bridge.readFigureRecipe(
      path: bridge.figureRecipePath(output: p.join(dir.path, 'first.png')),
    );
    expect(FigureRecipe.parse(saved).hasSilhouettes, isTrue);
    expect(await export('second.png', saved), first);
    expect(tester.takeException(), isNull);
  });
}

// Sets in records compare by identity, so their tips are checked instead.
Matcher _sameMark((TreeSilhouetteSide, Set<String>) mark) => predicate(
      (Object? other) =>
          other is (TreeSilhouetteSide, Set<String>) &&
          other.$1 == mark.$1 &&
          other.$2.length == mark.$2.length &&
          other.$2.containsAll(mark.$2),
      '$mark',
    );
