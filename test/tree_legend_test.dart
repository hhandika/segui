import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_support.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/src/rust/api/tree_compare.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/themes.dart';

MemoryTreeSource _tree() => MemoryTreeSource(const [
      MemoryTreeNode(),
      MemoryTreeNode(parent: 0, length: 0.5, support: 98),
      MemoryTreeNode(parent: 1, label: 'A', length: 0.1),
      MemoryTreeNode(parent: 1, label: 'B', length: 0.3),
      MemoryTreeNode(parent: 0, label: 'C', length: 0.4),
    ]);

const TreeCompareData _data = TreeCompareData(
  linkStatus: [TreeLinkStatus.shared],
  links: [TreeTipLink(left: 2, right: 2)],
  leftStatus: [],
  rightStatus: [],
  leftArcs: [],
  rightArcs: [],
  rf: 0,
  rfTotal: 2,
  crossings: 0,
  units: 1,
  unmatched: 0,
  unlinkedLeft: 0,
  unlinkedRight: 0,
);

/// A tree collapsed above its strong cutoff, so no weak range is left.
class _StrongOnlySource extends MemoryTreeSource {
  _StrongOnlySource() : super(_tree().nodes);

  @override
  int setCollapse(double? cutoff, int node) => node;

  @override
  TreeSupportInfo supportInfo(
    TreeSupportPreset? preset, {
    double weak = 0,
    double strong = 0,
    int? part,
  }) {
    return const TreeSupportInfo(
      hasSupport: true,
      isFraction: false,
      weak: 97,
      strong: 97,
      strongText: '≥97',
      weakText: '',
      label: 'UFboot',
      parts: ['Support'],
      partIndex: 0,
      partName: 'Support',
    );
  }
}

