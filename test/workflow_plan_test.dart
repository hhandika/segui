import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/workflow/workflow.dart';
import 'package:segui/src/rust/api/report.dart';

WorkflowStepDto _step(
  String id, {
  String? fromStep,
  List<WorkflowAuxDto> auxiliary = const [],
}) =>
    WorkflowStepDto(
      id: id,
      kind: 'align.filter',
      kindLabel: id,
      files: fromStep == null ? const ['a.nex'] : const [],
      fromStep: fromStep,
      roles: const [],
      auxiliary: auxiliary,
      parametersJson: '{"min_taxa": 3, "concat": false}',
      outputSubdir: id,
    );

void main() {
  final WorkflowDto workflow = WorkflowDto(
    name: 'wf',
    createdUtc: '',
    segulCoreVersion: '',
    steps: [
      _step('filter'),
      _step(
        'split',
        fromStep: 'filter',
        auxiliary: const [WorkflowAuxDto(role: 'partition', path: 'p.nex')],
      ),
    ],
  );

  test('finds input steps, the first file step, and dependents', () {
    expect(workflow.inputSteps.map((s) => s.id), ['filter', 'split']);
    expect(workflow.firstFileStep?.id, 'filter');
    expect(workflow.dependents('filter'), ['split']);
    expect(workflow.dependents('split'), isEmpty);
    expect(workflow.steps.first.parameters['min_taxa'], 3);
  });

  test('recorded inputs make one run with no overrides', () {
    const WorkflowInputPlan plan = WorkflowInputPlan();
    expect(plan.validate(workflow), isNull);
    final targets = plan.targets(workflow, 'out');
    expect(targets.single.name, isNull);
    expect(targets.single.outputDir, 'out');
    expect(targets.single.inputs, isEmpty);
  });

  test('new files need at least one file', () {
    const WorkflowInputPlan empty =
        WorkflowInputPlan(mode: WorkflowInputMode.newFiles);
    expect(empty.validate(workflow), isNotNull);

    final WorkflowInputPlan plan = empty.copyWith(
      files: {
        'filter': ['x.nex'],
      },
      auxiliary: {
        'split': {'partition': 'q.nex'},
      },
    );
    expect(plan.validate(workflow), isNull);
    final inputs = plan.targets(workflow, 'out').single.inputs;
    final filter = inputs.firstWhere((i) => i.stepId == 'filter');
    final split = inputs.firstWhere((i) => i.stepId == 'split');
    expect(filter.files, ['x.nex']);
    expect(split.files, isEmpty);
    expect(split.auxRoles, ['partition']);
    expect(split.auxPaths, ['q.nex']);
  });

  test('batch makes one run per selected sample in its own folder', () {
    final WorkflowInputPlan plan = WorkflowInputPlan(
      mode: WorkflowInputMode.batch,
      samples: const [
        WorkflowSampleDto(name: 's1', stepId: 'filter', files: ['1.nex']),
        WorkflowSampleDto(name: 's2', stepId: 'filter', files: ['2.nex']),
        WorkflowSampleDto(name: 's3', stepId: 'filter', files: ['3.nex']),
      ],
      excludedSamples: const {'s2'},
      auxiliary: const {
        'split': {'partition': 'q.nex'},
      },
    );
    expect(plan.validate(workflow), isNull);
    final targets = plan.targets(workflow, 'out');
    expect(targets.map((t) => t.name), ['s1', 's3']);
    expect(targets.first.outputDir, p.join('out', 's1'));
    expect(targets.first.inputs.first.files, ['1.nex']);
    expect(targets.first.inputs.any((i) => i.stepId == 'split'), isTrue);

    expect(
      plan.copyWith(excludedSamples: {'s1', 's2', 's3'}).validate(workflow),
      isNotNull,
    );
  });
}
