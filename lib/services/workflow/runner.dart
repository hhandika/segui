import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/workflow/workflow.dart';
import 'package:segui/src/rust/api/report.dart';

/// Runs one workflow step and returns the path of its new report.
typedef WorkflowStepRunner = Future<String> Function({
  required String workflowPath,
  required int index,
  required String outputDir,
  required List<WorkflowInputDto> inputs,
});

/// Writes the batch comparison table and returns its path.
typedef BatchSummaryWriter = Future<String> Function({
  required String workflowPath,
  required String outputDir,
  required List<String> sampleNames,
  required List<String> errors,
});

/// Runs workflow steps through the SEGUL core. Tests override it.
final workflowStepRunnerProvider = Provider<WorkflowStepRunner>(
  (ref) => ({
    required String workflowPath,
    required int index,
    required String outputDir,
    required List<WorkflowInputDto> inputs,
  }) =>
      RunReportServices.runWorkflowStep(
        workflowPath: workflowPath,
        index: BigInt.from(index),
        outputDir: outputDir,
        inputs: inputs,
      ),
);

/// Writes batch summaries through the SEGUL core. Tests override it.
final batchSummaryWriterProvider = Provider<BatchSummaryWriter>(
  (ref) => ({
    required String workflowPath,
    required String outputDir,
    required List<String> sampleNames,
    required List<String> errors,
  }) =>
      RunReportServices.writeWorkflowBatchSummary(
        workflowPath: workflowPath,
        outputDir: outputDir,
        sampleNames: sampleNames,
        errors: errors,
      ),
);

enum StepStatus { pending, running, done, failed, skipped }

/// State of one step of one sample.
@immutable
class StepRun {
  const StepRun({
    this.status = StepStatus.pending,
    this.reportPath,
    this.error,
    this.startedAt,
    this.elapsed,
  });

  final StepStatus status;

  /// Report the step wrote, once done.
  final String? reportPath;
  final String? error;
  final DateTime? startedAt;
  final Duration? elapsed;
}

/// One run of the workflow: a single run or one sample of a batch.
@immutable
class SampleRun {
  const SampleRun({required this.target, required this.steps});

  final WorkflowRunTarget target;
  final List<StepRun> steps;

  String? get name => target.name;
  String get outputDir => target.outputDir;

  bool get isDone => steps.every((s) => s.status == StepStatus.done);
  bool get hasFailed => steps.any((s) => s.status == StepStatus.failed);

  /// Steps that finished.
  int get doneCount => steps.where((s) => s.status == StepStatus.done).length;

  String? get error {
    for (final StepRun step in steps) {
      if (step.error != null) {
        return step.error;
      }
    }
    return null;
  }

  SampleRun withStep(int index, StepRun step) {
    return SampleRun(
      target: target,
      steps: [
        for (final (i, current) in steps.indexed) i == index ? step : current,
      ],
    );
  }
}

enum WorkflowRunPhase { idle, running, paused, stopped, finished }

/// Progress of a workflow run across its samples and steps.
@immutable
class WorkflowRunState {
  const WorkflowRunState({
    this.phase = WorkflowRunPhase.idle,
    this.workflowPath,
    this.stepLabels = const [],
    this.samples = const [],
    this.pauseAfter = const {},
    this.outputDir,
    this.isBatch = false,
    this.summaryPath,
  });

  final WorkflowRunPhase phase;
  final String? workflowPath;

  /// Tool name of each step, for showing the run.
  final List<String> stepLabels;
  final List<SampleRun> samples;

  /// Step indexes to pause after, so outputs can be reviewed.
  final Set<int> pauseAfter;
  final String? outputDir;
  final bool isBatch;

  /// Batch comparison table, once written.
  final String? summaryPath;

  bool get isActive =>
      phase == WorkflowRunPhase.running || phase == WorkflowRunPhase.paused;

  int get totalSteps => samples.length * stepLabels.length;

