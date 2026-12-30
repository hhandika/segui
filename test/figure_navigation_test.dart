import 'package:flutter/gestures.dart';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/figure_composer/composer_page.dart';
import 'package:segui/screens/figure_composer/composer_toolbar.dart';
import 'package:segui/screens/figure_composer/figure_tray.dart';
import 'package:segui/screens/figure_composer/inspector.dart';
import 'package:segui/screens/figure_composer/page_canvas.dart';
import 'package:segui/screens/figure_composer/source_location.dart';
import 'package:segui/screens/home/components/navigation.dart';
import 'package:segui/screens/home/large_screen.dart';
import 'package:segui/screens/home/more_page.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/figures/page_units.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/export.dart';
import 'package:segui/services/io/figure_export.dart' show FigureResolution;
import 'package:segui/services/io/input.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/viewers/inspector.dart' show FileContentKind;
import 'package:segui/services/viewers/send_to_tool.dart';
import 'package:segui/services/viewers/viewer_format.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

const FigureSource _tree = FigureSource({
  'kind': 'tree',
  'path': 'a.nwk',
  'name': 'Tree A',
  'settings': <String, dynamic>{},
});

void main() {
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
  });

  tearDown(() => container.dispose());

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(1000, 1000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: SeguiTheme.lightTheme(), home: home),
    ));
    await tester.pumpAndSettle();
  }

  void addToTray() => container.read(figureTrayProvider.notifier).add(_tree);

  group('Figures entry', () {
    testWidgets('Rail shows Composer while the tray is empty', (tester) async {
      await pump(tester, const LargeScreenView());
      expect(find.byType(FigureComposerButton), findsOneWidget);
    });

    testWidgets('Rail shows Figures below Viewer without a count',
        (tester) async {
      await pump(tester, const LargeScreenView());
      addToTray();
      await tester.pumpAndSettle();
      final Finder figures = find.byType(FigureComposerButton);
      expect(figures, findsOneWidget);
      expect(
        tester.getTopLeft(figures).dy,
        greaterThan(tester.getTopLeft(find.byType(ViewerButton)).dy),
      );
      expect(
        find.descendant(of: figures, matching: find.byType(Badge)),
        findsNothing,
      );
    });

    testWidgets('Drawer shows Figures after Viewer', (tester) async {
      addToTray();
      await pump(tester, const LargeScreenView(), size: const Size(1600, 1000));
      final Finder figures = find.byType(FigureComposerMenuTile);
      expect(figures, findsOneWidget);
      expect(
        tester.getTopLeft(figures).dy,
        greaterThan(tester.getTopLeft(find.byType(ViewerMenuTile)).dy),
      );
    });

    testWidgets('More shows Figures beside Viewer', (tester) async {
      const Size phone = Size(390, 844);
      await pump(tester, const Scaffold(body: MorePage()), size: phone);
      expect(find.text('Composer'), findsOneWidget);
      expect(find.text('Compose figures'), findsOneWidget);
      addToTray();
      await tester.pumpAndSettle();
      final Finder figures = find.byKey(const ValueKey('more-figures-tile'));
      expect(figures, findsOneWidget);
      expect(find.text('Composer'), findsOneWidget);
      expect(find.text('1 in tray'), findsOneWidget);
      final Rect viewer = tester.getRect(find.byType(ViewerShortcutTile));
      final Rect tile = tester.getRect(figures);
      expect(tile.top, viewer.top);
      expect(tile.left, greaterThan(viewer.right));
    });
  });

  group('Composer More menu', () {
    for (final (String name, bool isPhone) in [
      ('desktop', false),
      ('phone', true),
    ]) {
      testWidgets('groups actions with icons on $name', (tester) async {
        final List<FigureComposerMenu> picked = [];
        await pump(
          tester,
          Scaffold(
            body: isPhone
                ? FigureComposerPhoneHeader(
                    onUndo: () {},
                    onMenu: picked.add,
                    onExport: () {},
                    onTray: () {},
                    onSettings: () {},
                  )
                : FigureComposerHeader(
                    isTrayShown: false,
                    onMenu: picked.add,
                    onExport: () {},
                    onTray: () {},
                  ),
          ),
          size: isPhone ? const Size(390, 844) : const Size(1000, 1000),
        );
        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        final List<FigureComposerMenu> shown = [
          if (isPhone) ...[FigureComposerMenu.save, FigureComposerMenu.refresh],
          FigureComposerMenu.rename,
          FigureComposerMenu.newFigure,
          FigureComposerMenu.openFile,
          FigureComposerMenu.saveAsFile,
          FigureComposerMenu.importStyles,
        ];
        final Finder items = find.byType(PopupMenuItem<FigureComposerMenu>);
        expect(items, findsNWidgets(shown.length));
        for (final (int i, FigureComposerMenu item) in shown.indexed) {
          expect(
            find.descendant(of: items.at(i), matching: find.text(item.label)),
            findsOneWidget,
          );
          expect(
            find.descendant(of: items.at(i), matching: find.byIcon(item.icon)),
            findsOneWidget,
          );
        }
        expect(find.byType(PopupMenuDivider), findsNWidgets(isPhone ? 3 : 2));
        await tester.tap(find.text('Import styles…'));
        await tester.pumpAndSettle();
        expect(picked, [FigureComposerMenu.importStyles]);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Composer tray', () {
    testWidgets('Tray sheet lists tray items and saved figures',
        (tester) async {
      // The library folder needs the app's platform plugins.
      container.dispose();
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      container = ProviderContainer(overrides: [
        settingProvider.overrideWithValue(preferences),
        savedFiguresProvider.overrideWith((ref) async => const []),
      ]);
      addToTray();
      await pump(
        tester,
        const Scaffold(body: FigureTraySheet()),
        size: const Size(390, 844),
      );
      expect(find.text('Tree A'), findsOneWidget);
      // Short trays show no count.
      expect(find.text('1 item'), findsNothing);
      // Saved figures show only once picked.
      expect(find.text('No saved figures'), findsNothing);
      Finder segment(String label) => find.descendant(
            of: find.byKey(const ValueKey('figure-tray-tabs')),
            matching: find.text(label),
          );
      await tester.tap(segment('Saved'));
      await tester.pumpAndSettle();
      expect(find.text('No saved figures'), findsOneWidget);
      expect(find.text('Tree A'), findsNothing);
      await tester.tap(segment('Tray'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('figure-list-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('figure-tray-remove-selected')));
      await tester.pumpAndSettle();
      expect(container.read(figureTrayProvider), isEmpty);
    });

    testWidgets('Side panel fits the tray and saved figures switch',
        (tester) async {
      container.dispose();
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      container = ProviderContainer(overrides: [
        settingProvider.overrideWithValue(preferences),
        savedFiguresProvider.overrideWith((ref) async => const []),
      ]);
      await pump(
        tester,
        const Scaffold(body: Row(children: [FigureTrayPanel()])),
        size: const Size(1280, 800),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('figure-tray-tabs')), findsOneWidget);
      expect(
          find.text('Add trees, charts, and overviews from viewers'), findsOne);
      // Each segment label stays on one line.
      for (final String label in ['Tray', 'Saved']) {
        final Finder text = find.descendant(
          of: find.byKey(const ValueKey('figure-tray-tabs')),
          matching: find.text(label),
        );
        expect(tester.getSize(text).height, lessThan(24));
      }
    });
  });

  group('Composer top panel', () {
    int settingsPresses = 0;
    final List<FigureComposerMenu> menus = [];

    setUp(() {
      settingsPresses = 0;
      menus.clear();
    });

    Widget topPanel() => Scaffold(
          body: FigureComposerTopPanel(
            header: FigureComposerHeader(
              isTrayShown: false,
              onMenu: menus.add,
              onExport: () {},
              onTray: () {},
            ),
            isSettingsShown: false,
            onSettings: () => settingsPresses++,
          ),
        );

    // The top panel beside the settings, as on wide windows.
    Widget withSettings() => Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: topPanel()),
              SizedBox(
                width: 360,
                child: ListView(children: const [FigureInspector()]),
              ),
            ],
          ),
        );

    testWidgets('tools sit above the pages', (tester) async {
      await pump(tester, topPanel(), size: const Size(1200, 600));
      for (final String label in ['Pages', 'Settings', 'Add', 'Zoom']) {
        expect(find.text(label), findsOneWidget);
      }
      final Finder tools = find.byKey(const ValueKey('figure-tools-row'));
      final Finder pages = find.byKey(const ValueKey('figure-pages-row'));
      expect(
        tester.getBottomLeft(tools).dy,
        lessThanOrEqualTo(tester.getTopLeft(pages).dy),
      );
      for (final String label in ['Settings', 'Add', 'Zoom']) {
        expect(find.descendant(of: tools, matching: find.text(label)),
            findsOneWidget);
      }
      expect(find.descendant(of: pages, matching: find.text('Pages')),
          findsOneWidget);
      expect(
        find.descendant(of: tools, matching: find.byType(FigureZoomControls)),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('viewer-toolbar-divider')),
          findsNWidgets(3));
      // The colorblind view sits in the app bar.
      expect(find.byKey(const ValueKey('color-vision-button')), findsNothing);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.textContaining('fit page'), findsOneWidget);
      // Page size and grid moved to the page settings.
      expect(find.byType(FigurePageSizeControl), findsNothing);
      // The header repeats no settings button.
      await tester.tap(find.byKey(const ValueKey('figure-settings-toggle')));
      expect(settingsPresses, 1);
    });

    testWidgets('undo and redo sit last', (tester) async {
      await pump(tester, topPanel(), size: const Size(1200, 600));
      final Finder undo = find.byTooltip('Undo');
      final Finder redo = find.byTooltip('Redo');
      double left(Finder finder) => tester.getTopLeft(finder).dx;
      expect(left(undo), greaterThan(left(find.byType(FigureZoomControls))));
      expect(left(redo), greaterThan(left(undo)));
      int pages() => container.read(figureComposerProvider).recipe.pages.length;
      container.read(figureComposerProvider.notifier).addPage();
      await tester.pumpAndSettle();
      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(pages(), 1);
      await tester.tap(redo);
      await tester.pumpAndSettle();
      expect(pages(), 2);
    });

    testWidgets('the edit button beside the name renames the figure',
        (tester) async {
      await pump(tester, topPanel(), size: const Size(1200, 600));
      container.read(figureComposerProvider.notifier).addSource(_tree);
      await tester.pumpAndSettle();
      // The name has no unsaved mark.
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('figure-name'))).data,
        'Figure',
      );
      await tester.tap(find.byKey(const ValueKey('figure-rename')));
      expect(menus, [FigureComposerMenu.rename]);
    });

    testWidgets('removing a page with panels asks first', (tester) async {
      await pump(tester, topPanel(), size: const Size(1200, 600));
      final FigureComposer composer =
          container.read(figureComposerProvider.notifier);
      composer.addSource(_tree);
      composer.addPage();
      composer.showPage(0);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove page 1'));
      await tester.pumpAndSettle();
      expect(find.text('Remove page 1?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(container.read(figureComposerProvider).recipe.pages, hasLength(2));
      await tester.tap(find.byTooltip('Remove page 1'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('figure-remove-page-confirm')));
      await tester.pumpAndSettle();
      expect(container.read(figureComposerProvider).recipe.pages, hasLength(1));
      // An empty page goes without asking.
      composer.addPage();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove page 2'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(container.read(figureComposerProvider).recipe.pages, hasLength(1));
    });

    Finder inTabs(String text) => find.descendant(
          of: find.byKey(const ValueKey('figure-settings-tabs')),
          matching: find.text(text),
        );

    FigureComposerState figure() => container.read(figureComposerProvider);

    FigureLayout layoutAt(int index) =>
        figure().recipe.layoutOf(figure().recipe.pages[index]);

    testWidgets('settings tabs stay in place while settings scroll',
        (tester) async {
      await pump(
        tester,
        const Scaffold(body: Row(children: [FigureInspectorPanel()])),
        size: const Size(1200, 400),
      );
      final Finder tabs = find.byKey(const ValueKey('figure-settings-tabs'));
      final double top = tester.getTopLeft(tabs).dy;
      await tester.drag(
        find.byKey(const ValueKey('figure-settings-panel')),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(tabs).dy, top);
      expect(
        tester
            .state<ScrollableState>(find
                .descendant(
                  of: find.byKey(const ValueKey('figure-settings-panel')),
                  matching: find.byType(Scrollable),
                )
                .first)
            .position
            .pixels,
        greaterThan(0),
      );
    });

    testWidgets('page settings hold every setting in one tab', (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 1600));
      container
          .read(figureComposerProvider.notifier)
          .setLayout(const FigureLayout(pageSize: FigurePageSize.a4));
      await tester.pumpAndSettle();
      final List<double> tops = [
        for (final String text in [
          'Page size',
          'Orientation',
          'Grid',
          'Spacing',
          'Labels',
          'Theme',
        ])
          tester.getTopLeft(find.text(text)).dy,
      ];
      expect(tops, [...tops]..sort());
      // One page has no others to apply to.
      expect(find.byType(FigureApplyToAllSwitch), findsNothing);
      container.read(figureComposerProvider.notifier).addPage();
      await tester.pumpAndSettle();
      expect(find.byType(FigureApplyToAllSwitch), findsOneWidget);
      expect(inTabs('Page 2'), findsOneWidget);
    });

    testWidgets('settings change every page or the current one',
        (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 1600));
      container.read(figureComposerProvider.notifier)
        ..setGrid(columns: 2)
        ..setLayout(layoutAt(0).withPageSize(FigurePageSize.a4))
        ..addPage();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Landscape'));
      await tester.tap(find.byTooltip('More columns'));
      await tester.pumpAndSettle();
      for (final int page in [0, 1]) {
        expect(layoutAt(page).isLandscape, isTrue);
        expect(figure().recipe.pages[page].columns, 3);
      }
      final Finder toggle = find.byKey(const ValueKey('figure-apply-to-all'));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      await tester.tap(find.text('Portrait'));
      await tester.pump();
      await tester.tap(find.text('Dark'));
      await tester.pump();
      await tester.tap(find.byTooltip('Fewer columns'));
      await tester.pumpAndSettle();
      expect(layoutAt(0).isLandscape, isTrue);
      expect(layoutAt(0).isDark, isFalse);
      expect(figure().recipe.pages.first.columns, 3);
      expect(layoutAt(1).isLandscape, isFalse);
      expect(layoutAt(1).isDark, isTrue);
      expect(figure().currentPage.columns, 2);
      expect(find.textContaining('mixed sizes'), findsOneWidget);
      // Turning it on gives every page this page's settings, as one edit.
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(figure().recipe.isUniform, isTrue);
      expect(layoutAt(0).isDark, isTrue);
      expect(figure().recipe.pages.first.columns, 2);
      container.read(figureComposerProvider.notifier).undo();
      await tester.pumpAndSettle();
      expect(layoutAt(0).isDark, isFalse);
      expect(layoutAt(1).isDark, isTrue);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    });

    testWidgets('the panel tab returns to the panel left', (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 1600));
      // An empty page has no panel to show.
      await tester.tap(inTabs('Panel'));
      await tester.pumpAndSettle();
      expect(find.byType(FigurePanelSettings), findsNothing);
      container.read(figureComposerProvider.notifier)
        ..addSource(_tree)
        ..addSource(_tree);
      await tester.pumpAndSettle();
      expect(figure().selected, 1);
      await tester.tap(inTabs('Page 1'));
      await tester.pumpAndSettle();
      expect(figure().selected, isNull);
      expect(find.byType(FigurePageSettings), findsOneWidget);
      await tester.tap(inTabs('Panel'));
      await tester.pumpAndSettle();
      expect(figure().selected, 1);
      expect(find.byType(FigurePanelSettings), findsOneWidget);
    });

    testWidgets('margins can differ on each side', (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 1600));
      FigureMargins margins() =>
          container.read(figureComposerProvider).currentLayout.margins;
      Future<void> type(String key, String text) async {
        await tester.enterText(find.byKey(ValueKey(key)), text);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      }

      await type('figure-margin', '9');
      expect(margins(), const FigureMargins.all(9));
      final Finder custom = find.byKey(const ValueKey('figure-custom-margins'));
      await tester.ensureVisible(custom);
      await tester.tap(custom);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('figure-margin')), findsNothing);
      expect(margins(), const FigureMargins.all(9));
      await type('figure-margin-top', '1');
      await type('figure-margin-bottom', '2');
      await type('figure-margin-left', '3');
      await type('figure-margin-right', '4');
      expect(
        margins(),
        const FigureMargins(top: 1, right: 4, bottom: 2, left: 3),
      );
      // Turning it off uses the top margin on every side, as one edit.
      await tester.tap(custom);
      await tester.pumpAndSettle();
      expect(margins(), const FigureMargins.all(1));
      container.read(figureComposerProvider.notifier).undo();
      await tester.pumpAndSettle();
      expect(margins().right, 4);
      expect(tester.widget<SwitchListTile>(custom).value, isTrue);
    });

    testWidgets('panel actions come before the source file', (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 1600));
      container.read(figureComposerProvider.notifier).addSource(_tree);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Remove panel')).dy,
        lessThan(tester.getTopLeft(find.text('Source file')).dy),
      );
    });

    testWidgets('panels can hide their label', (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 900));
      container.read(figureComposerProvider.notifier).addSource(_tree);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('panel-label-0-0')));
      await tester.pumpAndSettle();
      expect(
        container.read(figureComposerProvider).selectedPanel!.hideLabel,
        isTrue,
      );
      expect(
        find.byKey(const ValueKey('figure-edit-in-viewer')),
        findsOneWidget,
      );
      // A hidden label has nothing to type.
      expect(find.byKey(const ValueKey('panel-own-label-0-0')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('panel-label-0-0')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('panel-own-label-0-0')),
        'A1',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(container.read(figureComposerProvider).selectedPanel!.label, 'A1');
    });

    testWidgets('labels take a suffix, hidden without labels', (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 1400));
      expect(find.byKey(const ValueKey('figure-label-suffix')), findsNothing);
      container.read(figureComposerProvider.notifier).setLayout(
          const FigureLayout(panelLabels: FigurePanelLabels.lowerParen));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('figure-label-suffix')),
        '.',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final FigureComposer composer =
          container.read(figureComposerProvider.notifier);
      FigureLayout layout() =>
          container.read(figureComposerProvider).recipe.layout;
      expect(layout().labelSuffix, '.');
      composer
          .setLayout(layout().copyWith(panelLabels: FigurePanelLabels.none));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('figure-label-suffix')), findsNothing);
    });

    testWidgets('settings show the page, or the selected panel',
        (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 900));
      expect(
          find.byKey(const ValueKey('figure-page-settings')), findsOneWidget);
      expect(find.byKey(const ValueKey('figure-panel-settings')), findsNothing);
      container.read(figureComposerProvider.notifier).addSource(_tree);
      await tester.pumpAndSettle();
      expect(
          find.byKey(const ValueKey('figure-panel-settings')), findsOneWidget);
      expect(find.byKey(const ValueKey('figure-page-settings')), findsNothing);
      expect(find.byType(FigurePageSizeControl), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('panel-title-0-0')),
        'Species tree',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        container.read(figureComposerProvider).selectedPanel!.title,
        'Species tree',
      );
      expect(find.text('Species tree'), findsNWidgets(2));
      container.read(figureComposerProvider.notifier).select(null);
      await tester.pumpAndSettle();
      expect(
          find.byKey(const ValueKey('figure-page-settings')), findsOneWidget);
    });

    testWidgets('narrow windows keep both toolbar rows without overflow',
        (tester) async {
      await pump(tester, topPanel(), size: const Size(600, 700));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('figure-tools-row')), findsOneWidget);
      expect(find.byKey(const ValueKey('figure-pages-row')), findsOneWidget);
      expect(find.byType(FigureZoomControls), findsOneWidget);
      expect(find.byKey(const ValueKey('figure-add-items')), findsOneWidget);
    });

    testWidgets('top panel clips to a rounded outline', (tester) async {
      await pump(tester, topPanel(), size: const Size(1200, 600));
      final Finder panel = find.byKey(const ValueKey('figure-top-panel'));
      expect(tester.widget(panel), isA<OutlinedPanel>());
      final Material material = tester.widget(
        find.descendant(of: panel, matching: find.byType(Material)).first,
      );
      expect(material.shape, isA<RoundedRectangleBorder>());
      expect(material.clipBehavior, Clip.antiAlias);
    });

    testWidgets('custom size fields follow orientation', (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 900));
      expect(find.byKey(const ValueKey('figure-custom-width')), findsNothing);
      // A fit page has no orientation of its own.
      expect(find.byType(FigureOrientationControl), findsNothing);
      await tester.tap(find.text('Fit').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom').last);
      await tester.pumpAndSettle();
      // A4 portrait becomes a custom page of the same size.
      expect(find.text('210'), findsOneWidget);
      expect(find.text('297'), findsOneWidget);
      await tester.tap(find.text('Landscape'));
      await tester.pumpAndSettle();
      final FigureLayout layout =
          container.read(figureComposerProvider).recipe.layout;
      expect(layout.pageSizeMm, (297.0, 210.0));
      expect(
        tester
            .widget<TextField>(find.descendant(
              of: find.byKey(const ValueKey('figure-custom-width')),
              matching: find.byType(TextField),
            ))
            .controller!
            .text,
        '297',
      );
      expect(find.text('297 × 210 mm · 3508 × 2480 px'), findsOneWidget);
    });

    testWidgets('custom sizes are entered in pixels at the chosen resolution',
        (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 1200));
      expect(find.text('210 × 297 mm · 2480 × 3508 px'), findsOneWidget);
      await tester.tap(find.text('Fit').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom').last);
      await tester.pumpAndSettle();
      Future<void> enter(String key, String text) async {
        final Finder field = find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(TextField),
        );
        await tester.enterText(field, text);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('72 dpi'));
      await tester.pumpAndSettle();
      expect(find.text('210 × 297 mm · 595 × 842 px'), findsOneWidget);
      await tester.tap(find.text('px'));
      await tester.pumpAndSettle();
      expect(find.text('Width (px)'), findsOneWidget);
      await enter('figure-custom-width', '288');
      final FigureLayout layout =
          container.read(figureComposerProvider).recipe.layout;
      expect(layout.customWidthMm, closeTo(101.6, 1e-9));
      expect(layout.customHeightMm, 297);
      expect(tester.takeException(), isNull);
      // Remembered between launches.
      container.invalidate(figurePageUnitsProvider);
      expect(
        container.read(figurePageUnitsProvider),
        const FigurePageUnits(
          unit: FigureSizeUnit.px,
          resolution: FigureResolution.draft,
        ),
      );
    });

    testWidgets('panel settings show where the file is', (tester) async {
      final String path = p.join('data', 'trees', 'mammals.nwk');
      container.read(figureComposerProvider.notifier).addSource(
            FigureSource({'kind': 'tree', 'path': path, 'name': 'Mammals'}),
          );
      await pump(tester, withSettings(), size: const Size(1200, 1600));
      final Finder location = find.byType(FigureFileLocation);
      expect(location, findsOneWidget);
      for (final String text in [
        'mammals.nwk',
        p.join('data', 'trees'),
        'Copy path',
      ]) {
        expect(
          find.descendant(of: location, matching: find.text(text)),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('grid steppers change the current page', (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 1600));
      await tester.tap(find.byTooltip('More columns'));
      await tester.pumpAndSettle();
      expect(container.read(figureComposerProvider).currentPage.columns, 2);
      expect(find.byType(FigureCompactStepper), findsNWidgets(2));
    });

    Widget phoneHeader() => Scaffold(
          body: FigureComposerPhoneHeader(
            onUndo: () {},
            onMenu: (_) {},
            onExport: () {},
            onTray: () {},
            onSettings: () {},
          ),
        );

    testWidgets('phones show one row of buttons', (tester) async {
      await pump(tester, phoneHeader(), size: const Size(360, 640));
      expect(tester.takeException(), isNull);
      for (final String tooltip in [
        'Undo',
        'Tray',
        'Page settings',
        'Settings',
        'Export',
      ]) {
        expect(find.byTooltip(tooltip), findsOneWidget);
      }
      // Page controls live in sheets, not in the header.
      expect(find.byType(FigureComposerToolbar), findsNothing);
      expect(find.text('Page 1'), findsOneWidget);
    });

    testWidgets('phone page sheet adds and switches pages', (tester) async {
      await pump(tester, phoneHeader(), size: const Size(390, 844));
      await tester.tap(find.byKey(const ValueKey('figure-pages-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add page'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('figure-page-tile-1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('figure-page-tile-0')));
      await tester.pumpAndSettle();
      expect(container.read(figureComposerProvider).page, 0);
      expect(find.text('Page 1 of 2'), findsOneWidget);
    });

    testWidgets('phone page sheet holds zoom', (tester) async {
      await pump(tester, phoneHeader(), size: const Size(360, 640));
      await tester.tap(find.byTooltip('Page settings'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(FigureZoomControls),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.byType(FigureZoomControls), findsOneWidget);
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      expect(container.read(figureZoomProvider).fit, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('phone page setup sheet holds size and grid', (tester) async {
      await pump(tester, phoneHeader(), size: const Size(390, 844));
      await tester.tap(find.byTooltip('Page settings'));
      await tester.pumpAndSettle();
      expect(find.byType(FigurePageSizeControl), findsOneWidget);
      expect(find.byType(FigureGridControl), findsOneWidget);
      await tester.tap(find.text('Fit').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('figure-custom-width')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Composer page canvas', () {
    // The page is one panel box, drawn without Rust.
    Future<void> pumpCanvas(WidgetTester tester) async {
      container.dispose();
      SharedPreferences.setMockInitialValues({});
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      container = ProviderContainer(overrides: [
        settingProvider.overrideWithValue(preferences),
        figurePageBoxesProvider.overrideWithValue((
          pages: const [
            FigurePageBoxes(widthPt: 595, heightPt: 842, panels: [
              FigurePanelBox(
                index: 0,
                number: 0,
                column: 0,
                row: 0,
                colSpan: 1,
                rowSpan: 1,
                xPt: 30,
                yPt: 50,
                titleHeightPt: 14,
                widthPt: 500,
                heightPt: 400,
              ),
            ]),
          ],
          error: null,
        )),
        figurePreviewProvider.overrideWith((ref) async => const []),
        figureSourceStatusProvider.overrideWith((ref) async => const {}),
      ]);
      container.read(figureComposerProvider.notifier).addSource(_tree);
      await pump(
        tester,
        const Scaffold(
          body: FigureComposerShortcuts(
            child: Column(
              children: [
                FigureZoomControls(),
                Expanded(child: FigurePageCanvas()),
              ],
            ),
          ),
        ),
        size: const Size(900, 900),
      );
    }

    testWidgets('zoom menu fits the width and shows the actual size',
        (tester) async {
      await pumpCanvas(tester);
      expect(find.byKey(const ValueKey('figure-zoom')), findsOneWidget);
      // Fitted to the window, the zoom shows the fraction that fits.
      final double fit = container.read(figureFitScalesProvider).window;
      expect(fit, lessThan(1));
      expect(find.text(figureZoomLabel(fit)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('figure-zoom-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Actual size'));
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      expect(find.text('125%'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('figure-zoom-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fit to width'));
      await tester.pumpAndSettle();
      expect(container.read(figureZoomProvider).fit, FigureFit.width);
    });

    ScrollPosition scroll(WidgetTester tester, Axis axis) => tester
        .stateList<ScrollableState>(find.descendant(
          of: find.byType(FigurePageViewport),
          matching: find.byType(Scrollable),
        ))
        .map((state) => state.position)
        .firstWhere((position) => position.axis == axis);

    testWidgets('the wheel scrolls, and zooms at the pointer with Ctrl',
        (tester) async {
      await pumpCanvas(tester);
      final Finder page = find.byType(FigurePageSurface);
      const Offset at = Offset(400, 500);
      final TestPointer mouse = TestPointer(1, PointerDeviceKind.mouse);
      mouse.hover(at);
      Future<void> wheel(double dy) async {
        await tester.sendEventToBinding(mouse.scroll(Offset(0, dy)));
        await tester.pumpAndSettle();
      }

      // A fitted page has nothing to scroll and does not zoom.
      final Rect fitted = tester.getRect(page);
      await wheel(-100);
      expect(tester.getRect(page), fitted);
      expect(container.read(figureZoomProvider).fit, FigureFit.window);

      // The point of the page under the pointer, as fractions of the page.
      Offset held() {
        final Rect rect = tester.getRect(page);
        return Offset(
          (at.dx - rect.left) / rect.width,
          (at.dy - rect.top) / rect.height,
        );
      }

      // Several steps reach a size where the page overflows both ways.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await wheel(-200);
      final Offset before = held();
      await wheel(-100);
      await wheel(-50);
      expect(held().dx, moreOrLessEquals(before.dx, epsilon: 0.001));
      expect(held().dy, moreOrLessEquals(before.dy, epsilon: 0.001));
      expect(tester.getRect(page).width, greaterThan(fitted.width * 4));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

      final Rect zoomed = tester.getRect(page);
      await wheel(120);
      expect(tester.getRect(page).size, zoomed.size);
      expect(tester.getRect(page).top, moreOrLessEquals(zoomed.top - 120));
      expect(tester.takeException(), isNull);
    });

    testWidgets('zoom buttons keep the middle of the page in view',
        (tester) async {
      await pumpCanvas(tester);
      container.read(figureZoomProvider.notifier).set(2);
      await tester.pumpAndSettle();
      final ScrollPosition vertical = scroll(tester, Axis.vertical);
      expect(vertical.pixels,
          moreOrLessEquals(vertical.maxScrollExtent / 2, epsilon: 1));
    });

    testWidgets('two fingers zoom and one scrolls', (tester) async {
      await pumpCanvas(tester);
      final Finder page = find.byType(FigurePageSurface);
      final double width = tester.getRect(page).width;
      final TestGesture first =
          await tester.startGesture(const Offset(400, 500));
      final TestGesture second =
          await tester.startGesture(const Offset(500, 500));
      await first.moveTo(const Offset(300, 500));
      await second.moveTo(const Offset(600, 500));
      await tester.pumpAndSettle();
      expect(
          tester.getRect(page).width, moreOrLessEquals(width * 3, epsilon: 1));
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      final double top = tester.getRect(page).top;
      await tester.dragFrom(const Offset(450, 500), const Offset(0, -100));
      await tester.pumpAndSettle();
      expect(tester.getRect(page).top, lessThan(top));
      expect(
          tester.getRect(page).width, moreOrLessEquals(width * 3, epsilon: 1));
    });

    testWidgets('double-tapping a panel edits its title on the page',
        (tester) async {
      await pumpCanvas(tester);
      final Finder panel = find.byType(FigurePanelOverlay);
      await tester.tap(panel);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(panel);
      await tester.pumpAndSettle();
      expect(
          find.byKey(const ValueKey('figure-inline-title-0')), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Species tree');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        container.read(figureComposerProvider).currentPage.panels.single.title,
        'Species tree',
      );
      expect(find.byType(FigureInlineTitle), findsNothing);
    });

    testWidgets('keys remove, deselect, undo, and redo', (tester) async {
      await pumpCanvas(tester);
      final FigureComposer composer =
          container.read(figureComposerProvider.notifier);
      expect(container.read(figureComposerProvider).selected, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(container.read(figureComposerProvider).selected, isNull);
      composer.select(0);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(
          container.read(figureComposerProvider).currentPage.panels, isEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(container.read(figureComposerProvider).currentPage.panels,
          hasLength(1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(
          container.read(figureComposerProvider).currentPage.panels, isEmpty);
    });
  });

  group('Composer side panels', () {
    test('tray and settings visibility is remembered', () async {
      final FigureSidePanelsNotifier sides =
          container.read(figureSidePanelsProvider.notifier);
      expect(container.read(figureSidePanelsProvider),
          (tray: null, settings: null));
      await sides.setTray(true);
      await sides.setSettings(false);
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      final ProviderContainer later = ProviderContainer(
        overrides: [settingProvider.overrideWithValue(preferences)],
      );
      addTearDown(later.dispose);
      expect(
          later.read(figureSidePanelsProvider), (tray: true, settings: false));
    });
  });

  group('Viewer actions', () {
    test('groups always include Composer', () {
      expect(
        viewerActionGroups(canSendToTool: false),
        [
          [ViewerAction.figures],
          [
            ViewerAction.colors,
            ViewerAction.colorVision,
            ViewerAction.share,
            ViewerAction.guide,
          ],
          [ViewerAction.info],
        ],
      );
      expect(
        viewerActionGroups(canSendToTool: false, canShare: false)[1],
        [ViewerAction.colors, ViewerAction.colorVision, ViewerAction.guide],
      );
      expect(
        viewerActionGroups(canSendToTool: true).first,
        [ViewerAction.sendToTool, ViewerAction.figures],
      );
    });

    testWidgets('Wide viewers show icon buttons with dividers', (tester) async {
      await pump(
        tester,
        Scaffold(
          appBar: AppBar(actions: [ViewerActions(file: File('a.fas'))]),
        ),
      );
      final Finder composer =
          find.byKey(const ValueKey('viewer-action-figures'));
      // Composer shows with an empty tray, without a count.
      expect(composer, findsOneWidget);
      expect(
        find.byKey(const ValueKey('viewer-action-colors')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('viewer-action-divider')),
          findsNWidgets(2));
      Badge badge() => tester.widget(
            find.descendant(of: composer, matching: find.byType(Badge)),
          );
      expect(badge().isLabelVisible, isFalse);
      addToTray();
      await tester.pumpAndSettle();
      expect(badge().isLabelVisible, isTrue);
    });

    Future<void> pumpActions(WidgetTester tester, Size size) => pump(
          tester,
          Scaffold(
            appBar: AppBar(
              actions: [
                ViewerActions(
                  file: File('a.fas'),
                  kind: FileContentKind.alignment,
                ),
              ],
            ),
          ),
          size: size,
        );

    testWidgets('Phones keep File info and list the rest in a sheet',
        (tester) async {
      await pumpActions(tester, const Size(390, 844));
      expect(find.byKey(const ValueKey('viewer-action-info')), findsOneWidget);
      expect(find.byKey(const ValueKey('viewer-action-colors')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('viewer-actions-menu')));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerActionSheet), findsOneWidget);
      expect(find.byType(PopupMenuDivider), findsNothing);
      for (final String label in ['Send to tool', 'Colors', 'Guide']) {
        expect(find.text(label), findsOneWidget);
      }
      // Linux has no share sheet for files.
      expect(find.text('Share'), canShareFiles ? findsOneWidget : findsNothing);
      expect(find.text('File info'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(ViewerActionSheet),
          matching: find.byType(Divider),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Medium screens keep File info and put the rest in a menu',
        (tester) async {
      await pumpActions(tester, const Size(700, 900));
      expect(find.byKey(const ValueKey('viewer-action-info')), findsOneWidget);
      expect(find.byKey(const ValueKey('viewer-action-colors')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('viewer-actions-menu')));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerActionSheet), findsNothing);
      for (final String label in ['Send to tool', 'Colors', 'Guide']) {
        expect(find.text(label), findsOneWidget);
      }
      // Linux has no share sheet for files.
      expect(find.text('Share'), canShareFiles ? findsOneWidget : findsNothing);
      expect(find.byType(PopupMenuDivider), findsOneWidget);
    });
  });

  group('Send to tool', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('segui-send-');
    });

    tearDown(() => dir.delete(recursive: true));

    test('opens the tool with the file as its only input', () async {
      final File file = File(p.join(dir.path, 'locus.nex'));
      await file.writeAsString('#NEXUS\n');
      await sendToTool(
        container.read,
        file,
        const ToolTarget.alignment(AlignmentOperationType.trimming),
      );
      expect(container.read(tabSelectionProvider), alignmentToolTab);
      expect(
        container.read(alignmentOperationSelectionProvider),
        AlignmentOperationType.trimming,
      );
      final List<SegulInputFile> inputs =
          container.read(fileInputProvider).value!;
      expect(inputs.single.file.path, file.path);
    });

    test('sequence tools open the sequence tab', () async {
      final File file = File(p.join(dir.path, 'locus.fas'));
      await file.writeAsString('>a\nACGT\n');
      const ToolTarget target =
          ToolTarget.sequence(SequenceOperationType.translation);
      await sendToTool(container.read, file, target);
      expect(container.read(tabSelectionProvider), sequenceToolTab);
      expect(
        container.read(sequenceOperationSelectionProvider),
        SequenceOperationType.translation,
      );
      expect(target.label, 'Translate sequences');
    });

    test('tree tools open the tree tab with the tree as input', () async {
      final File file = File(p.join(dir.path, 'species.nwk'));
      await file.writeAsString('((a,b),c);\n');
      await sendToTool(
        container.read,
        file,
        const ToolTarget.tree(TreeOperationType.summary),
      );
      expect(container.read(tabSelectionProvider), treeToolTab);
      expect(
        container.read(treeOperationSelectionProvider),
        TreeOperationType.summary,
      );
      final SegulInputFile input =
          container.read(fileInputProvider).value!.single;
      expect(input.type, SegulType.phylogeneticTree);
    });

    test('genomic tools open the genomic tab', () async {
      final File file = File(p.join(dir.path, 'reads.fq.gz'));
      await file.writeAsString('');
      final ToolTarget target =
          toolTargetsFor(file, FileContentKind.text).single.targets.single;
      await sendToTool(container.read, file, target);
      expect(container.read(tabSelectionProvider), genomicToolTab);
      expect(
        container.read(genomicOperationSelectionProvider),
        GenomicOperationType.readSummary,
      );
      expect(
        container.read(fileInputProvider).value!.single.type,
        SegulType.genomicReads,
      );
    });

    test('a second input is labeled and keeps its type', () async {
      final File file = File(p.join(dir.path, 'loci.bed'));
      await file.writeAsString('chr1\t0\t10\n');
      final ToolTarget target =
          toolTargetsFor(file, FileContentKind.text).single.targets.single;
      expect(target.role, ToolInputRole.second);
      expect(target.inputLabel, 'As the BED file');
      await sendToTool(container.read, file, target);
      expect(
        container.read(genomicOperationSelectionProvider),
        GenomicOperationType.mafConversion,
      );
      expect(
        container.read(fileInputProvider).value!.single.type,
        SegulType.bed,
      );
    });

    test('targets follow what the viewer shows', () {
      List<String> titles(String name, FileContentKind kind) => [
            for (final ToolTargetGroup group
                in toolTargetsFor(File(p.join(dir.path, name)), kind))
              group.title,
          ];
      List<ToolTarget> targets(String name, FileContentKind kind) => [
            for (final ToolTargetGroup group
                in toolTargetsFor(File(p.join(dir.path, name)), kind))
              ...group.targets,
          ];
      expect(titles('locus.fas', FileContentKind.alignment), [
        'Alignment tools',
        'Sequence tools',
        'Tree tools',
        'Genomic tools',
      ]);
      // Contig summaries take FASTA only.
      expect(titles('locus.nex', FileContentKind.alignment), [
        'Alignment tools',
        'Sequence tools',
        'Tree tools',
      ]);
      expect(
        targets('locus.fas', FileContentKind.alignment),
        contains(const ToolTarget.tree(
          TreeOperationType.inference,
          inputType: sequenceTypeGroup,
        )),
      );
      expect(targets('species.nwk.gz', FileContentKind.tree), treeToolTargets);
      expect(
        targets('genes.part', FileContentKind.partition)
            .map((t) => t.alignment),
        [AlignmentOperationType.partition, AlignmentOperationType.split],
      );
      expect(
        targets('genome.maf.gz', FileContentKind.maf).map((t) => t.genomic),
        [GenomicOperationType.mafConversion, GenomicOperationType.mafSummary],
      );
      // Text, tables, and reports are view only.
      expect(targets('notes.txt', FileContentKind.text), isEmpty);
      expect(targets('summary.csv', FileContentKind.table), isEmpty);
      expect(targets('counts.tsv', FileContentKind.table), isEmpty);
      expect(targets('run_report.json', FileContentKind.runReport), isEmpty);
      // Tools read formats from the extension, so files opened in a picked
      // format stay in the viewer.
      expect(
        toolTargetsFor(
          File(p.join(dir.path, 'locus.aln')),
          FileContentKind.alignment,
          format: ViewerFormat.fasta,
        ),
        isEmpty,
      );
    });

    testWidgets('The tree viewer sends trees to tree tools only',
        (tester) async {
      await pump(
        tester,
        Scaffold(
          appBar: AppBar(
            actions: [
              ViewerActions(
                file: File(p.join(dir.path, 'species.nwk')),
                kind: FileContentKind.tree,
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('viewer-action-sendToTool')));
      await tester.pumpAndSettle();
      expect(find.byType(SendToToolSheet), findsOneWidget);
      expect(find.text('Tree tools'), findsOneWidget);
      expect(find.text('Summarize trees'), findsOneWidget);
      expect(find.text('Translate sequences'), findsNothing);
    });

    testWidgets('Tables have no Send to tool', (tester) async {
      await pump(
        tester,
        Scaffold(
          appBar: AppBar(
            actions: [
              ViewerActions(
                file: File(p.join(dir.path, 'summary.csv')),
                kind: FileContentKind.table,
              ),
            ],
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('viewer-action-sendToTool')),
        findsNothing,
      );
    });

    test('targets leave out tools that need a second file', () {
      expect(
        alignmentToolTargets.map((t) => t.alignment),
        isNot(contains(AlignmentOperationType.partition)),
      );
      expect(
        sequenceToolTargets.map((t) => t.sequence),
        isNot(contains(SequenceOperationType.addition)),
      );
    });
  });
}
