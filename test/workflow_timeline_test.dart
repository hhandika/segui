import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/workflow/workflow_timeline.dart';
import 'package:segui/services/workflow/runner.dart';
import 'package:segui/services/workflow/workflow.dart';

void main() {
  testWidgets('shows step status and retries failed steps', (tester) async {
    int? retried;
    const SampleRun sample = SampleRun(
      target: WorkflowRunTarget(name: 's1', outputDir: 'out', inputs: []),
      steps: [
        StepRun(status: StepStatus.done, elapsed: Duration(seconds: 3)),
        StepRun(status: StepStatus.failed, error: 'No input files'),
        StepRun(status: StepStatus.skipped),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: WorkflowTimeline(
              sample: sample,
              stepLabels: const ['Filter', 'Concatenate', 'Summary'],
              canRetry: true,
              onRetry: (step) => retried = step,
            ),
          ),
        ),
      ),
    );

    expect(find.text('1. Filter'), findsOneWidget);
    expect(find.text('Done in 3 s'), findsOneWidget);
    expect(find.text('No input files'), findsOneWidget);
    expect(find.text('Skipped'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    expect(retried, 1);
  });

  testWidgets('hides retry while running', (tester) async {
    const SampleRun sample = SampleRun(
      target: WorkflowRunTarget(name: null, outputDir: 'out', inputs: []),
      steps: [StepRun(status: StepStatus.failed, error: 'x')],
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: WorkflowTimeline(
              sample: sample,
              stepLabels: const ['Filter'],
              canRetry: false,
              onRetry: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Retry'), findsNothing);
  });
}
