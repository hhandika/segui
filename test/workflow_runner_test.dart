import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/workflow/runner.dart';
import 'package:segui/services/workflow/workflow.dart';
import 'package:segui/src/rust/api/report.dart';

WorkflowStepDto _step(String id, {String? fromStep}) => WorkflowStepDto(
      id: id,
      kind: 'align.concat',
      kindLabel: 'Concatenate $id',
      files: fromStep == null ? const ['a.nex'] : const [],
      fromStep: fromStep,
      roles: const [],
      auxiliary: const [],
      parametersJson: '{}',
      outputSubdir: id,
    );

const String _workflowPath = 'segul-workflow.json';

void main() {
  late Directory tmp;
  late List<(String, int)> calls;
  late Set<(String, int)> failing;
  late List<List<String>> summaries;
  late ProviderContainer container;

  final WorkflowDto workflow = WorkflowDto(
    name: 'wf',
    createdUtc: '',
    segulCoreVersion: '',
    steps: [
      _step('s1'),
      _step('s2', fromStep: 's1'),
      _step('s3', fromStep: 's2')
    ],
  );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('segui-workflow-runner');
    calls = [];
    failing = {};
    summaries = [];
    container = ProviderContainer(
      overrides: [
        workflowStepRunnerProvider.overrideWithValue(({
          required String workflowPath,
          required int index,
          required String outputDir,
          required List<WorkflowInputDto> inputs,
        }) async {
          final String sample = p.basename(outputDir);
          calls.add((sample, index));
          if (failing.contains((sample, index))) {
            throw StateError('bad input');
          }
          return p.join(outputDir, 'step$index', 'report.json');
        }),
        batchSummaryWriterProvider.overrideWithValue(({
          required String workflowPath,
          required String outputDir,
          required List<String> sampleNames,
          required List<String> errors,
        }) async {
          summaries.add(errors);
          return p.join(outputDir, 'batch-summary.csv');
        }),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await tmp.delete(recursive: true);
  });

  List<WorkflowRunTarget> targets(List<String> names) => [
        for (final name in names)
          WorkflowRunTarget(
            name: name,
            outputDir: p.join(tmp.path, name),
            inputs: const [],
          ),
      ];

  WorkflowRunController controller() =>
      container.read(workflowRunProvider.notifier);
  WorkflowRunState state() => container.read(workflowRunProvider);

  test('runs every step of every sample and writes a summary', () async {
    await controller().start(
      workflowPath: _workflowPath,
      workflow: workflow,
      targets: targets(['a', 'b']),
      outputDir: tmp.path,
      isBatch: true,
    );
    expect(state().phase, WorkflowRunPhase.finished);
    expect(calls, [('a', 0), ('a', 1), ('a', 2), ('b', 0), ('b', 1), ('b', 2)]);
    expect(state().doneSteps, 6);
    expect(state().summaryPath, p.join(tmp.path, 'batch-summary.csv'));
    expect(summaries.single, ['', '']);
  });

  test('a failed step skips the rest of its sample only', () async {
    failing.add(('a', 1));
    await controller().start(
      workflowPath: _workflowPath,
      workflow: workflow,
      targets: targets(['a', 'b']),
      outputDir: tmp.path,
      isBatch: true,
    );
    final SampleRun a = state().samples[0];
    expect(a.steps.map((s) => s.status), [
      StepStatus.done,
      StepStatus.failed,
      StepStatus.skipped,
    ]);
    expect(a.error, contains('bad input'));
    expect(state().samples[1].isDone, isTrue);
    expect(state().failedSamples, 1);
    expect(summaries.single.first, contains('bad input'));

    // Retrying the failed step runs it and the steps after it.
    failing.clear();
    calls.clear();
    await controller().retry(0, 1);
    expect(calls, [('a', 1), ('a', 2)]);
    expect(state().samples[0].isDone, isTrue);
  });

  test('pauses after chosen steps and resumes', () async {
    await controller().start(
      workflowPath: _workflowPath,
      workflow: workflow,
      targets: targets(['single']),
      outputDir: tmp.path,
      pauseAfter: {0, 2},
    );
    expect(state().phase, WorkflowRunPhase.paused);
    expect(calls, [('single', 0)]);
    expect(state().samples.single.steps.first.reportPath, isNotNull);

    await controller().resume();
    // No pause after the last step.
    expect(state().phase, WorkflowRunPhase.finished);
    expect(calls.length, 3);
    expect(summaries, isEmpty);
  });

  test('stop while paused ends the run', () async {
    await controller().start(
      workflowPath: _workflowPath,
      workflow: workflow,
      targets: targets(['single']),
      outputDir: tmp.path,
      pauseAfter: {0},
    );
    await controller().stop();
    expect(state().phase, WorkflowRunPhase.stopped);
    expect(calls.length, 1);
    controller().reset();
    expect(state().phase, WorkflowRunPhase.idle);
  });
}
