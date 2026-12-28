import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/download/download_page.dart';
import 'package:segui/screens/download/saved_downloads.dart';
import 'package:segui/screens/download/selection_panel.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/database/record_table.dart';
import 'package:segui/screens/shared/io/database/result_list.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/services/databases/archive.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/download.dart';
import 'package:segui/services/databases/history.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/databases.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/viewers/send_to_tool.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Size desktop = Size(1400, 1000);
const Size phone = Size(390, 844);

const List<DatabaseRecord> records = [
  DatabaseRecord(
    source: DatabaseSource.genBank,
    content: DownloadContent.nucleotide,
    accession: 'NC_001665.2',
    organism: 'Rattus norvegicus',
    title: 'Rattus norvegicus mitochondrion, complete genome',
    length: 16313,
  ),
  DatabaseRecord(
    source: DatabaseSource.genBank,
    content: DownloadContent.nucleotide,
    accession: 'AB033713.1',
    organism: 'Rattus norvegicus',
    length: 1140,
  ),
];

class FakeArchive implements SequenceArchive {
  final List<DatabaseQuery> queries = [];

  @override
  Future<DatabasePage> search(
    DatabaseQuery query, {
    PageCursor? after,
    CancelToken? cancel,
  }) async {
    queries.add(query);
    return const DatabasePage(records: records, total: 2);
  }

  @override
  Future<DatabasePage> lookUp(
    String text,
    DownloadContent content, {
    CancelToken? cancel,
  }) async =>
      const DatabasePage(records: records, total: 2);

  @override
  Future<List<String>> suggestOrganisms(
    String text, {
    CancelToken? cancel,
  }) async =>
      const [];
}

/// Ends when [gate] completes, with [report].
class FakeDownload implements DownloadHandle {
  FakeDownload(this.gate, this.report);

  final Completer<void> gate;
  final DownloadReport report;
  bool isDiscarded = false;

  @override
  Future<DownloadReport> run({
    CancelToken? cancel,
    void Function(DownloadProgress progress)? onProgress,
  }) async {
    await gate.future;
    return report;
  }

  @override
  Future<CompletedDownload> commit() async => CompletedDownload(
        files: [File(p.join('downloads', 'rat.fasta'))],
        dataType: 'DNA',
      );

  @override
  Future<void> discard() async => isDiscarded = true;
}

