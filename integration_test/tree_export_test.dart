// Exports a large tree from the tree viewer on a native target, checking
// that the export button stays and memory stays bounded.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/frb_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tips in the test tree, enough that a 288 dpi PNG would need gigabytes.
const int _tips = 20000;

// A caterpillar-free tree: tips joined pairwise, level by level.
String _newick(int tips) {
  List<String> nodes = [
    for (int i = 0; i < tips; i++)
      'Genus_species_${i.toString().padLeft(5, '0')}:0.01',
  ];
  int support = 50;
  while (nodes.length > 1) {
    final List<String> next = [];
    for (int i = 0; i < nodes.length; i += 2) {
      if (i + 1 == nodes.length) {
        next.add(nodes[i]);
      } else {
        support = support == 100 ? 50 : support + 1;
        next.add('(${nodes[i]},${nodes[i + 1]})$support:0.02');
      }
    }
    nodes = next;
  }
  return '${nodes.single.substring(0, nodes.single.lastIndexOf(':'))};';
}

/// Tree over the figure limit; set with
/// `--dart-define=SEGUI_LARGE_TREE=<path>`, or a generated star tree.
const String _largeTree = String.fromEnvironment('SEGUI_LARGE_TREE');

/// Tips of the generated star tree, which draws over 250,000 items.
const int _overLimitTips = 300000;

