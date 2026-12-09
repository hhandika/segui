import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:segui/src/rust/api/report.dart';

/// Helpers for reading a loaded `segul-workflow.json`.
extension WorkflowRecipeView on WorkflowDto {
  /// Steps that read files from outside the workflow, as primary or
  /// auxiliary inputs. These are the inputs a run can swap.
  List<WorkflowStepDto> get inputSteps => [
        for (final WorkflowStepDto step in steps)
          if (step.readsFiles || step.auxiliary.isNotEmpty) step,
      ];

  /// First step that reads primary files from outside the workflow. Batch
  /// samples replace its files.
  WorkflowStepDto? get firstFileStep {
    for (final WorkflowStepDto step in steps) {
      if (step.readsFiles) {
        return step;
      }
    }
    return null;
  }

  /// Ids of steps that read their inputs from [stepId].
  List<String> dependents(String stepId) => [
        for (final WorkflowStepDto step in steps)
          if (step.fromStep == stepId) step.id,
      ];

  WorkflowStepDto? stepById(String id) {
    for (final WorkflowStepDto step in steps) {
      if (step.id == id) {
        return step;
      }
    }
    return null;
  }
}

/// Helpers for one workflow step.
extension WorkflowStepView on WorkflowStepDto {
  /// Whether the step reads primary files from outside the workflow.
  bool get readsFiles => fromStep == null;

  /// Parameters decoded from JSON, or empty when they cannot be read.
  Map<String, dynamic> get parameters {
    try {
      final Object? decoded = jsonDecode(parametersJson);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }
}

/// Where a workflow run takes its inputs from.
enum WorkflowInputMode {
  /// The files the workflow recorded.
  recorded,

  /// New files for one run.
  newFiles,

  /// One run per sample found in a folder.
  batch,
}

/// How samples are laid out in a batch folder.
enum SampleLayout {
  folder('folder', 'Each folder'),
  file('file', 'Each file');

  const SampleLayout(this.wireName, this.label);

  /// Name the SEGUL core expects.
  final String wireName;
  final String label;
}

/// The inputs chosen for a workflow run.
@immutable
class WorkflowInputPlan {
  const WorkflowInputPlan({
    this.mode = WorkflowInputMode.recorded,
    this.files = const {},
    this.auxiliary = const {},
    this.samples = const [],
    this.excludedSamples = const {},
    this.batchDir,
    this.layout = SampleLayout.folder,
  });

  final WorkflowInputMode mode;

  /// New primary files per step id.
  final Map<String, List<String>> files;

  /// New auxiliary files per step id, then role.
  final Map<String, Map<String, String>> auxiliary;

  /// Samples found in [batchDir].
  final List<WorkflowSampleDto> samples;

  /// Names of samples left out of the batch.
  final Set<String> excludedSamples;
  final String? batchDir;
  final SampleLayout layout;

  List<WorkflowSampleDto> get selectedSamples => [
        for (final WorkflowSampleDto sample in samples)
          if (!excludedSamples.contains(sample.name)) sample,
      ];

  WorkflowInputPlan copyWith({
    WorkflowInputMode? mode,
    Map<String, List<String>>? files,
    Map<String, Map<String, String>>? auxiliary,
    List<WorkflowSampleDto>? samples,
    Set<String>? excludedSamples,
    String? batchDir,
    SampleLayout? layout,
  }) {
    return WorkflowInputPlan(
      mode: mode ?? this.mode,
      files: files ?? this.files,
      auxiliary: auxiliary ?? this.auxiliary,
      samples: samples ?? this.samples,
      excludedSamples: excludedSamples ?? this.excludedSamples,
      batchDir: batchDir ?? this.batchDir,
      layout: layout ?? this.layout,
    );
  }

  /// Returns why the run cannot start, or null when it can.
  String? validate(WorkflowDto workflow) {
    switch (mode) {
      case WorkflowInputMode.recorded:
        return null;
      case WorkflowInputMode.newFiles:
        final bool hasAny = files.values.any((f) => f.isNotEmpty) ||
            auxiliary.values.any((a) => a.isNotEmpty);
        return hasAny ? null : 'Choose new input files';
      case WorkflowInputMode.batch:
        if (workflow.firstFileStep == null) {
          return 'This workflow has no input files to swap';
        }
        return selectedSamples.isEmpty ? 'Choose samples' : null;
    }
  }

  /// The runs this plan makes: one, or one per selected sample in a batch.
  /// Each run writes into its own folder under [outputDir].
  List<WorkflowRunTarget> targets(WorkflowDto workflow, String outputDir) {
    final List<WorkflowInputDto> shared = _inputs(
      includeFiles: mode == WorkflowInputMode.newFiles,
    );
    if (mode != WorkflowInputMode.batch) {
      return [
        WorkflowRunTarget(name: null, outputDir: outputDir, inputs: shared),
      ];
    }
    return [
      for (final WorkflowSampleDto sample in selectedSamples)
        WorkflowRunTarget(
          name: sample.name,
          outputDir: p.join(outputDir, sample.name),
          inputs: [
            WorkflowInputDto(
              stepId: sample.stepId,
              files: sample.files,
              auxRoles: auxiliary[sample.stepId]?.keys.toList() ?? const [],
              auxPaths: auxiliary[sample.stepId]?.values.toList() ?? const [],
            ),
            for (final WorkflowInputDto input in shared)
              if (input.stepId != sample.stepId) input,
          ],
        ),
    ];
  }

  List<WorkflowInputDto> _inputs({required bool includeFiles}) {
    final Set<String> stepIds = {
      if (includeFiles) ...files.keys,
      ...auxiliary.keys,
    };
    return [
      for (final String id in stepIds)
        WorkflowInputDto(
          stepId: id,
          files: includeFiles ? files[id] ?? const [] : const [],
          auxRoles: auxiliary[id]?.keys.toList() ?? const [],
          auxPaths: auxiliary[id]?.values.toList() ?? const [],
        ),
    ];
  }
}

/// One run of a workflow: its sample name in a batch, folder, and inputs.
@immutable
class WorkflowRunTarget {
  const WorkflowRunTarget({
    required this.name,
    required this.outputDir,
    required this.inputs,
  });

  /// Sample name, or null for a single run.
  final String? name;
  final String outputDir;
  final List<WorkflowInputDto> inputs;
}
