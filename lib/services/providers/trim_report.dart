import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/viewers/trim_report.dart';
import 'package:segui/src/rust/api/trim_report.dart';

/// Loader for trimming reports, replaced in tests to avoid the Rust bridge.
final trimReportLoaderProvider =
    Provider<TrimReportLoader>((ref) => loadTrimReport);

/// The trimming report at a path.
final trimReportProvider =
    FutureProvider.autoDispose.family<TrimReportData, String>((ref, path) {
  return ref.watch(trimReportLoaderProvider)(path);
});
