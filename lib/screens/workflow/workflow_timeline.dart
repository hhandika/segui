import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/services/workflow/files.dart';
import 'package:segui/services/workflow/runner.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// The workflow run in progress: overall progress, run controls, each
/// sample's steps, and the batch comparison when done.
class WorkflowRunView extends ConsumerStatefulWidget {
  const WorkflowRunView({super.key});

  @override
  ConsumerState<WorkflowRunView> createState() => _WorkflowRunViewState();
}

class _WorkflowRunViewState extends ConsumerState<WorkflowRunView> {
  int _sample = 0;

  @override
  Widget build(BuildContext context) {
    final WorkflowRunState run = ref.watch(workflowRunProvider);
    if (run.phase == WorkflowRunPhase.idle || run.samples.isEmpty) {
      return const SizedBox.shrink();
    }
    final int sampleIndex = _sample.clamp(0, run.samples.length - 1);
    final SampleRun sample = run.samples[sampleIndex];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkflowRunHeader(run: run),
        if (run.isBatch) ...[
          const SizedBox(height: SeguiSpacing.lg),
          SamplePicker(
            samples: run.samples,
            selected: sampleIndex,
            onSelected: (index) => setState(() => _sample = index),
          ),
        ],
        const SizedBox(height: SeguiSpacing.lg),
        WorkflowTimeline(
          sample: sample,
          stepLabels: run.stepLabels,
          canRetry: run.phase != WorkflowRunPhase.running,
          onRetry: (step) =>
              ref.read(workflowRunProvider.notifier).retry(sampleIndex, step),
        ),
        if (run.summaryPath != null) ...[
          const SizedBox(height: SeguiSpacing.lg),
          BatchSummaryCard(run: run),
        ],
      ],
    );
  }
}

/// Run status, progress, and Continue, Stop, or Clear.
class WorkflowRunHeader extends ConsumerWidget {
  const WorkflowRunHeader({super.key, required this.run});

  final WorkflowRunState run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WorkflowRunController controller =
        ref.read(workflowRunProvider.notifier);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final double? progress =
        run.totalSteps == 0 ? null : run.doneSteps / run.totalSteps;
    return OutlinedPanel(
      padding: const EdgeInsets.all(SeguiSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_title(), style: textTheme.titleSmall),
                    Text(
                      '${run.doneSteps} of ${run.totalSteps} steps done',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (run.phase == WorkflowRunPhase.paused) ...[
                TextButton(
                  onPressed: controller.stop,
                  child: const Text('Stop'),
                ),
                const SizedBox(width: SeguiSpacing.sm),
                FilledButton.icon(
                  onPressed: controller.resume,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Continue'),
                ),
              ] else if (run.phase == WorkflowRunPhase.running)
                OutlinedButton.icon(
                  onPressed: controller.stop,
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('Stop'),
                )
              else
                TextButton(
                  onPressed: controller.reset,
                  child: const Text('Clear'),
                ),
            ],
          ),
          const SizedBox(height: SeguiSpacing.md),
          LinearProgressIndicator(
            value: run.phase == WorkflowRunPhase.running && progress == 0
                ? null
                : progress,
          ),
        ],
      ),
    );
  }

  String _title() {
    final int failed = run.failedSamples;
    return switch (run.phase) {
      WorkflowRunPhase.running => 'Running',
      WorkflowRunPhase.paused => 'Paused for review',
      WorkflowRunPhase.stopped => 'Stopped',
      WorkflowRunPhase.finished when failed > 0 =>
        run.isBatch ? 'Done, $failed failed' : 'Failed',
      WorkflowRunPhase.finished => 'Done',
      WorkflowRunPhase.idle => '',
    };
  }
}

/// Chips for choosing which batch sample's steps to show.
class SamplePicker extends StatelessWidget {
  const SamplePicker({
    super.key,
    required this.samples,
    required this.selected,
    required this.onSelected,
  });

  final List<SampleRun> samples;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (int index, SampleRun sample) in samples.indexed)
            Padding(
              padding: const EdgeInsets.only(right: SeguiSpacing.sm),
              child: ChoiceChip(
                selected: index == selected,
                avatar: Icon(
                  sample.hasFailed
                      ? Icons.error_outline_rounded
                      : sample.isDone
                          ? Icons.check_circle_outline_rounded
                          : Icons.radio_button_unchecked_rounded,
                  size: SeguiControlSize.iconSmall,
                  color: sample.hasFailed ? colors.error : null,
                ),
                label: Text(sample.name ?? 'Run'),
                onSelected: (_) => onSelected(index),
              ),
            ),
        ],
      ),
    );
  }
}

/// Steps of one run with their status, time, and output files.
class WorkflowTimeline extends StatelessWidget {
  const WorkflowTimeline({
    super.key,
    required this.sample,
    required this.stepLabels,
    required this.canRetry,
    required this.onRetry,
  });

  final SampleRun sample;
  final List<String> stepLabels;
  final bool canRetry;
  final ValueChanged<int> onRetry;