  int get doneSteps => samples.fold(0, (sum, s) => sum + s.doneCount);

  int get failedSamples => samples.where((s) => s.hasFailed).length;

  WorkflowRunState copyWith({
    WorkflowRunPhase? phase,
    List<SampleRun>? samples,
    String? summaryPath,
  }) {
    return WorkflowRunState(
      phase: phase ?? this.phase,
      workflowPath: workflowPath,
      stepLabels: stepLabels,
      samples: samples ?? this.samples,
      pauseAfter: pauseAfter,
      outputDir: outputDir,
      isBatch: isBatch,
      summaryPath: summaryPath ?? this.summaryPath,
    );
  }
}

/// The workflow run in progress, if any. One run at a time.
final workflowRunProvider =
    NotifierProvider<WorkflowRunController, WorkflowRunState>(
  WorkflowRunController.new,
);

/// Runs workflow samples one step at a time, pausing after chosen steps and
/// stopping between steps when asked.
class WorkflowRunController extends Notifier<WorkflowRunState> {
  bool _stopRequested = false;
  bool _isDriving = false;

  @override
  WorkflowRunState build() => const WorkflowRunState();

  /// Starts running [targets] through every step of the workflow.
  Future<void> start({
    required String workflowPath,
    required WorkflowDto workflow,
    required List<WorkflowRunTarget> targets,
    required String outputDir,
    bool isBatch = false,
    Set<int> pauseAfter = const {},
  }) async {
    if (state.isActive || targets.isEmpty) {
      return;
    }
    _stopRequested = false;
    state = WorkflowRunState(
      phase: WorkflowRunPhase.running,
      workflowPath: workflowPath,
      stepLabels: [for (final step in workflow.steps) step.kindLabel],
      samples: [
        for (final target in targets)
          SampleRun(
            target: target,
            steps: List.filled(workflow.steps.length, const StepRun()),
          ),
      ],
      pauseAfter: pauseAfter,
      outputDir: outputDir,
      isBatch: isBatch,
    );
    await _drive();
  }

  /// Continues a paused run.
  Future<void> resume() async {
    if (state.phase != WorkflowRunPhase.paused) {
      return;
    }
    _stopRequested = false;
    state = state.copyWith(phase: WorkflowRunPhase.running);
    await _drive();
  }

  /// Stops after the running step finishes, or now when paused.
  Future<void> stop() async {
    _stopRequested = true;
    if (state.phase == WorkflowRunPhase.paused) {
      await _finish(WorkflowRunPhase.stopped);
    }
  }

  /// Runs step [stepIndex] of sample [sampleIndex] again, with the steps
  /// after it.
  Future<void> retry(int sampleIndex, int stepIndex) async {
    if (state.phase == WorkflowRunPhase.running || _isDriving) {
      return;
    }
    final SampleRun sample = state.samples[sampleIndex];
    final List<SampleRun> samples = [...state.samples];
    samples[sampleIndex] = SampleRun(
      target: sample.target,
      steps: [
        for (final (i, step) in sample.steps.indexed)
          i >= stepIndex ? const StepRun() : step,
      ],
    );
    _stopRequested = false;
    state = state.copyWith(phase: WorkflowRunPhase.running, samples: samples);
    await _drive();
  }

  /// Clears a finished or stopped run.
  void reset() {
    if (!state.isActive) {
      state = const WorkflowRunState();
    }
  }

  Future<void> _drive() async {
    if (_isDriving) {
      return;
    }
    _isDriving = true;
    try {
      while (true) {
        final (int, int)? next = _nextPending();
        if (next == null) {
          await _finish(WorkflowRunPhase.finished);
          return;
        }
        if (_stopRequested) {
          await _finish(WorkflowRunPhase.stopped);
          return;
        }
        final (sampleIndex, stepIndex) = next;
        final bool succeeded = await _runStep(sampleIndex, stepIndex);
        final bool isLastStep = stepIndex == state.stepLabels.length - 1;
        if (succeeded && !isLastStep && state.pauseAfter.contains(stepIndex)) {
          state = state.copyWith(phase: WorkflowRunPhase.paused);
          return;
        }
      }
    } finally {
      _isDriving = false;
    }
  }