void main() {
  late TreeViewController controller;

  setUp(() {
    controller = TreeViewController(_tree())
      ..setSupportSymbols(TreeSupportPreset.bootstrap);
  });

  Future<void> pumpLegend(
    WidgetTester tester,
    TreeViewStyle style, {
    TreeCompareController? compare,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: TreeLegend(
                controller: controller,
                viewStyle: style,
                compare: compare,
                fileName: 'species.nwk',
              ),
            ),
          ),
        ),
      ),
    );
  }

  BoxDecoration decoration(WidgetTester tester) => tester
      .widget<DecoratedBox>(find.byKey(const ValueKey('tree-legend-box')))
      .decoration as BoxDecoration;

  testWidgets('Background is a card, an outline, or nothing', (tester) async {
    await pumpLegend(tester, const TreeViewStyle());
    expect(decoration(tester).color, isNotNull);
    expect(decoration(tester).border, isNotNull);

    await pumpLegend(
      tester,
      const TreeViewStyle(legendBackground: TreeLegendBackground.outline),
    );
    expect(decoration(tester).color, isNull);
    expect(decoration(tester).border, isNotNull);

    await pumpLegend(
      tester,
      const TreeViewStyle(legendBackground: TreeLegendBackground.none),
    );
    expect(decoration(tester).color, isNull);
    expect(decoration(tester).border, isNull);
  });

  testWidgets('Size sets the text style', (tester) async {
    double fontSize() => tester
        .widget<Text>(
          find
              .descendant(
                of: find.byKey(const ValueKey('tree-legend-symbols')),
                matching: find.byType(Text),
              )
              .first,
        )
        .style!
        .fontSize!;
    await pumpLegend(tester, const TreeViewStyle());
    final double small = fontSize();
    await pumpLegend(
      tester,
      const TreeViewStyle(legendSize: TreeLegendSize.large),
    );
    expect(fontSize(), greaterThan(small));
  });

  testWidgets('Turning an item off hides its row', (tester) async {
    await pumpLegend(tester, const TreeViewStyle());
    expect(find.byKey(const ValueKey('tree-legend-symbols')), findsOneWidget);
    await pumpLegend(
      tester,
      const TreeViewStyle(legendItems: {TreeLegendItem.bars}),
    );
    expect(find.byKey(const ValueKey('tree-legend-symbols')), findsNothing);
  });

  testWidgets('Stacked names line up first, or last', (tester) async {
    double left(String text) => tester.getTopLeft(find.text(text)).dx;
    await pumpLegend(tester, const TreeViewStyle());
    expect(find.byKey(const ValueKey('tree-legend-table')), findsOneWidget);
    // Names first: the support name before its symbols.
    expect(left('Bootstrap'), lessThan(left('≥70')));
    await pumpLegend(
      tester,
      const TreeViewStyle(legendNames: TreeLegendNames.last),
    );
    expect(left('Bootstrap'), greaterThan(left('≥70')));
  });

  testWidgets('Names can be left out', (tester) async {
    for (final TreeLegendLayout layout in TreeLegendLayout.values) {
      await pumpLegend(
        tester,
        TreeViewStyle(legendLayout: layout, legendNames: TreeLegendNames.none),
      );
      expect(find.text('Bootstrap'), findsNothing);
      expect(find.text('≥70'), findsOneWidget);
    }
  });

  testWidgets('Names setting offers none', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(child: TreeLegendSettings()),
            ),
          ),
        ),
      ),
    );
    final Finder names = find.byKey(const ValueKey('tree-legend-names'));
    await tester.tap(find.descendant(of: names, matching: find.text('None')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SegmentedButton<TreeLegendNames>>(names).selected,
      {TreeLegendNames.none},
    );
  });

  testWidgets('Open symbol hides without a weak range', (tester) async {
    Finder symbols() => find.descendant(
          of: find.byKey(const ValueKey('tree-legend-symbols')),
          matching: find.byType(TreeNodeSymbol),
        );
    await pumpLegend(tester, const TreeViewStyle());
    expect(symbols(), findsNWidgets(2));
    controller = TreeViewController(_StrongOnlySource())
      ..setSupportSymbols(TreeSupportPreset.ufBoot);
    await pumpLegend(tester, const TreeViewStyle());
    expect(symbols(), findsOneWidget);
    expect(find.text('≥97'), findsOneWidget);
  });

  testWidgets('Custom cutoffs start at the collapse cutoff', (tester) async {
    final TreeViewController tree = TreeViewController(_StrongOnlySource());
    addTearDown(tree.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: SafeArea(child: TreeSymbolCutoffs(controller: tree, step: 5)),
          ),
        ),
      ),
    );
    double strong() => tester
        .widget<TreeCutoffStepper>(
          find.widgetWithText(TreeCutoffStepper, 'Strong from'),
        )
        .value;
    expect(find.text('Weak from'), findsOneWidget);
    expect(strong(), 70);
    tree.setCollapse(80);
    await tester.pump();
    expect(find.text('Weak from'), findsNothing);
    expect(strong(), 80);
    tree.setCollapse(null);
    await tester.pump();
    expect(find.text('Weak from'), findsOneWidget);
    expect(strong(), 70);
  });

  testWidgets('Row layout puts items on one line', (tester) async {
    await pumpLegend(
      tester,
      const TreeViewStyle(legendLayout: TreeLegendLayout.row),
    );
    expect(find.byKey(const ValueKey('tree-legend-row')), findsOneWidget);
  });

  testWidgets('Title shows the file name or custom text', (tester) async {
    await pumpLegend(tester, const TreeViewStyle());
    expect(find.byKey(const ValueKey('tree-legend-title')), findsNothing);
    await pumpLegend(
      tester,
      const TreeViewStyle(legendTitle: TreeLegendTitle.fileName),
    );
    expect(find.text('species.nwk'), findsOneWidget);
    await pumpLegend(
      tester,
      const TreeViewStyle(
        legendTitle: TreeLegendTitle.custom,
        legendTitleText: 'Support',
      ),
    );
    expect(find.text('Support'), findsOneWidget);
  });

  testWidgets('Compare key follows the compare view', (tester) async {
    final TreeViewController other = TreeViewController(_tree());
    final TreeCompareController compare = TreeCompareController(
      primary: controller,
      secondary: other,
      secondaryName: 'other.nwk',
    )..data = _data;
    addTearDown(compare.dispose);
    await pumpLegend(tester, const TreeViewStyle(), compare: compare);
    expect(find.text('Tip link'), findsOneWidget);
    expect(find.text('Conflicting clade'), findsNothing);

    compare.view = TreeCompareView.conflicts;
    await pumpLegend(tester, const TreeViewStyle(), compare: compare);
    expect(find.text('Conflicting clade'), findsOneWidget);
    expect(find.text('Moved clade'), findsOneWidget);
    expect(find.text('Tip link'), findsNothing);
  });
}
