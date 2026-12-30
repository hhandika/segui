import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/composer_page.dart';
import 'package:segui/screens/figure_composer/inspector.dart';
import 'package:segui/screens/figure_composer/item_overlay.dart';
import 'package:segui/screens/figure_composer/page_canvas.dart';
import 'package:segui/services/figures/item_geometry.dart';
import 'package:segui/services/figures/items.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/phylopic.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phylopic_fake.dart';

FigureSource _source(String kind, String name) => FigureSource({
      'kind': kind,
      'path': 'data/$name',
      'name': name,
      'settings': <String, dynamic>{},
    });

const Size _page = Size(210, 297);

void main() {
  group('Item JSON', () {
    test('matches the SEGUL fields and reads back', () {
      const List<FigureItem> items = [
        FigureTextItem(
          box: Rect.fromLTWH(1, 2, 30, 10),
          text: 'A "note"\n#2',
          bold: true,
          align: FigureTextAlign.center,
          color: 0xFF102030,
        ),
        FigureLineItem(
          start: Offset(1, 2),
          end: Offset(3, 4),
          stroke: FigureStroke(widthPt: 2, dash: FigureDash.dotted),
          endArrow: true,
        ),
        FigureShapeItem(
          box: Rect.fromLTWH(5, 5, 20, 20),
          fill: 0xFFFFFFFF,
          fillOpacity: 0.5,
        ),
        FigureImageItem(
          box: Rect.fromLTWH(5, 5, 20, 10),
          source: 'image-1',
          border: FigureStroke(),
          alt: 'A frog',
        ),
        FigureSilhouetteItem(
          box: Rect.fromLTWH(5, 5, 20, 10),
          silhouette: ratSilhouette,
          color: 0xFF102030,
          opacity: 0.5,
          flip: true,
        ),
      ];
      const FigureRecipe recipe = FigureRecipe(pages: [
        FigurePage(items: items),
      ]);
      final Map page =
          ((jsonDecode(recipe.encode()) as Map)['pages'] as List).first as Map;
      final List json = page['items'] as List;
      expect(json.map((i) => (i as Map)['kind']),
          ['text', 'line', 'shape', 'image', 'silhouette']);
      expect(((json[4] as Map)['silhouette'] as Map)['source_id'], 'rat-1');
      expect((json[0] as Map)['color'], '#102030');
      expect((json[0] as Map)['align'], 'center');
      expect((json[1] as Map)['stroke'], {'width_pt': 2.0, 'dash': 'dotted'});
      expect((json[1] as Map)['end_arrow'], isTrue);
      expect((json[3] as Map)['source'], 'image-1');
      expect(FigureRecipe.parse(recipe.encode()).encode(), recipe.encode());
    });

    test('silhouettes are found on pages and in both trees', () {
      FigureRecipe recipe(Map<String, dynamic> settings, String kind) =>
          FigureRecipe(sources: {
            'a': FigureSource({'kind': kind, 'settings': settings}),
          });
      const Map<String, dynamic> marked = {
        'marks': [
          {'kind': 'box'},
          {'kind': 'silhouette'},
        ],
      };
      expect(recipe(const {}, 'tree').hasSilhouettes, isFalse);
      expect(recipe(marked, 'tree').hasSilhouettes, isTrue);
      expect(
        recipe(const {'left': {}, 'right': marked}, 'tanglegram')
            .hasSilhouettes,
        isTrue,
      );
      const FigureRecipe page = FigureRecipe(pages: [
        FigurePage(items: [
          FigureSilhouetteItem(box: Rect.zero, silhouette: ratSilhouette),
        ]),
      ]);
      expect(page.hasSilhouettes, isTrue);
    });

    test('silhouettes always resize in proportion', () {
      const FigureSilhouetteItem item = FigureSilhouetteItem(
        box: Rect.fromLTWH(10, 10, 20, 10),
        silhouette: ratSilhouette,
      );
      expect(
        FigureItemHandle.of(item).every((handle) => handle.isCorner),
        isTrue,
      );
      final FigureItem resized = resizeFigureItem(
        item,
        FigureItemHandle.bottomRight,
        const Offset(50, 15),
        page: _page,
      );
      expect(resized.bounds, const Rect.fromLTWH(10, 10, 40, 20));
    });

    test('pages and panels without them write nothing new', () {
      const FigureRecipe recipe = FigureRecipe(pages: [
        FigurePage(panels: [FigurePanel(source: 'tree-1')]),
      ]);
      expect(recipe.encode(), isNot(contains('"items"')));
      expect(recipe.encode(), isNot(contains('"border"')));
    });

    test('panel borders read and write', () {
      const FigurePanelBorder border = FigurePanelBorder(
        stroke: FigureStroke(widthPt: 2, color: 0xFFFF0000),
        radiusPt: 3,
      );
      final FigurePanel read = FigurePanel.fromJson(
        jsonDecode(jsonEncode(
          const FigurePanel(source: 'tree-1', border: border).toJson(),
        )) as Map<String, dynamic>,
      );
      expect(read.border, border);
    });
  });

  group('Item geometry', () {
    const FigureShapeItem square =
        FigureShapeItem(box: Rect.fromLTWH(50, 50, 40, 40));

    test('an unfilled square is hit near its border only', () {
      expect(hitsFigureItem(square, const Offset(70, 70), 2), isFalse);
      expect(hitsFigureItem(square, const Offset(51, 70), 2), isTrue);
      expect(
        hitsFigureItem(
          square.copyWith(fill: () => 0xFFFFFFFF),
          const Offset(70, 70),
          2,
        ),
        isTrue,
      );
    });

    test('shapes are hit on their outline, not their box', () {
      FigureShapeItem filled(FigureShape shape) =>
          square.copyWith(shape: shape, fill: () => 0xFFFFFFFF);
      const Offset corner = Offset(52, 52);
      expect(hitsFigureItem(filled(FigureShape.rect), corner, 1), isTrue);
      for (final FigureShape shape in [
        FigureShape.ellipse,
        FigureShape.triangle,
        FigureShape.diamond,
        FigureShape.arrow,
      ]) {
        expect(hitsFigureItem(filled(shape), corner, 1), isFalse);
        expect(hitsFigureItem(filled(shape), square.box.center, 1), isTrue);
      }
    });

    test('arrows and callouts reach the side they point to', () {
      for (final FigureShape shape in [
        FigureShape.arrow,
        FigureShape.callout,
      ]) {
        for (final FigureDirection direction in FigureDirection.values) {
          final Offset tip =
              figureShapeOutline(shape, direction, square.box)[3];
          expect(
            switch (direction) {
              FigureDirection.right => tip.dx == square.box.right,
              FigureDirection.left => tip.dx == square.box.left,
              FigureDirection.up => tip.dy == square.box.top,
              FigureDirection.down => tip.dy == square.box.bottom,
            },
            isTrue,
          );
        }
      }
    });

    test('squares saved before other shapes still read', () {
      final FigureItem? item = FigureItem.fromJson({
        'kind': 'rect',
        'width_mm': 20,
        'radius_pt': 3,
      });
      expect(item, isA<FigureShapeItem>());
      expect((item! as FigureShapeItem).shape, FigureShape.rect);
      expect((item as FigureShapeItem).radiusPt, 3);
    });

    test('a line is hit near its stroke', () {
      const FigureLineItem line =
          FigureLineItem(start: Offset(10, 10), end: Offset(50, 50));
      expect(hitsFigureItem(line, const Offset(30, 31), 2), isTrue);
      expect(hitsFigureItem(line, const Offset(40, 20), 2), isFalse);
    });

    test('resizing stays on the page and above the least size', () {
      Rect resize(Offset to) => resizeFigureItem(
            square,
            FigureItemHandle.bottomRight,
            to,
            page: _page,
          ).bounds;
      expect(resize(const Offset(500, 500)),
          const Rect.fromLTRB(50, 50, 210, 297));
      expect(resize(Offset.zero).size, const Size(2, 2));
    });

    test('proportional images and snapped squares keep their shape', () {
      const FigureImageItem image = FigureImageItem(
        box: Rect.fromLTWH(50, 50, 40, 20),
        source: 'image-1',
      );
      final Rect resized = resizeFigureItem(
        image,
        FigureItemHandle.topLeft,
        const Offset(-100, 40),
        page: _page,
      ).bounds;
      expect(resized.bottomRight, image.box.bottomRight);
      expect(resized.width / resized.height, closeTo(2, 1e-9));
      expect(resized.left, greaterThanOrEqualTo(0));
      final Rect snapped = resizeFigureItem(
        square,
        FigureItemHandle.right,
        const Offset(120, 50),
        page: _page,
        isSnapped: true,
      ).bounds;
      expect(snapped.width, snapped.height);
    });

    test('snapped lines turn in steps of 45°', () {
      const FigureLineItem line =
          FigureLineItem(start: Offset(10, 10), end: Offset(50, 10));
      final FigureLineItem snapped = resizeFigureItem(
        line,
        FigureItemHandle.lineEnd,
        const Offset(50, 15),
        page: _page,
        isSnapped: true,
      ) as FigureLineItem;
      expect(snapped.end.dy, closeTo(10, 1e-9));
    });
  });

  group('Composer items', () {
    late ProviderContainer container;
    late FigureComposer composer;

    setUp(() {
      container = ProviderContainer();
      composer = container.read(figureComposerProvider.notifier);
    });

    tearDown(() => container.dispose());

    FigureComposerState state() => container.read(figureComposerProvider);
    List<FigureItem> items() => state().currentPage.items;

    test('a new item is centered, selected, and one undo step', () {
      composer.addSource(_source('tree', 'a.nwk'));
      composer.select(0);
      composer.addShape(FigureShape.rect);
      expect(items().single.bounds.center, _page.center(Offset.zero));
      expect(state().selectedItem, 0);
      expect(state().selected, isNull);
      composer.select(0);
      expect(state().selectedItem, isNull);
      composer.undo();
      expect(items(), isEmpty);
      composer.redo();
      expect(items(), hasLength(1));
    });

    test('images fit half the page and leave with their source', () {
      composer.addImage(_source('image', 'a.png'), const Size(4000, 2000));
      final Rect box = items().single.bounds;
      expect(box.width, closeTo(105, 1e-9));
      expect(box.height, closeTo(52.5, 1e-9));
      expect(state().recipe.sources, hasLength(1));
      composer.duplicateItem(0);
      composer.removeItem(0);
      expect(state().recipe.sources, hasLength(1));
      composer.removeItem(0);
      expect(state().recipe.sources, isEmpty);
      expect(state().recipe.isEmpty, isTrue);
    });

    test('replacing an image keeps its width', () {
      composer.addImage(_source('image', 'a.png'), const Size(4000, 2000));
      composer.replaceImage(_source('image', 'b.png'), const Size(1000, 1000));
      expect(items().single.bounds.size, const Size(105, 105));
      expect(state().recipe.sources.values.single.name, 'b.png');
    });

    test('items change order and nudges held down undo at once', () {
      composer
        ..addText()
        ..addLine()
        ..restackItem(0, toFront: true);
      expect(items().last, isA<FigureTextItem>());
      expect(state().selectedItem, 1);
      final Rect before = items().last.bounds;
      composer
        ..nudgeItem(const Offset(1, 0))
        ..nudgeItem(const Offset(1, 0), isRepeat: true);
      expect(items().last.bounds.left, before.left + 2);
      composer.undo();
      expect(items().last.bounds, before);
    });

    test('a smaller page pulls items back', () {
      composer
        ..addShape(FigureShape.rect)
        ..updateItem(
          0,
          const FigureShapeItem(box: Rect.fromLTWH(170, 250, 30, 30)),
        )
        ..setLayout(
          state().currentLayout.withPageSize(FigurePageSize.custom),
        )
        ..setLayout(
          state().currentLayout.withCustomSize(widthMm: 100, heightMm: 100),
        );
      expect(items().single.bounds, const Rect.fromLTWH(70, 70, 30, 30));
    });
  });

  group('Panel borders', () {
    late ProviderContainer container;
    late FigureComposer composer;
    const FigurePanelBorder border = FigurePanelBorder(radiusPt: 4);

    setUp(() {
      container = ProviderContainer();
      composer = container.read(figureComposerProvider.notifier)
        ..addSource(_source('tree', 'a.nwk'))
        ..addSource(_source('tree', 'b.nwk'))
        ..addPage()
        ..addSource(_source('tree', 'c.nwk'))
        ..showPage(0)
        ..select(0);
    });

    tearDown(() => container.dispose());

    FigureComposerState state() => container.read(figureComposerProvider);
    List<FigurePanelBorder?> borders() => [
          for (final FigurePage page in state().recipe.pages)
            for (final FigurePanel panel in page.panels) panel.border,
        ];

    test('changes stay on one panel until applied to all', () {
      composer.setPanelBorder(border);
      expect(borders(), [border, null, null]);
      composer.setAppliesBorderToAll(true);
      expect(borders(), everyElement(border));
      composer.undo();
      expect(borders(), [border, null, null]);
      expect(state().appliesBorderToAll, isFalse);
    });

    test('later changes and new panels follow, until turned off', () {
      composer
        ..setAppliesBorderToAll(true)
        ..setPanelBorder(border)
        ..addSource(_source('tree', 'd.nwk'));
      expect(borders(), hasLength(4));
      expect(borders(), everyElement(border));
      composer
        ..setAppliesBorderToAll(false)
        ..select(0)
        ..setPanelBorder(null);
      expect(borders(), [null, border, border, border]);
    });

    test('a figure with one shared border opens with it applied to all', () {
      expect(state().appliesBorderToAll, isFalse);
      composer
        ..setAppliesBorderToAll(true)
        ..setPanelBorder(border)
        ..open(FigureRecipe.parse(state().recipe.encode()));
      expect(state().appliesBorderToAll, isTrue);
    });
  });

  group('Edit in viewer', () {
    FigureSource trees(String left, String right) => FigureSource({
          'kind': 'tanglegram',
          'path': left,
          'name': 'Trees',
          'settings': {'right_path': right},
        });

    test('compared trees update their panel on either side', () {
      final String left = p.join(p.separator, 'd', 'a.nwk');
      final String right = p.join(p.separator, 'd', 'b.nwk');
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final FigureComposer composer = container
          .read(figureComposerProvider.notifier)
        ..addSource(trees(left, right));
      final FigureSource source =
          container.read(figureComposerProvider).recipe.sources.values.single;
      expect(source.comparison?.rightPath, right);
      final FigureEditTarget target = FigureEditTarget(
        page: 0,
        index: 0,
        path: source.path,
        comparison: source.comparison,
      );
      expect(
        composer.updateEditedPanel(target, trees(right, left)),
        FigurePanelUpdate.updated,
      );
      // One tree alone never takes the place of two.
      expect(
        composer.updateEditedPanel(
          target,
          FigureSource({
            'kind': 'tree',
            'path': left,
            'settings': const <String, dynamic>{},
          }),
        ),
        FigurePanelUpdate.notEditing,
      );
    });
  });

  group('Composer page', () {
    late ProviderContainer container;
    late FigureComposer composer;

    Future<void> pump(
      WidgetTester tester, {
      Size size = const Size(1400, 1200),
      Widget home = const FigureComposerPage(),
    }) async {
      SharedPreferences.setMockInitialValues({});
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      container = ProviderContainer(overrides: [
        settingProvider.overrideWithValue(preferences),
        phyloPicClientProvider.overrideWithValue(fakePhyloPic()),
        silhouetteToolsProvider.overrideWithValue(const FakeSilhouetteTools()),
        savedFiguresProvider.overrideWith((ref) async => const []),
        figureSourceStatusProvider
            .overrideWith((ref) async => <String, FigureSourceStatus>{}),
        figurePreviewProvider.overrideWith((ref) async => <Uint8List>[]),
        figurePageBoxesProvider.overrideWith((ref) => (
              pages: const [
                FigurePageBoxes(
                  widthPt: 595.28,
                  heightPt: 841.89,
                  panels: [
                    FigurePanelBox(
                      index: 0,
                      number: 0,
                      column: 0,
                      row: 0,
                      colSpan: 1,
                      rowSpan: 1,
                      xPt: 28,
                      yPt: 28,
                      widthPt: 540,
                      heightPt: 780,
                      titleHeightPt: 0,
                    ),
                  ],
                ),
              ],
              error: null,
            )),
      ]);
      addTearDown(container.dispose);
      composer = container.read(figureComposerProvider.notifier);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: SeguiTheme.lightTheme(), home: home),
      ));
      await tester.pumpAndSettle();
    }

    FigureComposerState state() => container.read(figureComposerProvider);
    FigureItem item() => state().currentPage.items.first;

    // Where a point of the page, in millimeters, is on screen.
    Offset at(WidgetTester tester, Offset mm) {
      final Rect page = tester.getRect(find.byType(FigurePageSurface));
      return page.topLeft + mm * (page.width / 210.0);
    }

    testWidgets('the app bar has the colorblind view before the guide',
        (tester) async {
      await pump(tester);
      final Finder button = find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const ValueKey('color-vision-button')),
      );
      expect(button, findsOneWidget);
      expect(
        tester.getTopLeft(button).dx,
        lessThan(tester.getTopLeft(find.byTooltip('Guide')).dx),
      );
    });

    testWidgets(
        'Settings shows and hides the side panel, and selecting '
        'brings it back', (tester) async {
      await pump(tester);
      final Finder toggle =
          find.byKey(const ValueKey('figure-settings-toggle'));
      expect(find.byType(FigureInspectorPanel), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.byType(FigureInspectorPanel), findsNothing);
      await tester.tap(find.byKey(const ValueKey('figure-add-text')));
      await tester.pumpAndSettle();
      expect(find.byType(FigureInspectorPanel), findsOneWidget);
      expect(find.text('Size (pt)'), findsOneWidget);
    });

    testWidgets('an item drags, resizes, and leaves panels in reach',
        (tester) async {
      await pump(tester);
      composer.addSource(_source('tree', 'a.nwk'));
      composer.addShape(FigureShape.rect);
      await tester.pumpAndSettle();
      final Rect start = item().bounds;
      // The border moves the square in one undo step.
      final int steps = state().history.length;
      await tester.dragFrom(
        at(tester, Offset(start.left + 10, start.top)),
        at(tester, const Offset(20, 30)) - at(tester, Offset.zero),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(item().bounds.left, closeTo(start.left + 20, 0.5));
      expect(item().bounds.top, closeTo(start.top + 30, 0.5));
      expect(item().bounds.size, start.size);
      expect(state().history.length, steps + 1);
      // A corner resizes it.
      final Rect moved = item().bounds;
      await tester.dragFrom(
        at(tester, moved.bottomRight),
        at(tester, const Offset(15, 5)) - at(tester, Offset.zero),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(item().bounds.topLeft, moved.topLeft);
      expect(item().bounds.width, closeTo(45, 0.5));
      expect(item().bounds.height, closeTo(35, 0.5));
      // Its clear inside selects the panel below.
      await tester.tapAt(at(tester, item().bounds.center));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(state().selected, 0);
      expect(state().selectedItem, isNull);
    });

    testWidgets('a silhouette is picked, edited, replaced, and credited',
        (tester) async {
      await pump(tester);
      final Finder credits = find.byKey(const ValueKey('figure-add-credits'));
      expect(credits, findsNothing);
      Future<void> pick(String id) async {
        await tester.enterText(
          find.byKey(const ValueKey('phylopic-query')),
          'rattus',
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('phylopic-$id')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('phylopic-use')));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byKey(const ValueKey('figure-add-silhouette')));
      await tester.pumpAndSettle();
      await pick('rat-1');
      FigureSilhouetteItem silhouette() => item() as FigureSilhouetteItem;
      expect(silhouette().silhouette.sourceId, 'rat-1');
      expect(silhouette().box.size, const Size(30, 15));
      await tester.tap(find.byKey(const ValueKey('figure-item-flip')));
      await tester.pumpAndSettle();
      expect(silhouette().flip, isTrue);

      final Rect box = silhouette().box;
      await tester.tap(find.byKey(const ValueKey('silhouette-change')));
      await tester.pumpAndSettle();
      await pick('rat-2');
      expect(silhouette().silhouette.sourceId, 'rat-2');
      // Settings and place stay.
      expect((silhouette().flip, silhouette().box), (true, box));

      await tester.tap(credits);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('figure-credits-add')));
      await tester.pumpAndSettle();
      final FigureItem text = state().currentPage.items.last;
      expect((text as FigureTextItem).text, contains('A. Name'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('keys move, deselect, and remove an item', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('figure-add-shape')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('figure-add-shape-diamond')));
      await tester.pumpAndSettle();
      expect((item() as FigureShapeItem).shape, FigureShape.diamond);
      final Rect start = item().bounds;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(item().bounds.topLeft, start.topLeft + const Offset(1, 5));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(state().selectedItem, isNull);
      composer.selectItem(0);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(state().currentPage.items, isEmpty);
    });

    testWidgets('a double tap edits text on the page', (tester) async {
      await pump(tester);
      composer.addText();
      await tester.pumpAndSettle();
      final Offset center = at(tester, item().bounds.center);
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      final Finder field = find.byType(FigureInlineText);
      expect(field, findsOneWidget);
      // It takes the keys from the composer.
      expect(
        tester
            .state<EditableTextState>(
              find.descendant(of: field, matching: find.byType(EditableText)),
            )
            .widget
            .focusNode
            .hasFocus,
        isTrue,
      );
      await tester.enterText(field, 'New note');
      await tester.pump();
      await tester.tapAt(at(tester, const Offset(5, 5)));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect((item() as FigureTextItem).text, 'New note');
    });

    testWidgets('each kind of item has its settings', (tester) async {
      await pump(tester, size: const Size(1400, 2400));
      composer.addLine();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('figure-item-end-arrow')));
      await tester.pumpAndSettle();
      expect((item() as FigureLineItem).endArrow, isTrue);
      composer.newFigure();
      composer.addShape(FigureShape.rect);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('figure-item-fill-switch')));
      await tester.pumpAndSettle();
      expect((item() as FigureShapeItem).fill, isNotNull);
      await tester.enterText(
        find.byKey(const ValueKey('figure-item-fill-opacity')),
        '40',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect((item() as FigureShapeItem).fillOpacity, 0.4);
      // Another shape keeps the fill; arrows can turn.
      expect(find.byKey(const ValueKey('figure-item-direction')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('figure-item-shape-rect')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Arrow').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Point up'));
      await tester.pumpAndSettle();
      final FigureShapeItem arrow = item() as FigureShapeItem;
      expect(arrow.shape, FigureShape.arrow);
      expect(arrow.direction, FigureDirection.up);
      // A wide arrow turns tall.
      const FigureShapeItem wide = FigureShapeItem(
        box: Rect.fromLTWH(0, 10, 40, 20),
        shape: FigureShape.arrow,
      );
      expect(
        wide.withDirection(FigureDirection.down).box,
        const Rect.fromLTWH(10, 0, 20, 40),
      );
      expect(arrow.fill, isNotNull);
      composer.newFigure();
      composer.addImage(_source('image', 'a.png'), const Size(400, 200));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('figure-item-size-1')),
        '40',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(item().bounds.height, closeTo(20, 1e-6));
    });

    testWidgets('a panel border applies to all panels', (tester) async {
      await pump(tester, size: const Size(1400, 2400));
      composer.addSource(_source('tree', 'a.nwk'));
      composer.select(0);
      await tester.pumpAndSettle();
      final Finder all =
          find.byKey(const ValueKey('figure-border-apply-to-all'));
      expect(all, findsNothing);
      composer.addSource(_source('tree', 'b.nwk'));
      composer.select(0);
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('figure-panel-border-switch')));
      await tester.pumpAndSettle();
      List<bool> framed() => [
            for (final FigurePanel panel in state().currentPage.panels)
              panel.border != null,
          ];
      expect(framed(), [true, false]);
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(framed(), [true, true]);
    });

    testWidgets('phones add items from the tray and open their settings',
        (tester) async {
      await pump(tester, size: const Size(390, 844));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('figure-tray-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('figure-add-text')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('figure-add-text')), findsNothing);
      expect(state().selectedItem, 0);
      await tester.tap(find.byKey(const ValueKey('figure-settings-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Size (pt)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('phones drag only a selected item', (tester) async {
      await pump(tester, size: const Size(390, 844));
      composer.addText();
      composer.select(null);
      await tester.pumpAndSettle();
      final Rect start = item().bounds;
      await tester.dragFrom(
        at(tester, start.center),
        const Offset(0, 60),
      );
      await tester.pumpAndSettle();
      expect(item().bounds, start);
      composer.selectItem(0);
      await tester.pumpAndSettle();
      await tester.dragFrom(
        at(tester, start.center),
        const Offset(0, 60),
      );
      await tester.pumpAndSettle();
      expect(item().bounds.top, greaterThan(start.top + 5));
    });
  });

  test('Colors read as hex and as channels', () {
    expect(figureColorToJson(0xFF1B9E77), '#1B9E77');
    expect(figureColorFromJson('#1B9E77'), 0xFF1B9E77);
    expect(figureColorFromJson({'r': 27, 'g': 158, 'b': 119}), 0xFF1B9E77);
    for (final Object? bad in [null, '', '#FFF', '#GGGGGG', 'red', 7]) {
      expect(figureColorFromJson(bad), isNull);
    }
  });
}
