import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';

FigureSource _source(String kind, String name) => FigureSource({
      'kind': kind,
      'path': 'data/$name',
      'name': name,
      'settings': {'name': name},
    });

void main() {
  group('FigureRecipe', () {
    test('reads and writes the SEGUL recipe format', () {
      const String json = '''
{
  "schema": "segul-figure",
  "version": 1,
  "generator": {"segul-plot": "0.25.0"},
  "layout": {
    "page": {"custom": {"width_mm": 170, "height_mm": 200}},
    "landscape": true,
    "margin_mm": 10,
    "column_gutter_mm": 3,
    "row_gutter_mm": 5,
    "title": "Figure 1",
    "panel_labels": "upper",
    "label_size_pt": 10,
    "caption_size_pt": 8,
    "theme": "dark",
    "font_family": "Inter"
  },
  "export": {"format": "pdf", "archival": false, "png_scale": 4.0},
  "pages": [
    {"columns": 2, "rows": 1, "panels": [
      {"source": "tree-1", "col_span": 2, "row_span": 1, "caption": "Tree"}
    ]}
  ],
  "sources": {"tree-1": {"kind": "tree", "path": "a.nwk", "settings": {}}}
}''';
      final FigureRecipe recipe = FigureRecipe.parse(json);
      expect(recipe.layout.pageSize, FigurePageSize.custom);
      // A custom page turned sideways is stored as drawn: 200 by 170 mm.
      expect(recipe.layout.customWidthMm, 200);
      expect(recipe.layout.customHeightMm, 170);
      expect(recipe.layout.landscape, isFalse);
      expect(recipe.layout.pageSizeMm, (200.0, 170.0));
      expect(recipe.layout.panelLabels, FigurePanelLabels.upper);
      expect(recipe.layout.isDark, isTrue);
      expect(recipe.pages.single.panels.single.colSpan, 2);
      expect(recipe.sources['tree-1']!.isTree, isTrue);

      final Map<String, dynamic> out =
          jsonDecode(recipe.encode()) as Map<String, dynamic>;
      expect(out['schema'], 'segul-figure');
      expect(out['generator'], {'segul-plot': '0.25.0'});
      expect(out['export'], isA<Map>());
      final Map layout = out['layout'] as Map;
      expect(layout['page'], {
        'custom': {'width_mm': 200.0, 'height_mm': 170.0},
      });
      expect(layout['landscape'], isFalse);
      // Fields SEGUI does not edit are kept.
      expect(layout['font_family'], 'Inter');
      expect(layout['panel_labels'], 'upper');
      expect(FigureRecipe.parse(recipe.encode()).encode(), recipe.encode());
    });

    test('page background reads, writes, and clears', () {
      const FigureLayout plain = FigureLayout();
      expect(plain.toJson()['background'], isNull);
      expect(plain.pageColor, const Color(0xFFFFFFFF));
      final FigureLayout cream = plain.copyWith(background: () => 0xFFF5EFE0);
      expect(cream.toJson()['background'], {'r': 0xF5, 'g': 0xEF, 'b': 0xE0});
      expect(cream.pageColor, const Color(0xFFF5EFE0));
      final FigureLayout again = FigureLayout.fromJson(cream.toJson());
      expect(again.background, 0xFFF5EFE0);
      // The background is not kept twice among unedited fields.
      expect(again.extra.containsKey('background'), isFalse);
      expect(again.copyWith(background: () => null).background, isNull);
      expect(
        const FigureLayout(isDark: true).pageColor,
        const Color(0xFF121212),
      );
    });

    test('custom pages keep their width and height when turned', () {
      const FigureLayout custom = FigureLayout(
        pageSize: FigurePageSize.custom,
        customWidthMm: 180,
        customHeightMm: 240,
      );
      expect(custom.isLandscape, isFalse);
      final FigureLayout turned = custom.withOrientation(true);
      expect(turned.pageSizeMm, (240.0, 180.0));
      expect(turned.customWidthMm, 240);
      expect(turned.landscape, isFalse);
      expect(turned.isLandscape, isTrue);
      // A wide custom size reads as landscape without the switch.
      final FigureLayout wide = custom.withCustomSize(widthMm: 300);
      expect(wide.isLandscape, isTrue);
      expect(wide.pageSizeMm, (300.0, 240.0));
      expect(
          custom.withCustomSize(heightMm: 5).customHeightMm, figureMinPageMm);
    });

    test('changing paper keeps the page as drawn', () {
      const FigureLayout a4Landscape = FigureLayout(landscape: true);
      final FigureLayout custom =
          a4Landscape.withPageSize(FigurePageSize.custom);
      expect(custom.pageSizeMm, (297.0, 210.0));
      expect(custom.landscape, isFalse);
      final FigureLayout letter = custom.withPageSize(FigurePageSize.usLetter);
      expect(letter.landscape, isTrue);
      expect(letter.pageSizeMm, (279.4, 215.9));
      // Spacing and labels stay as they are.
      expect(letter.marginMm, a4Landscape.marginMm);
      expect(letter.panelLabels, a4Landscape.panelLabels);
    });

    test('blank captions and titles are left out', () {
      const FigureRecipe recipe = FigureRecipe(
        layout: FigureLayout(title: '  '),
        pages: [
          FigurePage(panels: [
            FigurePanel(source: 'a', title: ' ', caption: ' '),
          ]),
        ],
      );
      final Map<String, dynamic> out = recipe.toJson();
      expect((out['layout'] as Map)['title'], isNull);
      final Map page = (out['pages'] as List).single as Map;
      final Map panel = (page['panels'] as List).single as Map;
      expect(panel['caption'], isNull);
      expect(panel.containsKey('title'), isFalse);
    });

    test('panel titles read and write', () {
      final FigurePanel panel = FigurePanel.fromJson(const {
        'source': 'a',
        'col_span': 1,
        'row_span': 1,
        'title': 'Species tree',
      });
      expect(panel.title, 'Species tree');
      expect(panel.toJson()['title'], 'Species tree');
      expect(panel.copyWith(title: () => null).title, isNull);
    });

    test('new source ids skip used ones', () {
      expect(newFigureSourceId('tree', const []), 'tree-1');
      expect(newFigureSourceId('tree', const ['tree-1', 'tree-2']), 'tree-3');
      expect(newFigureSourceId('', const []), 'source-1');
    });
  });

  group('FigureComposer', () {
    late ProviderContainer container;
    FigureComposer composer() =>
        container.read(figureComposerProvider.notifier);
    FigureComposerState state() => container.read(figureComposerProvider);

    setUp(() => container = ProviderContainer());
    tearDown(() => container.dispose());

    test('adds sources as panels and reuses the same source', () {
      final FigureSource tree = _source('tree', 'a.nwk');
      composer().addSource(tree, id: 'tree-7');
      composer().addSource(_source('chart', 'Quality'));
      composer().addSource(tree);
      expect(state().recipe.sources.keys, ['tree-7', 'chart-1']);
      expect(
        state().currentPage.panels.map((p) => p.source),
        ['tree-7', 'chart-1', 'tree-7'],
      );
      expect(state().selected, 2);
      expect(state().isDirty, isTrue);
    });

    test('edits panels, moves them, and undoes', () {
      composer().addSource(_source('tree', 'a.nwk'));
      composer().addSource(_source('chart', 'B'));
      composer().select(0);
      composer().updatePanel((p) => p.copyWith(colSpan: 2, caption: () => 'T'));
      expect(state().currentPage.panels.first.colSpan, 2);
      composer().movePanel(0, 1);
      expect(state().currentPage.panels.last.caption, 'T');
      expect(state().selected, 1);
      composer().undo();
      expect(state().currentPage.panels.first.caption, 'T');
      composer().undo();
      expect(state().currentPage.panels.first.caption, isNull);
    });

    test('moves panels between pages and prunes removed sources', () {
      composer().addSource(_source('tree', 'a.nwk'));
      composer().addSource(_source('chart', 'B'));
      composer().movePanelToPage(1, 1);
      expect(state().recipe.pages, hasLength(2));
      expect(state().page, 1);
      expect(state().currentPage.panels.single.source, 'chart-1');
      composer().removePage(1);
      expect(state().recipe.pages, hasLength(1));
      expect(state().recipe.sources.keys, ['tree-1']);
      composer().removePanel(0);
      expect(state().recipe.isEmpty, isTrue);
      expect(state().recipe.sources, isEmpty);
    });

    test('grid sizes stay in range', () {
      composer().setGrid(columns: 20, rows: 0);
      expect(state().currentPage.columns, 6);
      expect(state().currentPage.rows, 1);
    });

    test('opening and saving update the name and dirty mark', () {
      composer().open(
        const FigureRecipe(pages: []),
        path: path.join('figs', 'Fig 2.segul-figure.json'),
      );
      expect(state().name, 'Fig 2');
      expect(state().recipe.pages, hasLength(1));
      composer().addSource(_source('tree', 'a.nwk'));
      expect(state().isDirty, isTrue);
      composer().markSaved(path.join('figs', 'Fig 3.segul-figure.json'));
      expect(state().isDirty, isFalse);
      expect(state().name, 'Fig 3');
    });

    test('renaming names the figure before saving', () {
      expect(state().isNamed, isFalse);
      composer().rename('   ');
      expect(state().name, 'Figure');
      expect(state().isNamed, isFalse);
      composer().rename(' Fig 4 ');
      expect(state().name, 'Fig 4');
      expect(state().isNamed, isTrue);
      expect(state().isDirty, isTrue);
      expect(state().path, isNull);
    });
  });

  group('Figure library names', () {
    test('names come from recipe files', () {
      expect(
          figureRecipeName(path.join('a', 'Plot.segul-figure.json')), 'Plot');
      expect(isFigureRecipePath('x.SEGUL-FIGURE.JSON'), isTrue);
      expect(isFigureRecipePath('x.json'), isFalse);
    });

    test('unsafe names are cleaned', () {
      expect(safeFigureName('a/b:c'), 'a-b-c');
      expect(safeFigureName('..hidden'), 'hidden');
      expect(safeFigureName('  '), 'Figure');
    });
  });

  testWidgets('Add to composer passes the titles and closes the sheet',
      (tester) async {
    String? added;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showFigureSheet(
              context,
              name: 'tree',
              isDark: false,
              initialTitle: 'Genes',
              onAddToFigure: (title, _) => added = title,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('figure-add')));
    await tester.pumpAndSettle();
    expect(added, 'Genes');
    expect(find.byType(FigureSheet), findsNothing);
  });
}
