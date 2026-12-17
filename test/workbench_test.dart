import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/alignment/entry_page.dart';
import 'package:segui/screens/shared/report_gull.dart';
import 'package:segui/screens/shared/io/summary_view.dart';
import 'package:segui/screens/shared/io/workbench_view.dart';
import 'package:segui/services/home_features.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('segui-workbench-');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  List<File> writeFiles(List<String> names) {
    return [
      for (final name in names)
        File(p.join(dir.path, name))..writeAsStringSync('ACGT'),
    ];
  }

  List<String> names(List<File> files) =>
      [for (final file in files) p.basename(file.path)];

  test('Every tool has a data flow', () {
    for (final tool in homeTools) {
      expect(dataFlowFor(tool).accepts, isNotEmpty, reason: tool.title);
    }
  });

  test('Partition files are named by SEGUL', () {
    expect(isPartitionFile(File(p.join('out', 'concat_partition.nex'))), true);
    expect(isPartitionFile(File(p.join('out', 'concat_partition.txt'))), true);
    expect(isPartitionFile(File(p.join('out', 'concat.nex'))), false);
  });

  test('Concatenation suggests inferring a tree from the supermatrix', () {
    final WorkbenchSuggestions suggestions = WorkbenchSuggestions.after(
      tool: concatenationTool,
      inputFiles: writeFiles(['a.fas', 'b.fas']),
      outputFiles: writeFiles(['concat.nex', 'concat_partition.nex']),
    );

    final WorkflowProgress supermatrix = suggestions.workflows.firstWhere(
        (progress) => progress.workflow.title.contains('supermatrix'));
    expect(supermatrix.stepIndex, 2);
    expect(supermatrix.next!.tool, treeInferenceTool);
    expect(supermatrix.next!.isFromOutput, true);
    expect(names(supermatrix.next!.inputs.single.files), ['concat.nex']);
  });

  test('Filter suggests the next workflow step with its output', () {
    final WorkbenchSuggestions suggestions = WorkbenchSuggestions.after(
      tool: filterTool,
      inputFiles: writeFiles(['a.nex', 'b.nex', 'c.nex']),
      outputFiles: writeFiles(['a_out.fas', 'b_out.fas', 'log.txt']),
    );

    final WorkflowProgress supermatrix = suggestions.workflows.firstWhere(
        (progress) => progress.workflow.title.contains('supermatrix'));
    expect(supermatrix.stepIndex, 1);
    expect(supermatrix.next!.tool, concatenationTool);
    expect(supermatrix.next!.isFromOutput, true);
    expect(names(supermatrix.next!.inputs.single.files),
        ['a_out.fas', 'b_out.fas']);

    // Filter ends this workflow, which the user did not start.
    expect(
        suggestions.workflows.where((progress) =>
            progress.workflow.title.contains('genome alignments')),
        isEmpty);

    final List<HomeTool> tools = [
      for (final step in suggestions.tools) step.tool,
    ];
    expect(tools, isNot(contains(filterTool)));
    // Already offered as the workflow's next step.
    expect(tools, isNot(contains(concatenationTool)));
    expect(tools, contains(alignmentSummaryTool));
    expect(tools, contains(removalTool));
    expect(tools, isNot(contains(readSummaryTool)));
    expect(tools, isNot(contains(partitionTool)));
  });

  test('Finished workflows show only when started as a workflow', () {
    final HomeWorkflow loci = homeWorkflows
        .firstWhere((workflow) => workflow.title.contains('genome alignments'));
    final WorkbenchSuggestions suggestions = WorkbenchSuggestions.after(
      tool: filterTool,
      inputFiles: writeFiles(['a.nex']),
      outputFiles: writeFiles(['a_out.fas']),
      activeWorkflow: loci,
    );

    final WorkflowProgress progress = suggestions.workflows
        .firstWhere((progress) => progress.workflow == loci);
    expect(progress.isComplete, true);
    // Unfinished workflows still offer their next step.
    expect(
        suggestions.workflows.any((progress) => progress.next != null), true);
  });

  test('Opening a tool sets or clears the active workflow', () {
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    final HomeWorkflow workflow = homeWorkflows.first;
    final HomeToolNavigator navigator =
        container.read(homeToolNavigatorProvider);

    navigator.open(workflow.steps.first, workflow: workflow);
    expect(container.read(activeWorkflowProvider), workflow);
    navigator.open(filterTool);
    expect(container.read(activeWorkflowProvider), isNull);
  });

  test('Summaries pass their input to the next step', () {
    final WorkbenchSuggestions suggestions = WorkbenchSuggestions.after(
      tool: alignmentSummaryTool,
      inputFiles: writeFiles(['a.nex', 'b.nex']),
      outputFiles: writeFiles(['summary.csv']),
    );

    final WorkbenchStep next = suggestions.workflows
        .firstWhere((progress) => progress.next?.tool == filterTool)
        .next!;
    expect(next.isFromOutput, false);
    expect(names(next.inputs.single.files), ['a.nex', 'b.nex']);
  });

  test('Split gets one alignment and its partition', () {
    final WorkbenchSuggestions suggestions = WorkbenchSuggestions.after(
      tool: concatenationTool,
      inputFiles: writeFiles(['a.nex', 'b.nex']),
      outputFiles: writeFiles(['concat.nex', 'concat_partition.txt']),
    );

    final WorkbenchStep split =
        suggestions.tools.firstWhere((step) => step.tool == splitTool);
    expect(split.inputs.map((input) => input.group),
        [sequenceTypeGroup, partitionTypeGroup]);
    expect(names(split.inputs.first.files), ['concat.nex']);
    expect(names(split.inputs.last.files), ['concat_partition.txt']);

    final WorkbenchStep summary = suggestions.tools
        .firstWhere((step) => step.tool == alignmentSummaryTool);
    expect(names(summary.inputs.single.files), ['concat.nex']);
  });

  test('Steps whose data does not match open without files', () {
    final WorkbenchSuggestions suggestions = WorkbenchSuggestions.after(
      tool: readSummaryTool,
      inputFiles: writeFiles(['a_R1.fastq.gz']),
      outputFiles: writeFiles(['reads.csv']),
    );

    final WorkbenchStep next = suggestions.workflows.single.next!;
    expect(next.tool, contigSummaryTool);
    expect(next.inputs, isEmpty);
    expect(stepInputCaption(next), 'Opens without input files');
    expect(suggestions.tools, isEmpty);
  });

  test('Next steps can take the input of a run that wrote data', () {
    final WorkbenchSuggestions suggestions = WorkbenchSuggestions.after(
      tool: filterTool,
      inputFiles: writeFiles(['a.nex', 'b.nex', 'c.nex']),
      outputFiles: writeFiles(['a_out.fas', 'b_out.fas']),
      source: WorkbenchSource.input,
    );

    final WorkbenchStep next = suggestions.workflows
        .firstWhere((progress) => progress.next?.tool == concatenationTool)
        .next!;
    expect(next.isFromOutput, false);
    expect(names(next.inputs.single.files), ['a.nex', 'b.nex', 'c.nex']);
    final WorkbenchStep summary = suggestions.tools
        .firstWhere((step) => step.tool == alignmentSummaryTool);
    expect(stepInputCaption(summary), 'Uses 3 input files');
  });

  test('Before a run, tools take the input', () {
    final WorkbenchSuggestions suggestions = WorkbenchSuggestions.before(
      tool: filterTool,
      inputFiles: writeFiles(['a.nex', 'b.nex']),
    );

    expect(suggestions.workflows, isEmpty);
    final List<HomeTool> tools = [
      for (final step in suggestions.tools) step.tool,
    ];
    expect(tools, isNot(contains(filterTool)));
    expect(tools, containsAll([concatenationTool, alignmentSummaryTool]));
    expect(suggestions.tools.every((step) => !step.isFromOutput), true);
  });

  group('Last run', () {
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      container = ProviderContainer(
        overrides: [settingProvider.overrideWithValue(preferences)],
      );
      container.read(tabSelectionProvider.notifier).setTab(2);
      container
          .read(alignmentOperationSelectionProvider.notifier)
          .setOperation(AlignmentOperationType.filter);
    });

    tearDown(() => container.dispose());

    test('Keeps settings until the input or tool changes', () async {
      final keep = container.listen(lastRunProvider, (_, __) {});
      addTearDown(keep.close);
      await container.read(fileInputProvider.notifier).addFiles([
        XFile(writeFiles(['a.nex']).single.path)
      ], sequenceTypeGroup);
      // Before a run, only the input is passed on.
      final WorkbenchSuggestions before =
          container.read(workbenchSuggestionsProvider)!;
      expect(before.workflows, isEmpty);
      expect(before.tools.first.isFromOutput, false);
      expect(container.read(workbenchSourceProvider), WorkbenchSource.input);

      container.read(lastRunProvider.notifier).record(const [
        RunParameter('Filter by', 'Minimum length'),
        RunParameter('Output prefix', ''),
      ]);
      final ToolRun run = container.read(lastRunProvider)!;
      expect(run.tool, filterTool);
      expect(run.parameters.map((e) => e.label), ['Filter by']);
      expect(run.report, isNull);

      final File report = File(p.join(dir.path, 'read-report.json'));
      container.read(lastRunProvider.notifier).record(const [], report: report);
      expect(container.read(lastRunProvider)!.report?.path, report.path);
      expect(
          container.read(workbenchSuggestionsProvider)!.workflows, isNotEmpty);
      expect(container.read(workbenchSourceProvider), WorkbenchSource.output);

      await container.read(fileInputProvider.notifier).clearAll();
      expect(container.read(lastRunProvider), isNull);
      expect(container.read(workbenchSuggestionsProvider), isNull);

      container.read(lastRunProvider.notifier).record(const []);
      container
          .read(alignmentOperationSelectionProvider.notifier)
          .setOperation(AlignmentOperationType.trimming);
      expect(container.read(lastRunProvider), isNull);
    });

    test('Each run gets its own id and only the report it names', () async {
      final keep = container.listen(lastRunProvider, (_, __) {});
      addTearDown(keep.close);
      // A report left by an earlier run in the output folder.
      final Directory outputDir = Directory(p.join(dir.path, 'out'))
        ..createSync();
      File(p.join(outputDir.path, 'report.json')).writeAsStringSync(
        '{"schema_version": 3, "kind": "align.filter", "run": {}, '
        '"inputs": {}, "outputs": {}}',
      );
      await container.read(fileOutputProvider.notifier).add(outputDir);

      container.read(lastRunProvider.notifier).record(const []);
      final ToolRun first = container.read(lastRunProvider)!;
      expect(first.report, isNull);

      final File report = File(p.join(outputDir.path, 'report.json'));
      container.read(lastRunProvider.notifier).record(const [], report: report);
      container.read(lastRunProvider.notifier).record(const [], report: report);
      final ToolRun rerun = container.read(lastRunProvider)!;
      expect(rerun.report?.path, report.path);
      expect(rerun.id, first.id + 2);
    });

    test('Opening a step switches tools and sets its input', () async {
      final WorkbenchStep step = WorkbenchStep(
        tool: contigSummaryTool,
        inputs: [
          ChainInput(
            group: genomicContigTypeGroup,
            files: writeFiles(['a.fasta', 'b.fasta']),
          ),
        ],
        isFromOutput: true,
      );
      await container.read(workbenchNavigatorProvider).open(step);

      expect(container.read(tabSelectionProvider), 1);
      expect(container.read(genomicOperationSelectionProvider),
          GenomicOperationType.contigSummary);
      final List<SegulInputFile> input =
          container.read(fileInputProvider).value!;
      expect(input.map((e) => p.basename(e.file.path)), ['a.fasta', 'b.fasta']);
      expect(input.map((e) => e.type).toSet(), {SegulType.genomicContig});
    });
  });

  testWidgets('Workbench shows parameters and next steps after a run',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);
    container.read(tabSelectionProvider.notifier).setTab(2);
    container
        .read(alignmentOperationSelectionProvider.notifier)
        .setOperation(AlignmentOperationType.filter);
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const Scaffold(body: AlignmentPage()),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(NextStepsHint), findsOneWidget);
    expect(find.text('Suggested workflows'), findsNothing);

    final Directory outputDir = Directory(p.join(dir.path, 'out'))
      ..createSync();
    await tester.runAsync(() async {
      await container.read(fileInputProvider.notifier).addFiles([
        for (final file in writeFiles(['a.nex', 'b.nex'])) XFile(file.path)
      ], sequenceTypeGroup);
      await container.read(fileOutputProvider.notifier).add(outputDir);
      for (final name in ['a.fas', 'b.fas']) {
        File(p.join(outputDir.path, name)).writeAsStringSync('ACGT');
      }
      container.read(lastRunProvider.notifier).record(const [
        RunParameter('Filter by', 'Minimum length'),
        RunParameter('Value', '800'),
      ]);
      await container.read(fileOutputProvider.notifier).refresh();
      await container.read(outputSummaryProvider.future);
    });
    await tester.pumpAndSettle();

    expect(find.byType(NextStepsHint), findsNothing);
    expect(find.byType(RunParametersCard), findsOneWidget);
    // A run that names no report shows no report card.
    expect(find.byType(RunReportCard), findsNothing);
    expect(find.text('Minimum length'), findsOneWidget);
    // The tool and output folder read as card content, not captions.
    final Finder parameters = find.byType(RunParametersCard);
    expect(find.descendant(of: parameters, matching: find.text('Tool')),
        findsOneWidget);
    expect(
        find.descendant(
            of: parameters, matching: find.text('Filter alignments')),
        findsOneWidget);
    expect(find.widgetWithText(FolderNameRow, 'out'), findsOneWidget);
    expect(find.text('Suggested workflows'), findsOneWidget);
    expect(find.byType(WorkflowProgressCard), findsOneWidget);
    // Only the report stands out; workflow cards are not highlighted.
    expect(
        tester
            .widgetList<WorkbenchCard>(find.descendant(
                of: find.byType(WorkflowProgressCard),
                matching: find.byType(WorkbenchCard)))
            .any((card) => card.isHighlighted),
        false);
    expect(find.text('Next: Concatenate alignments'), findsOneWidget);
    expect(find.text('Uses 2 output files'), findsWidgets);
    expect(find.text('Other compatible tools'), findsOneWidget);
    expect(find.text('Send files from'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Sending the input instead updates the next steps.
    await tester.tap(find.text('Output · 2 files'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Input · 2 files').last);
    await tester.pumpAndSettle();
    expect(container.read(workbenchSourceProvider), WorkbenchSource.input);
    expect(find.text('Uses 2 input files'), findsWidgets);
    expect(find.text('Uses 2 output files'), findsNothing);
    await tester.tap(find.text('Input · 2 files'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Output · 2 files').last);
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await container.read(fileInputProvider.future);
    });
    await tester.pumpAndSettle();
    expect(container.read(alignmentOperationSelectionProvider),
        AlignmentOperationType.concatenation);
    expect(
      container
          .read(fileInputProvider)
          .value!
          .map((e) => p.basename(e.file.path)),
      unorderedEquals(['a.fas', 'b.fas']),
    );
    // The new tool has not run yet, so its tools take the input.
    expect(find.byType(NextStepsHint), findsNothing);
    expect(find.text('Send files from'), findsNothing);
    expect(find.text('Suggested workflows'), findsNothing);
    expect(find.text('Compatible tools'), findsOneWidget);
    expect(find.text('Uses 2 input files'), findsWidgets);
  });

  testWidgets('Report card names the report and opens it', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: SeguiTheme.lightTheme(),
      home: Scaffold(
        // As narrow as the side panel.
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: SeguiContentWidth.panel,
            child: RunReportCard(
              report: File(p.join('out', 'a_long_prefix_read-report.json')),
            ),
          ),
        ),
      ),
    ));
    expect(find.text('Report ready'), findsOneWidget);
    expect(find.text('a_long_prefix_read-report.json'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'View report'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Report card replays for each run of the same report',
      (tester) async {
    final File report = File(p.join('out', 'report.json'));
    Future<void> pumpRun(int id) {
      return tester.pumpWidget(MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: SizedBox(
            width: SeguiContentWidth.panel,
            child: RunReportCard(report: report, playKey: id),
          ),
        ),
      ));
    }

    await pumpRun(1);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<Object>(1)), findsOneWidget);

    await pumpRun(2);
    expect(find.byKey(const ValueKey<Object>(1)), findsNothing);
    expect(find.byKey(const ValueKey<Object>(2)), findsOneWidget);
    expect(tester.widget<ReportGull>(find.byType(ReportGull)).playKey, 2);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
