import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/themes.dart';

/// ((Taxon_A:0.12,Taxon_B:0.34)98:0.56,(Taxon_C:0.1,Taxon_D:0.2,Taxon_E:0.3)85:0.4);
MemoryTreeSource _simple() => MemoryTreeSource(const [
      MemoryTreeNode(),
      MemoryTreeNode(parent: 0, length: 0.56, support: 98),
      MemoryTreeNode(parent: 1, label: 'Taxon_A', length: 0.12),
      MemoryTreeNode(parent: 1, label: 'Taxon_B', length: 0.34),
      MemoryTreeNode(parent: 0, label: 'Primates', length: 0.4, support: 85),
      MemoryTreeNode(parent: 4, label: 'Taxon_C', length: 0.1),
      MemoryTreeNode(parent: 4, label: 'Taxon_D', length: 0.2),
      MemoryTreeNode(parent: 4, label: 'Taxon_E', length: 0.3),
    ]);

String? _label(TreeViewController c) => c.cursorInfo?.label;

void main() {
  group('MemoryTreeSource', () {
    test('Lays out tips in rows with clades between them', () async {
      final MemoryTreeSource source = _simple();
      expect(source.rowCount, 5);
      expect(source.summary.tips, 5);
      expect(source.summary.lengthMax, closeTo(0.9, 1e-9));
      final TreeRowPage page = await source.rows(
        0,
        5,
        cladogram: false,
        layers: const [0],
      );
      expect(page.items.map((i) => i.label), [
        'Taxon_A',
        'Taxon_B',
        'Taxon_C',
        'Taxon_D',
        'Taxon_E',
      ]);
      expect(page.branches, hasLength(8));
      expect(page.connectors, hasLength(3));
      expect(page.marks.map((m) => m.text), containsAll(['98', '85']));
    });

    test('Folds clades into one row', () async {
      final MemoryTreeSource source = _simple();
      expect(source.toggleFold(1), isTrue);
      expect(source.rowCount, 4);
      expect(source.nodeInfo(2)!.row, isNull);
      expect(source.reveal(2), 0);
      expect(source.toggleFold(2), isFalse);
      expect(await source.subtreeNewick(1), '(Taxon_A:0.12,Taxon_B:0.34);');
    });
  });

  group('TreeViewController', () {
    test('Moves between rows, parents, and children', () {
      final TreeViewController c = TreeViewController(_simple());
      expect(_label(c), 'Taxon_A');
      c.moveRow(1);
      expect(_label(c), 'Taxon_B');
      c.moveRow(10);
      expect(_label(c), 'Taxon_E');
      c.goParent();
      expect(_label(c), 'Primates');
      c.goChild();
      expect(_label(c), 'Taxon_C');
      c.dispose();
    });

    test('Folds the parent of a tip and opens it again', () {
      final TreeViewController c = TreeViewController(_simple());
      final int version = c.layoutVersion;
      c.toggleFold();
      expect(c.cursor, 1);
      expect(c.rowCount, 4);
      expect(c.layoutVersion, greaterThan(version));
      c.goChild();
      expect(c.rowCount, 5);
      c.toggleFold();
      c.unfoldAll();
      expect(c.rowCount, 5);
      c.dispose();
    });

    test('Finds tips, unfolding clades that hide them', () async {
      final TreeViewController c = TreeViewController(_simple());
      c.toggleFold(5);
      expect(c.rowCount, 3);
      expect(await c.findNext('taxon_d'), 1);
      expect(_label(c), 'Taxon_D');
      expect(c.rowCount, 5);
      expect(await c.findNext('taxon'), 5);
      expect(_label(c), 'Taxon_E');
      expect(await c.findNext('taxon', forward: false), 5);
      expect(_label(c), 'Taxon_D');
      expect(await c.findNext('none'), 0);
      c.dispose();
    });

    test('Changes scale, zoom, layers, and branch colors', () async {
      final TreeViewController c = TreeViewController(_simple());
      expect(c.cladogram, isFalse);
      c.setCladogram(true);
      expect(c.xRange, (0.0, 2.0));
      c.zoomBy(1);
      expect(c.zoom, 2);
      c.zoomBy(-5);
      expect(c.zoom, 1);
      c.toggleLayer(1);
      expect(c.visibleLayers, {0, 1});
      await c.setColorLayer(0);
      expect(c.colorBy!.min, 85);
      await c.setColorLayer(null);
      expect(c.colorBy, isNull);
      c.dispose();
    });
  });

  group('TreeRowCache', () {
    test('Loads pages on request and drops them on reset', () async {
      final TreeRowCache cache = TreeRowCache(_simple());
      int notified = 0;
      cache.addListener(() => notified++);
      cache.reset(cladogram: false, layers: const []);
      expect(cache.pageAt(0), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(cache.pageAt(0)!.items, hasLength(5));
      cache.reset(cladogram: true, layers: const []);
      expect(cache.pageAt(0), isNull);
      expect(notified, greaterThanOrEqualTo(3));
      cache.dispose();
    });
  });

  test('Scale maps and ruler steps', () {
    const TreeScaleMap scale = TreeScaleMap(min: 0, max: 2, width: 100);
    expect(scale.toPixel(1), 50);
    expect(scale.toValue(25), 0.5);
    expect(niceStep(0.07), closeTo(0.1, 1e-12));
    expect(niceStep(0.3), closeTo(0.5, 1e-12));
    expect(niceStep(0), 1);
  });

  test('Status names clades and lists layer values', () {
    final MemoryTreeSource source = _simple();
    expect(treeNodeStatus(source.nodeInfo(2)), 'Taxon_A · Lengths 0.12');
    expect(
      treeNodeStatus(source.nodeInfo(4)),
      'Clade Primates · 3 tips · Support 85 · Lengths 0.4',
    );
    expect(treeNodeStatus(source.nodeInfo(0)), 'Root · 5 tips');
  });

  group('TreeExplorer', () {
    Future<TreeViewData> pumpExplorer(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final TreeViewData data = TreeViewData(_simple());
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: SeguiTheme.lightTheme(),
            home: Scaffold(
              body: TreeExplorer(fileName: 'simple.nwk', data: data),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return data;
    }

    testWidgets('Shows the summary, layers, canvas, and status',
        (tester) async {
      await pumpExplorer(tester);
      expect(find.text('simple.nwk'), findsOneWidget);
      expect(find.text('5 tips'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Support'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Lengths'), findsOneWidget);
      expect(find.byType(TreeCanvas), findsOneWidget);
      expect(find.text('Taxon_A · Lengths 0.12'), findsOneWidget);
    });

    testWidgets('Tree list tiles paint on a Material', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.byTooltip('Show tree list'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Tree 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Keys move the cursor and fold clades', (tester) async {
      await pumpExplorer(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('Taxon_B · Lengths 0.34'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(
        find.text('Clade · 2 tips (folded) · Support 98 · Lengths 0.56'),
        findsOneWidget,
      );
    });

    testWidgets('Tapping a tip selects it; tapping a clade twice folds it',
        (tester) async {
      await pumpExplorer(tester);
      final Offset origin = tester.getTopLeft(find.byType(TreeCanvas));
      final double treeWidth =
          tester.getSize(find.byType(TreeCanvas)).width - 200 - 24;
      // Row 3 holds Taxon_D; its name sits far right of its branch.
      await tester.tapAt(origin + const Offset(1100, 3 * 20 + 10));
      await tester.pump();
      expect(find.text('Taxon_D · Lengths 0.2'), findsOneWidget);

      // Primates sits on the same row, 0.4 of the way across.
      final Offset primates =
          origin + Offset(12 + 0.4 / 0.9 * treeWidth, 3 * 20 + 10);
      await tester.tapAt(primates);
      await tester.pump();
      expect(
        find.text('Clade Primates · 3 tips · Support 85 · Lengths 0.4'),
        findsOneWidget,
      );
      await tester.tapAt(primates);
      await tester.pump();
      expect(find.textContaining('3 tips (folded)'), findsOneWidget);
    });

    testWidgets('Finding a tip moves to it and counts matches', (tester) async {
      await pumpExplorer(tester);
      await tester.enterText(find.byType(TextField), 'taxon_e');
      await tester.pump();
      await tester.pump();
      expect(find.text('Taxon_E · Lengths 0.3'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('Cladogram turns off the length ruler', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.text('Cladogram').first);
      await tester.pump();
      expect(find.byType(TreeRuler), findsOneWidget);
      expect(find.text('Cladogram'), findsNWidgets(2));
    });
  });
}
