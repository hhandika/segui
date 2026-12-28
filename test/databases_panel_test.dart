import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/database/download_status.dart';
import 'package:segui/screens/shared/io/database/footer.dart';
import 'package:segui/screens/shared/io/database/panel.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/services/databases/archive.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/download.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/databases.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Size desktop = Size(1400, 1000);
const Size phone = Size(390, 844);

const DatabaseRecord protein = DatabaseRecord(
  source: DatabaseSource.genBank,
  content: DownloadContent.protein,
  accession: 'NP_904340.1',
  organism: 'Mus musculus',
  title: 'cytochrome b (mitochondrion) [Mus musculus]',
  length: 381,
);

/// Finds one protein for any request, without a network.
class FakeArchive implements SequenceArchive {
  const FakeArchive();

  static const DatabasePage _page = DatabasePage(records: [protein], total: 1);

  @override
  Future<DatabasePage> search(
    DatabaseQuery query, {
    PageCursor? after,
    CancelToken? cancel,
  }) async {
    if (query.organism.isEmpty) {
      throw const DatabaseException('Enter an organism, gene, or keyword.');
    }
    return _page;
  }

  @override
  Future<DatabasePage> lookUp(
    String text,
    DownloadContent content, {
    CancelToken? cancel,
  }) async =>
      _page;

  @override
  Future<List<String>> suggestOrganisms(
    String text, {
    CancelToken? cancel,
  }) async =>
      const [];
}

/// Writes a protein in place of a download.
class FakeDownload implements DownloadHandle {
  const FakeDownload(this.root);

  final Directory root;

  @override
  Future<DownloadReport> run({
    CancelToken? cancel,
    void Function(DownloadProgress progress)? onProgress,
  }) async =>
      const DownloadReport(completed: 1, failures: []);

  @override
  Future<CompletedDownload> commit() async {
    final File file = File(p.join(root.path, 'sequences.fasta'))
      ..writeAsStringSync('>Mus_musculus_NP_904340.1\nMTNMRKTHPL\n');
    return CompletedDownload(files: [file], dataType: 'AA');
  }

