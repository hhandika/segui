import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_compare_view.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/tree_compare.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ((A,B),C) with nodes numbered as listed.
const List<MemoryTreeNode> _nodes = [
  MemoryTreeNode(),
  MemoryTreeNode(parent: 0),
  MemoryTreeNode(parent: 1, label: 'A'),
  MemoryTreeNode(parent: 1, label: 'B'),
  MemoryTreeNode(parent: 0, label: 'C'),
];

_RootableTree _tree() => _RootableTree();

// A root with [tips] tips, taller than the test screen.
MemoryTreeSource _wideTree(int tips) => MemoryTreeSource([
      const MemoryTreeNode(),
      for (int i = 0; i < tips; i++)
        MemoryTreeNode(parent: 0, label: 'T$i', length: 1),
    ]);

/// A memory tree that records rooting instead of refusing it.
class _RootableTree extends MemoryTreeSource {
  _RootableTree() : super(_nodes);

  final List<String> roots = [];

  @override
  int rootOn(int node) {
    roots.add('branch $node');
    return node;
  }

  @override
  int rootAtMidpoint() {
    roots.add('midpoint');
    return 0;
  }
}

/// Compares nothing; records calls and answers with fixed data.
class _FakeCompare implements TreeCompareSource {
  int compares = 0;
  int crossingCalls = 0;
  bool lastUntangle = false;
  (TreeSource, TreeSource)? lastPair;
  Object? failure;

  @override
  Future<TreeCompareData> compare(
    TreeSource left,
    TreeSource right, {
    String? associationPath,
    required bool untangle,
  }) async {
    compares++;
    lastUntangle = untangle;
    final Completer<void>? wait = hold;
    if (wait != null) await wait.future;
    lastPair = (left, right);
    final Object? error = failure;
    if (error != null) throw error;
    return const TreeCompareData(
      links: [
        TreeTipLink(left: 2, right: 2),
        TreeTipLink(left: 3, right: 4),
        TreeTipLink(left: 4, right: 3),
      ],
      linkStatus: [
        TreeLinkStatus.shared,
        TreeLinkStatus.moved,
        TreeLinkStatus.moved,
      ],
      leftStatus: [
        TreeNodeStatus(node: 1, status: TreeCladeStatus.conflict),
      ],
      rightStatus: [],
      leftArcs: [TreeConflictArc(from: 3, to: 4, tips: 1)],
      rightArcs: [],
      rf: 2,
      rfTotal: 2,
      crossings: 1,
      units: 3,
      unmatched: 0,
      unlinkedLeft: 0,
      unlinkedRight: 0,
    );
  }

  @override
  List<double> nodeYs(TreeSource source, List<int> nodes) =>
      [for (final int node in nodes) node.toDouble()];

  @override
  int crossings(TreeSource left, TreeSource right, List<TreeTipLink> links) {
    crossingCalls++;
    return 1;
  }

  /// Node [matchingRoot] gives, or null for no match.
  int? match = 1;
  int exports = 0;
  List<TreeLinkPaint> lastPaints = const [];
  Completer<void>? hold;

  @override
  int? matchingRoot(
    TreeSource from,
    TreeSource to,
    List<TreeTipLink> links, {
    required bool fromIsLeft,
    required int node,
  }) =>
      match;

  // Tips 2 and 3 sit below node 1 on either side.
  @override
  List<int> linksBelow(
    TreeSource source,
    List<TreeTipLink> links, {
    required bool isLeft,
    required int node,
  }) =>
      [
        for (int i = 0; i < links.length; i++)
          if (node == 0 ||
              (isLeft ? links[i].left : links[i].right) == node ||
              (node == 1 &&
                  {2, 3}.contains(
                    isLeft ? links[i].left : links[i].right,
                  )))
            i,
      ];

  @override
  Future<FigureSize> tanglegramSize(
    TreeSource left,
    TreeSource right, {
    required TreeFigureRows leftRows,
    required TreeFigureRows rightRows,
    required List<TreeLinkPaint> links,
    required TreeFigureSettings settings,
  }) async =>
      const FigureSize(widthPt: 400, heightPt: 100);

