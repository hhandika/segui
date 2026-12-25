import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'tree_test_utils.dart';

// Species beside their vouchers; one species shows up twice, apart.
MemoryTreeSource sharedNames() => MemoryTreeSource(const [
      MemoryTreeNode(),
      MemoryTreeNode(parent: 0, length: 1),
      MemoryTreeNode(parent: 1, label: 'Crocidura_lea_USNM_1', length: 1),
      MemoryTreeNode(parent: 1, label: 'Crocidura_lea_LSUMZ_2', length: 1),
      MemoryTreeNode(parent: 0, length: 1),
      MemoryTreeNode(parent: 4, label: 'Crocidura_solita_FMNH_3', length: 1),
      MemoryTreeNode(parent: 4, label: 'Crocidura_ordinaria_MZB_4', length: 1),
      MemoryTreeNode(parent: 4, label: 'Crocidura_solita_NMV_5', length: 1),
    ]);

Finder switchOf(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(Switch),
    );

String shown(TreeViewController c, String label) =>
    c.source.tipSpans(label).map((s) => s.text).join();

void main() {
  testWidgets('Label shared names groups runs and hides their text',
      (tester) async {
    await pumpExplorer(tester, source: sharedNames());
    final TreeViewController c =
        tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
    // Works on the whole tree, without a selection.
    expect(c.isSelected, isFalse);
    await tester.tap(find.byKey(const ValueKey('tree-mark-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tree-group-item')));
    await tester.pumpAndSettle();
    expect(find.text('Groups neighboring tips in the whole tree.'),
        findsOneWidget);
    await tester.tap(switchOf('tree-group-abbreviate'));
    await tester.pump();
    final Finder shade = switchOf('tree-mark-shade');
    await tester.ensureVisible(shade);
    await tester.tap(shade);
    await tester.pump();
    final Finder vertical = find.text('Vertical');
    await tester.ensureVisible(vertical);
    await tester.tap(vertical);
    await tester.pump();
    expect(
      find.text('Text longer than its bar stays horizontal'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('tree-group-apply')));
    await tester.pumpAndSettle();

    final List<TreeCladeMark> labels = c.cladeMarks;
    expect(
      labels.map((m) => m.label).toList(),
      ['C. lea', 'C. solita', 'C. ordinaria', 'C. solita'],
    );
    expect(labels.every((m) => m.shade && m.italic), isTrue);
    expect(
      labels.every((m) => m.direction == TreeLabelDirection.vertical),
      isTrue,
    );
    expect(c.hasTipGroups, isTrue);
    expect(shown(c, 'Crocidura_lea_USNM_1'), 'USNM 1');

    // The Labels panel turns the shared text back on.
    await tester.tap(find.byTooltip('Labels'));
    await tester.pumpAndSettle();
    final Finder hide = find.byKey(const ValueKey('tree-group-hide-switch'));
    await tester.ensureVisible(hide);
    await tester.tap(hide);
    await tester.pumpAndSettle();
    expect(c.tipGroupsHidden, isFalse);
    expect(shown(c, 'Crocidura_lea_USNM_1'), 'Crocidura_lea_USNM_1');
  });

  testWidgets('A bad pattern turns off Add labels', (tester) async {
    await pumpExplorer(tester, source: sharedNames());
    await tester.tap(find.byKey(const ValueKey('tree-mark-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tree-group-item')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('tree-group-pattern')), '(');
    await tester.pump();
    final FilledButton apply =
        tester.widget(find.byKey(const ValueKey('tree-group-apply')));
    expect(apply.onPressed, isNull);
  });

  test('Grouping a clade leaves other tips alone', () {
    final TreeViewController c = TreeViewController(sharedNames());
    c.select(4);
    final int groups = c.groupTips(TreeGroupSpec(
      words: 2,
      pattern: '',
      abbreviate: false,
      hideShared: true,
      mark: markSpec(TreeMarkStyle.label),
    ));
    expect(groups, 3);
    expect(shown(c, 'Crocidura_lea_USNM_1'), 'Crocidura_lea_USNM_1');
    expect(shown(c, 'Crocidura_solita_FMNH_3'), 'FMNH 3');
    // Removing the labels shows the full names again.
    c.clearCladeMarks();
    expect(c.hasTipGroups, isFalse);
    expect(shown(c, 'Crocidura_solita_FMNH_3'), 'Crocidura_solita_FMNH_3');
  });
}
