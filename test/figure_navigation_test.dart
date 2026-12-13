import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/figure_tray.dart';
import 'package:segui/screens/home/components/navigation.dart';
import 'package:segui/screens/home/large_screen.dart';
import 'package:segui/screens/home/more_page.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/figures/recipe.dart';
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
    testWidgets('Rail hides Figures while the tray is empty', (tester) async {
      await pump(tester, const LargeScreenView());
      expect(find.byType(FigureComposerButton), findsNothing);
    });

    testWidgets('Rail shows Figures below Run with the tray count',
        (tester) async {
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
        find.descendant(of: figures, matching: find.text('1')),
        findsOneWidget,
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
      expect(find.text('Figures'), findsNothing);
      addToTray();
      await tester.pumpAndSettle();
      final Finder figures = find.byKey(const ValueKey('more-figures-tile'));
      expect(figures, findsOneWidget);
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

  group('Viewer actions', () {
    test('groups leave out empty groups', () {
      expect(
        viewerActionGroups(canSendToTool: false, hasFigures: false),
        [
          [ViewerAction.colors, ViewerAction.share, ViewerAction.guide],
          [ViewerAction.info],
        ],
      );
      expect(
        viewerActionGroups(canSendToTool: true, hasFigures: true).first,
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
      expect(
        find.byKey(const ValueKey('viewer-action-figures')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('viewer-action-colors')),
        findsOneWidget,
      );
      expect(
          find.byKey(const ValueKey('viewer-action-divider')), findsOneWidget);
      addToTray();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('viewer-action-figures')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('viewer-action-divider')),
          findsNWidgets(2));
    });

    testWidgets('Phones keep File info and put the rest in a menu',
        (tester) async {
      await pump(
        tester,
        Scaffold(
          appBar: AppBar(
            actions: [ViewerActions(file: File('a.fas'), canSendToTool: true)],
          ),
        ),
        size: const Size(390, 844),
      );
      expect(find.byKey(const ValueKey('viewer-action-info')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('viewer-action-colors')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('viewer-actions-menu')));
      await tester.pumpAndSettle();
      for (final String label in ['Send to tool', 'Colors', 'Share', 'Guide']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('File info'), findsNothing);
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