  (int, int)? _nextPending() {
    for (final (sampleIndex, sample) in state.samples.indexed) {
      if (sample.hasFailed) {
        continue;
      }
      for (final (stepIndex, step) in sample.steps.indexed) {
        if (step.status == StepStatus.pending) {
          return (sampleIndex, stepIndex);
        }
      }
    }
    return null;
  }

  Future<bool> _runStep(int sampleIndex, int stepIndex) async {
    final SampleRun sample = state.samples[sampleIndex];
    final DateTime startedAt = DateTime.now();
    _setStep(
      sampleIndex,
      stepIndex,
      StepRun(status: StepStatus.running, startedAt: startedAt),
    );
    try {
      final Directory outputDir = Directory(sample.outputDir);
      if (!outputDir.existsSync()) {
        await outputDir.create(recursive: true);
      }
      final String report = await ref.read(workflowStepRunnerProvider)(
        workflowPath: state.workflowPath!,
        index: stepIndex,
        outputDir: sample.outputDir,
        inputs: sample.target.inputs,
      );
      _setStep(
        sampleIndex,
        stepIndex,
        StepRun(
          status: StepStatus.done,
          reportPath: report,
          startedAt: startedAt,
          elapsed: DateTime.now().difference(startedAt),
        ),
      );
      return true;
    } catch (e) {
      _setStep(
        sampleIndex,
        stepIndex,
        StepRun(
          status: StepStatus.failed,
          error: _message(e),
          startedAt: startedAt,
          elapsed: DateTime.now().difference(startedAt),
        ),
      );
      _skipRest(sampleIndex, stepIndex);
      return false;
    }
  }

  void _setStep(int sampleIndex, int stepIndex, StepRun step) {
    final List<SampleRun> samples = [...state.samples];
    samples[sampleIndex] = samples[sampleIndex].withStep(stepIndex, step);
    state = state.copyWith(samples: samples);
  }

  void _skipRest(int sampleIndex, int failedIndex) {
    final SampleRun sample = state.samples[sampleIndex];
    final List<SampleRun> samples = [...state.samples];
    samples[sampleIndex] = SampleRun(
      target: sample.target,
      steps: [
        for (final (i, step) in sample.steps.indexed)
          i > failedIndex ? const StepRun(status: StepStatus.skipped) : step,
      ],
    );
    state = state.copyWith(samples: samples);
  }

  Future<void> _finish(WorkflowRunPhase phase) async {
    String? summary;
    if (state.isBatch && state.outputDir != null) {
      try {
        summary = await ref.read(batchSummaryWriterProvider)(
          workflowPath: state.workflowPath!,
          outputDir: state.outputDir!,
          sampleNames: [for (final s in state.samples) s.name ?? ''],
          errors: [for (final s in state.samples) s.error ?? ''],
        );
      } catch (_) {
        // The runs themselves are kept; only the comparison is missing.
      }
    } else {
      _recordLastReport();
    }
    state = state.copyWith(phase: phase, summaryPath: summary);
  }

  void _recordLastReport() {
    final String? report = state.samples.firstOrNull?.steps
        .lastWhere(
          (s) => s.reportPath != null,
          orElse: () => const StepRun(),
        )
        .reportPath;
    if (report != null) {
      ref.read(recentReportsProvider.notifier).record(report);
    }
  }

  String _message(Object error) {
    if (error is AnyhowException) {
      // The core's message comes first; drop the backtrace below it.
      return error.message.split('\n\nStack backtrace').first.trim();
    }
    return error.toString();
  }
}
