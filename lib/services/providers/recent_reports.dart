import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/providers/history.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/tasks/history.dart';
import 'package:segui/services/tasks/rerun.dart';
import 'package:segui/services/viewers/run_report.dart';

/// Most reports kept by [openedReportsProvider].
const int maxOpenedReports = 15;

/// Most workflows kept by [savedWorkflowPathsProvider].
const int maxSavedWorkflows = 50;

/// Most runs listed on the Run page.
const int maxRecentRuns = 10;

/// Latest runs whose report can still be opened, newest first.
final recentRunsProvider = Provider.autoDispose<List<PastRun>>((ref) {
  final List<PastRun> runs = ref.watch(pastRunsProvider).value ?? const [];
  return runs.where((run) => run.canOpen).take(maxRecentRuns).toList();
});

/// Opened reports that are not in the run history, such as those from
/// another computer, newest first.
final otherReportsProvider = Provider.autoDispose<List<String>>((ref) {
  final List<PastRun> runs = ref.watch(pastRunsProvider).value ?? const [];
  final Set<String> known = {
    for (final PastRun run in runs) p.normalize(run.reportPath),
  };
  return [
    for (final String path in ref.watch(openedReportsProvider))
      if (!known.contains(path)) path,
  ];
});

/// Report files opened before, newest first. Kept across launches.
final openedReportsProvider =
    NotifierProvider<OpenedReports, List<String>>(OpenedReports.new);

/// Workflow files saved, opened, or run before, newest first. Kept across
/// launches.
final savedWorkflowPathsProvider =
    NotifierProvider<SavedWorkflowPaths, List<String>>(SavedWorkflowPaths.new);

/// File paths saved in the preferences, newest first.
abstract class RecentPaths extends Notifier<List<String>> {
  String get prefsKey;

  /// Most paths kept.
  int get limit;

  @override
  List<String> build() => readSaved() ?? const [];

  /// Paths saved before, or null when there are none yet.
  List<String>? readSaved() {
    try {
      return ref.watch(settingProvider).getStringList(prefsKey);
    } catch (_) {
      // No saved preferences, as in widget tests.
      return null;
    }
  }

  /// Moves [path] to the front, dropping the oldest past the limit.
  void record(String path) {
    final String normalized = p.normalize(p.absolute(path));
    save([
      normalized,
      for (final String recent in state)
        if (recent != normalized) recent,
    ].take(limit).toList());
  }

  void remove(String path) {
    final String normalized = p.normalize(p.absolute(path));
    save([
      for (final String recent in state)
        if (recent != normalized) recent,
    ]);
  }

  void clear() => save(const []);

  void save(List<String> paths) {
    state = paths;
    persist(paths);
  }

  void persist(List<String> paths) {
    try {
      ref.read(settingProvider).setStringList(prefsKey, paths);
    } catch (_) {
      // No saved preferences, as in widget tests.
    }
  }
}

class OpenedReports extends RecentPaths {
  static const String key = 'recentReports';

  @override
  String get prefsKey => key;

  @override
  int get limit => maxOpenedReports;

  @override
  List<String> build() {
    // Earlier versions kept workflows in this list too.
    final List<String> workflows = ref.read(savedWorkflowPathsProvider);
    return [
      for (final String path in super.build())
        if (!workflows.contains(path)) path,
    ];
  }

  /// Remembers a report or workflow file. Workflows go to their own list.
  /// Reports are left out while the run history is off.
  @override
  void record(String path) {
    if (isWorkflowFile(File(path))) {
      ref.read(savedWorkflowPathsProvider.notifier).record(path);
    } else if (_isHistoryOn) {
      super.record(path);
    }
  }

  bool get _isHistoryOn {
    try {
      return ref.read(runHistoryProvider);
    } catch (_) {
      // No saved preferences, as in widget tests.
      return true;
    }
  }
}

class SavedWorkflowPaths extends RecentPaths {
  @override
  String get prefsKey => 'savedWorkflows';

  @override
  int get limit => maxSavedWorkflows;

  @override
  List<String> build() => readSaved() ?? _moveFromReports();

  /// Takes over the workflows that earlier versions kept with the reports.
  List<String> _moveFromReports() {
    try {
      final List<String> mixed =
          ref.read(settingProvider).getStringList(OpenedReports.key) ??
              const [];
      final List<String> workflows = [
        for (final String path in mixed)
          if (!isRunReportFile(File(path)) && isWorkflowFile(File(path))) path,
      ];
      persist(workflows);
      return workflows;
    } catch (_) {
      // No saved preferences, as in widget tests.
      return const [];
    }
  }
}

/// Report or workflow picked on the Run page, shared by its form and its
/// recent list. Cleared when the page closes.
final runReportProvider =
    NotifierProvider.autoDispose<RunReport, String?>(RunReport.new);

class RunReport extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String path) => state = path;

  void clear() => state = null;
}

/// What the report or workflow at a path holds.
final reportFileInfoProvider =
    FutureProvider.autoDispose.family<ReportFileInfo, String>(
  (ref, path) async => describeReportFile(
    File(path),
    toolTitle: (kind) => toolForTaskKind(kind)?.title,
  ),
);
