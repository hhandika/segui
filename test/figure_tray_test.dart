import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/figure_tray.dart';
import 'package:segui/screens/figure_composer/info_sheet.dart';
import 'package:segui/screens/figure_composer/saved_figures.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

FigureSource _tree(String name, String path) => FigureSource({
      'kind': 'tree',
      'path': path,
      'name': name,
      'settings': <String, dynamic>{},
    });

/// Holds the saved tray in memory and reads it once [ready] completes.
class _SlowLibrary extends FigureLibrary {
  _SlowLibrary(this.saved);

  Map<String, FigureSource> saved;
  final Completer<void> ready = Completer<void>();

  @override
  Future<Map<String, FigureSource>> readTray() async {
    await ready.future;
    return saved;
  }

  @override
  Future<void> writeTray(Map<String, FigureSource> sources) async {
    saved = sources;
  }
}

void main() {
  late ProviderContainer container;
  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(overrides: [
      settingProvider.overrideWithValue(preferences),
    ]);
    dir = await Directory.systemTemp.createTemp('segui_tray_');
  });

  tearDown(() async {
    container.dispose();
    await dir.delete(recursive: true);
  });

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(400, 1600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('Tray provider', () {
    test('renames, replaces, and removes items in place', () {
      final FigureTray tray = container.read(figureTrayProvider.notifier);
      final String a = tray.add(_tree('A', 'a.nwk'));
      final String b = tray.add(_tree('B', 'b.nwk'));
      final String c = tray.add(_tree('C', 'c.nwk'));
      tray.rename(b, 'Renamed');
      Map<String, FigureSource> state = container.read(figureTrayProvider);
      expect(state.keys, [a, b, c]);
      expect(state[b]!.name, 'Renamed');
      expect(state[b]!.path, 'b.nwk');
      tray.replace(a, _tree('A', 'moved.nwk'));
      expect(container.read(figureTrayProvider)[a]!.path, 'moved.nwk');
      tray.removeAll([a, c]);
      state = container.read(figureTrayProvider);
      expect(state.keys, [b]);
    });

    test('keeps saved items when others are added before they load', () async {
      final _SlowLibrary library = _SlowLibrary({
        'tree-1': _tree('Saved', 'saved.nwk'),
        'tree-3': _tree('Same', 'same.nwk'),
      });
      final ProviderContainer slow = ProviderContainer(overrides: [
        figureTrayProvider.overrideWith(() => FigureTray(library)),
      ]);
      addTearDown(slow.dispose);
      final FigureTray tray = slow.read(figureTrayProvider.notifier);
      expect(tray.add(_tree('New', 'new.nwk')), 'tree-1');
      tray.add(_tree('Second', 'second.nwk'));
      tray.add(_tree('Same', 'same.nwk'));
      library.ready.complete();
      await pumpEventQueue();
      final Map<String, FigureSource> state = slow.read(figureTrayProvider);
      expect(
        state.map((id, source) => MapEntry(id, source.name)),
        {
          'tree-1': 'Saved',
          'tree-3': 'Same',
          'tree-4': 'New',
          'tree-2': 'Second',
        },
      );
      expect(library.saved, state);
    });

    test('marks items whose file is not found', () async {
      final String found = p.join(dir.path, 'found.nwk');
      await File(found).writeAsString('(a,b);');
      final FigureTray tray = container.read(figureTrayProvider.notifier);
      final String ok = tray.add(_tree('Found', found));
      final String gone = tray.add(_tree('Gone', p.join(dir.path, 'gone.nwk')));
      final String chart = tray.add(const FigureSource({'kind': 'chart'}));
      final Set<String> missing =
          await container.read(figureTrayMissingProvider.future);
      expect(missing, {gone});
      expect(missing, isNot(contains(ok)));
      expect(missing, isNot(contains(chart)));
    });

    test('titles show the count only past five', () {
      expect(figureListTitle(5, 'items'), '');
      expect(figureListTitle(6, 'items'), '6 items');
      expect(figureListTitle(3, 'items', missing: 1), '1 missing');
      expect(figureListTitle(8, 'items', missing: 2), '8 items · 2 missing');
    });

    test('matches names and file names ignoring case', () {
      expect(matchesFigureQuery('', 'Tree'), isTrue);
      expect(matchesFigureQuery('rodent', 'Rodent ML tree'), isTrue);
      expect(
        matchesFigureQuery('CONCAT', 'Tree', p.join('data', 'concat.nwk')),
        isTrue,
      );
      expect(
          matchesFigureQuery('data', 'Tree', p.join('data', 'x.nwk')), isFalse);
    });
  });

  group('Tray section', () {
    testWidgets('shows missing files and removes them by selection',
        (tester) async {
      // Real file checks don't finish under the test clock; the provider
      // test covers them.
      container.dispose();
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      container = ProviderContainer(overrides: [
        settingProvider.overrideWithValue(preferences),
        figureTrayMissingProvider.overrideWith((ref) async => {
              for (final e in ref.watch(figureTrayProvider).entries)
                if (e.value.name == 'Gone') e.key,
            }),
      ]);
      final FigureTray tray = container.read(figureTrayProvider.notifier);
      tray.add(_tree('Found', p.join(dir.path, 'found.nwk')));
      tray.add(_tree('Gone', p.join(dir.path, 'gone.nwk')));
      await pump(tester, const FigureTraySection());
      expect(find.text('1 missing'), findsOneWidget);
      expect(find.text('File not found · gone.nwk'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('figure-list-select')));
      await tester.pumpAndSettle();
      expect(find.byType(Checkbox), findsNWidgets(2));
      await tester.tap(find.text('Missing'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('figure-tray-remove-selected')));
      await tester.pumpAndSettle();
      expect(
        container.read(figureTrayProvider).values.map((s) => s.name),
        ['Found'],
      );
      // Removing ends selection.
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('renames an item from its menu', (tester) async {
      final String id = container
          .read(figureTrayProvider.notifier)
          .add(_tree('Old', 'a.nwk'));
      await pump(tester, const FigureTraySection());
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'New name');
      await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
      await tester.pumpAndSettle();
      expect(container.read(figureTrayProvider)[id]!.name, 'New name');
      expect(find.text('New name'), findsOneWidget);
    });

    testWidgets('searches only long trays', (tester) async {
      final FigureTray tray = container.read(figureTrayProvider.notifier);
      for (int i = 0; i < figureListSearchMin; i++) {
        tray.add(_tree('Tree $i', 't$i.nwk'));
      }
      await pump(tester, const FigureTraySection());
      expect(find.byKey(const ValueKey('figure-tray-search')), findsNothing);
      tray.add(_tree('Rodent', 'rodent.nwk'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('figure-tray-search')), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('figure-tray-search')), 'rod');
      await tester.pumpAndSettle();
      expect(find.text('Rodent'), findsOneWidget);
      expect(find.text('Tree 1'), findsNothing);
      // All picks only the matches.
      await tester.tap(find.byKey(const ValueKey('figure-list-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
    });
  });

  group('Row menu', () {
    Color? textColor(WidgetTester tester, String label) =>
        tester.widget<Text>(find.text(label)).style?.color;

    testWidgets('pops up with icons and a red Remove on wide screens',
        (tester) async {
      container.read(figureTrayProvider.notifier).add(_tree('A', 'a.nwk'));
      await pump(tester, const FigureTraySection(),
          size: const Size(1200, 900));
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.byIcon(Icons.link_rounded), findsOneWidget);
      expect(find.byType(PopupMenuDivider), findsOneWidget);
      final Color error =
          Theme.of(tester.element(find.text('Remove'))).colorScheme.error;
      expect(textColor(tester, 'Remove'), error);
      expect(textColor(tester, 'Rename'), isNot(error));
      // Remove comes last, after the divider.
      expect(
        tester.getTopLeft(find.text('Remove')).dy,
        greaterThan(tester.getTopLeft(find.byType(PopupMenuDivider)).dy),
      );
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(container.read(figureTrayProvider), isEmpty);
    });

    for (final (String name, Size size) in [
      ('a dialog on wide screens', const Size(1200, 900)),
      ('a sheet on phones', const Size(390, 844)),
    ]) {
      testWidgets('shows Info in $name', (tester) async {
        // Real file checks don't finish under the test clock.
        container.dispose();
        final SharedPreferences preferences =
            await SharedPreferences.getInstance();
        container = ProviderContainer(overrides: [
          settingProvider.overrideWithValue(preferences),
          figureTrayMissingProvider.overrideWith(
            (ref) async => ref.watch(figureTrayProvider).keys.toSet(),
          ),
        ]);
        final String path = p.join('missing', 'a.nwk');
        container.read(figureTrayProvider.notifier).add(_tree('A', path));
        await pump(tester, const FigureTraySection(), size: size);
        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Info'));
        await tester.pumpAndSettle();
        final Finder sheet = find.byType(FigureSourceInfoSheet);
        for (final String text in ['Tree', 'File not found', 'missing']) {
          expect(
            find.descendant(of: sheet, matching: find.text(text)),
            findsOneWidget,
          );
        }
        expect(
          find.byType(Dialog),
          size.width > 600 ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('opens a sheet on phones', (tester) async {
      container.read(figureTrayProvider.notifier).add(_tree('A', 'a.nwk'));
      await pump(tester, const FigureTraySection(), size: const Size(390, 844));
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(PopupMenuDivider), findsNothing);
      expect(find.byIcon(Icons.remove_circle_outline_rounded), findsOneWidget);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(container.read(figureTrayProvider), isEmpty);
    });
  });

  group('Saved section', () {
    testWidgets('selects saved figures and searches long lists',
        (tester) async {
      final List<SavedFigure> figures = [
        for (int i = 0; i <= figureListSearchMin; i++)
          SavedFigure(
            path: p.join(dir.path, 'figure_$i.json'),
            name: i == 0 ? 'Rodent plate' : 'Figure $i',
            modified: DateTime(2026, 12, 1),
            pages: 1,
            panels: 2,
          ),
      ];
      container.dispose();
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      container = ProviderContainer(overrides: [
        settingProvider.overrideWithValue(preferences),
        savedFiguresProvider.overrideWith((ref) async => figures),
      ]);
      await pump(tester, const SavedFiguresSection());
      expect(find.text('${figures.length} figures'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('saved-figures-search')), 'rodent');
      await tester.pumpAndSettle();
      expect(find.text('Rodent plate'), findsOneWidget);
      expect(find.text('Figure 1'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('figure-list-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rodent plate'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('saved-figures-delete-selected')));
      await tester.pumpAndSettle();
      expect(find.text('Delete 1 figure?'), findsOneWidget);
    });
  });
}
