import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

final String _path = p.join('data', 'genes.nwk');

/// Records the tips and folded clades shown, so folding changes the source.
class _Source extends MemoryTreeSource {
  _Source()
      : super(const [
          MemoryTreeNode(parent: null),
          MemoryTreeNode(parent: 0, label: 'A', length: 1),
          MemoryTreeNode(parent: 0, length: 1),
          MemoryTreeNode(parent: 2, label: 'B', length: 1),
          MemoryTreeNode(parent: 2, label: 'C', length: 1),
        ]);

  String sha256 = 'one';

  @override
  Future<String> figureSource({
    required TreeFigureRows rows,
    required TreeFigureSettings settings,
    List<String>? clade,
  }) async =>
      jsonEncode({
        'kind': 'tree',
        'path': _path,
        'sha256': sha256,
        'settings': {
          'tree_index': 0,
          'rows': {for (int i = 0; i < rowCount; i++) rowNode(i)}.length,
          'figure': {'title': settings.title},
          if (clade != null) 'clade': clade,
        },
      });
}

FigureSource _panel({List<String>? clade}) => FigureSource({
      'kind': 'tree',
      'path': _path,
      'sha256': 'one',
      'settings': {
        'tree_index': 0,
        'rows': 99,
        'figure': {'title': 'Mine'},
        if (clade != null) 'clade': clade,
      },
    });

