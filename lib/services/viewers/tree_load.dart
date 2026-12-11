import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/src/rust/api/tree_load.dart';

/// What the tree viewer says while a tree opens.
class TreeLoadText {
  const TreeLoadText({
    required this.label,
    this.detail,
    this.fraction,
    this.isWaiting = false,
  });

  final String label;

  /// Bytes read so far, such as `120.0 MB of 300.0 MB`.
  final String? detail;

  /// Share of the file read, from 0 to 1; null when unknown.
  final double? fraction;

  /// Whether no bytes have arrived yet, as while a cloud file downloads.
  final bool isWaiting;
}

/// Words and progress for [status]; null before the first report.
TreeLoadText treeLoadText(TreeLoadStatus? status) {
  if (status == null || status.stage == TreeLoadStage.waiting) {
    return const TreeLoadText(label: 'Opening tree', isWaiting: true);
  }
  if (status.stage == TreeLoadStage.building) {
    return const TreeLoadText(label: 'Laying out tree');
  }
  final BigInt total = status.totalBytes;
  if (total == BigInt.zero) {
    return TreeLoadText(
      label: 'Reading tree',
      detail: '${formatBytes(status.bytesRead)} read',
    );
  }
  return TreeLoadText(
    label: 'Reading tree',
    detail: '${formatBytes(status.bytesRead)} of ${formatBytes(total)}',
    fraction: (status.bytesRead / total).clamp(0, 1).toDouble(),
  );
}