  @override
  Future<void> exportTanglegram(
    TreeSource left,
    TreeSource right, {
    required TreeFigureRows leftRows,
    required TreeFigureRows rightRows,
    required List<TreeLinkPaint> links,
    required String path,
    required TreeFigureSettings settings,
    required FigureOptions options,
    int? exportId,
  }) async {
    exports++;
    lastPaints = links;
  }

  @override
  Future<String> tanglegramSource(
    TreeSource left,
    TreeSource right, {
    required TreeFigureRows leftRows,
    required TreeFigureRows rightRows,
    required List<TreeLinkPaint> links,
    required TreeFigureSettings settings,
    String? associationPath,
    required bool untangle,
  }) async {
    lastPaints = links;
    return '{"kind":"tanglegram","path":"left.nwk","name":"Trees"}';
  }
}

void main() {
  late TreeViewController primary;
  late TreeViewController secondary;
  late _FakeCompare fake;
  late TreeCompareController compare;

  setUp(() {
    primary = TreeViewController(_tree());
    secondary = TreeViewController(_tree());
    fake = _FakeCompare();
    compare = TreeCompareController(
      primary: primary,
      secondary: secondary,
      secondaryName: 'other.nwk',
      source: fake,
    );
  });

  tearDown(() {
    compare.dispose();
    primary.dispose();
  });

  test('compares and summarizes the trees', () async {
    await compare.refresh();
    expect(fake.compares, 1);
    expect(fake.lastUntangle, isTrue);
    expect(compare.error, isNull);
    expect(compare.summary, 'RF 2/2 · 3 links · 1 crossings');
    compare.setView(TreeCompareView.conflicts);
    expect(compare.summary, 'RF 2/2 · 3 links · 1 moved');
  });

  test('gives statuses and arcs per side', () async {
    await compare.refresh();
    expect(compare.statusOf(primary), {1: TreeCladeStatus.conflict});
    expect(compare.statusOf(secondary), isEmpty);
    expect(compare.arcsOf(primary), hasLength(1));
    expect(compare.tipYs(primary), [2, 3, 4]);
    expect(compare.tipYs(secondary), [2, 4, 3]);
  });

  test('counts crossings once per layout', () async {
    await compare.refresh();
    expect(compare.crossings, 1);
    expect(compare.crossings, 1);
    expect(fake.crossingCalls, 1);
    primary.reloadRows();
    expect(compare.crossings, 1);
    expect(fake.crossingCalls, 2);
  });

  test('swapping puts the second tree on the left', () async {
    await compare.refresh();
    expect(identical(compare.left, primary), isTrue);
    await compare.swapSides();
    expect(identical(compare.left, secondary), isTrue);
    expect(identical(fake.lastPair?.$1, secondary.source), isTrue);
    expect(fake.compares, 2);
  });

  test('turning untangle off compares again in file order', () async {
    await compare.refresh();
    await compare.setUntangle(false);
    expect(fake.compares, 2);
    expect(fake.lastUntangle, isFalse);
    // Same value again does nothing.
    await compare.setUntangle(false);
    expect(fake.compares, 2);
  });

  test('rerooting either tree compares again', () async {
    await compare.refresh();
    // Memory trees cannot reroot; mark it as rooting does.
    primary.rootVersion++;
    primary.reloadRows();
    await pumpEventQueue();
    expect(fake.compares, 2);
  });

  test('keeps the error when no tips link', () async {
    fake.failure = Exception('No tips link the two trees');
    await compare.refresh();
    expect(compare.data, isNull);
    expect(compare.summary, contains('No tips link'));
    expect(compare.statusOf(primary), isEmpty);
  });

  test('roots the selected tree only, or both', () async {
    await compare.refresh();
    final _RootableTree a = primary.source as _RootableTree;
    final _RootableTree b = secondary.source as _RootableTree;
    secondary.select(3);
    expect(identical(compare.active, secondary), isTrue);
    expect(await compare.root(TreeRootAction.branch), isNull);
    await pumpEventQueue();
    expect(b.roots, ['branch 3']);
    expect(a.roots, isEmpty);

    compare.setRootBoth(true);
    final int before = fake.compares;
    secondary.select(3);
    expect(await compare.root(TreeRootAction.branch), isNull);
    await pumpEventQueue();
    expect(b.roots.last, 'branch 3');
    expect(a.roots, ['branch 1']);
    // Both trees compare again once.
    expect(fake.compares, before + 1);
    expect(identical(compare.active, secondary), isTrue);

    expect(await compare.root(TreeRootAction.midpoint), isNull);
    expect(a.roots.last, 'midpoint');
    expect(b.roots.last, 'midpoint');
  });

  test('root both refuses a clade without a match', () async {
    await compare.refresh();
    compare.setRootBoth(true);
    fake.match = null;
    primary.select(1);
    expect(
      await compare.root(TreeRootAction.branch),
      'No matching clade in the other tree',
    );
    expect((primary.source as _RootableTree).roots, isEmpty);
    expect((secondary.source as _RootableTree).roots, isEmpty);
  });

  test('a newer comparison wins over an older one', () async {
    fake.hold = Completer<void>();
    final Future<void> first = compare.refresh();
    fake.failure = Exception('No tips link the two trees');
    final Completer<void> firstHold = fake.hold!;
    fake.hold = null;
    await compare.refresh();
    expect(compare.data, isNull);
    firstHold.complete();
    await first;
    // The older comparison finished last but is dropped.
    expect(compare.data, isNull);
    expect(compare.error, contains('No tips link'));
  });

  test('colors lines by mode, painted clades first', () async {
    await compare.refresh();
    const int plain = 0xFF111111;
    const int moved = 0xFFAA0000;
    expect(compare.linkColors(plain: plain, moved: moved), [
      plain,
      plain,
      plain,
    ]);
    compare.setLinkColor(0xFF00AA00);
    expect(compare.linkColors(plain: plain, moved: moved).first, 0xFF00AA00);
    compare.setLinkColor(null);
    compare.setLinkColorMode(TreeLinkColorMode.status);
    expect(compare.linkColors(plain: plain, moved: moved), [
      plain,
      moved,
      moved,
    ]);
    primary.select(1);
    expect(compare.paintSelectedClade(0xFF0000FF), isNull);
    expect(compare.linkColors(plain: plain, moved: moved), [
      0xFF0000FF,
      0xFF0000FF,
      moved,
    ]);
    expect(compare.highlightedLinks, {0, 1});
    // Painted colors follow tip names through a new comparison.
    await compare.refresh();
    expect(compare.linkColors(plain: plain, moved: moved).first, 0xFF0000FF);
    compare.clearLinkPaint();
    expect(compare.hasPaintedLinks, isFalse);
  });

  test('painting needs a selected clade', () async {
    await compare.refresh();
    expect(compare.paintSelectedClade(0xFF0000FF), 'Select a clade first');
  });

  test('exports both trees with their line colors', () async {
    await compare.refresh();
    final FigureSize? size = await compare.figureSize(
      _settings(),
      colors: const [figureLineColor, 0xFFAA0000, 0xFFAA0000],
    );
    expect(size?.widthPt, 400);
    final String? error = await compare.exportFigure(
      'tangle.pdf',
      settings: _settings(),
      options: const FigureOptions(
        format: FigureFormat.pdf,
        theme: FigureTheme.light,
        isArchival: false,
        pngScale: 2,
      ),
      colors: const [figureLineColor, 0xFFAA0000, 0xFFAA0000],
    );
    expect(error, isNull);
    expect(fake.exports, 1);
    expect(fake.lastPaints.map((p) => p.color), [null, 0xFFAA0000, 0xFFAA0000]);
  });

  test('adds both trees with their line colors to a figure', () async {
    final ({String? source, String? error}) before =
        await compare.figureSource(settings: _settings(), colors: const []);
    expect(before.source, isNull);
    expect(before.error, isNotNull);
    await compare.refresh();
    final ({String? source, String? error}) result = await compare.figureSource(
      settings: _settings(),
      colors: const [figureLineColor, 0xFFAA0000, 0xFFAA0000],
    );
    expect(result.error, isNull);
    final FigureSource source = FigureSource.parse(result.source!);
    expect(source.kind, 'tanglegram');
    expect(source.isTree, isTrue);
    expect(fake.lastPaints.map((p) => p.color), [null, 0xFFAA0000, 0xFFAA0000]);
  });

  test('a new clade order untangles again', () async {
    await compare.refresh();
    final int before = fake.compares;
    secondary.setLadder(TreeLadder.largerFirst);
    await pumpEventQueue();
    expect(fake.compares, before + 1);
  });

  testWidgets('scrolls both trees together', (tester) async {
    final ScrollController a = ScrollController();
    final ScrollController b = ScrollController();
    final ScrollController c = ScrollController();
    final ScrollController d = ScrollController();
    bool isOn = true;
    final TreeScrollLink link = TreeScrollLink(
      leftVertical: a,
      rightVertical: b,
      leftHorizontal: c,
      rightHorizontal: d,
      isOn: () => isOn,
    );
    Widget list(ScrollController controller, double height) => Expanded(
          child: SingleChildScrollView(
            controller: controller,
            child: SizedBox(height: height),
          ),
        );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 200,
          child: Row(children: [list(a, 1600), list(b, 1000)]),
        ),
      ),
    );
    a.jumpTo(500);
    expect(b.offset, closeTo(200, 0.5));
    b.jumpTo(0);
    expect(a.offset, 0);
    isOn = false;
    a.jumpTo(500);
    expect(b.offset, 0);
    link.dispose();
  });

  testWidgets('side by side trees scroll together', (tester) async {
    final TreeViewController tall = TreeViewController(_wideTree(80));
    final TreeViewController other = TreeViewController(_wideTree(80));
    final TreeCompareController compare = TreeCompareController(
      primary: tall,
      secondary: other,
      secondaryName: 'other.nwk',
      source: fake,
    );
    // The comparison disposes the second tree.
    addTearDown(() {
      compare.dispose();
      tall.dispose();
    });
    await compare.refresh();
    await tester.pumpWidget(
      MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: TreeComparePanel(
            compare: compare,
            viewStyle: const TreeViewStyle(),
            onClose: () {},
          ),
        ),
      ),
    );
    final List<ScrollController> verticals = [
      for (final SingleChildScrollView view
          in tester.widgetList<SingleChildScrollView>(
              find.byType(SingleChildScrollView)))
        if (view.scrollDirection == Axis.vertical) view.controller!,
    ];
    expect(verticals, hasLength(2));
    final ScrollController left = verticals.first;
    final ScrollController right = verticals.last;
    expect(left.position.maxScrollExtent, greaterThan(0));

    left.jumpTo(left.position.maxScrollExtent / 2);
    await tester.pump();
    expect(right.offset, closeTo(right.position.maxScrollExtent / 2, 0.5));

    compare.setScrollTogether(false);
    left.jumpTo(0);
    await tester.pump();
    expect(right.offset, greaterThan(0));

    // Turning it on again lines the right tree up with the left.
    compare.setScrollTogether(true);
    await tester.pump();
    expect(right.offset, 0);
  });

  testWidgets('swapping sides while scrolled paints without errors',
      (tester) async {
    final TreeViewController tall = TreeViewController(_wideTree(80));
    final TreeViewController other = TreeViewController(_wideTree(80));
    final TreeCompareController compare = TreeCompareController(
      primary: tall,
      secondary: other,
      secondaryName: 'other.nwk',
      source: fake,
    );
    // The comparison disposes the second tree.
    addTearDown(() {
      compare.dispose();
      tall.dispose();
    });
    await compare.refresh();
    await tester.pumpWidget(
      MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: TreeComparePanel(
            compare: compare,
            viewStyle: const TreeViewStyle(),
            onClose: () {},
          ),
        ),
      ),
    );
    final ScrollController left = tester
        .widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .firstWhere((view) => view.scrollDirection == Axis.vertical)
        .controller!;
    left.jumpTo(left.position.maxScrollExtent);
    await tester.pump();
    // The canvases are rebuilt for the swapped trees, and the old scroll
    // views stay attached until the frame ends.
    await compare.swapSides();
    await tester.pump();
    expect(tester.takeException(), isNull);
    left.jumpTo(0);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test('tip name ends match what the canvas draws', () {
    final TreeGeometry geometry = TreeGeometry(
      controller: primary,
      viewportWidth: 400,
      nameWidth: 100,
    );
    // Ten pixels a character, fifteen when bold.
    double measure(InlineSpan span) {
      final String text = span.toPlainText();
      final bool isBold = span.style?.fontWeight == FontWeight.bold ||
          (span is TextSpan &&
              (span.children ?? const []).any(
                (child) => child.style?.fontWeight == FontWeight.bold,
              ));
      return text.length * (isBold ? 15.0 : 10.0);
    }

    double end({
      bool isBold = false,
      String? values,
      double right = double.infinity,
    }) =>
        treeTipNameEnd(
          controller: primary,
          geometry: geometry,
          viewStyle: const TreeViewStyle(),
          labelStyle: const TextStyle(),
          measure: measure,
          x: 0,
          label: 'Abc',
          isFolded: false,
          tips: 1,
          isBold: isBold,
          values: values,
          valueStyle: const TextStyle(),
          right: right,
        );
    final double name = end();
    expect(end(isBold: true), greaterThan(name));
    // Values sit after the name.
    expect(end(values: '0.12'), name + SeguiSpacing.md + 40);
    // Names and values stop where the canvas cuts them.
    expect(
      end(values: '0.12', right: name + SeguiSpacing.md + 5),
      name + SeguiSpacing.md + 5,
    );
    // Values without room are left out.
    expect(end(values: '0.12', right: name + 5), name);
    expect(end(right: name - 10), name - 10);
  });

  testWidgets('a tanglegram edited from a figure opens compared, once',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final List<(String, int)> opened = [];
    final TreeViewData data = TreeViewData(_tree());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: TreeExplorer(
              fileName: 'left.nwk',
              treeCount: 1,
              data: data,
              comparison: const FigureTreeComparison(
                rightPath: 'data/right.nwk',
                rightIndex: 2,
                untangle: false,
              ),
              compareLoader: (path, index) async {
                opened.add((path, index));
                return TreeViewData(_tree(), index: index);
              },
              compareSource: fake,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(opened, [('data/right.nwk', 2)]);
    expect(fake.lastUntangle, isFalse);
    expect(find.byType(TreeComparePanel), findsOneWidget);
    // Closing it keeps it closed.
    await tester.tap(find.byTooltip('Close comparison'));
    await tester.pumpAndSettle();
    expect(find.byType(TreeComparePanel), findsNothing);
    expect(opened, hasLength(1));
  });

  testWidgets('laptops describe the compared tree selected last',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: TreeExplorer(
              fileName: 'left.nwk',
              treeCount: 1,
              data: TreeViewData(_tree()),
              comparison: const FigureTreeComparison(
                rightPath: 'data/right.nwk',
                rightIndex: 0,
                untangle: false,
              ),
              compareLoader: (path, index) async => TreeViewData(_tree()),
              compareSource: fake,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final TreeCompareController shown =
        tester.widget<TreeComparePanel>(find.byType(TreeComparePanel)).compare;
    shown.secondary.select(3);
    await tester.pumpAndSettle();
    expect(shown.active, shown.secondary);
    final Finder status = find.byType(TreeStatusBar);
    expect(
      find.descendant(of: status, matching: find.textContaining('B')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: status,
        matching: find.byTooltip('Clear selection'),
      ),
    );
    await tester.pumpAndSettle();
    expect(shown.secondary.isSelected, isFalse);
  });

  testWidgets('switches between side by side and conflicts', (tester) async {
    await compare.refresh();
    bool isClosed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: TreeComparePanel(
            compare: compare,
            viewStyle: const TreeViewStyle(),
            onClose: () => isClosed = true,
          ),
        ),
      ),
    );
    expect(find.byType(TreeTangle), findsOneWidget);
    expect(find.text('Untangle'), findsOneWidget);
    expect(find.textContaining('other.nwk · RF 2/2'), findsOneWidget);

    await tester.tap(find.text('Conflicts'));
    await tester.pump();
    expect(compare.view, TreeCompareView.conflicts);
    expect(find.byType(TreeConflicts), findsOneWidget);
    expect(find.text('Untangle'), findsNothing);

    await tester.tap(find.byTooltip('Close comparison'));
    expect(isClosed, isTrue);
  });
}

TreeFigureSettings _settings() => const TreeFigureSettings(
      rowHeight: 20,
      branchWidth: 1.5,
      tipFontSize: 12,
      showTipNames: true,
      boldTips: false,
      alignTips: false,
      showNodeLabels: true,
      axis: TreeFigureAxis.scaleBar,
      grid: false,
      scaleBarAlign: TreeFigureScaleBarAlign.left,
      axisUnit: '',
      barOpacity: 0.3,
      barThickness: 0.4,
    );