void main() {
  late ProviderContainer container;
  late _Source source;

  // What the first panel draws.
  FigureSource drawn() {
    final FigureRecipe recipe = container.read(figureComposerProvider).recipe;
    return recipe.sources[recipe.pages.first.panels.first.source]!;
  }

  TreeViewController tree(WidgetTester tester) =>
      tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;

  // Opens the tree viewer over a first page, for [panel] when given.
  Future<void> pump(
    WidgetTester tester, {
    FigureSource? panel,
    Size size = const Size(1800, 1200),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);
    source = _Source();
    FigureEditTarget? target;
    if (panel != null) {
      container.read(figureComposerProvider.notifier).addSource(panel);
      target = FigureEditTarget(
        page: 0,
        index: 0,
        path: panel.path,
        source: panel,
      );
      container.read(figureEditTargetProvider.notifier).set(target);
    }
    final GlobalKey<NavigatorState> navigator = GlobalKey();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        navigatorKey: navigator,
        home: const Scaffold(body: Text('First page')),
      ),
    ));
    final TreeViewData data = TreeViewData(source);
    navigator.currentState!.push(MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: AppBar(),
        body: TreeExplorer(
          fileName: 'genes.nwk',
          path: _path,
          data: data,
          editTarget: target,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('Leaving after an edit updates the panel', (tester) async {
    await pump(tester, panel: _panel());
    // It opens as the panel draws it.
    expect(jsonDecode(source.restored!), _panel().treeSettings);
    tree(tester).toggleFold(2);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('First page'), findsOneWidget);
    expect(drawn().treeSettings!['rows'], 2);
    expect(drawn().treeTitle, 'Mine');
    expect(find.text('Panel updated'), findsOneWidget);
    expect(container.read(figureComposerProvider.notifier).canUndo, isTrue);
  });

  testWidgets('Leaving without an edit keeps the panel', (tester) async {
    await pump(tester, panel: _panel());
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('First page'), findsOneWidget);
    expect(drawn().treeSettings!['rows'], 99);
    expect(find.text('Panel updated'), findsNothing);
  });

  testWidgets('Saving over the file updates the panel', (tester) async {
    await pump(tester, panel: _panel());
    source.sha256 = 'two';
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(drawn().sha256, 'two');
  });

  testWidgets('Update panel updates at once and keeps the clade',
      (tester) async {
    await pump(tester, panel: _panel(clade: ['B', 'C']));
    expect(find.byTooltip('Add to composer'), findsNothing);
    await tester.tap(find.byTooltip('Update panel'));
    await tester.pumpAndSettle();
    expect(drawn().treeSettings!['rows'], 3);
    expect(drawn().clade, ['B', 'C']);
    expect(container.read(figureTrayProvider), isEmpty);
    await tester.tap(find.text('Back to composer'));
    await tester.pumpAndSettle();
    expect(find.text('First page'), findsOneWidget);
  });

  testWidgets('Quick add puts the tree in the tray and on the page once',
      (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Add to composer'));
    await tester.pumpAndSettle();
    expect(container.read(figureTrayProvider), hasLength(1));
    expect(find.text('Added to page 1'), findsOneWidget);
    List<FigurePanel> panels() =>
        container.read(figureComposerProvider).currentPage.panels;
    expect(panels(), hasLength(1));
    await tester.tap(find.byTooltip('Add to composer'));
    await tester.pumpAndSettle();
    expect(find.text('Already on page 1'), findsOneWidget);
    expect(panels(), hasLength(1));
    expect(container.read(figureTrayProvider), hasLength(1));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('First page'), findsOneWidget);
  });

  testWidgets('The selected clade is added as a new tree', (tester) async {
    await pump(tester, panel: _panel());
    final Finder add = find.byKey(const ValueKey('tree-add-clade'));
    VoidCallback? press() => tester.widget<IconButton>(add).onPressed;
    expect(add, findsNothing);
    tree(tester).select(1);
    await tester.pump();
    expect(press(), isNull, reason: 'a tip is no clade');
    tree(tester).select(2);
    await tester.pump();
    await tester.tap(add);
    await tester.pumpAndSettle();
    final FigureSource added = container.read(figureTrayProvider).values.single;
    expect(added.clade, ['B', 'C']);
    expect(
      container.read(figureComposerProvider).currentPage.panels,
      hasLength(2),
    );
    // The edited panel stays.
    expect(drawn().treeSettings!['rows'], 99);

    // The note gives way to the next one, and leads back to the composer.
    tree(tester).toggleFold(2);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('First page'), findsOneWidget);
    expect(find.text('Added to page 1'), findsNothing);
    expect(find.text('Panel updated'), findsOneWidget);
    expect(drawn().treeSettings!['rows'], 2);
  });

  testWidgets('Phones add from the save menu and the selection sheet',
      (tester) async {
    await pump(tester, size: const Size(400, 900));
    await tester.tap(find.byTooltip('Save or export'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to composer'));
    await tester.pumpAndSettle();
    expect(container.read(figureTrayProvider), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  group('Refresh', () {
    late Map<String, String?> files;

    Future<FigureRefresh> refresh(List<FigureSource> sources) {
      container = ProviderContainer(overrides: [
        figureFileHashProvider.overrideWithValue((path) async =>
            files[p.basename(path)] ?? (throw StateError('missing'))),
      ]);
      addTearDown(container.dispose);
      final FigureComposer composer =
          container.read(figureComposerProvider.notifier);
      sources.forEach(composer.addSource);
      return composer.refreshSources();
    }

    FigureSource file(String kind, String name) => FigureSource({
          'kind': kind,
          'path': p.join('data', name),
          'sha256': 'one',
          'settings': {
            'view': {
              'tip_order': ['B', 'A'],
              'folded': ['x'],
            },
          },
        });

    test('reads changed trees again as one undo step', () async {
      files = {'a.nwk': 'two', 'b.nwk': 'two', 'c.tsv': 'two'};
      final FigureRefresh found = await refresh([
        file('tree', 'a.nwk'),
        file('tree', 'b.nwk'),
        file('chart', 'c.tsv'),
      ]);
      expect(found, (updated: 2, charts: 1, missing: 0));
      final FigureComposerState state = container.read(figureComposerProvider);
      expect(
        state.recipe.sources.values.map((s) => s.sha256),
        unorderedEquals(['two', 'two', 'one']),
      );
      final Map<String, dynamic> view = state.recipe.sources.values
          .firstWhere((s) => s.kind == 'tree')
          .treeSettings!['view'] as Map<String, dynamic>;
      // The order of the file shows; folds stay.
      expect(view['tip_order'], isEmpty);
      expect(view['folded'], ['x']);
      container.read(figureComposerProvider.notifier).undo();
      expect(
        container
            .read(figureComposerProvider)
            .recipe
            .sources
            .values
            .map((s) => s.sha256)
            .toSet(),
        {'one'},
      );
    });

    test('counts missing files and leaves the rest', () async {
      files = {'a.nwk': 'ONE'};
      final FigureRefresh found =
          await refresh([file('tree', 'a.nwk'), file('image', 'gone.png')]);
      expect(found, (updated: 0, charts: 0, missing: 1));
      expect(figureRefreshMessage(found), 'A file was not found');
      expect(
        figureRefreshMessage((updated: 0, charts: 0, missing: 0)),
        'Figure is up to date',
      );
    });
  });
}
