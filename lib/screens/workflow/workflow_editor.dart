import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/workflow/editor.dart';
import 'package:segui/src/rust/api/report.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Edits a workflow's name, step folders, and parameters, then saves a
/// copy. Pops with the saved path.
class WorkflowEditorPage extends ConsumerStatefulWidget {
  const WorkflowEditorPage({
    super.key,
    required this.path,
    required this.workflow,
  });

  final String path;
  final WorkflowDto workflow;

  @override
  ConsumerState<WorkflowEditorPage> createState() => _WorkflowEditorPageState();
}

class _WorkflowEditorPageState extends ConsumerState<WorkflowEditorPage> {
  late WorkflowDraft _draft = WorkflowDraft.fromWorkflow(widget.workflow);
  bool _isSaving = false;

  @override
  Widget build(BuildContext context) {
    final String? error = _draft.validate();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit workflow'),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: SeguiSpacing.md),
            child: FilledButton(
              onPressed: error == null && !_isSaving ? _save : null,
              child: Text(_isSaving ? 'Saving...' : 'Save copy'),
            ),
          ),
        ],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: SeguiContentWidth.form,
            ),
            child: ListView(
              padding: EdgeInsets.all(
                isPhoneScreen(context)
                    ? SeguiPageMargin.compact
                    : SeguiPageMargin.regular,
              ),
              children: [
                FormCard(
                  children: [
                    TextFormField(
                      initialValue: _draft.name,
                      decoration: InputDecoration(
                        labelText: 'Name',
                        helperText: 'Saved as a new file',
                        errorText: error,
                      ),
                      onChanged: (name) =>
                          setState(() => _draft = _draft.rename(name)),
                    ),
                  ],
                ),
                for (final (int index, StepDraft step)
                    in _draft.steps.indexed) ...[
                  CardTitle(step: index + 1, title: step.kindLabel),
                  StepEditorCard(
                    key: ValueKey(step.id),
                    step: step,
                    removeBlockedBy: _draft.whyNotRemovable(step.id),
                    onChanged: (updated) =>
                        setState(() => _draft = _draft.updateStep(updated)),
                    onRemove: () =>
                        setState(() => _draft = _draft.removeStep(step.id)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _isSaving = true);
    try {
      final String output = editedWorkflowPath(
        widget.path,
        _draft.name,
        exists: (path) => File(path).existsSync(),
      );
      final String saved = await RunReportServices.saveWorkflow(
        workflowPath: widget.path,
        outputPath: output,
        edit: _draft.toEdit(),
      );
      ref.read(savedWorkflowPathsProvider.notifier).record(saved);
      navigator.pop(saved);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
            content: Text('Could not save: ${e.toString().split('\n').first}')),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }
}

/// Output folder and simple parameters of one step, and Remove.
class StepEditorCard extends StatelessWidget {
  const StepEditorCard({
    super.key,
    required this.step,
    required this.removeBlockedBy,
    required this.onChanged,
    required this.onRemove,
  });

  final StepDraft step;

  /// Why the step cannot be removed, or null when it can.
  final String? removeBlockedBy;
  final ValueChanged<StepDraft> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final List<EditableParameter> params = editableParameters(step.parameters);
    final bool hasOther = params.length < step.parameters.length;
    return FormCard(
      children: [
        TextFormField(
          initialValue: step.outputSubdir,
          decoration: const InputDecoration(
            labelText: 'Output folder',
            helperText: 'Folder name inside the run output',
          ),
          onChanged: (value) => onChanged(step.copyWith(outputSubdir: value)),
        ),
        for (final EditableParameter param in params)
          if (param.isFlag)
            SwitchForm(
              label: param.label,
              value: param.value as bool,
              onPressed: (value) => _set(param.key, value),
            )
          else
            ParameterTextField(
              param: param,
              onChanged: (value) => _set(param.key, value),
            ),
        if (hasOther)
          const FieldHelperText(
            text: 'Other settings stay as recorded. Edit them in the tool.',
          ),
        Align(
          alignment: Alignment.centerRight,
          child: Tooltip(
            message: removeBlockedBy ?? 'Remove this step',
            child: TextButton.icon(
              onPressed: removeBlockedBy == null ? onRemove : null,
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Remove step'),
            ),
          ),
        ),
      ],
    );
  }

  void _set(String key, Object? value) {
    onChanged(step.copyWith(parameters: {...step.parameters, key: value}));
  }
}

/// Text or number parameter. Keeps the old value while the text does not
/// fit its type, and says so.
class ParameterTextField extends StatefulWidget {
  const ParameterTextField({
    super.key,
    required this.param,
    required this.onChanged,
  });

  final EditableParameter param;
  final ValueChanged<Object?> onChanged;

  @override
  State<ParameterTextField> createState() => _ParameterTextFieldState();
}

class _ParameterTextFieldState extends State<ParameterTextField> {
  String? _error;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      initialValue: '${widget.param.value}',
      keyboardType: widget.param.isNumber
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: widget.param.label,
        errorText: _error,
      ),
      onChanged: (text) {
        final Object? value = parseParameter(widget.param.value, text);
        setState(() => _error = value == null ? 'Enter a number' : null);
        if (value != null) {
          widget.onChanged(value);
        }
      },
    );
  }
}
