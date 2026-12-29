import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/home/more_page.dart';
import 'package:segui/screens/run/run_page.dart';
import 'package:segui/screens/settings/reproducibility.dart';
import 'package:segui/screens/settings/settings.dart';
import 'package:segui/screens/settings/themes.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/viewer.dart';
import 'package:segui/services/viewers/viewer_files.dart';
import 'package:segui/styles/themes.dart';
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

  tearDown(() => container.dispose());

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const Scaffold(body: MorePage()),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openSettings(WidgetTester tester) async {
    await pump(tester);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingMenu), findsOneWidget);
  }

  testWidgets('More lists its tiles in the order of the rail', (tester) async {
    await pump(tester);
    Rect tile(String title) =>
        tester.getRect(find.widgetWithText(MoreShortcutTile, title));
    double above = tile('Trees').bottom;
    for (final (String left, String right) in [
      ('Viewer', 'Composer'),
      ('Download', 'Run'),
      ('Colors', 'Settings'),
    ]) {
      expect(tile(left).top, greaterThan(above));
      expect(tile(right).top, tile(left).top);
      expect(tile(right).left, greaterThan(tile(left).right));
      expect(tile(right).width, tile(left).width);
      above = tile(left).bottom;
    }
    // The guide leaves the app, so it stands apart and says so.
    final Rect guide = tile('Guide');
    expect(guide.top - above,
        greaterThan(tile('Colors').top - tile('Run').bottom));
    expect(guide.width, tile('Trees').width);
    expect(find.byIcon(Icons.open_in_new_rounded), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(GuideShortcutTile),
        matching: find.byTooltip('Opens in browser'),
      ),
      findsOneWidget,
    );
    expect(find.text('Logs'), findsNothing);
    expect(find.text('Open files to view'), findsOneWidget);
    // Settings have their own page.
    expect(find.byType(ReduceMotionTile), findsNothing);
    expect(find.text('Data usage'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings opens every settings page', (tester) async {
    await openSettings(tester);
    // More has its own tile for these.
    expect(find.text('Colors'), findsNothing);
    for (final String title in [
      'Timescale',
      'Data usage',
      'Databases',
      'Run history',
      'Reproducibility',
      'Logs',
      'About',
    ]) {
      await tester.scrollUntilVisible(
        find.text(title),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(title), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('The Run shortcut opens the Run page', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Run'));
    await tester.pumpAndSettle();
    expect(find.byType(RunPage), findsOneWidget);
    expect(find.text('Open a report or workflow'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('The viewer shortcut counts recent files', (tester) async {
    container
        .read(viewerRecentsProvider.notifier)
        .record(const ViewerRecent(path: 'a.fas', isFolder: false));
    await pump(tester);
    expect(find.text('1 recent'), findsOneWidget);
  });

  testWidgets('Reproducibility opens its settings', (tester) async {
    await openSettings(tester);
    await tester.scrollUntilVisible(
      find.text('Reproducibility'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.text('Reproducibility'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reproducibility'));
    await tester.pumpAndSettle();
    expect(find.byType(ReproducibilitySettings), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Theme changes in place', (tester) async {
    await openSettings(tester);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(container.read(themeSettingProvider).value, ThemeMode.dark);
  });

  testWidgets('Reduce motion switches in place', (tester) async {
    await openSettings(tester);
    await tester.tap(find.text('Reduce motion'));
    await tester.pumpAndSettle();
    expect(container.read(reduceMotionProvider), isTrue);
  });
}
