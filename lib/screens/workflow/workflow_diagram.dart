import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/services/providers/replay.dart';
import 'package:segui/services/workflow/editor.dart';
import 'package:segui/services/workflow/workflow.dart';
import 'package:segui/src/rust/api/report.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Steps of a workflow top to bottom, with the files passed between them.
/// Each step can be set to pause the run for review.
class WorkflowDiagram extends StatelessWidget {
  const WorkflowDiagram({
    super.key,
    required this.workflow,
    this.pauseAfter = const {},
    this.onPauseChanged,
  });

  final WorkflowDto workflow;
  final Set<int> pauseAfter;

  /// Called when a step's pause choice changes. Null hides the choice.
  final void Function(int index, bool pause)? onPauseChanged;

  @override
  Widget build(BuildContext context) {
    final List<WorkflowStepDto> steps = workflow.steps;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (int index, WorkflowStepDto step) in steps.indexed) ...[
          if (index > 0) WorkflowConnector(step: step, workflow: workflow),
          WorkflowStepCard(
            index: index,
            step: step,
            workflow: workflow,
            isPaused: pauseAfter.contains(index),
            onPauseChanged: onPauseChanged == null || index == steps.length - 1
                ? null
                : (bool pause) => onPauseChanged!(index, pause),
          ),
        ],
      ],
    );
  }
}

/// One step: its tool, what it reads, and its main parameters.
class WorkflowStepCard extends StatelessWidget {
  const WorkflowStepCard({
    super.key,
    required this.index,
    required this.step,
    required this.workflow,
    this.isPaused = false,
    this.onPauseChanged,
  });

  final int index;
  final WorkflowStepDto step;
  final WorkflowDto workflow;
  final bool isPaused;
  final ValueChanged<bool>? onPauseChanged;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final IconData icon =
        toolForTaskKind(step.kind)?.icon ?? Icons.extension_outlined;
    final List<EditableParameter> params =
        editableParameters(step.parameters).take(4).toList();
    return OutlinedPanel(
      padding: const EdgeInsets.all(SeguiSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StepBadge(step: index + 1),
              const SizedBox(width: SeguiSpacing.lg),
              Icon(icon, color: getIconColor(context)),
              const SizedBox(width: SeguiSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(step.kindLabel, style: textTheme.titleSmall),
                    Text(
                      _source(),
                      style: textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (params.isNotEmpty) ...[
            const SizedBox(height: SeguiSpacing.md),
            Wrap(
              spacing: SeguiSpacing.sm,
              runSpacing: SeguiSpacing.sm,
              children: [
                for (final EditableParameter param in params)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('${param.label}: ${param.displayValue}'),
                  ),
              ],
            ),
          ],
          if (onPauseChanged != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Pause here to review'),
              value: isPaused,
              onChanged: onPauseChanged,
            ),
        ],
      ),
    );
  }

  String _source() {
    final String? fromStep = step.fromStep;
    final String aux = step.auxiliary.isEmpty
        ? ''
        : ' · ${step.auxiliary.map((a) => a.role).join(', ')}';
    if (fromStep == null) {
      final int count = step.files.length;
      return 'Reads $count ${count == 1 ? 'file' : 'files'}$aux';
    }
    final WorkflowStepDto? source = workflow.stepById(fromStep);
    return 'Reads ${source?.kindLabel ?? fromStep} output$aux';
  }
}

/// Line between two steps, labelled with the files passed along.
class WorkflowConnector extends StatelessWidget {
  const WorkflowConnector({
    super.key,
    required this.step,
    required this.workflow,
  });

  /// The step after the line.
  final WorkflowStepDto step;
  final WorkflowDto workflow;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool isLinked = step.fromStep != null;
    final String label = !isLinked
        ? 'New input files'
        : step.roles.isEmpty
            ? 'All outputs'
            : step.roles.join(', ');
    return Padding(
      padding: const EdgeInsets.only(
        left: SeguiSpacing.lg + SeguiControlSize.badge / 2,
      ),
      child: SizedBox(
        height: SeguiSpacing.xxxl,
        child: Row(
          children: [
            VerticalDivider(
              width: SeguiStroke.regular,
              thickness: SeguiStroke.regular,
              color: isLinked ? colors.primary : colors.outlineVariant,
            ),
            const SizedBox(width: SeguiSpacing.lg),
            Icon(
              isLinked ? Icons.arrow_downward_rounded : Icons.input_rounded,
              size: SeguiControlSize.iconSmall,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: SeguiSpacing.xs),
            Text(
              label,
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
