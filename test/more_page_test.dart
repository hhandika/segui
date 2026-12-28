import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/home/more_page.dart';
import 'package:segui/screens/run/run_page.dart';
import 'package:segui/screens/settings/reproducibility.dart';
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

  testWidgets('More shows shortcuts, quick settings, and settings pages',
      (tester) async {
    await pump(tester);
    for (final String title in ['Viewer', 'Run', 'Colors', 'Logs', 'Guide']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Open files to view'), findsOneWidget);
    expect(find.byType(ReduceMotionTile), findsOneWidget);
    // Viewer sits under Trees, beside Download, with Composer below both.
    expect(
      tester.getTopLeft(find.text('Viewer')).dy,
      greaterThan(tester.getTopLeft(find.text('Trees')).dy),
    );
    final Rect viewer = tester.getRect(find.byType(ViewerShortcutTile));
    final Rect composer =
        tester.getRect(find.byKey(const ValueKey('more-figures-tile')));
    final Rect download = tester.getRect(find.byType(DownloadShortcutTile));
    expect(download.top, viewer.top);
    expect(download.left, greaterThan(viewer.right));
    expect(composer.top, greaterThan(viewer.bottom));
    expect(composer.left, viewer.left);
    expect(composer.right, download.right);
    // Grid rows: Run beside Colors, then Logs beside Guide.
    final double runRow = tester.getTopLeft(find.text('Run')).dy;
    expect(runRow, greaterThan(tester.getTopLeft(find.text('Viewer')).dy));
    expect(tester.getTopLeft(find.text('Colors')).dy, runRow);
    expect(
      tester.getTopLeft(find.text('Logs')).dy,
      tester.getTopLeft(find.text('Guide')).dy,
    );
    expect(tester.getTopLeft(find.text('Logs')).dy, greaterThan(runRow));
    // The settings list starts below the fold.
    for (final String title in ['Data usage', 'Reproducibility', 'About']) {
      await tester.scrollUntilVisible(
        find.text(title),
        100,
        scrollable: find.byType(Scrollable).first,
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
    await pump(tester);
    await tester.scrollUntilVisible(
      find.text('Reproducibility'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Reproducibility'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reproducibility'));
    await tester.pumpAndSettle();
    expect(find.byType(ReproducibilitySettings), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Theme changes in place', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(container.read(themeSettingProvider).value, ThemeMode.dark);
  });

  testWidgets('Reduce motion switches in place', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Reduce motion'));
    await tester.pumpAndSettle();
    expect(container.read(reduceMotionProvider), isTrue);
  });
}
