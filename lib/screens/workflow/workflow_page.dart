import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/run/run_page.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/workflow/workflow_diagram.dart';
import 'package:segui/screens/workflow/workflow_editor.dart';
import 'package:segui/screens/workflow/workflow_inputs.dart';
import 'package:segui/screens/workflow/workflow_timeline.dart';
import 'package:segui/services/io/directory.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/tasks/replay.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/workflow/files.dart';
import 'package:segui/services/workflow/runner.dart';
import 'package:segui/services/workflow/workflow.dart';
import 'package:segui/src/rust/api/report.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Opens the workflow at [path] in a [WorkflowPage].
Future<void> openWorkflowPage(BuildContext context, String path) {
  return Navigator.of(context).push(
    MaterialPageRoute(builder: (context) => WorkflowPage(path: path)),
  );
}

/// A saved workflow: its steps, inputs to run it on, and the live run.
class WorkflowPage extends ConsumerWidget {
  const WorkflowPage({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<WorkflowDto> workflow =
        ref.watch(loadedWorkflowProvider(path));
    return Scaffold(
      appBar: AppBar(
        title: Text(workflow.value?.name ?? 'Workflow'),
        backgroundColor: getSEGULBackgroundColor(context),
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: SeguiContentWidth.form,
            ),
            child: workflow.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(SeguiSpacing.xl),
                  child: Text('Could not open workflow: $error'),
                ),
              ),
              data: (data) => WorkflowRunForm(path: path, workflow: data),
            ),
          ),
        ),
      ),
    );
  }
}

/// Steps, inputs, output, and the run of one workflow.
class WorkflowRunForm extends ConsumerStatefulWidget {
  const WorkflowRunForm({
    super.key,
    required this.path,
    required this.workflow,
  });

  final String path;
  final WorkflowDto workflow;

  @override
  ConsumerState<WorkflowRunForm> createState() => _WorkflowRunFormState();
}

class _WorkflowRunFormState extends ConsumerState<WorkflowRunForm> {
  late final TextEditingController _outputName =
      TextEditingController(text: widget.workflow.name);
  WorkflowInputPlan _plan = const WorkflowInputPlan();
  Directory? _outputDir;
  Set<int> _pauseAfter = {};

  @override
  void dispose() {
    _outputName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isMobile = runningPlatform == PlatformType.isMobile;
    final WorkflowRunState run = ref.watch(workflowRunProvider);
    final bool isThisRun = run.workflowPath == widget.path;
    final bool isBusy = run.isActive;
    final String? inputError = _plan.validate(widget.workflow);
    final bool hasOutput = isMobile || _outputDir != null;
    final bool canRun = !isBusy && inputError == null && hasOutput;
    return ListView(
      padding: EdgeInsets.all(
        isPhoneScreen(context)
            ? SeguiPageMargin.compact
            : SeguiPageMargin.regular,
      ),
      children: [
        WorkflowSummaryHeader(
          workflow: widget.workflow,
          onEdit: isBusy ? null : _edit,
        ),
        const CardTitle(step: 1, title: 'Steps'),
        WorkflowDiagram(
          workflow: widget.workflow,
          pauseAfter: _pauseAfter,
          onPauseChanged: isBusy ? null : _setPause,
        ),
        const CardTitle(step: 2, title: 'Inputs'),
        WorkflowInputsCard(
          workflowPath: widget.path,
          workflow: widget.workflow,
          plan: _plan,
          enabled: !isBusy,
          onChanged: (plan) => setState(() => _plan = plan),
        ),
        const CardTitle(step: 3, title: 'Output'),
        FormCard(
          children: [
            if (isMobile)
              SharedTextField(
                label: 'Directory name',
                hint: 'Enter output directory name',
                helper: 'Where to save the results',
                controller: _outputName,
              )
            else
              FieldWithHelper(
                helper: _plan.mode == WorkflowInputMode.batch
                    ? 'Each sample gets its own folder here'
                    : 'Where to save the results',
                child: RunFolderField(
                  title: 'Select output directory',
                  hint: 'Choose where to save the results.',
                  label: 'Output directory',
                  directory: _outputDir,
                  isOutput: true,
                  onPick: _pickOutput,
                  onClear: () => setState(() => _outputDir = null),
                ),
              ),
          ],
        ),
        const SizedBox(height: SeguiSpacing.lg),
        Row(
          children: [
            Expanded(
              child: Text(
                isBusy && !isThisRun
                    ? 'Another workflow is running'
                    : inputError ??
                        (hasOutput ? '' : 'Choose an output folder'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            FilledButton.icon(
              onPressed: canRun ? _run : null,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(
                _plan.mode == WorkflowInputMode.batch
                    ? 'Run ${_plan.selectedSamples.length} samples'
                    : 'Run',
              ),
            ),
          ],
        ),
        if (isThisRun) ...[
          const CardTitle(title: 'Run'),
          const WorkflowRunView(),
        ],
      ],
    );
  }

  void _setPause(int index, bool pause) {
    setState(() {
      _pauseAfter =
          pause ? {..._pauseAfter, index} : ({..._pauseAfter}..remove(index));
    });
  }

  Future<void> _pickOutput() async {
    final Directory? dir = await pickDirectory();
    if (dir != null && mounted) {
      setState(() => _outputDir = dir);
    }
  }

  Future<void> _run() async {
    final String outputDir = runningPlatform == PlatformType.isMobile
        ? (await rerunOutputDir(_outputName.text)).path
        : _outputDir!.path;
    if (!mounted) {
      return;
    }
    await ref.read(workflowRunProvider.notifier).start(
          workflowPath: widget.path,
          workflow: widget.workflow,
          targets: _plan.targets(widget.workflow, outputDir),
          outputDir: outputDir,
          isBatch: _plan.mode == WorkflowInputMode.batch,
          pauseAfter: _pauseAfter,
        );
  }

  Future<void> _edit() async {
    final NavigatorState navigator = Navigator.of(context);
    final String? saved = await navigator.push<String>(
      MaterialPageRoute(
        builder: (context) => WorkflowEditorPage(
          path: widget.path,
          workflow: widget.workflow,
        ),
      ),
    );
    if (saved != null && mounted) {
      navigator.pushReplacement(
        MaterialPageRoute(builder: (context) => WorkflowPage(path: saved)),
      );
    }
  }
}

/// Workflow name, step count, where it came from, and Edit.
class WorkflowSummaryHeader extends StatelessWidget {
  const WorkflowSummaryHeader({
    super.key,
    required this.workflow,
    required this.onEdit,
  });

  final WorkflowDto workflow;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final int steps = workflow.steps.length;
    final String created = workflow.createdUtc.length >= 10
        ? ' · ${workflow.createdUtc.substring(0, 10)}'
        : '';
    return Row(
      children: [
        Icon(Icons.account_tree_outlined, color: getIconColor(context)),
        const SizedBox(width: SeguiSpacing.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(workflow.name, style: textTheme.titleMedium),
              Text(
                '$steps ${steps == 1 ? 'step' : 'steps'}$created',
                style: textTheme.bodySmall,
              ),
            ],
          ),
        ),
        OutlinedButton.icon(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Edit'),
        ),
      ],
    );
  }
}
