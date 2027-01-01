import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/main.dart';
import 'package:segui/screens/home/components/quick_start.dart';
import 'package:segui/screens/home/home.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/tasks/alignment.dart';
import 'package:segui/services/tasks/genomics.dart';
import 'package:segui/services/tasks/sequences.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/chart_figure.dart';
import 'package:segui/services/viewers/file_open.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/maf.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/viewer_format.dart';
import 'package:segui/services/workflow/files.dart';
import 'package:segui/services/workflow/runner.dart';
import 'package:segui/services/workflow/workflow.dart';
import 'package:segui/src/rust/api/common.dart';
import 'package:segui/src/rust/api/csv.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/progress.dart';
import 'package:segui/src/rust/api/report.dart';
import 'package:segui/src/rust/api/sequence.dart';
import 'package:segui/src/rust/api/sequence/alignment.dart';
import 'package:segui/src/rust/api/trim_report.dart';
import 'package:segui/src/rust/frb_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'themeMode': 'system'});
    await RustLibraryService.init();
  });

  tearDownAll(RustLib.dispose);

  testWidgets('Native startup loads SEGUL and opens the quick-start guide',
      (tester) async {
    expect(await getApiVersion(), isNotEmpty);
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [settingProvider.overrideWithValue(preferences)],
      child: const MyApp(),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(HomePage), findsOneWidget);
    expect(find.text('Common workflows'), findsNothing);
    expect(find.text('Concatenate alignments'), findsOneWidget);
    final quickStart = find.text('Quick start', skipOffstage: false);
    await tester.ensureVisible(quickStart);
    await tester.pumpAndSettle();
    await tester.tap(quickStart);
    await tester.pumpAndSettle();
    expect(find.byType(QuickStartPage), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    expect(tester.takeException(), isNull);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    expect(await getApiVersion(), isNotEmpty);
    expect(tester.takeException(), isNull);
  });

  test('Native bridge reads a file written by Dart', () async {
    final directory = await Directory.systemTemp.createTemp('segui-bridge-');
    addTearDown(() => directory.delete(recursive: true));
    final input = File(p.join(directory.path, 'locus summary.csv'));
    await input.writeAsString('locus,length\nlocus_a,4\nlocus_b,8\n');

    final summary = await CsvSummaryServices.newInstance(
      inputPath: input.path,
      segulType: CsvSegulType.locusSummary,
    );
    expect(await summary.getLine(), BigInt.from(3));
    expect(await summary.getColumnNames(), ['length']);
  });

  test('Files with unknown extensions open after their format checks out',
      () async {
    final directory = await Directory.systemTemp.createTemp('segui-open-as-');
    addTearDown(() => directory.delete(recursive: true));
    final File fasta = File(p.join(directory.path, 'locus'));
    await fasta.writeAsString('>a\nACGT\n>b\nAC-T\n');
    final FileOpening opening = await fileOpeningOf(fasta);
    expect(opening.kind, FileContentKind.alignment);
    expect(opening.format, ViewerFormat.fasta);

    const ViewerFormatValidator validator = ViewerFormatValidator();
    final File reads = File(p.join(directory.path, 'reads.dat'));
    await reads.writeAsString('@r1\nACGT\n+\nIIII\n');
    final ViewerFormatCheck wrong =
        await validator.validate(reads, ViewerFormat.phylip);
    expect(wrong.isValid, isFalse);
    expect(wrong.title, 'Not a PHYLIP file');

    final File table = File(p.join(directory.path, 'counts.dat'));
    await table.writeAsString('name\tcount\na\t2\n');
    expect((await validator.validate(table, ViewerFormat.tsv)).isValid, isTrue);
    expect(
        (await validator.validate(table, ViewerFormat.csv)).isValid, isFalse);
  });

  test('MAF files open in the block browser', () async {
    final directory = await Directory.systemTemp.createTemp('segui-maf-');
    addTearDown(() => directory.delete(recursive: true));
    final File maf = File(p.join(directory.path, 'genome.maf'));
    await maf.writeAsString('##maf version=1\n'
        'a score=10\n'
        's hg38.chr1 100 4 + 1000 acGT\n'
        's mm39.chr2 200 3 - 2000 AC-T\n'
        'e rn7.chr3 50 30 + 3000 I\n'
        '\n'
        'a score=5\n'
        's hg38.chr1 104 2 + 1000 GA\n');
    expect(await contentKindOf(maf), FileContentKind.maf);
    final MafViewFile file = await openMafFile(maf.path);
    addTearDown(file.dispose);
    expect(file.blockCount, 2);
    expect(file.summary.reference, 'hg38.chr1');
    expect(file.blockAt(1).start.toInt(), 104);
    final MafBlockView block =
        MafBlockView.of(await file.handle.block(index: 0));
    addTearDown(block.dispose);
    expect(block.data.names, ['hg38.chr1', 'mm39.chr2']);
    expect(block.positionOf(0, 2), 103);
    expect(block.block.emptyRows.single.species, 'rn7');
    expect(
      file.handle.findBlock(reference: 'hg38.chr1', position: BigInt.from(104)),
      1,
    );
    const ViewerFormatValidator validator = ViewerFormatValidator();
    final File renamed = File(p.join(directory.path, 'genome.dat'));
    await maf.copy(renamed.path);
    expect(
        (await validator.validate(renamed, ViewerFormat.maf)).isValid, isTrue);
  });

  test('The tree viewer exports figures in every format', () async {
    final directory = await Directory.systemTemp.createTemp('segui-figure-');
    addTearDown(() => directory.delete(recursive: true));
    final File tree = File(p.join(directory.path, 'tree.nwk'));
    await tree.writeAsString('((A:0.1,B:0.2)90:0.3,(C:0.1,D:0.2)70:0.2);\n');
    final TreeViewData data = await loadTreeView(tree.path, 0);
    addTearDown(data.dispose);
    final TreeViewController controller = TreeViewController(data.source);
    addTearDown(controller.dispose);
    const Map<FigureFormat, List<int>> magic = {
      FigureFormat.pdf: [0x25, 0x50, 0x44, 0x46],
      FigureFormat.png: [0x89, 0x50, 0x4E, 0x47],
      FigureFormat.svg: [0x3C],
      FigureFormat.typst: [0x23, 0x73, 0x65, 0x74],
    };
    for (final MapEntry(key: format, value: start) in magic.entries) {
      final String path =
          p.join(directory.path, figureFileName(tree.path, format));
      final String? error = await controller.exportFigure(
        path,
        settings: treeFigureSettings(
          const TreeViewStyle(),
          colormap: 'viridis',
          title: 'Example',
        ),
        options: FigureOptions(
          format: format,
          theme: FigureTheme.light,
          widthMm: 85,
          isArchival: format == FigureFormat.pdf,
          pngScale: 2,
        ),
      );
      expect(error, isNull, reason: '$format');
      final List<int> bytes = await File(path).readAsBytes();
      expect(bytes.take(start.length), start, reason: '$format');
    }
  });

  test('Report charts export as figures in every format', () async {
    final directory = await Directory.systemTemp.createTemp('segui-chart-');
    addTearDown(() => directory.delete(recursive: true));
    final FigureChart bars = barChartFigure(
      title: 'Site types',
      xLabel: 'Site type',
      yLabel: 'Share (%)',
      categories: const ['Conserved', 'Variable'],
      series: const [
        (name: 'Sites (%)', values: [60, 40], color: 0xFF1B9E77),
        (name: 'Loci (%)', values: [10, 90], color: 0xFFD95F02),
      ],
    );
    final FigureChart lines = lineChartFigure(
      title: 'Quality',
      xLabel: 'Position (bp)',
      yLabel: 'Quality score',
      minY: 0,
      maxY: 42,
      lines: const [
        (
          name: 'Q1',
          x: [1, 2, 3],
          y: [20, 22, 21],
          color: 0xFF336699,
          visible: false,
          dashed: false,
        ),
        (
          name: 'Q3',
          x: [1, 2, 3],
          y: [34, 36, 35],
          color: 0xFF336699,
          visible: false,
          dashed: false,
        ),
        (
          name: 'Median',
          x: [1, 2, 3],
          y: [30, 31, 29],
          color: 0xFF336699,
          visible: true,
          dashed: true,
        ),
      ],
      bands: const [(from: 0, to: 1, color: 0x33336699)],
      zones: const [(from: 0, to: 20, color: 0x1FFF0000)],
    );
    const Map<FigureFormat, List<int>> magic = {
      FigureFormat.pdf: [0x25, 0x50, 0x44, 0x46],
      FigureFormat.png: [0x89, 0x50, 0x4E, 0x47],
      FigureFormat.svg: [0x3C],
      FigureFormat.typst: [0x23, 0x73, 0x65, 0x74],
    };
    for (final (String name, FigureChart chart) in [
      ('bars', bars),
      ('lines', lines),
    ]) {
      for (final MapEntry(key: format, value: start) in magic.entries) {
        final String path = p.join(
          directory.path,
          '$name.${figureFormatExtensions[format]!}',
        );
        final String? error = await exportChartFigure(
          path,
          chart,
          FigureOptions(
            format: format,
            theme: FigureTheme.dark,
            widthMm: 120,
            isArchival: format == FigureFormat.pdf,
            pngScale: 2,
          ),
        );
        expect(error, isNull, reason: '$name $format');
        final List<int> bytes = await File(path).readAsBytes();
        expect(bytes.take(start.length), start, reason: '$name $format');
      }
    }
  });

  test('Native bridge writes converted sequence output', () async {
    final directory = await Directory.systemTemp.createTemp('segui-output-');
    addTearDown(() => directory.delete(recursive: true));
    final input = File(p.join(directory.path, 'input alignment.fasta'));
    await input.writeAsString('>sample_a\nACGT\n>sample_b\nACGA\n');
    final output = Directory(p.join(directory.path, 'converted alignments'));

    await SequenceConversionServices(
      inputFiles: [input.path],
      inputFmt: 'fasta',
      datatype: 'dna',
      outputDir: output.path,
      outputFmt: 'nexus',
      sort: false,
    ).convertSequence();

    final files = await output
        .list(recursive: true)
        .where((e) => e is File && p.basename(e.path) != 'report.json')
        .toList();
    expect(files, hasLength(1));
    expect(File(p.join(output.path, 'report.json')).existsSync(), isTrue);
    final content = await File(files.single.path).readAsString();
    expect(content.toUpperCase(), contains('#NEXUS'));
    expect(content, contains('sample_a'));
    expect(content, contains('ACGA'));
  });

  group('New SEGUL tasks run through the bridge', () {
    late Directory directory;
    late List<SegulInputFile> alignments;

    Future<List<String>> outputNames(Directory output) {
      return output
          .list(recursive: true)
          .where((e) => e is File)
          .map((e) => p.basename(e.path))
          .toList();
    }

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('segui-tasks-');
      final locus1 = File(p.join(directory.path, 'locus_1.fas'));
      await locus1.writeAsString(
          '>sample_a\nATGCATGC--GTAC\n>sample_b\nATGCATGCAAGTAA\n');
      final locus2 = File(p.join(directory.path, 'locus_2.fas'));
      await locus2.writeAsString('>sample_a\nGGCCTTAA\n>sample_c\nGGC-TTAA\n');
      alignments = [
        for (final file in [locus1, locus2])
          SegulInputFile(file: file, type: SegulType.standardSequence),
      ];
    });

    tearDown(() => directory.delete(recursive: true));

    test('Distance writes a matrix per locus and a summary', () async {
      final output = Directory(p.join(directory.path, 'distance'));
      final String report = await AlignmentDistanceRunner(
        inputFiles: alignments,
        inputFmt: 'Auto',
        datatype: 'DNA',
        outputDir: output,
        prefix: '',
        model: 'k2p',
        triangle: 'lower',
        diagonal: 'zero',
      ).run();
      expect(
          await outputNames(output),
          containsAll([
            'locus_1.csv',
            'locus_2.csv',
            'distance_summary.csv',
            'report.json',
          ]));
      expect(p.basename(report), 'report.json');
    });

    test('An invalid model surfaces as an error', () async {
      final output = Directory(p.join(directory.path, 'distance-aa'));
      expect(
        AlignmentDistanceRunner(
          inputFiles: alignments,
          inputFmt: 'Auto',
          datatype: 'DNA',
          outputDir: output,
          prefix: '',
          model: 'poisson',
          triangle: 'full',
          diagonal: 'zero',
        ).run(),
        throwsA(anything),
      );
    });

    test('Transpose writes one file per sample', () async {
      final output = Directory(p.join(directory.path, 'transpose'));
      await SequenceTranspositionRunner(
        inputFiles: alignments,
        inputFmt: 'Auto',
        datatype: 'DNA',
        outputDir: output,
        isInterleave: false,
      ).run();
      expect(
          await outputNames(output),
          unorderedEquals([
            'sample_a.fas',
            'sample_b.fas',
            'sample_c.fas',
            'report.json',
          ]));
    });

    test('Addition writes sources into matching destinations', () async {
      final destination = File(p.join(directory.path, 'dest', 'locus_1.fas'));
      await destination.create(recursive: true);
      await destination.writeAsString('>sample_x\nATGCATGCAAGTAC\n');
      final output = Directory(p.join(directory.path, 'added'));
      await SequenceAdditionRunner(
        inputFiles: [
          ...alignments,
          SegulInputFile(
              file: destination, type: SegulType.destinationSequence),
        ],
        inputFmt: 'Auto',
        datatype: 'DNA',
        destinationFmt: 'Auto',
        outputDir: output,
        isInterleave: false,
        isAddedOnly: true,
        isSingleDestination: false,
        isFilenameIncluded: false,
      ).run();
      final files = await output
          .list(recursive: true)
          .where((e) => e is File && p.basename(e.path) != 'report.json')
          .cast<File>()
          .toList();
      expect(files, hasLength(1));
      expect(File(p.join(output.path, 'report.json')).existsSync(), isTrue);
      final content = await files.single.readAsString();
      expect(content, contains('sample_x'));
      expect(content, contains('sample_b'));
    });

    Future<File> writeMaf({bool gzip = false}) async {
      const text = '##maf version=1\n'
          'a score=1.0\n'
          's ref.chr1 100 8 + 1000 ACGTACGT\n'
          's other.chr1 50 8 + 900 ACGTACGA\n\n';
      if (gzip) {
        final file = File(p.join(directory.path, 'genome.maf.gz'));
        return file.writeAsBytes(GZipCodec().encode(text.codeUnits));
      }
      return File(p.join(directory.path, 'genome.maf')).writeAsString(text);
    }

    test('MAF conversion names loci from a four-column BED file', () async {
      final maf = await writeMaf();
      final bed = File(p.join(directory.path, 'loci.bed'));
      await bed.writeAsString('chr1\t100\t108\tlocus_a\n');
      final output = Directory(p.join(directory.path, 'maf'));
      await MafConversionRunner(
        inputFiles: [
          SegulInputFile(file: maf, type: SegulType.multipleAlignment),
          SegulInputFile(file: bed, type: SegulType.bed),
        ],
        outputDir: output,
        outputFormat: 'FASTA',
        isInterleave: false,
      ).run();
      expect(
          await outputNames(output),
          unorderedEquals([
            'locus_a-chr1-100-108.fas',
            'maf_convert.csv',
            'report.json',
          ]));
      final locus = await File(p.join(output.path, 'locus_a-chr1-100-108.fas'))
          .readAsString();
      expect(locus, contains('>ref'));
      expect(locus, contains('>other'));
      expect(locus, isNot(contains('chr1')));
    });

    test('Gzipped MAF converts by block without a BED file', () async {
      final maf = await writeMaf(gzip: true);
      final output = Directory(p.join(directory.path, 'maf-gz'));
      await MafConversionRunner(
        inputFiles: [
          SegulInputFile(file: maf, type: SegulType.multipleAlignment),
        ],
        outputDir: output,
        outputFormat: 'NEXUS',
        isInterleave: false,
      ).run();
      expect(
        await outputNames(output),
        unorderedEquals(['chr1-100-108.nex', 'report.json']),
      );
    });

    test('MAF summary writes per-file and per-species tables', () async {
      final maf = await writeMaf();
      final output = Directory(p.join(directory.path, 'maf-summary'));
      await MafSummaryRunner(
        inputFiles: [
          SegulInputFile(file: maf, type: SegulType.multipleAlignment),
        ],
        outputDir: output,
      ).run();
      expect(
          await outputNames(output),
          unorderedEquals([
            'maf_summary_per_file.csv',
            'maf_summary_per_species.csv',
            'report.json'
          ]));
    });

    test('MAF summary reports file progress', () async {
      final maf = await writeMaf();
      final monitor = RunMonitor();
      final Future<List<TaskProgress>> stream = monitor.subscribe().toList();
      await MafSummaryRunner(
        inputFiles: [
          SegulInputFile(file: maf, type: SegulType.multipleAlignment),
        ],
        outputDir: Directory(p.join(directory.path, 'maf-progress')),
        monitor: monitor,
      ).run();
      monitor.close();
      final List<TaskProgress> updates = await stream;
      expect(updates.map((u) => u.total), contains(1));
      expect(updates.map((u) => u.done), contains(1));
      expect(updates.last.stage, 'Writing summary');
    });

    test('A cancelled run stops before reading files', () async {
      final maf = await writeMaf();
      final output = Directory(p.join(directory.path, 'maf-cancelled'));
      final monitor = RunMonitor()..cancel();
      await expectLater(
        MafSummaryRunner(
          inputFiles: [
            SegulInputFile(file: maf, type: SegulType.multipleAlignment),
          ],
          outputDir: output,
          monitor: monitor,
        ).run(),
        throwsA(anything),
      );
      expect(monitor.isCancelled(), isTrue);
      expect(output.existsSync(), isFalse);
    });

    test('A non-MAF file is rejected with a clear error', () async {
      final reads = File(p.join(directory.path, 'reads.fq.gz'));
      await reads.writeAsBytes(GZipCodec().encode('@r\nA\n+\nI\n'.codeUnits));
      expect(
        MafSummaryRunner(
          inputFiles: [
            SegulInputFile(file: reads, type: SegulType.multipleAlignment),
          ],
          outputDir: Directory(p.join(directory.path, 'bad')),
        ).run(),
        throwsA(contains('Not a MAF file')),
      );
    });
  });

  test('A saved workflow runs on new samples through the bridge', () async {
    final directory = await Directory.systemTemp.createTemp('segui-workflow-');
    addTearDown(() => directory.delete(recursive: true));
    Future<File> fasta(String dir, String name, String seq) async {
      final file = File(p.join(directory.path, dir, name));
      await file.parent.create(recursive: true);
      return file.writeAsString('>sample_a\n$seq\n>sample_b\n$seq\n');
    }

    final recorded = await fasta('recorded', 'locus_1.fasta', 'ACGT');
    final firstRun = Directory(p.join(directory.path, 'first_run'));
    await SequenceConversionServices(
      inputFiles: [recorded.path],
      inputFmt: 'fasta',
      datatype: 'dna',
      outputDir: firstRun.path,
      outputFmt: 'nexus',
      sort: false,
    ).convertSequence();
    final workflowPath = p.join(directory.path, 'segul-workflow.json');
    await RunReportServices.exportWorkflow(
      reportPath: p.join(firstRun.path, 'report.json'),
      outputPath: workflowPath,
    );
    final WorkflowDto workflow =
        await RunReportServices.loadWorkflow(workflowPath: workflowPath);

    for (final sample in ['s1', 's2']) {
      await fasta(p.join('samples', sample), '$sample.fasta', 'ACGA');
    }
    final WorkflowInputPlan plan = WorkflowInputPlan(
      mode: WorkflowInputMode.batch,
      samples: await findWorkflowSamples(
        workflowPath: workflowPath,
        dir: p.join(directory.path, 'samples'),
        layout: SampleLayout.folder,
      ),
    );
    expect(plan.samples.map((s) => s.name), ['s1', 's2']);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final batchDir = p.join(directory.path, 'batch');
    await container.read(workflowRunProvider.notifier).start(
          workflowPath: workflowPath,
          workflow: workflow,
          targets: plan.targets(workflow, batchDir),
          outputDir: batchDir,
          isBatch: true,
        );
    final WorkflowRunState run = container.read(workflowRunProvider);
    expect(run.phase, WorkflowRunPhase.finished);
    expect(run.failedSamples, 0);
    final String report = run.samples.first.steps.single.reportPath!;
    final summary = await RunReportServices.inspect(reportPath: report);
    expect(summary.primaryInputs.single.path, endsWith('s1.fasta'));
    final csv = await File(run.summaryPath!).readAsLines();
    expect(csv, hasLength(3));
    expect(csv[1], startsWith('s1,done,1/1'));
  });

  testWidgets('The trim preview matches the report of the same settings',
      (tester) async {
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('segui-trim-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final File input = File(p.join(directory.path, 'locus.fasta'))
        ..writeAsStringSync('>a\nACGTA--A\n>b\nACGTA--A\n>c\nAC-TC-GA\n');
      const TrimmingSettings settings = TrimmingSettings(
        maxMissing: 0.5,
        autoGap: false,
        removeSingletons: true,
        entropyWindow: 0,
        codon: false,
        endsOnly: false,
        saveRemoved: false,
      );
      final String report = await AlignmentTrimmingServices(
        inputFiles: [input.path],
        inputFmt: 'auto',
        datatype: 'dna',
        outputDir: p.join(directory.path, 'out'),
        outputFmt: 'fasta',
        settings: settings,
      ).trim();
      expect(await contentKindOf(File(report)), FileContentKind.trimReport);

      final trimmed = await TrimReportServices(path: report).load();
      // Sites 6 and 7 are mostly gaps, and site 5 has a singleton.
      expect(trimmed.loci.sitesAfter, [5]);
      expect(
        {for (final reason in trimmed.reasons) reason.name: reason.sites},
        {'missing_data': 2, 'singleton': 1},
      );

      final view = await loadAlignmentView(input.path);
      addTearDown(view.residues.dispose);
      final preview = await view.residues.trimPreview(settings);
      expect(preview.after.sites, 5);
      expect(
        [for (final s in preview.removed) (s.start, s.end)],
        [(4, 5), (5, 7)],
      );
      final edited = await view.residues.deleteSites(preview.removed);
      expect(edited.changed, 3);
    });
  });

  testWidgets('Load into tool keeps the report inputs and output folder',
      (tester) async {
    final directory = await tester.runAsync(
      () => Directory.systemTemp.createTemp('segui-load-tool-'),
    );
    addTearDown(() => directory!.deleteSync(recursive: true));
    final File input = File(p.join(directory!.path, 'in', 'locus_1.fasta'))
      ..createSync(recursive: true)
      ..writeAsStringSync('>sample_a\nACGT\n>sample_b\nACGA\n');
    final String runDir = p.join(directory.path, 'run');
    await tester.runAsync(
      () => SequenceConversionServices(
        inputFiles: [input.path],
        inputFmt: 'fasta',
        datatype: 'dna',
        outputDir: runDir,
        outputFmt: 'nexus',
        sort: false,
      ).convertSequence(),
    );

    final container = ProviderContainer();
    addTearDown(container.dispose);
    late WidgetRef widgetRef;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: Consumer(builder: (context, ref, _) {
        widgetRef = ref;
        return const SizedBox.shrink();
      }),
    ));
    final String? warning = await tester.runAsync<String?>(
      () => loadReportIntoTool(widgetRef, p.join(runDir, 'report.json')),
    );
    await tester.pump();
    expect(warning, isNull);
    // Opening the tool resets the file lists, so it must happen before they
    // are filled.
    final inputs = container.read(fileInputProvider).value!;
    expect(inputs.map((f) => f.file.path), [input.path]);
    expect(
      container.read(fileOutputProvider).value!.directory!.path,
      runDir,
    );
  });
}
