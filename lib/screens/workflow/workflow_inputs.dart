import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/services/io/directory.dart';
import 'package:segui/services/workflow/files.dart';
import 'package:segui/services/workflow/workflow.dart';
import 'package:segui/src/rust/api/report.dart';
import 'package:segui/styles/design_tokens.dart';

/// Where a workflow run takes its inputs: recorded files, new files, or
/// one run per sample in a folder.
class WorkflowInputsCard extends StatefulWidget {
  const WorkflowInputsCard({
    super.key,
    required this.workflowPath,
    required this.workflow,
    required this.plan,
    required this.onChanged,
    this.enabled = true,
  });

  final String workflowPath;
  final WorkflowDto workflow;
  final WorkflowInputPlan plan;
  final ValueChanged<WorkflowInputPlan> onChanged;
  final bool enabled;

  @override
  State<WorkflowInputsCard> createState() => _WorkflowInputsCardState();
}

class _WorkflowInputsCardState extends State<WorkflowInputsCard> {
  bool _isFinding = false;

  @override
  Widget build(BuildContext context) {
    final WorkflowInputPlan plan = widget.plan;
    final List<WorkflowStepDto> fileSteps = [
      for (final step in widget.workflow.inputSteps)
        if (step.readsFiles) step,
    ];
    final bool canBatch = widget.workflow.firstFileStep != null;
    return FormCard(
      children: [
        FieldWithHelper(
          helper: switch (plan.mode) {
            WorkflowInputMode.recorded => 'Rerun on the recorded files',
            WorkflowInputMode.newFiles => 'Swap in new files for one run',
            WorkflowInputMode.batch => 'Run once per sample',
          },
          child: SegmentedButton<WorkflowInputMode>(
            segments: [
              const ButtonSegment(
                value: WorkflowInputMode.recorded,
                icon: Icon(Icons.history_rounded),
                label: Text('Recorded'),
              ),
              const ButtonSegment(
                value: WorkflowInputMode.newFiles,
                icon: Icon(Icons.upload_file_outlined),
                label: Text('New files'),
              ),
              ButtonSegment(
                value: WorkflowInputMode.batch,
                enabled: canBatch,
                icon: const Icon(Icons.dynamic_feed_outlined),
                label: const Text('Batch'),
              ),
            ],
            selected: {plan.mode},
            onSelectionChanged: widget.enabled
                ? (modes) => widget.onChanged(plan.copyWith(mode: modes.first))
                : null,
          ),
        ),
        if (plan.mode == WorkflowInputMode.newFiles)
          for (final WorkflowStepDto step in fileSteps)
            FieldWithHelper(
              helper: 'Recorded: ${describeFiles(step.files)}',
              child: StepFilesField(
                title: '${step.kindLabel} input',
                files: plan.files[step.id] ?? const [],
                enabled: widget.enabled,
                onPickFiles: () => _pickFiles(step),
                onPickFolder: () => _pickFolder(step),
                onClear: () => _setFiles(step.id, const []),
              ),
            ),
        if (plan.mode == WorkflowInputMode.batch) ...[
          FieldWithHelper(
            helper: 'Folder with one sample per ${plan.layout.wireName}',
            child: BatchFolderField(
              dir: plan.batchDir,
              isLoading: _isFinding,
              enabled: widget.enabled,
              onPick: _pickBatchFolder,
            ),
          ),
          SegmentedButton<SampleLayout>(
            segments: [
              for (final SampleLayout layout in SampleLayout.values)
                ButtonSegment(value: layout, label: Text(layout.label)),
            ],
            selected: {plan.layout},
            onSelectionChanged: widget.enabled
                ? (layouts) => _findSamples(plan.batchDir, layouts.first)
                : null,
          ),
          if (plan.samples.isNotEmpty)
            SampleChecklist(
              samples: plan.samples,
              excluded: plan.excludedSamples,
              enabled: widget.enabled,
              onChanged: (excluded) =>
                  widget.onChanged(plan.copyWith(excludedSamples: excluded)),
            ),
        ],
        if (plan.mode != WorkflowInputMode.recorded)
          for (final WorkflowStepDto step in widget.workflow.steps)
            for (final WorkflowAuxDto aux in step.auxiliary)
              FieldWithHelper(
                helper: 'Optional. Recorded: ${describeFiles([aux.path])}',
                child: StepFilesField(
                  title: '${step.kindLabel} ${aux.role}',
                  files: [
                    if (plan.auxiliary[step.id]?[aux.role]
                        case final String path)
                      path,
                  ],
                  enabled: widget.enabled,
                  onPickFiles: () => _pickAux(step, aux.role),
                  onClear: () => _setAux(step.id, aux.role, null),
                ),
              ),
      ],
    );
  }

  Future<void> _pickFiles(WorkflowStepDto step) async {
    final List<String> files = await pickWorkflowFiles();
    if (files.isNotEmpty && mounted) {
      _setFiles(step.id, files);
    }
  }

