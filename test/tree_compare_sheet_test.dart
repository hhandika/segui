import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/viewers/tree/tree_compare_sheet.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/services/viewers/viewer_files.dart';
import 'package:segui/services/viewers/viewer_format.dart';
import 'package:segui/styles/themes.dart';

void main() {
  final String treePath = p.join('data', 'second.nwk');
  final String tablePath = p.join('data', 'links.csv');

  Future<List<TreeCompareFiles?>> pumpSheet(
    WidgetTester tester, {
    List<String>? viewerTrees,
    OpenTree? open,
    int trees = 1,
    String? picked,
    List<String>? recentTrees,
    Size size = const Size(1200, 900),
  }) async {
    tester.view.physicalSize = size;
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
                        viewerTrees: viewerTrees == null
                            ? null
                            : Future.value(viewerTrees),
                        recentTrees: recentTrees == null
                            ? null
                            : Future.value(recentTrees),
                        open: open,
                        countTrees: (path) async => trees,
                        pickTree: () async => picked ?? treePath,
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
    // No open files to list, so there is nothing to switch between.
    expect(find.text('From disk'), findsNothing);
    expect(find.text('Choose a tip table'), findsNothing);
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
    await tester.tap(find.text('Add tip links'));
    await tester.pumpAndSettle();
    expect(find.text('Tip links · optional'), findsOneWidget);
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

  testWidgets('Viewer trees are picked from a list', (tester) async {
    final String first = p.join('data', 'first.nwk');
    final String third = p.join('data', 'third.tre');
    final List<TreeCompareFiles?> results =
        await pumpSheet(tester, viewerTrees: [first, third]);
    // Listing open files hides the file field.
    expect(find.text('Choose a tree'), findsNothing);
    expect(find.text('Filter by name'), findsNothing);
    expect(compareButton(tester).onPressed, isNull);
    await tester.tap(find.text('third.tre'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a tree'), findsNothing);
    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    expect(results.single?.tree, third);
  });

  testWidgets('Each tab compares its own choice', (tester) async {
    final List<TreeCompareFiles?> results = await pumpSheet(
      tester,
      viewerTrees: [p.join('data', 'first.nwk')],
    );
    await tester.tap(find.text('first.nwk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From disk'));
    await tester.pumpAndSettle();
    expect(find.text('first.nwk'), findsNothing);
    // The tree picked in the other tab is not compared from here.
    expect(compareButton(tester).onPressed, isNull);
    await tester.tap(find.text('Choose a tree'));
    await tester.pumpAndSettle();
    expect(find.text('second.nwk'), findsOneWidget);
    // Coming back keeps the choice made in the list.
    await tester.tap(find.text('Open files'));
    await tester.pumpAndSettle();
    expect(find.text('second.nwk'), findsNothing);
    expect(
      tester
          .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
          .groupValue,
      p.join('data', 'first.nwk'),
    );
    await tester.tap(find.text('From disk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    expect(results.single?.tree, treePath);
  });

  testWidgets('Recent trees are picked in their own tab', (tester) async {
    final String recent = p.join('data', 'recent.nwk');
    final List<TreeCompareFiles?> results = await pumpSheet(
      tester,
      viewerTrees: [p.join('data', 'first.nwk')],
      recentTrees: [recent],
    );
    expect(find.text('recent.nwk'), findsNothing);
    await tester.tap(find.text('Recent'));
    await tester.pumpAndSettle();
    expect(find.text('first.nwk'), findsNothing);
    await tester.tap(find.text('recent.nwk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    expect(results.single?.tree, recent);
  });

  testWidgets('Tabs without trees are left out', (tester) async {
    await pumpSheet(
      tester,
      viewerTrees: [],
      recentTrees: [p.join('data', 'recent.nwk')],
    );
    expect(find.text('Open files'), findsNothing);
    expect(find.text('From disk'), findsOneWidget);
    // Recent is first, so its list shows.
    expect(find.text('recent.nwk'), findsOneWidget);
  });

  testWidgets('Phones shorten the tabs', (tester) async {
    await pumpSheet(
      tester,
      viewerTrees: [p.join('data', 'first.nwk')],
      recentTrees: [p.join('data', 'recent.nwk')],
      size: const Size(412, 915),
    );
    for (final TreeCompareTab tab in TreeCompareTab.values) {
      expect(find.text(tab.shortLabel), findsWidgets);
      expect(find.byIcon(tab.icon), findsOneWidget);
    }
    expect(find.text('From disk'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('Recent trees include those in recent folders', () async {
    final Directory dir = await Directory.systemTemp.createTemp('compare_');
    addTearDown(() => dir.delete(recursive: true));
    final Directory folder = Directory(p.join(dir.path, 'trees'))..createSync();
    File write(String parent, String name) =>
        File(p.join(parent, name))..writeAsStringSync('(A,B);');
    final File open = write(dir.path, 'open.nwk');
    final File single = write(dir.path, 'single.nwk');
    final File tenth = write(folder.path, 'locus_10.nwk');
    final File second = write(folder.path, 'locus_2.nwk');
    write(folder.path, 'notes.txt');
    ViewerRecent file(File file) =>
        ViewerRecent(path: file.path, isFolder: false);
    expect(
      await recentTreesOf(
        [
          file(open),
          file(tenth),
          ViewerRecent(path: folder.path, isFolder: true),
          file(File(p.join(dir.path, 'gone.nwk'))),
          ViewerRecent(path: p.join(dir.path, 'gone'), isFolder: true),
          file(single),
        ],
        openPath: open.path,
      ),
      // Newest first, each file once, and a folder's trees by name.
      [tenth.path, second.path, single.path],
    );
  });

  testWidgets('A tree number survives filtering its file out', (tester) async {
    final List<TreeCompareFiles?> results = await pumpSheet(
      tester,
      viewerTrees: [
        for (int i = 0; i < 9; i++) p.join('data', 'locus_$i.nwk'),
      ],
      trees: 5,
    );
    await tester.tap(find.text('locus_1.nwk'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(TreeCompareNumberField),
        matching: find.byType(TextField),
      ),
      '4',
    );
    final Finder filter = find.widgetWithText(TextField, 'Filter by name');
    await tester.enterText(filter, 'locus_2');
    await tester.pumpAndSettle();
    expect(find.byType(TreeCompareNumberField), findsNothing);
    await tester.enterText(filter, 'locus');
    await tester.pumpAndSettle();
    expect(find.text('4'), findsOneWidget);
    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    expect(results.single?.index, 3);
  });

  testWidgets('Long lists filter by name', (tester) async {
    await pumpSheet(
      tester,
      viewerTrees: [
        for (int i = 0; i < 30; i++) p.join('data', 'locus_$i.nwk'),
      ],
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Filter by name'),
      'LOCUS_27',
    );
    await tester.pumpAndSettle();
    expect(find.byType(RadioListTile<String>), findsOneWidget);
    expect(find.text('locus_27.nwk'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Only other trees of the viewer are offered', () async {
    final Directory dir = await Directory.systemTemp.createTemp('compare_');
    addTearDown(() => dir.delete(recursive: true));
    File write(String name, String text) =>
        File(p.join(dir.path, name))..writeAsStringSync(text);
    final File open = write('open.nwk', '(A,B);');
    final File other = write('other.tre', '(A,B);');
    final File nexusTree =
        write('tree.nex', '#NEXUS\nbegin trees;\ntree t = (A,B);\nend;');
    final File alignment =
        write('locus.nex', '#NEXUS\nbegin data;\nmatrix\nA AC\n;\nend;');
    final File table = write('links.csv', 'a,b');
    final File xml = write('species.xml', '<phyloxml></phyloxml>');
    final File text = write('notes.nwk', 'notes');
    expect(
      await compareTreesOf(
        [open, other, nexusTree, alignment, table, xml, text],
        openPath: open.path,
        formats: {
          xml.path: ViewerFormat.tree,
          text.path: ViewerFormat.text,
        },
      ),
      [other.path, nexusTree.path, xml.path],
    );
  });

  test('Large viewer lists are checked for trees in the background', () async {
    final Directory dir = await Directory.systemTemp.createTemp('compare_');
    addTearDown(() => dir.delete(recursive: true));
    final List<File> files = [
      for (int i = 0; i < 450; i++)
        File(p.join(dir.path, 'f$i.nex'))
          ..writeAsStringSync(i % 100 == 0
              ? '#NEXUS\nbegin trees;\ntree t = (A,B);\nend;'
              : '#NEXUS\nbegin data;\nmatrix\nA AC\n;\nend;'),
    ];
    expect(
      await compareTreesOf(files),
      [for (int i = 0; i < 450; i += 100) files[i].path],
    );
  });

  testWidgets('Files with several trees ask which one', (tester) async {
    final List<TreeCompareFiles?> results = await pumpSheet(tester, trees: 12);
    expect(find.byType(TreeCompareNumberField), findsNothing);
    await tester.tap(find.text('Choose a tree'));
    await tester.pumpAndSettle();
    final Finder number = find.descendant(
      of: find.byType(TreeCompareNumberField),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(number).controller!.text, '1');
    expect(find.text('of 12'), findsOneWidget);
    await tester.enterText(number, '13');
    await tester.pumpAndSettle();
    expect(find.text('Enter 1 to 12'), findsOneWidget);
    expect(compareButton(tester).onPressed, isNull);
    await tester.enterText(number, '7');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next tree'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    expect(results.single?.index, 7);
  });

  testWidgets('Another tree of the open file can be compared', (tester) async {
    final String open = p.join('data', 'open.trees');
    final List<TreeCompareFiles?> results = await pumpSheet(
      tester,
      open: (path: open, index: 1, count: 3),
    );
    await tester.tap(find.text('This file · 3 trees'));
    await tester.pumpAndSettle();
    final Finder number = find.descendant(
      of: find.byType(TreeCompareNumberField),
      matching: find.byType(TextField),
    );
    // Starts at the next tree, and steps over the open one.
    expect(tester.widget<TextField>(number).controller!.text, '3');
    await tester.tap(find.byTooltip('Previous tree'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(number).controller!.text, '1');
    await tester.enterText(number, '2');
    await tester.pumpAndSettle();
    expect(find.text('Already open'), findsOneWidget);
    expect(compareButton(tester).onPressed, isNull);
    await tester.enterText(number, '1');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    expect(results.single?.tree, open);
    expect(results.single?.index, 0);
  });

  testWidgets('A browsed open file starts beside the open tree',
      (tester) async {
    final List<TreeCompareFiles?> results = await pumpSheet(
      tester,
      // Still being counted when the sheet opens.
      open: (path: treePath, index: 0, count: null),
      trees: 5,
    );
    await tester.tap(find.text('Choose a tree'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    expect(results.single?.index, 1);
  });

  testWidgets('Files that are not trees are refused', (tester) async {
    await pumpSheet(tester, picked: p.join('data', 'links.csv'));
    await tester.tap(find.text('Choose a tree'));
    await tester.pumpAndSettle();
    expect(find.text('Not a tree file'), findsOneWidget);
    expect(compareButton(tester).onPressed, isNull);
  });

  test('NEXUS files are accepted when they hold trees', () async {
    final Directory dir = await Directory.systemTemp.createTemp('compare_');
    addTearDown(() => dir.delete(recursive: true));
    final File tree = File(p.join(dir.path, 'tree.nex'))
      ..writeAsStringSync('#NEXUS\nbegin trees;\ntree t = (A,B);\nend;');
    final File locus = File(p.join(dir.path, 'locus.nex'))
      ..writeAsStringSync('#NEXUS\nbegin data;\nmatrix\nA AC\n;\nend;');
    expect(await isCompareTreeFile(tree.path), isTrue);
    expect(await isCompareTreeFile(locus.path), isFalse);
  });

  test('Dropped files are checked by extension', () async {
    expect(await isCompareTreeFile(p.join('a', 'tree.NWK')), isTrue);
    expect(await isCompareTreeFile(p.join('a', 'links.csv')), isFalse);
    expect(isTipLinkFile(p.join('a', 'links.tsv')), isTrue);
    expect(isTipLinkFile(p.join('a', 'tree.nex')), isFalse);
  });
}
