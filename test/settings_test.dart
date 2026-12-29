import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/settings/about.dart';
import 'package:segui/screens/settings/databases.dart';
import 'package:segui/screens/settings/settings.dart';
import 'package:segui/screens/settings/themes.dart';
import 'package:segui/screens/shared/motion.dart';
import 'package:segui/services/databases/rust_download.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/providers/databases.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
  });

  void setWindowSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  test('About art is bundled', () {
    // Asset keys always use POSIX separators.
    final List<String> parts = p.posix.split(AboutGull.asset);
    expect(File(p.joinAll(parts)).existsSync(), isTrue);
  });

  for (final (name, size, isCompact) in [
    ('phone', const Size(360, 1400), true),
    ('desktop', const Size(1000, 900), false),
  ]) {
    testWidgets('Theme choices fit and save on $name', (tester) async {
      setWindowSize(tester, size);
      final ProviderContainer container = ProviderContainer(
        overrides: [settingProvider.overrideWithValue(preferences)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const ThemeSettings(),
        ),
      ));
      await tester.pumpAndSettle();

      final Iterable<ThemeChoiceCard> cards =
          tester.widgetList(find.byType(ThemeChoiceCard));
      expect(cards.length, ThemeChoice.values.length);
      expect(cards.every((card) => card.isCompact == isCompact), isTrue);
      expect(
        cards.singleWhere((card) => card.isSelected).choice,
        ThemeChoice.system,
      );

      await tester.tap(find.text(ThemeChoice.dark.title));
      await tester.pumpAndSettle();
      expect(container.read(themeSettingProvider).value, ThemeMode.dark);
      expect(preferences.getString('themeMode'), 'dark');
      expect(
        tester
            .widgetList<ThemeChoiceCard>(find.byType(ThemeChoiceCard))
            .singleWhere((card) => card.isSelected)
            .choice,
        ThemeChoice.dark,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final (name, size, isSheet) in [
    ('phone', const Size(360, 800), true),
    ('desktop', const Size(1000, 800), false),
  ]) {
    for (final theme in [SeguiTheme.lightTheme(), SeguiTheme.darkTheme()]) {
      testWidgets(
          'About opens as a ${isSheet ? 'bottom sheet' : 'dialog'} on $name '
          'in ${theme.brightness.name} mode', (tester) async {
        setWindowSize(tester, size);
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppAbout(
                  context,
                  loadVersion: () async => SegulVersion(
                    name: 'segui',
                    version: '1.2.3',
                    buildNumber: '45',
                    apiVersion: '0.9.0',
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ));

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.byType(AboutGull), findsOneWidget);
        expect(
            find.byType(BottomSheet), isSheet ? findsOneWidget : findsNothing);
        expect(find.byType(Dialog), isSheet ? findsNothing : findsOneWidget);
        expect(find.text('v1.2.3'), findsOneWidget);
        expect(find.text('45'), findsOneWidget);
        expect(find.text('v0.9.0'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(AboutSheet), findsNothing);
      });
    }
  }

  testWidgets('About shows dashes when versions cannot be read',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AboutSheet(loadVersion: () => Future.error(StateError('none'))),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('—'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reduce motion saves and turns off animations', (tester) async {
    setWindowSize(tester, const Size(1000, 1400));
    final ProviderContainer container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);
    bool? disabled;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        builder: (context, child) => ReduceMotionScope(child: child!),
        home: Scaffold(
          body: Column(
            children: [
              const Expanded(child: ThemeSettingView()),
              Builder(builder: (context) {
                disabled = MediaQuery.disableAnimationsOf(context);
                return const SizedBox.shrink();
              }),
            ],
          ),
        ),
      ),
    ));
    expect(disabled, isFalse);
    await tester.scrollUntilVisible(find.text('Reduce motion'), 200);
    await tester.tap(find.text('Reduce motion'));
    await tester.pumpAndSettle();
    expect(disabled, isTrue);
    expect(preferences.getBool('reduceMotion'), isTrue);
    expect(container.read(reduceMotionProvider), isTrue);
  });

  testWidgets('Reduce motion follows the device setting', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    setWindowSize(tester, const Size(1000, 1400));
    await tester.pumpWidget(ProviderScope(
      overrides: [settingProvider.overrideWithValue(preferences)],
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const Scaffold(body: ThemeSettingView()),
      ),
    ));
    await tester.scrollUntilVisible(find.text('Reduce motion'), 200);
    final SwitchListTile tile = tester.widget(find.byType(SwitchListTile));
    expect(tile.value, isTrue);
    expect(tile.onChanged, isNull);
    expect(find.textContaining('Your device reduces motion'), findsOneWidget);
  });

  testWidgets('NCBI API key saves, toggles visibility, and clears',
      (tester) async {
    setWindowSize(tester, const Size(1000, 900));
    final ProviderContainer container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const DatabaseSettings(),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'NCBI API key'),
      ' test_ncbi_key_42 ',
    );
    await tester.pump();
    expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText, isTrue);

    await tester.tap(find.byTooltip('Show key'));
    await tester.pump();
    expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText, isFalse);

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(preferences.getString('ncbiApiKey'), 'test_ncbi_key_42');
    expect(container.read(ncbiApiKeyProvider), 'test_ncbi_key_42');
    expect(find.text('Saved on this device'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Clear'));
    await tester.pumpAndSettle();
    expect(preferences.getString('ncbiApiKey'), isNull);
    expect(container.read(ncbiApiKeyProvider), isEmpty);
    expect(find.text('Saved on this device'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Maximum connections start at the limit and are saved',
      (tester) async {
    setWindowSize(tester, const Size(1000, 900));
    final ProviderContainer container = ProviderContainer(
      overrides: [
        settingProvider.overrideWithValue(preferences),
        connectionLimitProvider.overrideWithValue(8),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const DatabaseSettings(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(container.read(maxConnectionsProvider), 8);
    expect(find.text('8'), findsOneWidget);

    // The middle of 1 to 8 rounds to a whole step.
    await tester.tap(find.byType(Slider));
    await tester.pumpAndSettle();
    final int chosen = container.read(maxConnectionsProvider);
    expect(chosen, inInclusiveRange(4, 5));
    expect(preferences.getInt('downloadConnections'), chosen);
    expect(find.text('$chosen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('Maximum connections', () {
    Future<ProviderContainer> containerWith(
      Map<String, Object> saved, {
      int limit = 8,
    }) async {
      SharedPreferences.setMockInitialValues(saved);
      final ProviderContainer container = ProviderContainer(overrides: [
        settingProvider
            .overrideWithValue(await SharedPreferences.getInstance()),
        connectionLimitProvider.overrideWithValue(limit),
      ]);
      addTearDown(container.dispose);
      return container;
    }

    for (final (String mode, int desktop, int phone) in [
      ('auto', 8, 4),
      ('conservative', 4, 2),
      ('single', 1, 1),
    ]) {
      test('carry over the $mode mode', () async {
        final saved = {'downloadConcurrency': mode};
        expect(
            (await containerWith(saved)).read(maxConnectionsProvider), desktop);
        expect(
          (await containerWith(saved, limit: 4)).read(maxConnectionsProvider),
          phone,
        );
      });
    }

    test('stay between one and the limit', () async {
      final container = await containerWith(
        {'downloadConnections': 20, 'downloadConcurrency': 'single'},
      );
      expect(container.read(maxConnectionsProvider), 8);
      await container.read(maxConnectionsProvider.notifier).set(0);
      expect(container.read(maxConnectionsProvider), 1);
    });

    test('reach the download', () async {
      final container = await containerWith({'downloadConnections': 3});
      final handle = container.read(downloadHandleFactoryProvider)(
        records: const [],
        options: const DownloadOptions(),
        trimsToFrame: false,
        root: Directory('unused'),
        takenNames: const {},
      );
      expect((handle as RustDownloadHandle).maxConnections, 3);
    });
  });

  testWidgets('Settings exposes Databases page on desktop', (tester) async {
    setWindowSize(tester, const Size(1200, 900));
    final ProviderContainer container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const SettingMenu(isFromNavigationDrawer: true),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('Databases'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'NCBI API key'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Large screen settings drawer renders all pages without overflow',
      (tester) async {
    setWindowSize(tester, const Size(1200, 900));
    final ProviderContainer container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: LargeScreenSettings(pages: SettingsPage.values),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('Folder access'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (String layout, Size size) in const [
    ('Side panel', Size(1300, 900)),
    ('List', Size(700, 1400)),
  ]) {
    testWidgets('$layout has the settings in the same order', (tester) async {
      setWindowSize(tester, size);
      final ProviderContainer container = ProviderContainer(
        overrides: [settingProvider.overrideWithValue(preferences)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const SettingMenu(isFromNavigationDrawer: true),
        ),
      ));
      await tester.pumpAndSettle();
      double top(String title) => tester.getTopLeft(find.text(title).first).dy;
      final List<double> tops = [
        for (final String title in [
          'Theme',
          'Colors',
          'Timescale',
          'Data usage',
          'Databases',
          'Run history',
          'Reproducibility',
          'Logs',
        ])
          top(title),
      ];
      expect(tops, [...tops]..sort());
      expect(tops.toSet(), hasLength(tops.length));
      expect(tester.takeException(), isNull);
    });
  }
}