  Future<void> _pickFolder(WorkflowStepDto step) async {
    final Directory? dir = await pickDirectory();
    if (dir == null || !mounted) {
      return;
    }
    try {
      final List<String> files = await workflowStepFilesIn(
        workflowPath: widget.workflowPath,
        stepId: step.id,
        dir: dir.path,
      );
      if (mounted) {
        _setFiles(step.id, files);
      }
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _pickAux(WorkflowStepDto step, String role) async {
    final List<String> files = await pickWorkflowFiles(multiple: false);
    if (files.isNotEmpty && mounted) {
      _setAux(step.id, role, files.first);
    }
  }

  Future<void> _pickBatchFolder() async {
    final Directory? dir = await pickDirectory();
    if (dir != null && mounted) {
      await _findSamples(dir.path, widget.plan.layout);
    }
  }

  Future<void> _findSamples(String? dir, SampleLayout layout) async {
    if (dir == null) {
      widget.onChanged(widget.plan.copyWith(layout: layout));
      return;
    }
    setState(() => _isFinding = true);
    try {
      final List<WorkflowSampleDto> samples = await findWorkflowSamples(
        workflowPath: widget.workflowPath,
        dir: dir,
        layout: layout,
      );
      if (mounted) {
        widget.onChanged(widget.plan.copyWith(
          batchDir: dir,
          layout: layout,
          samples: samples,
          excludedSamples: const {},
        ));
      }
    } catch (e) {
      if (mounted) {
        widget.onChanged(widget.plan.copyWith(
          batchDir: dir,
          layout: layout,
          samples: const [],
        ));
      }
      _showError(e);
    } finally {
      if (mounted) {
        setState(() => _isFinding = false);
      }
    }
  }

  void _setFiles(String stepId, List<String> files) {
    widget.onChanged(widget.plan.copyWith(
      files: {...widget.plan.files, stepId: files},
    ));
  }

  void _setAux(String stepId, String role, String? path) {
    final Map<String, String> roles = {
      ...?widget.plan.auxiliary[stepId],
    };
    if (path == null) {
      roles.remove(role);
    } else {
      roles[role] = path;
    }
    widget.onChanged(widget.plan.copyWith(
      auxiliary: {...widget.plan.auxiliary, stepId: roles},
    ));
  }

  void _showError(Object error) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_errorText(error))),
    );
  }

  String _errorText(Object error) {
    final String text = error.toString();
    return text.split('\n').first;
  }
}

/// Picks files, or a folder of them, for a workflow step.
class StepFilesField extends StatelessWidget {
  const StepFilesField({
    super.key,
    required this.title,
    required this.files,
    required this.onPickFiles,
    required this.onClear,
    this.onPickFolder,
    this.enabled = true,
  });

  final String title;
  final List<String> files;
  final VoidCallback onPickFiles;
  final VoidCallback? onPickFolder;
  final VoidCallback onClear;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final List<PickerAction> pickActions = [
      PickerAction(
        label: 'Choose files',
        icon: Icons.file_open_outlined,
        onSelected: enabled ? onPickFiles : () {},
      ),
      if (onPickFolder != null)
        PickerAction(
          label: 'Choose folder',
          icon: Icons.folder_open_outlined,
          onSelected: enabled ? onPickFolder! : () {},
        ),
    ];
    if (files.isEmpty) {
      return PickerDropZone(
        compact: true,
        icon: Icons.upload_file_outlined,
        title: title,
        hint: 'Leave empty to use the recorded files.',
        actions: pickActions,
      );
    }
    return PickerSelectionCard(
      icon: Icons.description,
      title: Text(
        describeFiles(files),
        style: Theme.of(context).textTheme.labelLarge,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: title,
      sheetTitle: title,
      actions: [
        ...pickActions,
        PickerAction(
          label: 'Use recorded files',
          icon: Icons.clear_rounded,
          isDestructive: true,
          onSelected: enabled ? onClear : () {},
        ),
      ],
    );
  }
}

/// Picks the folder that holds batch samples.
class BatchFolderField extends StatelessWidget {
  const BatchFolderField({
    super.key,
    required this.dir,
    required this.isLoading,
    required this.onPick,
    this.enabled = true,
  });

  final String? dir;
  final bool isLoading;
  final VoidCallback onPick;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final PickerAction pick = PickerAction(
      label: 'Choose folder',
      icon: Icons.folder_open_outlined,
      onSelected: enabled ? onPick : () {},
    );
    final String? current = dir;
    if (current == null) {
      return PickerDropZone(
        compact: true,
        icon: Icons.folder_open_outlined,
        title: 'Select sample folder',
        hint: 'Each sample is a subfolder or a file.',
        isLoading: isLoading,
        actions: [pick],
      );
    }
    return PickerSelectionCard(
      icon: Icons.folder,
      title: PathTextWithOverflow(path: current),
      subtitle: 'Sample folder',
      sheetTitle: 'Sample folder',
      actions: [pick],
    );
  }
}

/// Samples found for a batch, each with a check box to leave it out.
class SampleChecklist extends StatelessWidget {
  const SampleChecklist({
    super.key,
    required this.samples,
    required this.excluded,
    required this.onChanged,
    this.enabled = true,
  });

  final List<WorkflowSampleDto> samples;
  final Set<String> excluded;
  final ValueChanged<Set<String>> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final int selected = samples.length - excluded.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '$selected of ${samples.length} samples',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            TextButton(
              onPressed: enabled
                  ? () => onChanged(
                        excluded.isEmpty
                            ? {for (final s in samples) s.name}
                            : const {},
                      )
                  : null,
              child: Text(excluded.isEmpty ? 'Select none' : 'Select all'),
            ),
          ],
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(
            maxHeight: SeguiControlSize.formListMax,
          ),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: samples.length,
            itemBuilder: (context, index) {
              final WorkflowSampleDto sample = samples[index];
              return CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: !excluded.contains(sample.name),
                title: Text(sample.name),
                subtitle: Text(describeFiles(sample.files)),
                onChanged: enabled
                    ? (bool? keep) => onChanged(
                          keep ?? false
                              ? ({...excluded}..remove(sample.name))
                              : {...excluded, sample.name},
                        )
                    : null,
              );
            },
          ),
        ),
      ],
    );
  }
}
