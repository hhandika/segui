import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:segui/screens/figure_composer/page_canvas.dart';
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/page_units.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/figure_export.dart' show FigureResolution;
import 'package:segui/services/providers/figure_composer.dart';

FigureSource _source(String kind, String name) => FigureSource({
      'kind': kind,
      'path': 'data/$name',
      'name': name,
      'settings': {'name': name},
    });

FigureSource _chart() => FigureSource({
      'kind': 'chart',
      'path': '',
      'name': 'Sites',
      'settings': {
        'report': 'read-summary',
        'chart': 'sites',
        'data': {
          'title': 'Sites',
          'x_label': 'Type',
          'y_label': 'Count',
          'series': [
            {'name': 'A'},
            {'name': 'B'},
          ],
        },
      },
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

    test('a page keeps its own settings', () {
      const FigureLayout shared = FigureLayout(
        title: 'Figure',
        labelSuffix: '.',
        background: 0xFF000000,
      );
      const FigureRecipe recipe = FigureRecipe(layout: shared, pages: [
        FigurePage(),
        FigurePage(
            layout:
                FigureLayout(landscape: true, margins: FigureMargins.all(3))),
      ]);
      final FigureRecipe read = FigureRecipe.parse(recipe.encode());
      expect(read.pages.first.layout, isNull);
      final FigureLayout own = read.layoutOf(read.pages.last);
      expect(own.landscape, isTrue);
      expect(own.margins, const FigureMargins.all(3));
      expect(own.labelSuffix ?? '', isEmpty);
      expect(own.background, isNull);
      expect(own.title, 'Figure');
      expect(read.encode(), recipe.encode());
    });

    test('a page with only its own margin follows the rest', () {
      final FigureRecipe read = FigureRecipe.fromJson({
        'layout': const FigureLayout(background: 0xFF000000).toJson(),
        'pages': [
          {'columns': 1, 'rows': 1, 'margin_mm': 2, 'panels': <Object>[]},
        ],
      });
      final FigureLayout own = read.layoutOf(read.pages.single);
      expect(own.margins, const FigureMargins.all(2));
      expect(own.background, 0xFF000000);
    });

    test('margins are one number until the sides differ', () {
      const FigureLayout even = FigureLayout(margins: FigureMargins.all(8));
      expect(even.toJson()['margin_mm'], 8);
      final FigureLayout own =
          even.copyWith(margins: even.margins.copyWith(left: 20));
      expect(
        own.toJson()['margin_mm'],
        {'top': 8, 'right': 8, 'bottom': 8, 'left': 20},
      );
      expect(FigureLayout.fromJson(own.toJson()).margins, own.margins);
      expect(own.sameAs(even), isFalse);
      // A page can have sides of its own.
      final FigureRecipe recipe = FigureRecipe(
        layout: even,
        pages: [const FigurePage(), FigurePage(layout: own)],
      );
      final FigureRecipe read = FigureRecipe.parse(recipe.encode());
      expect(read.layoutOf(read.pages.last).margins.left, 20);
      expect(read.layoutOf(read.pages.first).margins, even.margins);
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

    test('saved dpi moves to the closest resolution', () {
      expect(FigureResolution.nearest(96), FigureResolution.draft);
      expect(FigureResolution.nearest(150), FigureResolution.screen);
      expect(FigureResolution.nearest(300), FigureResolution.print);
      expect(FigureResolution.nearest(1200), FigureResolution.high);
    });

    test('figures from reports take the name of the export', () {
      expect(
        figureReportName(path.join('out', 'Figure 1_report.json')),
        'Figure 1',
      );
      expect(figureReportName('report.json'), 'Figure');
    });

    test('page sizes convert between millimeters and pixels', () {
      const FigurePageUnits mm = FigurePageUnits();
      expect(mm.sizeLabel((210, 297)), '210 × 297 mm · 2480 × 3508 px');
      expect(mm.sizeLabel((215.9, 279.4)), '215.9 × 279.4 mm · 2550 × 3300 px');
      expect(mm.toMm(50), 50);
      const FigurePageUnits px = FigurePageUnits(unit: FigureSizeUnit.px);
      expect(px.toMm(1200), closeTo(101.6, 1e-9));
      expect(px.fromMm(px.toMm(1200)), 1200);
    });

    test('changing paper keeps the page as drawn', () {
      const FigureLayout a4Landscape = FigureLayout(
        pageSize: FigurePageSize.a4,
        landscape: true,
      );
      final FigureLayout custom =
          a4Landscape.withPageSize(FigurePageSize.custom);
      expect(custom.pageSizeMm, (297.0, 210.0));
      expect(custom.landscape, isFalse);
      final FigureLayout letter = custom.withPageSize(FigurePageSize.usLetter);
      expect(letter.landscape, isTrue);
      expect(letter.pageSizeMm, (279.4, 215.9));
      // Spacing and labels stay as they are.
      expect(letter.margins, a4Landscape.margins);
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

    test('page styles, hidden labels, and title places read and write', () {
      final FigureRecipe recipe = FigureRecipe.parse('''
{
  "schema": "segul-figure",
  "version": 1,
  "layout": {"panel_title": "label"},
  "pages": [
    {"columns": 1, "rows": 1, "margin_mm": 5,
     "background": {"r": 0, "g": 0, "b": 0},
     "panels": [{"source": "a", "hide_label": true}]},
    {"columns": 1, "rows": 1, "panels": []}
  ],
  "sources": {"a": {"kind": "tree", "path": "a.nwk", "settings": {}}}
}''');
      expect(recipe.layout.panelTitle, FigurePanelTitle.afterLabel);
      final FigurePage first = recipe.pages.first;
      final FigureLayout own = recipe.layoutOf(first);
      expect(own.margins, const FigureMargins.all(5));
      expect(own.background, 0xFF000000);
      expect(own.pageColor, const Color(0xFF000000));
      expect(first.panels.single.hideLabel, isTrue);
      expect(recipe.pages[1].layout, isNull);
      final Map<String, dynamic> out = recipe.toJson();
      expect((out['layout'] as Map)['panel_title'], 'label');
      final List pages = out['pages'] as List;
      expect((pages[0] as Map)['margin_mm'], 5);
      expect((pages[0] as Map)['background'], {'r': 0, 'g': 0, 'b': 0});
      expect((pages[1] as Map).containsKey('margin_mm'), isFalse);
      expect((pages[1] as Map).containsKey('background'), isFalse);
      final Map panel = ((pages[0] as Map)['panels'] as List).single as Map;
      expect(panel['hide_label'], isTrue);
      expect(FigureRecipe.parse(recipe.encode()).encode(), recipe.encode());
    });

    test('roman labels, suffixes, and own labels read and write', () {
      final FigureRecipe recipe = FigureRecipe.parse('''
{
  "schema": "segul-figure",
  "version": 1,
  "layout": {"panel_labels": "upper-roman", "label_suffix": ". "},
  "pages": [{"columns": 1, "rows": 1, "panels": [
    {"source": "a", "label": "A1"}, {"source": "a", "label": "  "}
  ]}],
  "sources": {"a": {"kind": "tree", "path": "a.nwk", "settings": {}}}
}''');
      expect(recipe.layout.panelLabels, FigurePanelLabels.upperRoman);
      expect(recipe.layout.labelSuffix, '. ');
      expect(recipe.pages.single.panels.first.label, 'A1');
      final Map<String, dynamic> out = recipe.toJson();
      final Map layout = out['layout'] as Map;
      expect(layout['panel_labels'], 'upper-roman');
      // A suffix keeps its spaces.
      expect(layout['label_suffix'], '. ');
      final List panels = ((out['pages'] as List).single as Map)['panels'];
      expect((panels[0] as Map)['label'], 'A1');
      expect((panels[1] as Map).containsKey('label'), isFalse);
      expect(
        recipe.layout.copyWith(labelSuffix: () => '').toJson()['label_suffix'],
        isNull,
      );
      expect(
        FigurePanelLabels.fromKey('lower-roman'),
        FigurePanelLabels.lowerRoman,
      );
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

    test('imported styles are one undo step', () {
      composer().addSource(_source('tree', 'a.nwk'));
      final FigureRecipe before = state().recipe;
      composer().applyStyles(
        before.copyWith(
          layout: before.layout
              .copyWith(isDark: true, margins: const FigureMargins.all(20)),
        ),
      );
      expect(state().currentLayout.isDark, isTrue);
      expect(state().currentPage.panels, hasLength(1));
      composer().undo();
      expect(state().recipe.encode(), before.encode());
    });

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

    test('redo brings back what undo took, until the next edit', () {
      composer().addSource(_source('tree', 'a.nwk'));
      composer().setGrid(columns: 3);
      composer().undo();
      expect(state().currentPage.columns, 1);
      expect(composer().canRedo, isTrue);
      composer().redo();
      expect(state().currentPage.columns, 3);
      composer().undo();
      composer().setGrid(rows: 4);
      expect(composer().canRedo, isFalse);
    });

    test('pages edited one at a time keep their own settings', () {
      composer().addPage();
      composer().setAppliesToAllPages(false);
      composer().setLayout(
        state().currentLayout.copyWith(
            margins: const FigureMargins.all(3), title: () => 'Figure'),
      );
      expect(state().currentLayout.margins, const FigureMargins.all(3));
      expect(state().recipe.layout.margins, const FigureMargins.all(12));
      // The title belongs to the figure.
      expect(state().recipe.layout.title, 'Figure');
      // Going back to the shared settings leaves none of its own.
      composer().setLayout(
          state().currentLayout.copyWith(margins: const FigureMargins.all(12)));
      expect(state().currentPage.layout, isNull);
    });

    test('the only page left gives the figure its settings', () {
      composer().addPage();
      composer().setAppliesToAllPages(false);
      composer().setLayout(
          state().currentLayout.copyWith(margins: const FigureMargins.all(3)));
      composer().removePage(0);
      expect(state().recipe.layout.margins, const FigureMargins.all(3));
      expect(state().recipe.isUniform, isTrue);
    });

    test('a panel moved to a new page keeps the grid of every page', () {
      composer().setGrid(columns: 3);
      composer().addSource(_source('tree', 'a.nwk'));
      composer().movePanelToPage(0, 1);
      expect(state().currentPage.columns, 3);
      expect(state().appliesToAllPages, isTrue);
    });

    test('a panel edited in its viewer points at the new source', () {
      composer().addSource(_source('tree', 'a.nwk'));
      final FigureSource edited = FigureSource({
        'kind': 'tree',
        'path': 'data/a.nwk',
        'name': 'a.nwk',
        'settings': {'folded': true},
      });
      composer().replacePanelSource(0, 0, edited);
      final String id = state().currentPage.panels.single.source;
      expect(state().recipe.sources[id]!.json['settings'], {'folded': true});
      // The old source is no longer used, so it goes.
      expect(state().recipe.sources, hasLength(1));
      expect(state().selected, 0);
    });

    test('only the panel still drawing the edited file updates', () {
      final FigureSource tree = _source('tree', 'a.nwk');
      composer().addSource(tree);
      final FigureEditTarget target =
          FigureEditTarget(page: 0, index: 0, path: tree.path);
      FigureSource edited(Object folded) => FigureSource({
            ...tree.json,
            'settings': {'folded': folded},
          });
      expect(composer().updateEditedPanel(target, tree),
          FigurePanelUpdate.unchanged);
      final int undoSteps = state().history.length;
      expect(composer().updateEditedPanel(target, edited(true)),
          FigurePanelUpdate.updated);
      expect(state().history.length, undoSteps + 1);
      // Adding the same edit again changes nothing.
      expect(composer().updateEditedPanel(target, edited(true)),
          FigurePanelUpdate.unchanged);
      expect(state().history.length, undoSteps + 1);
      expect(state().recipe.sources, hasLength(1));
      // Another file is not this edit.
      expect(
        composer().updateEditedPanel(target, _source('tree', 'b.nwk')),
        FigurePanelUpdate.notEditing,
      );
      // A panel that went away is never replaced.
      composer().removePanel(0);
      expect(composer().updateEditedPanel(target, edited(false)),
          FigurePanelUpdate.missing);
      expect(state().recipe.sources, isEmpty);
      // Nor is a panel now drawing another file.
      composer().addSource(_source('tree', 'b.nwk'));
      expect(composer().updateEditedPanel(target, edited(false)),
          FigurePanelUpdate.missing);
    });

    test('zoom steps up and down and fits', () {
      final FigureZoomNotifier zoom =
          container.read(figureZoomProvider.notifier);
      expect(container.read(figureZoomProvider).fit, FigureFit.window);
      zoom.zoomIn(0.8);
      expect(container.read(figureZoomProvider), const FigureZoom.scale(1));
      zoom.zoomOut(1);
      expect(container.read(figureZoomProvider).scale, 0.75);
      zoom.set(10);
      expect(container.read(figureZoomProvider).scale, figureZoomSteps.last);
      zoom.fit(FigureFit.width);
      expect(container.read(figureZoomProvider).fit, FigureFit.width);
      expect(figureZoomLabel(1.25), '125%');
    });

    test('new figures fit one panel without labels', () {
      final FigureRecipe recipe = state().recipe;
      expect(recipe.layout.pageSize, FigurePageSize.fit);
      expect(recipe.layout.panelLabels, FigurePanelLabels.none);
      expect(recipe.pages.single.columns, 1);
      expect(recipe.pages.single.rows, 1);
      final FigureRecipe read = FigureRecipe.parse(recipe.encode());
      expect(read.layout.pageSize, FigurePageSize.fit);
      // Recipes that leave these out keep the defaults of SEGUL.
      final FigureLayout older = FigureLayout.fromJson(const {});
      expect(older.pageSize, FigurePageSize.a4);
      expect(older.panelLabels, FigurePanelLabels.lowerParen);
    });

    test('fit pages take their measured size', () async {
      final List<String> measured = [];
      final ProviderContainer container = ProviderContainer(overrides: [
        figurePageSizerProvider.overrideWithValue((recipe) async {
          measured.add(recipe);
          return const [(278.04, 182.0)];
        }),
      ]);
      addTearDown(container.dispose);
      final FigureComposer composer =
          container.read(figureComposerProvider.notifier);
      FigureComposerState state() => container.read(figureComposerProvider);
      expect(state().pageSizeMm, (210.0, 297.0));
      composer.addSource(_source('chart', 'B'));
      final int undoSteps = state().history.length;
      final subscription = container.listen(figureFitProvider, (_, __) {});
      await container.read(figureFitProvider.future);
      expect(state().pageSizeMm, (278.04, 182.0));
      expect(state().history, hasLength(undoSteps));
      // Taking the size measures nothing again.
      await container.pump();
      expect(measured, hasLength(1));
      final FigureRecipe drawn =
          state().recipe.withFitSizes(state().fitSizesMm);
      expect(drawn.layoutOf(drawn.pages.first).pageSizeMm, (278.04, 182.0));
      // Other sizes start from the page as drawn.
      final FigureLayout layout = state().currentLayout;
      final (double, double) size = state().pageSizeMm;
      expect(
        layout.withPageSize(FigurePageSize.custom, drawnMm: size).pageSizeMm,
        (278.0, 182.0),
      );
      expect(
        layout.withPageSize(FigurePageSize.a4, drawnMm: size).isLandscape,
        isTrue,
      );
      subscription.close();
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

    test('overrides one panel of a shared source', () {
      final FigureSource chart = _chart();
      composer().addSource(chart);
      composer().addSource(chart);
      expect(state().recipe.sources, hasLength(1));
      composer().select(1);
      const FigurePanelOverrides moved = FigurePanelOverrides(
        title: '',
        legend: FigureLegendPosition.bottomLeft,
      );
      composer().setPanelOverrides(moved);
      final List<FigurePanel> panels = state().currentPage.panels;
      expect(panels[0].source, isNot(panels[1].source));
      FigureSource sourceOf(int i) =>
          state().recipe.sources[state().currentPage.panels[i].source]!;
      expect(sourceOf(0).overrides.isEmpty, isTrue);
      expect(sourceOf(1).overrides.legend, FigureLegendPosition.bottomLeft);
      // Its own source now changes in place.
      final String id = panels[1].source;
      composer().setPanelOverrides(moved.copyWith(yLabel: () => 'Reads'));
      expect(state().currentPage.panels[1].source, id);
      expect(sourceOf(1).overrides.yLabel, 'Reads');
      // Clearing every override draws the source as it came.
      composer().setPanelOverrides(const FigurePanelOverrides());
      expect(sourceOf(1).sameAs(chart), isTrue);
    });
  });

  group('Figure panel overrides', () {
    test('read the drawn text and legend of charts and trees', () {
      final FigureSource chart = _chart();
      expect(chart.drawnTitle, 'Sites');
      expect(chart.drawnXLabel, 'Type');
      expect(chart.drawnYLabel, 'Count');
      expect(chart.hasLegend, isTrue);
      final FigureSource tree = FigureSource({
        'kind': 'tree',
        'path': 'a.nwk',
        'settings': {
          'figure': {'title': 'Tree', 'axis_label': 'Years', 'legend': {}},
        },
      });
      expect(tree.drawnTitle, 'Tree');
      expect(tree.drawnXLabel, 'Years');
      expect(tree.hasLegend, isTrue);
      expect(_source('tree', 'b.nwk').hasLegend, isFalse);
    });

    test('write only what they change', () {
      const FigurePanelOverrides overrides = FigurePanelOverrides(
        xLabel: 'Kind',
        legend: FigureLegendPosition.hidden,
      );
      final FigureSource source = _chart().withOverrides(overrides);
      expect(
        source.json['settings']['overrides'],
        {'x_label': 'Kind', 'legend': 'hidden'},
      );
      expect(source.overrides.xLabel, 'Kind');
      expect(source.overrides.title, isNull);
      // Empty overrides leave a source without them as it is.
      final FigureSource plain = _chart();
      expect(
        identical(plain.withOverrides(const FigurePanelOverrides()), plain),
        isTrue,
      );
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
