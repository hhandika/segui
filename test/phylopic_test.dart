import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/phylopic/phylopic_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_mark_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_match_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_shape.dart';
import 'package:segui/screens/viewers/tree/tree_shape_marks.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/phylopic/phylopic.dart';
import 'package:segui/services/phylopic/tip_matcher.dart';
import 'package:segui/services/providers/phylopic.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'databases_fake.dart';
import 'phylopic_fake.dart';
import 'tree_test_utils.dart';

void main() {
  group('Names', () {
    test('go from the species to the genus', () {
      expect(
        phyloPicNames('Rattus_norvegicus_MVZ123'),
        ['rattus norvegicus', 'rattus'],
      );
      expect(phyloPicNames("'Rattus rattus'"), ['rattus rattus', 'rattus']);
      expect(phyloPicNames('Rattus_sp._1'), ['rattus']);
      expect(phyloPicNames('Rattus_cf_rattus'), ['rattus']);
      expect(phyloPicNames('Taxon_A'), ['taxon']);
      expect(phyloPicNames('98/100'), isEmpty);
      expect(phyloPicNames(''), isEmpty);
    });
  });

  group('Service', () {
    test('falls back to the genus and pages', () async {
      final FakeDatabaseClient client = fakePhyloPic();
      final PhyloPicService service = PhyloPicService(client);
      final PhyloPicResults first =
          await service.search(['Rattus_norvegicus', 'rattus']);
      expect(first.name, 'rattus');
      // Images without a drawing are left out.
      expect(first.images.map((i) => i.id), ['rat-1', 'rat-2']);
      expect(first.hasMore, isTrue);
      final PhyloPicResults second = await service.more(first);
      expect(second.images.map((i) => i.id), ['rat-3']);
      expect(second.hasMore, isFalse);
      expect((await service.more(second)).images, isEmpty);
      expect(
        client.requests.map((r) => r.url.queryParameters['filter_name']),
        containsAllInOrder(['rattus norvegicus', 'rattus']),
      );
      // The index version is read once.
      expect(client.requests.where((r) => r.url.path == '/'), hasLength(1));
    });

    test('reads an outdated index again once', () async {
      final FakeDatabaseClient client = fakePhyloPic(staleBuilds: 1);
      final PhyloPicResults results =
          await PhyloPicService(client).search(['rattus']);
      expect(results.images, hasLength(2));
      expect(client.requests.last.url.queryParameters['build'], '2');
      expect(
        PhyloPicService(fakePhyloPic(staleBuilds: 5)).search(['rattus']),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('filters licenses and finds nothing for unknown names', () async {
      final FakeDatabaseClient client = fakePhyloPic();
      final PhyloPicService service = PhyloPicService(client);
      await service.search(['rattus'], license: PhyloPicLicense.commercial);
      final Map<String, String> query =
          client.requests.last.url.queryParameters;
      expect(query['filter_license_nc'], 'false');
      expect(query.containsKey('filter_license_by'), isFalse);
      expect((await service.search(['unknown'])).images, isEmpty);
      expect((await service.search(const [])).images, isEmpty);
    });

    test('downloads the drawing with its credit', () async {
      final PhyloPicService service = PhyloPicService(fakePhyloPic());
      final PhyloPicResults results = await service.search(['rattus']);
      expect(await service.download(results.images.first),
          ratSilhouette.withContributor('B. Upload'));
    });

    test('only reaches PhyloPic', () async {
      for (final (String url, bool isAllowed) in const [
        ('https://api.phylopic.org/images', true),
        ('https://images.phylopic.org/a.svg', true),
        ('http://api.phylopic.org/', false),
        ('https://api.phylopic.org.example.com/', false),
        ('https://example.com/', false),
      ]) {
        expect(isPhyloPicUrl(Uri.parse(url)), isAllowed, reason: url);
      }
      final Map<String, Object?> item = phyloPicItem('x', 'X');
      ((item['_links']! as Map)['vectorFile'] as Map)['href'] =
          'https://example.com/vector.svg';
      expect(PhyloPicImage.fromJson(item), isNull);
      final HttpDatabaseClient client =
          HttpDatabaseClient(isAllowed: isPhyloPicUrl);
      addTearDown(client.close);
      await expectLater(
        client.read(Uri.parse('https://example.com/')),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('Picker', () {
    Future<List<FigureSilhouette?>> open(
      WidgetTester tester, {
      List<String> names = const [],
      DatabaseClient? client,
      Size size = const Size(1200, 1400),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final List<FigureSilhouette?> picked = [];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          phyloPicClientProvider.overrideWithValue(client ?? fakePhyloPic()),
          silhouetteToolsProvider
              .overrideWithValue(const FakeSilhouetteTools()),
        ],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    picked.add(await showPhyloPicSheet(context, names: names)),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      return picked;
    }

    for (final Size size in const [Size(1200, 1400), Size(390, 844)]) {
      testWidgets('shows licenses, loads more, and returns one at $size',
          (tester) async {
        final List<FigureSilhouette?> picked =
            await open(tester, names: ['rattus'], size: size);
        expect(find.byType(PhyloPicTile), findsNWidgets(2));
        expect(find.text('CC BY 4.0'), findsNWidgets(2));
        final Finder use = find.byKey(const ValueKey('phylopic-use'));
        expect(tester.widget<FilledButton>(use).onPressed, isNull);
        final Finder more = find.byKey(const ValueKey('phylopic-more'));
        await tester.ensureVisible(more);
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(find.byType(PhyloPicTile), findsNWidgets(3));
        expect(more, findsNothing);
        final Finder tile = find.byKey(const ValueKey('phylopic-rat-1'));
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.text('Rattus by A. Name'), findsOneWidget);
        await tester.tap(use);
        await tester.pumpAndSettle();
        expect(picked.single?.sourceId, 'rat-1');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('sends nothing until text is typed', (tester) async {
      final FakeDatabaseClient client = fakePhyloPic();
      await open(tester, client: client);
      expect(client.requests, isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('phylopic-query')),
        'ratt',
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, 'rattus'));
      await tester.pumpAndSettle();
      expect(find.byType(PhyloPicTile), findsNWidgets(2));
    });

    testWidgets('says when nothing matches or it is offline', (tester) async {
      await open(tester, names: ['unknown']);
      expect(find.text('No silhouettes found.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      bool isOffline = true;
      final FakeDatabaseClient online = fakePhyloPic();
      await open(
        tester,
        names: ['rattus'],
        client: FakeDatabaseClient(
          (url, form) => isOffline
              ? throw const DatabaseException('Could not connect.')
              : online.reply(url, form),
        ),
      );
      expect(find.text('Could not connect.'), findsOneWidget);
      isOffline = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byType(PhyloPicTile), findsNWidgets(2));
    });
  });

  group('Reuse and files', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('segui-svg-'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<List<FigureSilhouette?>> open(
      WidgetTester tester, {
      List<FigureSilhouette> used = const [],
      String? path,
      DatabaseClient? client,
    }) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final List<FigureSilhouette?> picked = [];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          phyloPicClientProvider.overrideWithValue(client ?? fakePhyloPic()),
          silhouetteToolsProvider
              .overrideWithValue(const FakeSilhouetteTools()),
          silhouettePathProvider.overrideWithValue(() async => path),
        ],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    picked.add(await showPhyloPicSheet(context, used: used)),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      return picked;
    }

    // Files are read in real time.
    Future<void> openSvg(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('silhouette-open')));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
    }

    testWidgets('uses a drawing again offline', (tester) async {
      final FakeDatabaseClient client = fakePhyloPic();
      final List<FigureSilhouette?> picked = await open(
        tester,
        used: const [ratSilhouette, ratSilhouette],
        client: client,
      );
      expect(find.text('On this tree'), findsOneWidget);
      // Each drawing shows once.
      expect(find.byType(SilhouetteTile), findsOneWidget);
      await tester.tap(find.byType(SilhouetteTile));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('phylopic-use')));
      await tester.pumpAndSettle();
      expect(picked.single, ratSilhouette);
      expect(client.requests, isEmpty);
    });

    testWidgets('opens an SVG with its credit', (tester) async {
      final String path = p.join(dir.path, 'my_shrew.svg');
      File(path).writeAsStringSync(ratSvg);
      final List<FigureSilhouette?> picked = await open(tester, path: path);
      await openSvg(tester);
      expect(find.widgetWithText(TextField, 'my shrew'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('silhouette-file-creator')),
        'C. Artist',
      );
      await tester.enterText(
        find.byKey(const ValueKey('silhouette-file-license')),
        'CC0 1.0',
      );
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('silhouette-file-use')));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(
        picked.single,
        const FigureSilhouette(
          name: 'my shrew',
          svg: ratSvg,
          attribution: 'C. Artist',
          licenseUrl: 'CC0 1.0',
        ),
      );
    });

    testWidgets('refuses other files', (tester) async {
      final String path = p.join(dir.path, 'notes.svg');
      File(path).writeAsStringSync('no drawing');
      final List<FigureSilhouette?> picked = await open(tester, path: path);
      await openSvg(tester);
      expect(find.text('The file is not an SVG image.'), findsNothing);
      expect(
          find.textContaining('cannot be used').evaluate().length +
              find.text('Not an SVG image').evaluate().length,
          1);
      File(path).writeAsBytesSync([0xff, 0xfe, 0x00, 0x80]);
      await openSvg(tester);
      expect(find.text('The file is not an SVG image.'), findsOneWidget);
      expect(picked, isEmpty);
    });
  });

  group('Matching', () {
    const List<TreeTipName> tips = [
      TreeTipName(node: 1, name: 'Rattus_norvegicus_MVZ1'),
      TreeTipName(node: 2, name: 'Rattus_norvegicus_MVZ2'),
      TreeTipName(node: 3, name: 'Rattus_rattus'),
      TreeTipName(node: 4, name: 'Mus_musculus'),
      TreeTipName(node: 5, name: 'Unknownia_nova'),
      TreeTipName(node: 6, name: '98/100'),
    ];

    test('groups tips and asks for each name once', () async {
      final List<TipNameGroup> groups = groupTipNames(tips);
      expect(groups.map((g) => g.name), [
        'Rattus norvegicus',
        'Rattus rattus',
        'Mus musculus',
        'Unknownia nova',
      ]);
      expect(groups.first.nodes, [1, 2]);
      final FakeDatabaseClient client = fakePhyloPic();
      final Map<String, String?> found = {};
      await TipMatcher(PhyloPicService(client)).match(
        groups,
        onMatch: (group, image) => found[group.name] = image?.id,
      );
      // The species is unknown, so the genus answers.
      expect(found, {
        'Rattus norvegicus': 'rat-1',
        'Rattus rattus': 'rat-1',
        'Mus musculus': 'mouse-1',
        'Unknownia nova': null,
      });
      expect(
        client.requests
            .where((r) => r.url.queryParameters['filter_name'] == 'rattus'),
        hasLength(1),
      );
    });

    test('stops when cancelled or offline', () async {
      final List<TipNameGroup> groups = [
        for (int i = 0; i < 50; i++)
          TipNameGroup(
              names: ['name${String.fromCharCode(97 + i % 26)}$i'], nodes: [i]),
      ];
      final CancelToken cancel = CancelToken();
      int given = 0;
      await expectLater(
        TipMatcher(PhyloPicService(fakePhyloPic())).match(
          groups,
          cancel: cancel,
          onMatch: (_, __) {
            if (++given == 3) cancel.cancel();
          },
        ),
        throwsA(isA<DatabaseCancelled>()),
      );
      expect(given, 3);
      final FakeDatabaseClient offline = FakeDatabaseClient(
        (url, form) => throw const DatabaseException('Could not connect.'),
      );
      await expectLater(
        TipMatcher(PhyloPicService(offline)).match(groups, onMatch: (_, __) {}),
        throwsA(isA<DatabaseException>()),
      );
      // The rest never start.
      expect(offline.requests.length, lessThanOrEqualTo(tipMatchParallel));
    });

    for (final Size size in const [Size(1200, 1400), Size(390, 844)]) {
      testWidgets('is reviewed before it is added at $size', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});
        final SharedPreferences preferences =
            await SharedPreferences.getInstance();
        List<TreeTipMarks>? marks;
        await tester.pumpWidget(ProviderScope(
          overrides: [
            settingProvider.overrideWithValue(preferences),
            phyloPicClientProvider.overrideWithValue(fakePhyloPic()),
            silhouetteToolsProvider
                .overrideWithValue(const FakeSilhouetteTools()),
          ],
          child: MaterialApp(
            theme: SeguiTheme.lightTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async =>
                      marks = await showResponsiveSheet<List<TreeTipMarks>>(
                    context: context,
                    builder: (context) =>
                        TreeMatchSheet(groups: groupTipNames(tips)),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.text('Rattus norvegicus · 2 tips'), findsOneWidget);
        expect(find.text('No silhouette found'), findsOneWidget);
        expect(
          find.widgetWithText(ActionChip, 'Unknownia nova'),
          findsOneWidget,
        );
        expect(find.text('Add 3'), findsOneWidget);
        final Finder box = find.descendant(
          of: find.byKey(const ValueKey('tree-match-rattus rattus')),
          matching: find.byType(Checkbox),
        );
        await tester.ensureVisible(box);
        await tester.pumpAndSettle();
        await tester.tap(box);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add 2'));
        await tester.pumpAndSettle();
        // The fake gives both names one drawing, so one mark holds them.
        expect(marks?.single.nodes, [1, 2, 4]);
        expect(marks?.single.spec.eachTip, isTrue);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('needs an inner branch', (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      expect(treeMatchReason(c), 'Select a branch first');
      c.select(c.source.rowNode(0)!, reveal: false);
      expect(treeMatchReason(c), 'Select an inner branch');
      c.select(4, reveal: false);
      expect(treeMatchReason(c), isNull);
    });
  });

  group('Tree', () {
    TreeMarkSpec spec(
      TreeSilhouetteSide side, {
      int size = 100,
      bool eachTip = false,
    }) =>
        TreeMarkSpec(
          style: TreeMarkStyle.silhouette,
          color: 0xFF1B9E77,
          label: '',
          reach: TreeBoxReach.names,
          radius: 0,
          align: TreeLabelAlign.center,
          alignTo: TreeMarkAlign.clade,
          textSize: 100,
          bold: false,
          italic: false,
          barWidth: 100,
          shade: false,
          silhouette: ratSilhouette,
          side: side,
          size: size,
          eachTip: eachTip,
        );

    testWidgets('is added from the menu and edited', (tester) async {
      await pumpExplorer(tester, phyloPic: fakePhyloPic());
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(4, reveal: false);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tree-mark-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tree-silhouette-item')));
      await tester.pumpAndSettle();
      // The clade label starts the search.
      expect(find.widgetWithText(TextField, 'primates'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('phylopic-query')),
        'rattus',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('phylopic-rat-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('phylopic-use')));
      await tester.pumpAndSettle();
      // Names it is past line up; before them there is nothing to line up.
      expect(find.text('Align to'), findsOneWidget);
      await tester.tap(find.text('Before names'));
      await tester.pumpAndSettle();
      expect(find.text('Align to'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('tree-mark-apply')));
      await tester.pumpAndSettle();
      TreeCladeMark mark() => c.cladeMarks.single;
      expect(mark().style, TreeMarkStyle.silhouette);
      expect(mark().side, TreeSilhouetteSide.before);
      expect(mark().silhouette?.sourceId, 'rat-1');
      expect(c.source.silhouettes, hasLength(1));

      await tester.tap(find.byKey(const ValueKey('tree-mark-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit mark…'));
      await tester.pumpAndSettle();
      expect(find.text('Edit silhouette'), findsOneWidget);
      await tester.tap(find.text('After names'));
      await tester.pumpAndSettle();
      final Finder flip = find.descendant(
        of: find.byKey(const ValueKey('tree-silhouette-flip')),
        matching: find.byType(Switch),
      );
      await tester.ensureVisible(flip);
      await tester.pumpAndSettle();
      await tester.tap(flip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tree-mark-apply')));
      await tester.pumpAndSettle();
      expect((mark().side, mark().flip), (TreeSilhouetteSide.after, true));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a label, box, and silhouette stay on one clade',
        (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(4, reveal: false);
      c
        ..markSelection(markSpec(TreeMarkStyle.box))
        ..markSelection(markSpec(TreeMarkStyle.label, label: 'X'))
        ..markSelection(spec(TreeSilhouetteSide.after))
        ..markSelection(spec(TreeSilhouetteSide.after, size: 300));
      await tester.pumpAndSettle();
      expect(c.cladeMarks, hasLength(3));
      // The label and the silhouette take columns of their own.
      expect(
        c.cladeMarks
            .where((m) => m.style != TreeMarkStyle.box)
            .map((m) => m.column),
        [0, 1],
      );
      expect(tester.takeException(), isNull);
    });

    for (final Size size in const [Size(1200, 1400), Size(390, 844)]) {
      testWidgets('goes to the node or every tip at $size', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pumpExplorer(tester);
        final TreeViewController c =
            tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
        c.select(4, reveal: false);
        c.markSelection(spec(TreeSilhouetteSide.after));
        await tester.pumpAndSettle();
        final BuildContext context = tester.element(find.byType(TreeCanvas));
        Future<void> edit(List<String> labels) async {
          unawaited(showTreeMarkEditSheet(context, c));
          await tester.pumpAndSettle();
          for (final String label in labels) {
            await tester.ensureVisible(find.text(label));
            await tester.pumpAndSettle();
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const ValueKey('tree-mark-apply')));
          await tester.pumpAndSettle();
        }

        TreeCladeMark mark() => c.cladeMarks.single;
        await edit(['At node', 'On node']);
        expect(mark().side, TreeSilhouetteSide.node);
        expect((mark().drawTop + mark().drawBottom) / 2, mark().nodeY);
        await edit(['Every tip']);
        expect(mark().eachTip, isTrue);
        expect(mark().side, TreeSilhouetteSide.before);
        expect(mark().tips.length, greaterThan(1));
        await edit(['Beside names']);
        expect(
            (mark().eachTip, mark().side), (false, TreeSilhouetteSide.after));
      });
    }

    testWidgets('only sits beside the name of a tip', (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(c.source.rowNode(0)!, reveal: false);
      expect(c.isCladeSelection, isFalse);
      c.markSelection(spec(TreeSilhouetteSide.after));
      unawaited(
        showTreeMarkEditSheet(tester.element(find.byType(TreeCanvas)), c),
      );
      await tester.pumpAndSettle();
      expect(find.text('Position'), findsOneWidget);
      expect(find.text('Place'), findsNothing);
    });

    testWidgets('repeats on tips past other silhouettes', (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(4, reveal: false);
      c
        ..markSelection(spec(TreeSilhouetteSide.above, size: 200))
        ..markSelection(spec(TreeSilhouetteSide.before, eachTip: true));
      await tester.pumpAndSettle();
      expect(c.cladeMarks, hasLength(2));
      final TreeMarkRoom room =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).markColumns;
      // One at the node takes no room beside the names.
      expect(room.columns, isEmpty);
      final TreeGeometry geometry = TreeGeometry(
        controller: c,
        viewportWidth: 800,
        nameWidth: 100,
        markColumns: room,
      );
      final TreeNamePlaces places = TreeNamePlaces.of(
        c.cladeMarks,
        geometry: geometry,
        controller: c,
        viewStyle: const TreeViewStyle(),
      );
      final TreeCladeMark repeated = c.cladeMarks.singleWhere((m) => m.eachTip);
      expect(places.silhouettes, hasLength(repeated.tips.length));
      for (final (int i, TreeMarkTip tip) in repeated.tips.indexed) {
        // Each follows its own tip, and its name follows it.
        final double x = geometry.scale.toPixel(tip.x) + SeguiSpacing.xs;
        expect(places.silhouettes[i].x, closeTo(x, 1e-6));
        expect(places.start(tip.y), greaterThan(x));
      }
      final TreeMarkSpot above =
          placeTreeMarksAtNodes(c.cladeMarks, geometry: geometry).single;
      expect(above.bottom, lessThan(above.mark.nodeY));
      expect(above.x, greaterThanOrEqualTo(SeguiTreeLayout.inset));
      expect(tester.takeException(), isNull);
    });

    testWidgets('are placed around circular and unrooted trees',
        (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(4, reveal: false);
      c
        ..markSelection(spec(TreeSilhouetteSide.node))
        ..markSelection(spec(TreeSilhouetteSide.before, eachTip: true))
        ..markSelection(spec(TreeSilhouetteSide.after, size: 300));
      await tester.pumpAndSettle();
      for (final (TreeViewShape shape, TreeShapeKind kind) in const [
        (TreeViewShape.circular, TreeShapeKind.circular),
        (TreeViewShape.unrooted, TreeShapeKind.unrooted),
      ]) {
        final List<TreeShapePoint> points =
            await c.source.shapeLayout(kind, c.scale, 360);
        final TreeShapeFit fit = TreeShapeFit(
          points: points,
          shape: shape,
          size: const Size(800, 800),
          margin: 100,
          zoom: 1,
          pan: Offset.zero,
        );
        final bool isCircle = shape == TreeViewShape.circular;
        final TreeShapeLayout layout = TreeShapeLayout(
          fit: fit,
          marks: c.cladeMarks,
          viewStyle: const TreeViewStyle(),
          rowCount: c.rowCount,
          openAngle: 360,
          leaves: [
            for (final TreeShapePoint p in points)
              if (p.isLeaf)
                TreeShapeLeaf(
                  point: p,
                  origin: isCircle ? fit.toScreenXY(0, 0) : fit.toScreen(p),
                  angle: p.angle,
                  tip: isCircle ? fit.toLength(p.depth) : 0,
                  name: null,
                ),
          ],
        );
        final TreeCladeMark repeated =
            c.cladeMarks.singleWhere((m) => m.eachTip);
        // One at the node, one on each tip, and one for the clade.
        expect(layout.drawings, hasLength(repeated.tips.length + 2));
        final Rect atNode =
            layout.drawings.singleWhere((d) => d.$1.isAtNode).$2;
        final TreeShapePoint node = points.singleWhere((p) => p.node == 4);
        expect((atNode.center - fit.toScreen(node)).distance, lessThan(1e-6));
        final List<Rect> beside = [
          for (final (TreeCladeMark mark, Rect box) in layout.drawings)
            if (!mark.isAtNode) box,
        ];
        for (int i = 0; i < beside.length; i++) {
          for (int j = 0; j < i; j++) {
            expect(beside[i].deflate(0.01).overlaps(beside[j]), isFalse);
          }
        }
        // Names of marked tips move out past their drawings.
        for (final TreeMarkTip tip in repeated.tips) {
          final TreeShapeLeaf leaf =
              layout.leaves.singleWhere((l) => l.point.node == tip.node);
          expect(leaf.nameStart, greaterThan(leaf.tip + SeguiSpacing.sm));
        }
      }
    });

    testWidgets('names start past silhouettes before them', (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(4, reveal: false);
      c.markSelection(spec(TreeSilhouetteSide.before, size: 300));
      await tester.pumpAndSettle();
      final TreeMarkRoom room =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).markColumns;
      expect(room.columns, isEmpty);
      expect(room.before, greaterThan(0));
      for (final bool isAligned in [false, true]) {
        final TreeViewStyle style = TreeViewStyle(alignTips: isAligned);
        final TreeGeometry geometry = TreeGeometry(
          controller: c,
          viewportWidth: 800,
          nameWidth: 100,
          markColumns: room,
        );
        final TreeNamePlaces places = TreeNamePlaces.of(
          c.cladeMarks,
          geometry: geometry,
          controller: c,
          viewStyle: style,
        );
        final double x = places.silhouettes.single.x;
        // Past the farthest tip of the clade, 0.7 from the root.
        expect(x, greaterThanOrEqualTo(geometry.scale.toPixel(0.7)));
        final double end = x +
            treeSilhouetteWidth(c.cladeMarks.single, geometry.rowHeight) +
            SeguiSpacing.xs;
        expect(places.start(3), closeTo(end, 1e-6));
        expect(places.silhouetteAt(3), x);
        // Rows of the other clade keep their names unless names align.
        expect(places.start(0), isNull);
        if (isAligned) {
          expect(places.column, closeTo(end, 1e-6));
        } else {
          expect(places.column, isNull);
        }
      }
      expect(tester.takeException(), isNull);
    });
  });
}

extension on FigureSilhouette {
  FigureSilhouette withContributor(String contributor) => FigureSilhouette(
        name: name,
        svg: svg,
        sourceId: sourceId,
        sourceUrl: sourceUrl,
        licenseUrl: licenseUrl,
        attribution: attribution,
        contributor: contributor,
      );
}
