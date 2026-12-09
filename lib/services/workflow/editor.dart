import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/workflow/workflow.dart';
import 'package:segui/src/rust/api/report.dart';

/// Editable copy of one workflow step.
@immutable
class StepDraft {
  const StepDraft({
    required this.id,
    required this.kind,
    required this.kindLabel,
    required this.outputSubdir,
    required this.parameters,
    this.fromStep,
  });

  factory StepDraft.fromStep(WorkflowStepDto step) {
    return StepDraft(
      id: step.id,
      kind: step.kind,
      kindLabel: step.kindLabel,
      outputSubdir: step.outputSubdir,
      parameters: Map.unmodifiable(step.parameters),
      fromStep: step.fromStep,
    );
  }

  final String id;
  final String kind;
  final String kindLabel;
  final String outputSubdir;
  final Map<String, dynamic> parameters;

  /// Step this one reads its inputs from.
  final String? fromStep;

  StepDraft copyWith({
    String? outputSubdir,
    Map<String, dynamic>? parameters,
  }) {
    return StepDraft(
      id: id,
      kind: kind,
      kindLabel: kindLabel,
      outputSubdir: outputSubdir ?? this.outputSubdir,
      parameters: parameters ?? this.parameters,
      fromStep: fromStep,
    );
  }
}

/// Editable copy of a workflow: its name and remaining steps.
@immutable
class WorkflowDraft {
  const WorkflowDraft({required this.name, required this.steps});

  factory WorkflowDraft.fromWorkflow(WorkflowDto workflow) {
    return WorkflowDraft(
      name: workflow.name,
      steps: [for (final step in workflow.steps) StepDraft.fromStep(step)],
    );
  }

  final String name;
  final List<StepDraft> steps;

  WorkflowDraft rename(String name) => WorkflowDraft(name: name, steps: steps);

  WorkflowDraft updateStep(StepDraft step) {
    return WorkflowDraft(
      name: name,
      steps: [for (final s in steps) s.id == step.id ? step : s],
    );
  }

  /// Ids of remaining steps that read from [stepId].
  List<String> dependents(String stepId) => [
        for (final StepDraft step in steps)
          if (step.fromStep == stepId) step.id,
      ];

  /// Why [stepId] cannot be removed, or null when it can.
  String? whyNotRemovable(String stepId) {
    if (steps.length <= 1) {
      return 'A workflow needs at least one step';
    }
    final List<String> users = dependents(stepId);
    if (users.isNotEmpty) {
      final String labels = [
        for (final StepDraft step in steps)
          if (users.contains(step.id)) step.kindLabel,
      ].join(', ');
      return 'Used by $labels';
    }
    return null;
  }

  WorkflowDraft removeStep(String stepId) {
    if (whyNotRemovable(stepId) != null) {
      return this;
    }
    return WorkflowDraft(
      name: name,
      steps: [
        for (final StepDraft step in steps)
          if (step.id != stepId) step,
      ],
    );
  }

  /// Why the draft cannot be saved, or null when it can.
  String? validate() {
    if (name.trim().isEmpty) {
      return 'Enter a name';
    }
    final Set<String> folders = {};
    for (final StepDraft step in steps) {
      final String folder = step.outputSubdir.trim();
      if (folder.isEmpty) {
        return '${step.kindLabel} needs an output folder';
      }
      if (p.basename(folder) != folder || folder == '.' || folder == '..') {
        return '${step.kindLabel}: use a folder name, not a path';
      }
      if (!folders.add(folder)) {
        return 'Output folder "$folder" is used twice';
      }
    }
    return null;
  }

  /// Changes to send to the SEGUL core.
  WorkflowEditDto toEdit() {
    return WorkflowEditDto(
      name: name.trim(),
      steps: [
        for (final StepDraft step in steps)
          WorkflowStepEditDto(
            id: step.id,
            outputSubdir: step.outputSubdir.trim(),
            parametersJson: jsonEncode(step.parameters),
          ),
      ],
    );
  }
}

/// A parameter a form can edit directly: a flag, number, or text.
@immutable
class EditableParameter {
  const EditableParameter({required this.key, required this.value});

  final String key;
  final Object? value;

  /// Readable label from a snake_case key, such as `min_taxa` → `Min taxa`.
  String get label {
    final String words = key.replaceAll('_', ' ');
    return words.isEmpty ? key : words[0].toUpperCase() + words.substring(1);
  }

  bool get isFlag => value is bool;
  bool get isNumber => value is num;

  /// Value for display, with flags as Yes or No.
  String get displayValue => switch (value) {
        true => 'Yes',
        false => 'No',
        _ => '$value',
      };
}

/// Top-level parameters with simple values, in recorded order. Nested
/// values such as filter criteria are edited in the tool form instead.
List<EditableParameter> editableParameters(Map<String, dynamic> parameters) {
  return [
    for (final MapEntry<String, dynamic> entry in parameters.entries)
      if (entry.value is bool || entry.value is num || entry.value is String)
        EditableParameter(key: entry.key, value: entry.value),
  ];
}

/// Parses [text] as a replacement for [original], keeping its type. Returns
/// null when the text does not fit, such as letters for a number.
Object? parseParameter(Object? original, String text) {
  final String trimmed = text.trim();
  if (original is int) {
    return int.tryParse(trimmed);
  }
  if (original is num) {
    return num.tryParse(trimmed);
  }
  return text;
}

/// Path for a saved copy of a workflow next to [path], named after [name].
/// Never the original file or one that [exists] reports.
String editedWorkflowPath(
  String path,
  String name, {
  required bool Function(String path) exists,
}) {
  final String safe = name
      .trim()
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final String base = safe.isEmpty ? 'segul-workflow' : safe;
  final String dir = p.dirname(path);
  String candidate = p.join(dir, '$base.json');
  int copy = 2;
  while (p.equals(candidate, path) || exists(candidate)) {
    candidate = p.join(dir, '$base-$copy.json');
    copy++;
  }
  return candidate;
}
