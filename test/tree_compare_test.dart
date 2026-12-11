import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_compare_view.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/src/rust/api/tree_compare.dart';
import 'package:segui/styles/themes.dart';

// ((A,B),C) with nodes numbered as listed.
MemoryTreeSource _tree() => MemoryTreeSource(const [
      MemoryTreeNode(),
      MemoryTreeNode(parent: 0),
      MemoryTreeNode(parent: 1, label: 'A'),
      MemoryTreeNode(parent: 1, label: 'B'),
      MemoryTreeNode(parent: 0, label: 'C'),
    ]);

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
    lastPair = (left, right);
    final Object? error = failure;
    if (error != null) throw error;
    return const TreeCompareData(
      links: [
        TreeTipLink(left: 2, right: 2),
        TreeTipLink(left: 3, right: 4),
        TreeTipLink(left: 4, right: 3),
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
