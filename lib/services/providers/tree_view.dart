import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';

/// The open tree at a path and index. Its rows are laid out as they are
/// shown and released when the viewer closes.
final treeDataProvider =
    FutureProvider.autoDispose.family<TreeViewData, ({String path, int index})>(
  (ref, args) async {
    bool isDisposed = false;
    TreeViewData? data;
    ref.onDispose(() {
      isDisposed = true;
      data?.dispose();
    });
    final TreeViewData loaded = await loadTreeView(args.path, args.index);
    if (isDisposed) {
      loaded.dispose();
    } else {
      data = loaded;
    }
    return loaded;
  },
);

/// Trees in the file at a path, counted without building them.
final treeCountProvider = FutureProvider.autoDispose.family<int, String>(
  (ref, path) => countTreeFile(path: path),
);
