import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/phylopic/phylopic_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/phylopic/phylopic.dart';
import 'package:segui/services/providers/phylopic.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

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

  group('Tree', () {
    TreeMarkSpec spec(TreeSilhouetteSide side, {int size = 100}) =>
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
        final double x = places.silhouettes.single.$2;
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
