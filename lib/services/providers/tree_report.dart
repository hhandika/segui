import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/viewers/tree_report.dart';
import 'package:segui/src/rust/api/tree_report.dart';

/// Loader for tree reports, replaced in tests to avoid the Rust bridge.
final treeReportLoaderProvider =
    Provider<TreeReportLoader>((ref) => loadTreeReport);

/// The tree report at a path.
final treeReportProvider =
    FutureProvider.autoDispose.family<TreeReportData, String>((ref, path) {
  return ref.watch(treeReportLoaderProvider)(path);
});
