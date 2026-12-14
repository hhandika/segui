import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/figure_composer/composer_page.dart';
import 'package:segui/screens/figure_composer/composer_toolbar.dart';
import 'package:segui/screens/figure_composer/figure_tray.dart';
import 'package:segui/screens/figure_composer/inspector.dart';
import 'package:segui/screens/home/components/navigation.dart';
import 'package:segui/screens/home/large_screen.dart';
import 'package:segui/screens/home/more_page.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/export.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/viewers/send_to_tool.dart';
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

    testWidgets('Rail shows Figures below Run without a count', (tester) async {
      await pump(tester, const LargeScreenView());
      addToTray();
      await tester.pumpAndSettle();
      final Finder figures = find.byType(FigureComposerButton);
      expect(figures, findsOneWidget);
      expect(
        tester.getTopLeft(figures).dy,
        greaterThan(tester.getTopLeft(find.byType(RunButton)).dy),
      );
      expect(
        find.descendant(of: figures, matching: find.byType(Badge)),
        findsNothing,
      );
    });

    testWidgets('Drawer shows Figures after Run', (tester) async {
      addToTray();
      await pump(tester, const LargeScreenView(), size: const Size(1600, 1000));
      final Finder figures = find.byType(FigureComposerMenuTile);
      expect(figures, findsOneWidget);
      expect(
        tester.getTopLeft(figures).dy,
        greaterThan(tester.getTopLeft(find.byType(RunMenuTile)).dy),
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
      expect(find.text('Saved figures'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(container.read(figureTrayProvider), isEmpty);
    });
  });

  group('Composer top panel', () {
    int pageSettingsPresses = 0;
    final List<FigureComposerMenu> menus = [];

    setUp(() {
      pageSettingsPresses = 0;
      menus.clear();
    });

    Widget topPanel() => Scaffold(
          body: FigureComposerTopPanel(
            header: FigureComposerHeader(
              isTrayShown: false,
              isSettingsShown: true,
              onUndo: () {},
              onMenu: menus.add,
              onExport: () {},
              onTray: () {},
              onSettings: () {},
            ),
            isPageSettingsShown: false,
            onPageSettings: () => pageSettingsPresses++,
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

    testWidgets('groups pages, page settings, and view apart', (tester) async {
      await pump(tester, topPanel(), size: const Size(1200, 600));
      for (final String label in ['Pages', 'Page', 'View']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('viewer-toolbar-divider')),
          findsNWidgets(2));
      expect(find.byKey(const ValueKey('color-vision-button')), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.textContaining('A4 portrait'), findsOneWidget);
      // Page size and grid moved to the page settings.
      expect(find.byType(FigurePageSizeControl), findsNothing);
      await tester
          .tap(find.byKey(const ValueKey('figure-page-settings-toggle')));
      expect(pageSettingsPresses, 1);
    });

    testWidgets('tapping the name renames the figure', (tester) async {
      await pump(tester, topPanel(), size: const Size(1200, 600));
      await tester.tap(find.byKey(const ValueKey('figure-name')));
      expect(menus, [FigureComposerMenu.rename]);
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
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      // A4 portrait becomes a custom page of the same size.
      expect(find.text('210'), findsOneWidget);
      expect(find.text('297'), findsOneWidget);
      await tester.tap(find.byTooltip('Landscape'));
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
      expect(find.textContaining('297 × 210 mm'), findsOneWidget);
    });

    testWidgets('grid steppers change the current page', (tester) async {
      await pump(tester, withSettings(), size: const Size(1200, 900));
      await tester.tap(find.byTooltip('More columns'));
      await tester.pumpAndSettle();
      expect(container.read(figureComposerProvider).currentPage.columns, 3);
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

    testWidgets('phone page setup sheet holds size and grid', (tester) async {
      await pump(tester, phoneHeader(), size: const Size(390, 844));
      await tester.tap(find.byTooltip('Page settings'));
      await tester.pumpAndSettle();
      expect(find.byType(FigurePageSizeControl), findsOneWidget);
      expect(find.byType(FigureGridControl), findsOneWidget);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('figure-custom-width')), findsOneWidget);
      expect(tester.takeException(), isNull);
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
                ViewerActions(file: File('a.fas'), canSendToTool: true),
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
