import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/src/rust/api/report.dart';

/// A run report with whether each parent report is on disk.
class RunDetails {
  const RunDetails({required this.summary, required this.parentFiles});

  final RunReportSummary summary;

  /// Resolved path of each parent report, or null when it is missing.
  final List<String?> parentFiles;
}

/// Reads the run report at a path through the Rust bridge.
final runDetailsProvider =
    FutureProvider.autoDispose.family<RunDetails, String>((ref, path) async {
  final RunReportSummary summary =
      await RunReportServices.inspect(reportPath: path);
  final List<String?> parents = [];
  for (final ParentReportDto parent in summary.parentReports) {
    final String resolved = p.isAbsolute(parent.path) || summary.baseDir.isEmpty
        ? parent.path
        : p.normalize(p.join(summary.baseDir, parent.path));
    parents.add(await File(resolved).exists() ? resolved : null);
  }
  return RunDetails(summary: summary, parentFiles: parents);
});

/// The last check of a report's files.
class RunVerification {
  const RunVerification({
    this.result,
    this.error,
    this.isRunning = false,
    this.checkedAt,
  });

  final VerifyReportDto? result;
  final String? error;
  final bool isRunning;
  final DateTime? checkedAt;
}

/// Checks a report's files against their recorded sizes and checksums.
/// Results stay while the app runs, so switching tabs keeps them.
class RunVerificationNotifier extends Notifier<RunVerification> {
  RunVerificationNotifier(this.reportPath);

  final String reportPath;

  @override
  RunVerification build() => const RunVerification();

  Future<void> verify() async {
    if (state.isRunning) return;
    state = RunVerification(
      result: state.result,
      checkedAt: state.checkedAt,
      isRunning: true,
    );
    try {
      final VerifyReportDto result = await RunReportServices.verify(
        reportPath: reportPath,
        scope: 'all',
      );
      state = RunVerification(result: result, checkedAt: DateTime.now());
    } catch (e) {
      state = RunVerification(error: e.toString(), checkedAt: DateTime.now());
    }
  }
}

final runVerificationProvider =
    NotifierProvider.family<RunVerificationNotifier, RunVerification, String>(
  RunVerificationNotifier.new,
);
