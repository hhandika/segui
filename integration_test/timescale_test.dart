// Checks the timescale settings that come from SEGUL. Run on a native
// target:
//
//   flutter test integration_test/timescale_test.dart -d linux
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as bridge;
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/frb_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _timeTree = '((A[&height=0]:20,B[&height=0]:20)[&height=20]:40,'
    'C[&height=0]:60)[&height=60];';

// Keeps the tray in memory, so the test never writes to the saved one.
class _MemoryTray extends FigureTray {
  @override
  Map<String, FigureSource> build() => const {};
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => RustLibraryService.init());

  tearDownAll(RustLib.dispose);

  test('toggling ranks keeps them coarse to fine', () {
    TimescaleSettings settings = const TimescaleSettings();
    expect(settings.isAuto, isTrue);
    settings =
        settings.toggleRank(TimescaleRank.age).toggleRank(TimescaleRank.epoch);
    expect(settings.ranks, [TimescaleRank.epoch, TimescaleRank.age]);
    settings = settings.toggleRank(TimescaleRank.age);
    expect(settings.ranks, [TimescaleRank.epoch]);
    settings = settings.toggleRank(TimescaleRank.epoch);
    expect(settings.isAuto, isTrue);
  });

  test('labels match segul view tree', () {
    expect(timescaleRankLabel(rank: TimescaleRank.subPeriod), 'Sub-period');
    expect(
      timescaleThemeLabel(theme: TimescaleThemeKind.icsAccessible),
      'ICS, colorblind friendly',
    );
    expect(
      timescaleUnitLabel(unit: TimescaleAgeUnit.ka),
      'Thousand years (ka)',
    );
  });

  testWidgets('Dated trees keep their timescale in the composer',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Directory dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('segui-timescale-'),
    ))!;
    addTearDown(() => dir.delete(recursive: true));
    final String path = p.join(dir.path, 'dated.nwk');
    await tester.runAsync(() => File(path).writeAsString(_timeTree));
    final TreeViewData data =
        (await tester.runAsync(() => loadTreeView(path, 0)))!;
    addTearDown(data.dispose);
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingProvider.overrideWithValue(preferences),
          figureTrayProvider.overrideWith(_MemoryTray.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: TreeExplorer(
              fileName: p.basename(path),
              path: path,
              data: data,
            ),
          ),
        ),
      ),
    );
    for (int i = 0; i < 50 && find.text('Cite').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    expect(find.text('Cite'), findsOneWidget);
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
    await tester.tap(find.byTooltip('Add to composer'));
    for (int i = 0; i < 50 && container.read(figureTrayProvider).isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    // It goes onto the current page too.
    expect(
      container.read(figureComposerProvider).currentPage.panels,
      hasLength(1),
    );
    final String recipe = container.read(figureRecipeJsonProvider);
    expect(recipe, contains('Paleogene'));
    expect(recipe, contains('Ruler'));
    final pages = (await tester.runAsync(
      () => bridge.renderFigurePreview(recipe: recipe, scale: 1.5),
    ))!;
    expect(pages, hasLength(1));
  });
}
