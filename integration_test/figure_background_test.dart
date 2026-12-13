// Custom backgrounds on a native target: the tree viewer draws on them,
// the export sheet starts with them, and exported and composed figures
// are filled with them.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/figure_background.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as bridge;
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/src/rust/frb_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _newick = '((A:0.1,B:0.2)90:0.3,(C:0.15,D:0.25)75:0.2,E:0.4);';
const int _navy = 0xFF102040;

// RGBA of the top-left pixel of [png].
Future<List<int>> _corner(Uint8List png) async {
  final ui.Codec codec = await ui.instantiateImageCodec(png);
  final ui.Image image = (await codec.getNextFrame()).image;
  final ByteData data =
      (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  image.dispose();
  codec.dispose();
  return [for (int i = 0; i < 4; i++) data.getUint8(i)];
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late String treePath;

  setUpAll(() async => RustLibraryService.init());

  tearDownAll(RustLib.dispose);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('segui-background-');
    treePath = p.join(dir.path, 'genes.nwk');
    await File(treePath).writeAsString(_newick);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  testWidgets('The tree viewer draws and exports on its background',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final TreeViewData data =
        await tester.runAsync(() => loadTreeView(treePath, 0)) as TreeViewData;
    addTearDown(data.dispose);
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          theme: ThemeData.light(),
          home: Scaffold(
            body: TreeExplorer(
              fileName: p.basename(treePath),
              path: treePath,
              data: data,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
    container.read(treeViewStyleProvider.notifier).update(
          container
              .read(treeViewStyleProvider)
              .copyWith(background: () => _navy),
        );
    await tester.pumpAndSettle();
    final FigureBackgroundTheme area =
        tester.widget(find.byType(FigureBackgroundTheme));
    expect(area.color, const Color(_navy));
    // A navy background reads with a dark theme, though the app is light.
    final BuildContext canvas = tester.element(find.byType(TreeCanvas));
    expect(Theme.of(canvas).brightness, Brightness.dark);
    expect(Theme.of(canvas).colorScheme.surface, const Color(_navy));

    // The export sheet starts with the viewer's background.
    await tester.tap(find.byTooltip('Export figure'));
    for (int i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      if (find.byKey(const ValueKey('figure-format')).evaluate().isNotEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
    final SwitchListTile custom = tester.widget(
      find.byKey(const ValueKey('figure-background-switch')),
    );
    expect(custom.value, isTrue);
    expect(find.text('Light'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // The exported PNG is filled with it.
    final TreeViewController controller =
        tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
    final String out = p.join(dir.path, 'tree.png');
    final String? error = await tester.runAsync<String?>(
      () => controller.exportFigure(
        out,
        settings: treeFigureSettings(
          container.read(treeViewStyleProvider),
          colormap: 'viridis',
        ),
        options: const FigureOptions(
          format: FigureFormat.png,
          theme: FigureTheme.light,
          background: _navy,
          isArchival: false,
          pngScale: 2,
        ),
      ),
    );
    expect(error, isNull);
    final List<int> pixel = (await tester.runAsync(
      () async => _corner(await File(out).readAsBytes()),
    ))!;
    expect(pixel, [0x10, 0x20, 0x40, 0xFF]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Composed pages are filled with the page background',
      (tester) async {
    final String treeSource = (await tester.runAsync(() async {
      final TreeHandle tree = await TreeHandle.open(path: treePath, index: 0);
      return tree.figureSource(
        rows: TreeFigureRows(
          scale: TreeLayoutScale.lengths,
          layers: Uint32List(0),
        ),
        settings: treeFigureSettings(
          const TreeViewStyle(),
          colormap: 'viridis',
        ),
      );
    }))!;
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    final FigureComposer composer =
        container.read(figureComposerProvider.notifier);
    composer.addSource(FigureSource.parse(treeSource));
    final FigureLayout layout =
        container.read(figureComposerProvider).recipe.layout;
    composer.setLayout(layout.copyWith(background: () => 0xFFF5EFE0));
    final String recipe = container.read(figureRecipeJsonProvider);
    expect(
      (jsonDecode(recipe) as Map)['layout']['background'],
      {'r': 0xF5, 'g': 0xEF, 'b': 0xE0},
    );
    final List<Uint8List> pages = (await tester.runAsync(
      () => bridge.renderFigurePreview(recipe: recipe, scale: 0.5),
    ))!;
    expect(pages, hasLength(1));
    final List<int> pixel =
        (await tester.runAsync(() => _corner(pages.first)))!;
    expect(pixel, [0xF5, 0xEF, 0xE0, 0xFF]);
  });
}
