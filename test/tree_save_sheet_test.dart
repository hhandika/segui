import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/viewers/tree/tree_save_sheet.dart';
import 'package:segui/services/viewers/tree_save.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/themes.dart';

void main() {
  final String source = p.join('data', 'trees.nex');

  // Opens the sheet; Save to answers with [picked], recording what it was
  // asked for in [asked].
  Future<List<TreeSaveRequest?>> pumpSheet(
    WidgetTester tester, {
    TreeSaveFormat sourceFormat = TreeSaveFormat.nexus,
    List<TreeSaveFormat> formats = const [
      TreeSaveFormat.nexus,
      TreeSaveFormat.newick,
      TreeSaveFormat.extendedNewick,
    ],
    int? treeCount = 1,
    String? picked,
    List<String>? asked,
  }) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final List<TreeSaveRequest?> results = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                results.add(
                  await showDialog<TreeSaveRequest>(
                    context: context,
                    builder: (context) => Dialog(
                      child: TreeSaveSheet(
                        path: source,
                        sourceFormat: sourceFormat,
                        formats: formats,
                        treeCount: treeCount,
                        pickLocation: ({
                          required String suggestedName,
                          required TreeSaveFormat format,
                          String? directory,
                        }) async {
                          asked?.add(suggestedName);
                          return picked;
                        },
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

  testWidgets('Overwrite keeps the file and its format', (tester) async {
    final List<TreeSaveRequest?> results =
        await pumpSheet(tester, treeCount: 3);
    expect(find.text('Save tree'), findsOneWidget);
    expect(find.text('Replace trees.nex, keeping its other trees'),
        findsOneWidget);
    // Format and tree scope only matter for a new file.
    expect(find.byKey(const ValueKey('tree-save-format')), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(results.single, (
      path: source,
      format: TreeSaveFormat.nexus,
      allTrees: true,
      isOverwrite: true,
    ));
  });

  testWidgets('Save to offers only formats the tree fits', (tester) async {
    final String picked = p.join('data', 'copy.nwk');
    final List<String> asked = [];
    final List<TreeSaveRequest?> results = await pumpSheet(
      tester,
      treeCount: 3,
      picked: picked,
      asked: asked,
    );
    await tester.tap(find.text('Save to'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tree-save-format')));
    await tester.pumpAndSettle();
    expect(find.text('Extended Newick'), findsOneWidget);
    expect(find.text('PhyloXML'), findsNothing);
    expect(find.text('NeXML'), findsNothing);
    await tester.tap(find.text('Newick').last);
    await tester.pumpAndSettle();
    expect(find.text('Only formats that keep every part of this tree.'),
        findsOneWidget);
    await tester.tap(find.text('This tree only'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose file…'));
    await tester.pumpAndSettle();
    expect(asked, ['trees.nwk']);
    expect(results.single, (
      path: picked,
      format: TreeSaveFormat.newick,
      allTrees: false,
      isOverwrite: false,
    ));
  });

  testWidgets('A tree that no longer fits its file only saves to',
      (tester) async {
    final List<TreeSaveRequest?> results = await pumpSheet(
      tester,
      sourceFormat: TreeSaveFormat.phyloXml,
      formats: const [TreeSaveFormat.extendedNewick],
    );
    expect(find.text('The tree no longer fits PhyloXML'), findsOneWidget);
    // One tree, so there is nothing to choose between.
    expect(find.text('This tree only'), findsNothing);
    expect(find.text('Choose file…'), findsOneWidget);
    await tester.tap(find.text('Choose file…'));
    await tester.pumpAndSettle();
    // Closing the file picker leaves the sheet open.
    expect(find.text('Save tree'), findsOneWidget);
    expect(results, isEmpty);
  });

  test('Extensions follow the format', () {
    expect(treeSaveExtensionFits('a.nwk', TreeSaveFormat.newick), isTrue);
    expect(treeSaveExtensionFits('a.NEX.gz', TreeSaveFormat.nexus), isTrue);
    expect(treeSaveExtensionFits('a.nex', TreeSaveFormat.newick), isFalse);
    expect(treeSavePath('a', TreeSaveFormat.nexus), 'a.nex');
    expect(treeSavePath('a.tre', TreeSaveFormat.nexus), 'a.tre');
    expect(treeSaveFileName(p.join('d', 'x.tree.gz'), TreeSaveFormat.neXml),
        'x.nexml');
  });
}
