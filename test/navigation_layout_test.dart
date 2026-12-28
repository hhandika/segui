import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/home/components/navigation.dart';
import 'package:segui/screens/home/large_screen.dart';
import 'package:segui/screens/settings/settings.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
  });

  tearDown(() {
    container.dispose();
  });

  Future<void> pumpAt(
    WidgetTester tester,
    double width, {
    double height = 1000,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: LargeScreenView()),
    ));
    await tester.pumpAndSettle();
  }

  for (final double width in [1000, 1200, 1599]) {
    testWidgets('Navigation is a rail at $width px', (tester) async {
      await pumpAt(tester, width);
      expect(find.byType(MediumScreenRail), findsOneWidget);
      expect(find.byType(ExpandedScreenDrawer), findsNothing);
    });
  }

  testWidgets('Rail shows Run below Viewer', (tester) async {
    await pumpAt(tester, 1000);
    final Offset viewer = tester.getCenter(find.byType(ViewerButton));
    final Offset run = tester.getCenter(find.byType(RunButton));
    expect(run.dx, viewer.dx);
    expect(run.dy, greaterThan(viewer.dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Rail and drawer show Download below Composer', (tester) async {
    await pumpAt(tester, 1000);
    expect(
      tester.getCenter(find.byType(DownloadButton)).dy,
      greaterThan(tester.getCenter(find.byType(FigureComposerButton)).dy),
    );
    await pumpAt(tester, 1600);
    expect(
      tester.getCenter(find.byType(DownloadMenuTile)).dy,
      greaterThan(tester.getCenter(find.byType(FigureComposerMenuTile)).dy),
    );
  });

  testWidgets('Rail keeps Settings and About below Run', (tester) async {
    await pumpAt(tester, 1000);
    expect(find.text('Viewer'), findsOneWidget);
    expect(find.text('Run'), findsOneWidget);
    final double run = tester.getBottomLeft(find.byType(RunButton)).dy;
    final double settings = tester.getTopLeft(find.byType(SettingButtons)).dy;
    final double about = tester.getTopLeft(find.byType(AboutIconButton)).dy;
    expect(settings, greaterThan(run));
    expect(about, greaterThan(settings));
  });

  testWidgets('Rail fits a short window', (tester) async {
    await pumpAt(tester, 1000, height: 480);
    expect(find.byType(SettingButtons), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Drawer groups Viewer and Run apart from Settings',
      (tester) async {
    await pumpAt(tester, 1600);
    final double tools = tester.getTopLeft(find.text('Tools')).dy;
    final double workspace = tester.getTopLeft(find.text('Workspace')).dy;
    final double trees = tester.getTopLeft(find.text('Trees')).dy;
    final double run = tester.getBottomLeft(find.byType(RunMenuTile)).dy;
    final double settings = tester.getTopLeft(find.byType(SettingMenuTile)).dy;
    expect(trees, inInclusiveRange(tools, workspace));
    expect(tester.getTopLeft(find.byType(ViewerMenuTile)).dy,
        greaterThan(workspace));
    expect(settings, greaterThan(run));
    expect(find.byType(AboutMenuTile), findsOneWidget);
  });

  testWidgets('Navigation is a drawer on extra-large windows', (tester) async {
    await pumpAt(tester, 1600);
    expect(find.byType(ExpandedScreenDrawer), findsOneWidget);
    expect(find.byType(MediumScreenRail), findsNothing);
    expect(find.byType(RunMenuTile), findsOneWidget);
  });

  testWidgets('Menu button expands the rail on a large window', (tester) async {
    await pumpAt(tester, 1200);
    await tester.tap(find.byIcon(Icons.menu_open_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(ExpandedScreenDrawer), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