// Opens the tree at [path] in the tree viewer.
Future<TreeViewData> _pumpExplorer(WidgetTester tester, String path) async {
  tester.view.physicalSize = const Size(1600, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final TreeViewData data =
      await tester.runAsync(() => loadTreeView(path, 0)) as TreeViewData;
  SharedPreferences.setMockInitialValues({});
  final SharedPreferences preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [settingProvider.overrideWithValue(preferences)],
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
  await tester.pump();
  return data;
}

// Taps Export figure and waits for the sheet, which measures the figure.
Future<void> _openExportSheet(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Export figure'));
  for (int i = 0; i < 600; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    if (find.byKey(const ValueKey('figure-format')).evaluate().isNotEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

int _rssMb() => ProcessInfo.currentRss ~/ (1024 * 1024);
int _maxRssMb() => ProcessInfo.maxRss ~/ (1024 * 1024);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late String treePath;

  setUpAll(() async => RustLibraryService.init());

  tearDownAll(RustLib.dispose);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('segui-tree-export-');
    treePath = p.join(dir.path, 'large.nwk');
    await File(treePath).writeAsString(_newick(_tips));
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  testWidgets('Large tree export keeps the button and bounded memory',
      (tester) async {
    final TreeViewData data = await _pumpExplorer(tester, treePath);
    addTearDown(data.dispose);
    debugPrint('RSS after opening: ${_rssMb()} MB');

    // The sheet measures the figure in Rust before it opens.
    await tester.tap(find.byTooltip('Export figure'));
    for (int i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      if (find.byKey(const ValueKey('figure-format')).evaluate().isNotEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('figure-format')), findsOneWidget);
    expect(find.byTooltip('Export figure'), findsOneWidget);

    // 20,000 rows are too tall for a PNG at any resolution.
    await tester.tap(find.byKey(const ValueKey('figure-format')));
    await tester.pumpAndSettle();
    final DropdownMenuItem<FigureFormat> png = tester.widget(
      find.widgetWithText(DropdownMenuItem<FigureFormat>, 'PNG').last,
    );
    expect(png.enabled, isFalse);
    await tester.tap(find.text('PDF').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Export figure'), findsOneWidget);

    // The save dialog is native, so export through the viewer's controller,
    // as the sheet's export does.
    final TreeViewController controller =
        tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
    final TreeFigureSettings settings =
        treeFigureSettings(const TreeViewStyle(), colormap: 'viridis');
    for (final (FigureFormat format, double scale) in [
      (FigureFormat.png, FigureResolution.print.scale),
      (FigureFormat.pdf, 1),
      (FigureFormat.svg, 1),
    ]) {
      final String out = p.join(dir.path, 'large.${format.name}');
      final Stopwatch watch = Stopwatch()..start();
      final String? error = await tester.runAsync<String?>(
        () => controller.exportFigure(
          out,
          settings: settings,
          options: FigureOptions(
            format: format,
            theme: FigureTheme.light,
            widthMm: 85,
            isArchival: false,
            pngScale: scale,
          ),
        ),
      );
      await tester.pump();
      final bool exists = File(out).existsSync();
      debugPrint(
        '${format.name}: ${watch.elapsedMilliseconds} ms, '
        'error: ${error ?? 'none'}, '
        'file: ${exists ? '${File(out).lengthSync() ~/ 1024} KB' : 'none'}, '
        'RSS ${_rssMb()} MB, peak ${_maxRssMb()} MB',
      );
      if (format == FigureFormat.png) {
        expect(error, contains('too large for PNG'));
      } else {
        expect(error, isNull);
        expect(exists, isTrue);
      }
    }
    // Repeated exports must not keep adding memory.
    final List<int> rss = [];
    for (int i = 0; i < 3; i++) {
      await tester.runAsync<String?>(
        () => controller.exportFigure(
          p.join(dir.path, 'again.pdf'),
          settings: settings,
          options: const FigureOptions(
            format: FigureFormat.pdf,
            theme: FigureTheme.light,
            widthMm: 85,
            isArchival: false,
            pngScale: 1,
          ),
        ),
      );
      rss.add(_rssMb());
      debugPrint('pdf again #$i: RSS ${rss.last} MB, peak ${_maxRssMb()} MB');
    }
    expect(rss.last - rss.first, lessThan(300));
    expect(find.byTooltip('Export figure'), findsOneWidget);
    // A 288 dpi PNG of this tree would need about 25 GB.
    expect(_maxRssMb(), lessThan(4096));
  });

  testWidgets('Trees over the figure limit open but do not export',
      (tester) async {
    final String path;
    if (_largeTree.isNotEmpty) {
      path = _largeTree;
    } else {
      path = p.join(dir.path, 'star.nwk');
      final String tips = [
        for (int i = 0; i < _overLimitTips; i++) 't$i:1',
      ].join(',');
      await File(path).writeAsString('($tips);');
    }
    final Stopwatch watch = Stopwatch()..start();
    final TreeViewData data = await _pumpExplorer(tester, path);
    addTearDown(data.dispose);
    debugPrint('Opened ${p.basename(path)} in ${watch.elapsedMilliseconds} ms, '
        'RSS ${_rssMb()} MB');
    expect(find.byTooltip('Export figure'), findsOneWidget);

    watch.reset();
    await _openExportSheet(tester);
    debugPrint('Sheet in ${watch.elapsedMilliseconds} ms, RSS ${_rssMb()} MB, '
        'peak ${_maxRssMb()} MB');
    expect(find.textContaining('Tree too large for a figure'), findsOneWidget);
    final FilledButton export = tester.widget(
      find.widgetWithText(
        FilledButton,
        // Phones save without asking where.
        runningPlatform == PlatformType.isMobile ? 'Export' : 'Choose file…',
      ),
    );
    expect(export.onPressed, isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Exporting anyway, as an older sheet could, stops before drawing.
    final TreeViewController controller =
        tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
    watch.reset();
    final String? error = await tester.runAsync<String?>(
      () => controller.exportFigure(
        p.join(dir.path, 'large.pdf'),
        settings:
            treeFigureSettings(const TreeViewStyle(), colormap: 'viridis'),
        options: const FigureOptions(
          format: FigureFormat.pdf,
          theme: FigureTheme.light,
          widthMm: 85,
          isArchival: false,
          pngScale: 1,
        ),
      ),
    );
    debugPrint('PDF refused in ${watch.elapsedMilliseconds} ms: $error, '
        'RSS ${_rssMb()} MB, peak ${_maxRssMb()} MB');
    expect(error, startsWith('Tree too large for a figure'));
    expect(File(p.join(dir.path, 'large.pdf')).existsSync(), isFalse);
    expect(_maxRssMb(), lessThan(6144));
  });
}