  @override
  Future<void> discard() async {}
}

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('segui-panel-');
  });

  tearDown(() => root.deleteSync(recursive: true));

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required Size size,
    required SupportedTask task,
    XTypeGroup group = sequenceTypeGroup,
    IOController? controller,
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
        for (final source in DatabaseSource.values) source: const FakeArchive(),
      }),
      downloadHandleFactoryProvider.overrideWith((ref) {
        return ({
          required records,
          required options,
          required trimsToFrame,
          required root,
          takenNames = const {},
        }) =>
            FakeDownload(root);
      }),
      downloadsDirProvider.overrideWithValue(() async => root),
      // The Rust library that reads free space is not loaded in tests.
      downloadSpaceProvider.overrideWith((ref) async => 2 * 1024 * 1024 * 1024),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: brightness == Brightness.light
            ? SeguiTheme.lightTheme()
            : SeguiTheme.darkTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: controller == null
                ? SharedFilePicker(
                    label: 'Select files',
                    allowMultiple: true,
                    xTypeGroup: group,
                    hasSecondaryPicker: false,
                    task: task,
                    allowDirectorySelection: true,
                  )
                : SharedSequenceInputForm(
                    ctr: controller,
                    xTypeGroup: group,
                    task: task,
                  ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> openPanel(WidgetTester tester, Size size) async {
    if (size == phone) {
      await tester.tap(find.text('Browse'));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Search databases'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search databases'));
    await tester.pumpAndSettle();
  }

  for (final task in [
    SupportedTask.alignmentConcatenation,
    SupportedTask.alignmentDistance,
    SupportedTask.alignmentFiltering,
    SupportedTask.alignmentSplitting,
    SupportedTask.alignmentSummary,
    SupportedTask.alignmentTrimming,
    SupportedTask.alignmentUnalignment,
    SupportedTask.treeInference,
  ]) {
    testWidgets('$task has no search and no note', (tester) async {
      await pump(tester, size: desktop, task: task);
      expect(find.text('Search databases'), findsNothing);
      expect(find.textContaining('Needs aligned sequences'), findsNothing);
    });
  }

  for (final (task, group) in [
    (SupportedTask.sequenceTranslation, sequenceTypeGroup),
    (SupportedTask.sequenceFiltering, sequenceTypeGroup),
    (SupportedTask.alignmentConversion, sequenceTypeGroup),
    (SupportedTask.sequenceAddition, destinationSequenceTypeGroup),
    (SupportedTask.genomicRawReadSummary, genomicRawReadTypeGroup),
    (SupportedTask.genomicContigSummary, genomicContigTypeGroup),
  ]) {
    testWidgets('$task ${group.label} offers the search', (tester) async {
      await pump(tester, size: desktop, task: task, group: group);
      expect(find.text('Search databases'), findsOneWidget);
      expect(find.textContaining('Needs aligned sequences'), findsNothing);
    });
  }

  testWidgets('Tools outside the archives show neither', (tester) async {
    await pump(
      tester,
      size: desktop,
      task: SupportedTask.genomicMafSummary,
      group: mafTypeGroup,
    );
    expect(find.text('Search databases'), findsNothing);
    expect(find.textContaining('Needs aligned sequences'), findsNothing);
  });

  testWidgets('Reads hide GenBank', (tester) async {
    await pump(
      tester,
      size: desktop,
      task: SupportedTask.genomicRawReadSummary,
      group: genomicRawReadTypeGroup,
    );
    await openPanel(tester, desktop);
    expect(find.text('GenBank'), findsNothing);
    expect(find.text('Gene'), findsNothing);
  });

  testWidgets('ENA does not offer proteins', (tester) async {
    await pump(tester, size: desktop, task: SupportedTask.sequenceFiltering);
    await openPanel(tester, desktop);
    await tester.tap(find.text('ENA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Whole record'));
    await tester.pumpAndSettle();
    expect(find.text('Protein'), findsNothing);
    expect(find.text('Coding sequence'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    for (final (name, size) in [
      ('desktop', desktop),
      ('phone', phone),
      ('short phone', const Size(568, 320)),
    ]) {
      testWidgets('Panel fits a $name in ${brightness.name}', (tester) async {
        await pump(
          tester,
          size: size,
          task: SupportedTask.sequenceFiltering,
          brightness: brightness,
        );
        await openPanel(tester, size.width < 600 ? phone : size);
        expect(tester.takeException(), isNull);
        expect(
          tester
              .getSize(find.descendant(
                of: find.byType(DatabasePanel),
                matching: find.byType(Scaffold),
              ))
              .width,
          size.width < 600 ? size.width : SeguiContentWidth.databasePanel,
        );
      });
    }
  }

  testWidgets('Picker actions scroll in a short wide window', (tester) async {
    await pump(
      tester,
      size: const Size(844, 320),
      task: SupportedTask.sequenceFiltering,
    );
    showPickerActions(
      tester.element(find.byType(SharedFilePicker)),
      title: 'Select files',
      actions: [
        for (int i = 0; i < 7; i++)
          PickerAction(
            label: 'Action $i',
            icon: Icons.add,
            onSelected: () {},
          ),
      ],
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('An empty search explains what to enter', (tester) async {
    await pump(tester, size: desktop, task: SupportedTask.sequenceFiltering);
    await openPanel(tester, desktop);
    final button = find.widgetWithText(FilledButton, 'Search');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      find.text('Enter an organism, gene, or keyword.').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('A search scrolls its results into view', (tester) async {
    const size = Size(1400, 760);
    await pump(tester, size: size, task: SupportedTask.sequenceFiltering);
    await openPanel(tester, size);
    await tester.enterText(find.widgetWithText(TextField, 'Organism'), 'Mu');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Mus musculus').hitTestable(), findsOneWidget);
    expect(find.textContaining('2.00 Gb free'), findsOneWidget);
  });

  testWidgets('A download becomes input and sets the form', (tester) async {
    final controller = IOController.empty();
    addTearDown(controller.dispose);
    final container = await pump(
      tester,
      size: desktop,
      task: SupportedTask.sequenceUniqueId,
      controller: controller,
    );
    await openPanel(tester, desktop);
    await tester.tap(find.text('Whole record'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Protein').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paste accessions'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Accessions'),
      'NP_904340.1',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Find'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await tester.tap(find.text('Download and add'));
    // File IO ends in real time, and the widgets in fake time.
    for (int i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      if (find.byType(DatabasePanel).evaluate().isEmpty) break;
    }
    expect(find.byType(DatabasePanel), findsNothing);
    final inputs = container.read(fileInputProvider).value!;
    expect(inputs.single.file.readAsLinesSync().first,
        '>Mus_musculus_NP_904340.1');
    expect(controller.inputFormatController, 'FASTA');
    expect(controller.dataTypeController, 'AA');
    expect(find.text('1 file selected'), findsOneWidget);
  });

  testWidgets('Footer shows live bytes, speed, ETA, and stages',
      (tester) async {
    bool cancelled = false;
    await tester.pumpWidget(MaterialApp(
      theme: SeguiTheme.lightTheme(),
      home: Scaffold(
        body: Column(
          children: [
            DatabaseDownloadProgress(
              progress: const DownloadProgress(
                done: 1,
                total: 4,
                bytes: 5 * 1024 * 1024,
                bytesTotal: 20 * 1024 * 1024,
                bytesPerSecond: 1024 * 1024,
                stage: DownloadStage.downloading,
              ),
              onCancel: () => cancelled = true,
            ),
            DatabaseDownloadProgress(
              progress: const DownloadProgress(
                done: 0,
                total: 1,
                stage: DownloadStage.retrying,
                retryAttempt: 2,
                retryMax: 3,
              ),
              onCancel: () {},
            ),
          ],
        ),
      ),
    ));
    expect(find.text('Downloading 1 of 4 records'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.textContaining('5.00 Mb / 20.00 Mb'), findsOneWidget);
    expect(find.textContaining('1.00 Mb/s'), findsOneWidget);
    expect(find.textContaining('15s left'), findsOneWidget);
    expect(find.text('Retrying (2/3)…'), findsOneWidget);
    expect(find.text('Waiting for server…'), findsOneWidget);

    await tester.tap(find.byTooltip('Stop').first);
    expect(cancelled, isTrue);
  });

  testWidgets('DownloadingList renders per-record status indicators',
      (tester) async {
    const List<DatabaseRecord> records = [
      DatabaseRecord(
        source: DatabaseSource.genBank,
        content: DownloadContent.nucleotide,
        accession: 'U49845.1',
      ),
      DatabaseRecord(
        source: DatabaseSource.genBank,
        content: DownloadContent.nucleotide,
        accession: 'U49846.1',
      ),
      DatabaseRecord(
        source: DatabaseSource.genBank,
        content: DownloadContent.nucleotide,
        accession: 'U49847.1',
      ),
      DatabaseRecord(
        source: DatabaseSource.genBank,
        content: DownloadContent.nucleotide,
        accession: 'U49848.1',
      ),
    ];
    await tester.pumpWidget(MaterialApp(
      theme: SeguiTheme.lightTheme(),
      home: Scaffold(
        body: DownloadingList(
          records: records,
          statuses: {
            records[0].key: RecordDownloadStatus.done,
            records[1].key: RecordDownloadStatus.active,
            records[2].key: RecordDownloadStatus.failed,
            records[3].key: RecordDownloadStatus.pending,
          },
        ),
      ),
    ));
    expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
  });
}
