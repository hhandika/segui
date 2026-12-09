import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/providers/replay.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/tasks/replay.dart';

/// Most reports kept by [recentReportsProvider].
const int maxRecentReports = 15;

/// Report and workflow files run or opened before, newest first. Kept
/// across launches so past runs are quick to rerun.
final recentReportsProvider =
    NotifierProvider<RecentReports, List<String>>(RecentReports.new);

class RecentReports extends Notifier<List<String>> {
  static const String _key = 'recentReports';

  @override
  List<String> build() {
    try {
      return ref.watch(settingProvider).getStringList(_key) ?? const [];
    } catch (_) {
      // No saved preferences, as in widget tests.
      return const [];
    }
  }

  /// Moves [path] to the front, dropping the oldest past the limit.
  void record(String path) {
    final String normalized = p.normalize(p.absolute(path));
    _save([
      normalized,
      for (final String recent in state)
        if (recent != normalized) recent,
    ].take(maxRecentReports).toList());
  }

  void remove(String path) {
    final String normalized = p.normalize(p.absolute(path));
    _save([
      for (final String recent in state)
        if (recent != normalized) recent,
    ]);
  }

  void clear() => _save(const []);

  void _save(List<String> reports) {
    state = reports;
    try {
      ref.read(settingProvider).setStringList(_key, reports);
    } catch (_) {
      // No saved preferences, as in widget tests.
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