void main() {
  late FakeArchive archive;
  late FakeDownload job;
  late List<SavedDownload> saved;

  setUp(() {
    archive = FakeArchive();
    job = FakeDownload(
      Completer<void>(),
      const DownloadReport(completed: 2, failures: []),
    );
    saved = [];
  });

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Size size, {
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [
      settingProvider.overrideWithValue(preferences),
      databaseArchivesProvider.overrideWithValue({
        for (final source in DatabaseSource.values) source: archive,
      }),
      downloadHandleFactoryProvider.overrideWith(
        (ref) => ({
          required records,
          required options,
          required trimsToFrame,
          required root,
          takenNames = const {},
        }) =>
            job,
      ),
      downloadsDirProvider.overrideWithValue(() async => Directory('unused')),
      downloadSpaceProvider.overrideWith((ref) async => null),
      savedDownloadsProvider.overrideWith((ref) async => saved),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: brightness == Brightness.light
            ? SeguiTheme.lightTheme()
            : SeguiTheme.darkTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => const DownloadPage(),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> search(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).first, 'Rattus');
    final Finder button = find.widgetWithText(FilledButton, 'Search');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  DatabaseState session(ProviderContainer container) =>
      container.read(databaseSessionProvider(standaloneTarget));

  for (final Brightness brightness in Brightness.values) {
    for (final (String name, Size size) in [
      ('desktop', desktop),
      ('small window', const Size(900, 600)),
      ('phone', phone),
      ('short phone', const Size(568, 320)),
    ]) {
      testWidgets('Fits a $name in ${brightness.name}', (tester) async {
        await pump(tester, size, brightness: brightness);
        await search(tester);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Wide pages list records in a table beside the selection',
      (tester) async {
    await pump(tester, desktop);
    await search(tester);
    expect(find.byType(DatabaseRecordRow), findsNWidgets(2));
    expect(find.text('Select records to download.'), findsOneWidget);
    await tester.tap(find.text('NC_001665.2'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectedRecordTile), findsOneWidget);
    expect(find.text('Selected · 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove NC_001665.2'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectedRecordTile), findsNothing);
  });

  testWidgets('Phones list records as tiles and review them in a sheet',
      (tester) async {
    await pump(tester, phone);
    await search(tester);
    expect(find.byType(DatabaseRecordTile), findsWidgets);
    expect(find.byType(DownloadSelectionPanel), findsNothing);
    expect(find.text('Review'), findsNothing);
    await tester.tap(find.text('Select shown'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.byType(DownloadReviewSheet), findsOneWidget);
    expect(find.byType(SelectedRecordTile), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('A filter chip narrows the results and clears', (tester) async {
    await pump(tester, desktop);
    await search(tester);
    await tester.tap(find.widgetWithText(InputChip, 'Gene'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Gene'), 'CYTB');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Gene: CYTB'), findsOneWidget);
    expect(archive.queries.last.gene, 'CYTB');
    expect(archive.queries.last.organism, 'Rattus');
    await tester.tap(find.byTooltip('Clear gene'));
    await tester.pumpAndSettle();
    expect(archive.queries.last.gene, isEmpty);
  });

  testWidgets('Pasted accessions are found and selected', (tester) async {
    final container = await pump(tester, desktop);
    await tester.tap(find.byTooltip('Find records by'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'By accession'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Accessions'),
      'NC_001665.2 AB033713.1',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Find'));
    await tester.pumpAndSettle();
    expect(session(container).selection, hasLength(2));
  });

  testWidgets('A protein file sets the data type of the tool', (tester) async {
    final controller = IOController.empty();
    addTearDown(controller.dispose);
    final container = await pump(tester, desktop);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        // A new app, without the pages open in the last one.
        key: UniqueKey(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SharedSequenceInputForm(
              ctr: controller,
              xTypeGroup: sequenceTypeGroup,
              task: SupportedTask.sequenceFiltering,
            ),
          ),
        ),
      ),
    ));
    expect(controller.dataTypeController, 'DNA');
    await sendFilesToTool(
      container.read,
      [File('protein.fasta')],
      sequenceToolTargets.first,
      dataType: 'AA',
    );
    await tester.pumpAndSettle();
    expect(controller.dataTypeController, 'AA');
    expect(find.text('AA'), findsOneWidget);
    expect(container.read(sentDataTypeProvider), isNull);
  });

  testWidgets('ENA hides the filters it lacks', (tester) async {
    await pump(tester, desktop);
    expect(find.text('RefSeq only'), findsOneWidget);
    await tester.tap(find.byTooltip('Database'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'ENA'));
    await tester.pumpAndSettle();
    expect(find.text('RefSeq only'), findsNothing);
  });

  testWidgets('A download continues after leaving the page', (tester) async {
    // Made here, so its future completes in the test's fake time.
    job = FakeDownload(
      Completer<void>(),
      const DownloadReport(completed: 1, failures: []),
    );
    final container = await pump(tester, desktop);
    await search(tester);
    await tester.tap(find.text('NC_001665.2'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Download'));
    await tester.pump();
    expect(session(container).isDownloading, isTrue);
    await tester.pageBack();
    // The progress spinner never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(DownloadPage), findsNothing);
    expect(job.isDiscarded, isFalse);
    expect(session(container).isDownloading, isTrue);

    job.gate.complete();
    await tester.pumpAndSettle();
    expect(session(container).isDownloading, isFalse);
    expect(session(container).selected, isEmpty);
    expect(find.text('Downloaded 1 file'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('A download that fails on another page says so', (tester) async {
    job = FakeDownload(
      Completer<void>(),
      DownloadReport(
        completed: 0,
        failures: [DownloadFailure(record: records[0], reason: 'Not found.')],
      ),
    );
    final container = await pump(tester, desktop);
    await search(tester);
    await tester.tap(find.text('NC_001665.2'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Download'));
    await tester.pump();
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    job.gate.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Download incomplete'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Not found.'), findsOneWidget);
    expect(session(container).report, isNotNull);
  });

  testWidgets('Keeping the rest leaves the failed records selected',
      (tester) async {
    job = FakeDownload(
      Completer<void>()..complete(),
      DownloadReport(
        completed: 1,
        failures: [DownloadFailure(record: records[1], reason: 'Not found.')],
      ),
    );
    final container = await pump(tester, phone);
    await search(tester);
    await tester.tap(find.text('Select shown'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Download'));
    await tester.pumpAndSettle();
    expect(find.text('Not found.'), findsOneWidget);
    await tester.tap(find.text('Keep the rest'));
    await tester.pumpAndSettle();
    expect(session(container).selected.keys, [records[1].key]);
    expect(session(container).report, isNull);
  });

  group('Saved downloads', () {
    late Directory root;

    setUp(() => root = Directory.systemTemp.createTempSync('segui-saved-'));
    tearDown(() => root.deleteSync(recursive: true));

    void write(String folder, String file, String text, {String? sources}) {
      final String dir = p.join(root.path, folder);
      File(p.join(dir, file))
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      if (sources != null) {
        File(p.join(dir, sourcesFileName)).writeAsStringSync(sources);
      }
    }

    String sources(List<String> accessions, String date) => [
          'database\taccession\tfile\tdownloaded',
          for (final accession in accessions)
            'GenBank\t$accession\tx.fasta\t$date',
        ].join('\n');

    test('are read from their folders, newest first', () async {
      write('old', 'a.fasta', '>a\nACGT\n',
          sources: sources(['A1', 'A1'], '2026-01-01T00:00:00.000000Z'));
      write('new', 'b.fasta', '>b\nACGT\n',
          sources: sources(['B1', 'B2'], '2026-02-01T00:00:00.000000Z'));
      write('other', 'c.fasta', '>c\nACGT\n');
      final downloads = await readSavedDownloads(root);
      expect(downloads.map((d) => d.name), ['b.fasta', 'a.fasta']);
      expect(downloads.first.accessions, ['B1', 'B2']);
      expect(downloads.last.accessions, ['A1']);
      expect(downloads.first.databases, ['GenBank']);
      expect(downloads.first.bytes, 8);
    });

    test('a missing folder has none', () async {
      expect(
        await readSavedDownloads(Directory(p.join(root.path, 'none'))),
        isEmpty,
      );
    });

    test('proteins are told from nucleotides', () async {
      write('x', 'dna.fasta', '>LEFT\nACGTNRYKM\n');
      write('x', 'aa.fasta', '>a\nMTNMRKTHPL\n');
      File file(String name) => File(p.join(root.path, 'x', name));
      expect(await sequenceDataType(file('dna.fasta')), 'DNA');
      expect(await sequenceDataType(file('aa.fasta')), 'AA');
      expect(await sequenceDataType(File('reads.fastq.gz')), isNull);
    });

    test('files go to tools that read them', () {
      List<String> titles(List<String> names) => [
            for (final group
                in downloadToolTargetsFor([for (final n in names) File(n)]))
              group.title,
          ];
      expect(titles(['a_1.fastq.gz', 'a_2.fastq.gz']), ['Genomic tools']);
      expect(titles(['a.fasta']), contains('Sequence tools'));
      expect(titles(['a.fna']), contains('Genomic tools'));
      expect(titles(['a.txt']), isEmpty);
    });

    testWidgets('open in a tool with all their files', (tester) async {
      saved = [
        SavedDownload(
          folder: Directory('reads'),
          files: [
            File(p.join('reads', 'a_1.fastq.gz')),
            File(p.join('reads', 'a_2.fastq.gz')),
          ],
          databases: const ['ENA'],
          accessions: const ['R1', 'R2', 'R3', 'R4'],
          bytes: 2048,
          downloadedAt: DateTime(2026),
        ),
      ];
      final container = await pump(tester, phone);
      await tester.tap(find.text('Downloads · 1'));
      await tester.pumpAndSettle();
      expect(find.byType(SavedDownloadCard), findsOneWidget);
      expect(find.text('R1, R2, R3 and 1 more'), findsOneWidget);
      await tester.tap(find.text('Open in tool'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text(genomicOperationMap[GenomicOperationType.readSummary]!),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DownloadPage), findsNothing);
      expect(container.read(fileInputProvider).value, hasLength(2));
    });
  });
}
