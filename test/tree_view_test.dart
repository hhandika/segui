import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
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

/// A time tree: node heights and a 95% HPD layer, as from BEAST.
class _TimeTreeSource extends MemoryTreeSource {
  _TimeTreeSource() : super(_simple().nodes);

  @override
  TreeSummary get summary {
    final TreeSummary base = super.summary;
    return TreeSummary(
      tips: base.tips,
      rows: base.rows,
      hasLengths: true,
      rootedness: 'rooted',
      isNetwork: false,
      layers: const ['Support', 'Lengths', 'height', 'height_95%_HPD'],
      lengthMin: base.lengthMin,
      lengthMax: base.lengthMax,
      cladogramMax: base.cladogramMax,
      isRerooted: false,
      longestTip: base.longestTip,
      hasHeights: true,
      heightTop: 0.9,
      barLayers: Uint32List.fromList([3]),
    );
  }
}

/// Rooting that only records the call, standing in for the Rust tree.
class _RootingSource extends MemoryTreeSource {
  _RootingSource() : super(_simple().nodes);

  final List<String> calls = [];

  @override
  int rootOn(int node) {
    calls.add('branch $node');
    return node;
  }

  @override
  int rootAtMidpoint() {
    calls.add('midpoint');
    return 0;
  }
}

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
        scale: TreeLayoutScale.lengths,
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

    test('Centers clades between their first and last child', () async {
      final MemoryTreeSource source = _simple();
      expect(source.nodeInfo(1)!.y, 0.5);
      expect(source.nodeInfo(4)!.y, 3);
      // The root sits midway between its clades at 0.5 and 3.
      expect(source.nodeInfo(0)!.y, 1.75);
      expect(source.nodeInfo(0)!.row, 2);
      final TreeRowPage page = await source
          .rows(0, 5, scale: TreeLayoutScale.lengths, layers: const []);
      final TreeConnector root = page.connectors.firstWhere((c) => c.node == 0);
      expect((root.topY, root.bottomY), (0.5, 3.0));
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
      expect(c.scale, TreeLayoutScale.lengths);
      // Memory trees have no node heights.
      c.setScale(TreeLayoutScale.heights);
      expect(c.scale, TreeLayoutScale.lengths);
      c.setScale(TreeLayoutScale.cladogram);
      expect(c.cladogram, isTrue);
      expect(c.xRange, (0.0, 2.0));
      c.zoomBy(1);
      expect(c.zoom, 2);
      c.zoomBy(-5);
      expect(c.zoom, 1);
      c.setZoom(1000, anchorX: 40);
      expect(c.zoom, treeZoomMax);
      expect(c.zoomAnchorX, 40);
      c.fit();
      expect(c.zoom, treeZoomMin);
      c.toggleLayer(1);
      expect(c.visibleLayers, {0, 1});
      await c.setColorLayer(0);
      expect(c.colorBy!.min, 85);
      await c.setColorLayer(null);
      expect(c.colorBy, isNull);
      c.dispose();
    });
  });

  group('Scales and node bars', () {
    test('Time trees open on node heights with age bars', () {
      final TreeViewController c = TreeViewController(_TimeTreeSource());
      expect(c.scale, TreeLayoutScale.heights);
      expect(c.xRange, (0.0, 0.9));
      expect(c.ageAt(0.9), 0);
      expect(c.barLayer, 3);
      final int layout = c.layoutVersion;
      c.setBarLayer(null);
      expect(c.barLayer, isNull);
      expect(c.layoutVersion, layout);
      c.setScale(TreeLayoutScale.lengths);
      expect(c.scale, TreeLayoutScale.lengths);
      c.dispose();
    });

    test('Other trees open on lengths, or a cladogram without them', () {
      final TreeSummary simple = _simple().summary;
      expect(defaultTreeScale(simple), TreeLayoutScale.lengths);
      expect(defaultBarLayer(simple), isNull);
      expect(canUseScale(simple, TreeLayoutScale.heights), isFalse);
      final TreeSummary noLengths = MemoryTreeSource(const [
        MemoryTreeNode(),
        MemoryTreeNode(parent: 0, label: 'A'),
        MemoryTreeNode(parent: 0, label: 'B'),
      ]).summary;
      expect(defaultTreeScale(noLengths), TreeLayoutScale.cladogram);
    });
  });

  group('Style', () {
    test('Keeps row height in range and steps it', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final TreeViewStyleNotifier notifier =
          container.read(treeViewStyleProvider.notifier);
      expect(container.read(treeViewStyleProvider).rowHeight, 20);
      notifier.stepRowHeight(2);
      expect(container.read(treeViewStyleProvider).rowHeight, 28);
      notifier.setRowHeight(500);
      expect(container.read(treeViewStyleProvider).rowHeight, treeRowHeightMax);
      notifier.setRowHeight(1);
      expect(container.read(treeViewStyleProvider).rowHeight, treeRowHeightMin);
      const TreeViewStyle style = TreeViewStyle(labelDecimals: 2);
      expect(style.copyWith().labelDecimals, 2);
      expect(style.copyWith(labelDecimals: () => null).labelDecimals, isNull);
    });

    test('Rows take the styled height', () {
      final TreeViewController c = TreeViewController(_simple());
      final TreeGeometry geometry = TreeGeometry(
        controller: c,
        viewportWidth: 1000,
        nameWidth: 100,
        rowHeight: 40,
      );
      expect(geometry.height, 200);
      expect(geometry.rowCenter(1), 60);
      expect(geometry.yCenter(0.5), 40);
      // Room for the scale bar adds to the scrollable height.
      final TreeGeometry spaced = TreeGeometry(
        controller: c,
        viewportWidth: 1000,
        nameWidth: 100,
        rowHeight: 40,
        bottomSpace: 30,
      );
      expect(spaced.height, 230);
      // A scale bar at the top moves every row down.
      final TreeGeometry topped = TreeGeometry(
        controller: c,
        viewportWidth: 1000,
        nameWidth: 100,
        rowHeight: 40,
        topSpace: 30,
      );
      expect(topped.rowCenter(0), 50);
      expect(topped.rowAt(70), 1);
      c.dispose();
    });

    test('Values take the chosen decimals', () {
      final TreeViewController c = TreeViewController(_simple());
      c.setLabelDecimals(1);
      expect(
        treeNodeStatus(c.source.nodeInfo(4)),
        'Clade Primates · 3 tips · Support 85.0 · Lengths 0.4',
      );
      c.setLabelDecimals(null);
      expect(treeNodeStatus(c.source.nodeInfo(1)), contains('Support 98 '));
      c.dispose();
    });

    test('Scale bar length sits right, or centered above or below', () {
      const Size label = Size(20, 10);
      ({double lineY, Offset label}) at(TreeScaleBarLabel position) =>
          scaleBarLayout(
            left: 10,
            bottom: 100,
            pixels: 60,
            label: label,
            position: position,
          );
      final right = at(TreeScaleBarLabel.right);
      expect(right.label.dx, greaterThan(70));
      final above = at(TreeScaleBarLabel.above);
      // Centered: 10 + (60 - 20) / 2.
      expect(above.label.dx, 30);
      expect(above.label.dy + label.height, lessThan(above.lineY));
      final below = at(TreeScaleBarLabel.below);
      expect(below.label.dx, 30);
      expect(below.label.dy, greaterThan(below.lineY));
      expect(below.label.dy + label.height, lessThanOrEqualTo(100));
      expect(
        scaleBarSpace(
          const TreeViewStyle(),
          TreeCanvasStyle.of(SeguiTheme.lightTheme()),
          TextScaler.noScaling,
        ),
        0,
      );
    });

    test('Scale bar aligns left, center, or right in the view', () {
      const Size label = Size(20, 10);
      double left(TreeScaleBarAlign align, TreeScaleBarLabel position) =>
          scaleBarLeft(
            viewLeft: 100,
            viewWidth: 400,
            pixels: 60,
            label: label,
            style: TreeViewStyle(scaleBarAlign: align, scaleBarLabel: position),
          );
      const double inset = SeguiTreeLayout.inset;
      expect(
          left(TreeScaleBarAlign.left, TreeScaleBarLabel.right), 100 + inset);
      // Bar, gap, and length: 60 + 6 + 20 = 86 wide.
      expect(
        left(TreeScaleBarAlign.center, TreeScaleBarLabel.right),
        100 + (400 - 86) / 2,
      );
      expect(
        left(TreeScaleBarAlign.right, TreeScaleBarLabel.above),
        100 + 400 - inset - 60,
      );
    });

    test('Scale bar lengths show only the decimals they need', () {
      expect(treeLengthDecimals(0.25), 2);
      expect(treeLengthDecimals(2), 0);
      expect(treeLengthDecimals(0.1), 1);
    });

    test('Axis ticks count ages back from the tips', () {
      const TreeScaleMap scale = TreeScaleMap(min: 0, max: 3, width: 300);
      final List<(double, String)> ages = treeAxisTicks(scale, ageTop: 3);
      expect(ages.first, (3.0, '0'));
      expect(ages.last, (0.0, '3'));
      expect(treeAxisTicks(scale, decimals: 2).first.$2, '0.00');
    });
  });

  group('Rooting', () {
    test('Moves to the rooted node and reloads rows', () {
      final _RootingSource source = _RootingSource();
      final TreeViewController c = TreeViewController(source);
      c.moveRow(2);
      final int layout = c.layoutVersion;
      expect(c.root(TreeRootAction.branch), isNull);
      expect(source.calls, ['branch 5']);
      expect(c.cursor, 5);
      expect(c.rootVersion, 1);
      expect(c.layoutVersion, greaterThan(layout));
      expect(c.root(TreeRootAction.midpoint), isNull);
      expect(c.cursor, 0);
      c.dispose();
    });

    test('Returns the reason rooting failed', () {
      final TreeViewController c = TreeViewController(_simple());
      expect(c.root(TreeRootAction.branch), 'Rooting needs the Rust tree');
      expect(c.rootVersion, 0);
      c.dispose();
    });
  });

  group('TreeRowCache', () {
    test('Loads pages on request and drops them on reset', () async {
      final TreeRowCache cache = TreeRowCache(_simple());
      int notified = 0;
      cache.addListener(() => notified++);
      cache.reset(scale: TreeLayoutScale.lengths, layers: const []);
      expect(cache.pageAt(0), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(cache.pageAt(0)!.items, hasLength(5));
      cache.reset(scale: TreeLayoutScale.cladogram, layers: const []);
      expect(cache.pageAt(0), isNull);
      expect(notified, greaterThanOrEqualTo(3));
      cache.dispose();
    });
  });

  test('Name column fits the longest name, up to half the view', () {
    final TreeViewController c = TreeViewController(_simple());
    expect(c.summary.longestTip, 'Taxon_A');
    TreeGeometry geometry(double nameWidth) => TreeGeometry(
          controller: c,
          viewportWidth: 1000,
          nameWidth: nameWidth,
        );
    expect(geometry(80).namesWidth, 80);
    expect(geometry(80).treeWidth, 1000 - 80 - 24);
    expect(geometry(900).namesWidth, 500);
    c.zoomBy(1);
    expect(geometry(80).treeWidth, (1000 - 80 - 24) * 2);
    c.dispose();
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
    Future<TreeViewData> pumpExplorer(
      WidgetTester tester, {
      TreeSource? source,
    }) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final TreeViewData data = TreeViewData(source ?? _simple());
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
      final double nameWidth =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).nameWidth;
      final double treeWidth =
          tester.getSize(find.byType(TreeCanvas)).width - nameWidth - 24;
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

    testWidgets('Rulers sit above and below the tree', (tester) async {
      await pumpExplorer(tester);
      expect(find.byType(TreeRuler), findsNWidgets(2));
      expect(find.byTooltip('Fit to window'), findsOneWidget);
      expect(find.text('1×'), findsOneWidget);
    });

    testWidgets('Root menu lists the rooting actions', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.byTooltip('Root'));
      await tester.pumpAndSettle();
      expect(find.text('Root on selected branch'), findsOneWidget);
      expect(find.text('Midpoint root'), findsOneWidget);
      final MenuItemButton restore = tester.widget(
        find.widgetWithText(MenuItemButton, 'Restore original root'),
      );
      expect(restore.onPressed, isNull);
      // The memory tree cannot be rooted, so the reason shows.
      await tester.tap(find.text('Root on selected branch'));
      await tester.pumpAndSettle();
      expect(find.text('Rooting needs the Rust tree'), findsOneWidget);
    });

    testWidgets('Ctrl with the wheel zooms and Fit resets', (tester) async {
      await pumpExplorer(tester);
      // Below the last row, where the canvas is empty.
      final Offset center = tester.getCenter(find.byType(TreeCanvas));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, -200),
        ),
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(find.text('2.7×'), findsOneWidget);
      await tester.tap(find.byTooltip('Fit to window'));
      await tester.pump();
      expect(find.text('1×'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      expect(find.text('2×'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pump();
      expect(find.text('1×'), findsOneWidget);
    });

    testWidgets('Heights is off for trees without node heights',
        (tester) async {
      await pumpExplorer(tester);
      final SegmentedButton<TreeLayoutScale> scales =
          tester.widget(find.byType(SegmentedButton<TreeLayoutScale>));
      final ButtonSegment<TreeLayoutScale> heights = scales.segments
          .firstWhere((segment) => segment.value == TreeLayoutScale.heights);
      expect(heights.enabled, isFalse);
      // No interval layers, so no node bar picker.
      expect(find.text('Node bars'), findsNothing);
    });

    testWidgets('Time trees show heights, age rulers, and node bars',
        (tester) async {
      await pumpExplorer(tester, source: _TimeTreeSource());
      final SegmentedButton<TreeLayoutScale> scales =
          tester.widget(find.byType(SegmentedButton<TreeLayoutScale>));
      expect(scales.selected, {TreeLayoutScale.heights});
      expect(find.byType(TreeRuler), findsNWidgets(2));
      expect(find.text('Node bars'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tree-node-bars')),
          matching: find.text('height_95%_HPD'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Taller rows keep taps on the right tip', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      container.read(treeViewStyleProvider.notifier).setRowHeight(40);
      await tester.pump();
      final Offset origin = tester.getTopLeft(find.byType(TreeCanvas));
      // Row 3 holds Taxon_D, now 40 px per row.
      await tester.tapAt(origin + const Offset(1100, 3 * 40 + 20));
      await tester.pump();
      expect(find.text('Taxon_D · Lengths 0.2'), findsOneWidget);
      await tester.tap(find.byTooltip('Taller rows'));
      await tester.pump();
      expect(container.read(treeViewStyleProvider).rowHeight, 44);
      // Five rows fit the canvas many times over, so rows reach the cap.
      await tester.tap(find.byTooltip('Fit height'));
      await tester.pump();
      expect(container.read(treeViewStyleProvider).rowHeight, treeRowHeightMax);
      container.read(treeViewStyleProvider.notifier).setRowHeight(20);
    });

    testWidgets('Style panel sets the axis to a scale bar', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      await tester.tap(find.byTooltip('Style'));
      await tester.pumpAndSettle();
      expect(find.text('Branches'), findsOneWidget);
      // The memory tree has no intervals, so no bar settings.
      expect(find.text('Node bars'), findsNothing);
      // Scale bar options show only once the bar is on.
      expect(find.text('End marks'), findsNothing);
      await tester.tap(find.text('Scale bar'));
      await tester.pumpAndSettle();
      expect(container.read(treeViewStyleProvider).showScaleBar, isTrue);
      expect(find.text('End marks'), findsOneWidget);
      // Rulers and the scale bar show together.
      expect(find.byType(TreeRuler), findsNWidgets(2));
      await tester.tap(find.text('Above'));
      await tester.pumpAndSettle();
      expect(
        container.read(treeViewStyleProvider).scaleBarLabel,
        TreeScaleBarLabel.above,
      );
      await tester.tap(find.text('End marks'));
      await tester.pumpAndSettle();
      expect(container.read(treeViewStyleProvider).scaleBarEnds, isFalse);
      // A set length, then back to a picked one.
      await tester.enterText(
        find.byKey(const ValueKey('tree-scale-bar-length')),
        '0.25',
      );
      await tester.pump();
      expect(container.read(treeViewStyleProvider).scaleBarLength, 0.25);
      await tester.enterText(
        find.byKey(const ValueKey('tree-scale-bar-length')),
        '-1',
      );
      await tester.pump();
      expect(find.text('Above 0'), findsOneWidget);
      expect(container.read(treeViewStyleProvider).scaleBarLength, 0.25);
      await tester.tap(find.byTooltip('Auto length'));
      await tester.pump();
      expect(container.read(treeViewStyleProvider).scaleBarLength, isNull);
      await tester.tap(find.text('Top'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Center'));
      await tester.pumpAndSettle();
      final TreeViewStyle placed = container.read(treeViewStyleProvider);
      expect(placed.scaleBarTop, isTrue);
      expect(placed.scaleBarAlign, TreeScaleBarAlign.center);
      await tester.tap(find.text('Rulers'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeRuler), findsNothing);
      await tester.tap(find.byTooltip('More Value decimals'));
      await tester.pumpAndSettle();
      expect(container.read(treeViewStyleProvider).labelDecimals, 0);
    });

    testWidgets('Fit height leaves room for the scale bar', (tester) async {
      // A star of 60 tips, too many to reach the tallest rows.
      final MemoryTreeSource star = MemoryTreeSource([
        const MemoryTreeNode(),
        for (int i = 0; i < 60; i++)
          MemoryTreeNode(parent: 0, label: 'T$i', length: 1),
      ]);
      await pumpExplorer(tester, source: star);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      final TreeViewStyleNotifier notifier =
          container.read(treeViewStyleProvider.notifier);
      notifier.update(const TreeViewStyle(showScaleBar: true));
      await tester.pump();
      await tester.tap(find.byTooltip('Fit height'));
      await tester.pump();
      final TreeViewStyle style = container.read(treeViewStyleProvider);
      final double space = scaleBarSpace(
        style,
        TreeCanvasStyle.of(SeguiTheme.lightTheme()),
        TextScaler.noScaling,
      );
      final double view = tester.getSize(find.byType(TreeCanvas)).height;
      expect(space, greaterThan(0));
      expect(style.rowHeight * 60, lessThanOrEqualTo(view - space + 1e-6));
      expect(style.rowHeight * 60, greaterThan(view - space - 60));
      notifier.update(const TreeViewStyle());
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
