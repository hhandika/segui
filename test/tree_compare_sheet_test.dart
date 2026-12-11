import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/viewers/tree/tree_compare_sheet.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/styles/themes.dart';

void main() {
  final String treePath = p.join('data', 'second.nwk');
  final String tablePath = p.join('data', 'links.csv');

  Future<List<TreeCompareFiles?>> pumpSheet(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final List<TreeCompareFiles?> results = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                results.add(
                  await showDialog<TreeCompareFiles>(
                    context: context,
                    builder: (context) => Dialog(
                      child: TreeCompareSheet(
                        pickTree: () async => treePath,
                        pickTable: () async => tablePath,
                      ),
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return results;
  }

  FilledButton compareButton(WidgetTester tester) => tester.widget(
        find.ancestor(
          of: find.text('Compare'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );

  testWidgets('Compare waits for a tree; the tip table is optional',
      (tester) async {
    final List<TreeCompareFiles?> results = await pumpSheet(tester);
    expect(find.text('Compare trees'), findsOneWidget);
    expect(find.text('Tip links · optional'), findsOneWidget);
    expect(compareButton(tester).onPressed, isNull);

    await tester.tap(find.text('Choose a tree'));
    await tester.pumpAndSettle();
    expect(find.text('second.nwk'), findsOneWidget);
    expect(compareButton(tester).onPressed, isNotNull);

    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    expect(results.single?.tree, treePath);
    expect(results.single?.tipLinks, isNull);
  });

  testWidgets('Compare returns the tip table when chosen', (tester) async {
    final List<TreeCompareFiles?> results = await pumpSheet(tester);
    await tester.tap(find.text('Choose a tree'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a tip table'));
    await tester.pumpAndSettle();
    expect(find.text('links.csv'), findsOneWidget);
    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    expect(results.single?.tipLinks, tablePath);
  });

  testWidgets('Cancel closes without comparing', (tester) async {
    final List<TreeCompareFiles?> results = await pumpSheet(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(results.single, isNull);
  });

  test('Dropped files are checked by extension', () {
    expect(isCompareTreeFile(p.join('a', 'tree.NWK')), isTrue);
    expect(isCompareTreeFile(p.join('a', 'links.csv')), isFalse);
    expect(isTipLinkFile(p.join('a', 'links.tsv')), isTrue);
    expect(isTipLinkFile(p.join('a', 'tree.nex')), isFalse);
  });
}
