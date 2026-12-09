import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/workflow/editor.dart';
import 'package:segui/src/rust/api/report.dart';

WorkflowStepDto _step(String id, {String? fromStep}) => WorkflowStepDto(
      id: id,
      kind: 'align.filter',
      kindLabel: 'Tool $id',
      files: const [],
      fromStep: fromStep,
      roles: const [],
      auxiliary: const [],
      parametersJson: '{"min_taxa": 3, "concat": false, "criterion": {"a": 1}}',
      outputSubdir: '0_$id',
    );

void main() {
  final WorkflowDraft draft = WorkflowDraft.fromWorkflow(
    WorkflowDto(
      name: 'wf',
      createdUtc: '',
      segulCoreVersion: '',
      steps: [_step('a'), _step('b', fromStep: 'a'), _step('c')],
    ),
  );

  test('steps others read from cannot be removed', () {
    expect(draft.whyNotRemovable('a'), 'Used by Tool b');
    expect(draft.removeStep('a').steps.length, 3);
    final WorkflowDraft removed = draft.removeStep('b');
    expect(removed.steps.map((s) => s.id), ['a', 'c']);
    expect(removed.whyNotRemovable('a'), isNull);
  });

  test('validates names and output folders', () {
    expect(draft.validate(), isNull);
    expect(draft.rename(' ').validate(), 'Enter a name');
    final StepDraft first = draft.steps.first;
    expect(
      draft.updateStep(first.copyWith(outputSubdir: '0_b')).validate(),
      contains('used twice'),
    );
    expect(
      draft
          .updateStep(first.copyWith(outputSubdir: p.join('x', 'y')))
          .validate(),
      contains('folder name'),
    );
  });

  test('turns edits into a save request', () {
    final StepDraft first = draft.steps.first;
    final WorkflowEditDto edit = draft
        .rename(' renamed ')
        .updateStep(
            first.copyWith(parameters: {...first.parameters, 'min_taxa': 5}))
        .toEdit();
    expect(edit.name, 'renamed');
    expect(edit.steps.first.parametersJson, contains('"min_taxa":5'));
  });

  test('lists simple parameters and parses replacements by type', () {
    final params = editableParameters(draft.steps.first.parameters);
    expect(params.map((e) => e.key), ['min_taxa', 'concat']);
    expect(params.first.label, 'Min taxa');
    expect(params.last.displayValue, 'No');
    expect(parseParameter(3, '7'), 7);
    expect(parseParameter(3, 'x'), isNull);
    expect(parseParameter(0.5, '0.75'), 0.75);
    expect(parseParameter('nexus', 'fasta'), 'fasta');
  });

  test('saved copies never replace existing files', () {
    final String source = p.join('data', 'segul-workflow.json');
    final Set<String> existing = {p.join('data', 'My-run.json')};
    expect(
      editedWorkflowPath(source, 'My run', exists: existing.contains),
      p.join('data', 'My-run-2.json'),
    );
    expect(
      editedWorkflowPath(source, 'segul-workflow', exists: (_) => false),
      p.join('data', 'segul-workflow-2.json'),
    );
  });
}