  @override
  Widget build(BuildContext context) {
    return OutlinedPanel(
      child: Column(
        children: [
          for (final (int index, StepRun step) in sample.steps.indexed) ...[
            if (index > 0) const CommonDivider(),
            TimelineStepTile(
              index: index,
              label: index < stepLabels.length ? stepLabels[index] : '',
              step: step,
              onRetry: canRetry && step.status == StepStatus.failed
                  ? () => onRetry(index)
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}

/// One step in the timeline. Done steps list their outputs, which open in
/// the matching viewer.
class TimelineStepTile extends StatelessWidget {
  const TimelineStepTile({
    super.key,
    required this.index,
    required this.label,
    required this.step,
    this.onRetry,
  });

  final int index;
  final String label;
  final StepRun step;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String? reportPath = step.reportPath;
    return Padding(
      padding: const EdgeInsets.all(SeguiSpacing.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StepStatusIcon(status: step.status),
          const SizedBox(width: SeguiSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${index + 1}. $label', style: textTheme.titleSmall),
                if (_detail() case final String detail)
                  Text(
                    detail,
                    style: textTheme.bodySmall?.copyWith(
                      color: step.status == StepStatus.failed
                          ? colors.error
                          : colors.onSurfaceVariant,
                    ),
                  ),
                if (reportPath != null) ...[
                  const SizedBox(height: SeguiSpacing.md),
                  StepOutputChips(reportPath: reportPath),
                ],
              ],
            ),
          ),
          if (onRetry != null)
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
        ],
      ),
    );
  }

  String? _detail() {
    return switch (step.status) {
      StepStatus.pending => 'Waiting',
      StepStatus.running => 'Running',
      StepStatus.skipped => 'Skipped',
      StepStatus.failed => step.error ?? 'Failed',
      StepStatus.done => step.elapsed == null
          ? null
          : 'Done in ${_formatDuration(step.elapsed!)}',
    };
  }

  String _formatDuration(Duration duration) {
    if (duration.inSeconds < 1) {
      return '${duration.inMilliseconds} ms';
    }
    if (duration.inMinutes < 1) {
      return '${duration.inSeconds} s';
    }
    return '${duration.inMinutes} min ${duration.inSeconds % 60} s';
  }
}

class StepStatusIcon extends StatelessWidget {
  const StepStatusIcon({super.key, required this.status});

  final StepStatus status;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    if (status == StepStatus.running) {
      return const SizedBox.square(
        dimension: SeguiControlSize.icon,
        child: Padding(
          padding: EdgeInsets.all(SeguiSpacing.xs),
          child: CircularProgressIndicator(strokeWidth: SeguiStroke.regular),
        ),
      );
    }
    final (IconData icon, Color color) = switch (status) {
      StepStatus.done => (Icons.check_circle_rounded, colors.primary),
      StepStatus.failed => (Icons.error_rounded, colors.error),
      StepStatus.skipped => (
          Icons.remove_circle_outline_rounded,
          colors.onSurfaceVariant
        ),
      _ => (Icons.radio_button_unchecked_rounded, colors.outline),
    };
    return Icon(icon, color: color, size: SeguiControlSize.icon);
  }
}

/// Output files of a finished step. Tapping one opens it in its viewer.
class StepOutputChips extends ConsumerWidget {
  const StepOutputChips({super.key, required this.reportPath});

  final String reportPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<File>> outputs =
        ref.watch(stepOutputFilesProvider(reportPath));
    return outputs.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, __) => ActionChip(
        avatar: const Icon(Icons.description_outlined),
        label: Text(p.basename(reportPath)),
        onPressed: () => openFileView(context, File(reportPath)),
      ),
      data: (files) => Wrap(
        spacing: SeguiSpacing.sm,
        runSpacing: SeguiSpacing.sm,
        children: [
          for (final File file in files)
            ActionChip(
              avatar: Icon(
                p.equals(file.path, reportPath)
                    ? Icons.fact_check_outlined
                    : Icons.insert_drive_file_outlined,
                color: getIconColor(context),
              ),
              label: Text(p.basename(file.path)),
              tooltip: 'Open',
              onPressed: () => openFileView(context, file, siblings: files),
            ),
        ],
      ),
    );
  }
}

/// Batch results: how many samples ran and the comparison table.
class BatchSummaryCard extends StatelessWidget {
  const BatchSummaryCard({super.key, required this.run});

  final WorkflowRunState run;

  @override
  Widget build(BuildContext context) {
    final int total = run.samples.length;
    final int failed = run.failedSamples;
    return OutlinedPanel(
      child: ListTile(
        leading: Icon(Icons.table_chart_outlined, color: getIconColor(context)),
        title: const Text('Sample comparison'),
        subtitle: Text(
          failed == 0
              ? '$total samples done'
              : '${total - failed} of $total samples done',
        ),
        trailing: FilledButton.tonal(
          onPressed: () => openFileView(context, File(run.summaryPath!)),
          child: const Text('Open'),
        ),
      ),
    );
  }
}
