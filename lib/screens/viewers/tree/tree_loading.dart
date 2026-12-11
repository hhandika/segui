import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree_load.dart';
import 'package:segui/src/rust/api/tree_load.dart';

/// Shows how far the tree at [treeKey] has been read, then that it is being
/// laid out, so a large tree does not look frozen.
class TreeLoadingIndicator extends ConsumerWidget {
  const TreeLoadingIndicator({super.key, required this.treeKey});

  final ({String path, int index}) treeKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ValueListenableBuilder<TreeLoadStatus?>(
      valueListenable: ref.watch(treeLoadStatusProvider(treeKey)),
      builder: (context, status, _) {
        final TreeLoadText text = treeLoadText(status);
        return FileLoadingIndicator(
          label: text.label,
          detail: text.detail,
          fraction: text.fraction,
          isWaiting: text.isWaiting,
        );
      },
    );
  }
}
