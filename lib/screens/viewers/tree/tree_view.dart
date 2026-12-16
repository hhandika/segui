import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/file_error_view.dart';
import 'package:segui/screens/viewers/tree/tree_explorer.dart';
import 'package:segui/screens/viewers/tree/tree_loading.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/providers/viewer_format.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

export 'package:segui/screens/viewers/tree/tree_explorer.dart';

/// Foldable, zoomable view of a Newick, NEXUS, PhyloXML, or NeXML tree
/// file. Files with several trees step between them.
class TreeFileView extends ConsumerStatefulWidget {
  const TreeFileView({super.key, required this.file});

  final File file;

  @override
  ConsumerState<TreeFileView> createState() => _TreeFileViewState();
}

class _TreeFileViewState extends ConsumerState<TreeFileView> {
  // The figure panel this file was opened from, if any.
  late final FigureEditTarget? _editTarget = _findEditTarget();
  late int _index =
      _editTarget?.source?.treeIndex ?? _editTarget?.comparison?.leftIndex ?? 0;
  // Kept here so the tree list stays open while stepping between trees.
  bool _showSidebar = false;
  // Whether a tree has been shown, so trees are counted only then.
  bool _hasOpened = false;

  @override
  Widget build(BuildContext context) {
    final String path = widget.file.path;
    // Counting reads the whole file, so it waits for the open tree rather
    // than reading a large file twice at once. The body watches the same
    // tree, so this does not load it again.
    _hasOpened = _hasOpened ||
        ref.watch(treeDataProvider((path: path, index: _index))).hasValue;
    final int? count =
        _hasOpened ? ref.watch(treeCountProvider(path)).value : null;
    final bool isCompact = isPhoneScreen(context);
    return Scaffold(
      appBar: AppBar(
        title: TreeFileTitle(
          name: p.basename(path),
          // Phones name the open tree here, as the panel has no room.
          position: isCompact && treeHasMany(count)
              ? treePosition(_index, count)
              : null,
        ),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [
          ViewerActions(
            file: widget.file,
            guideUrl: treeViewerGuideUrl,
            kind: FileContentKind.tree,
            format: ref.watch(viewerFormatProvider)[path],
          )
        ],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: ColorVisionFilter(
          child: SafeArea(
        child: Padding(
          padding:
              EdgeInsets.all(isCompact ? SeguiSpacing.sm : SeguiSpacing.xl),
          child: TreeViewBody(
            key: ValueKey(path),
            path: path,
            index: _index,
            treeCount: count,
            onOpenTree: (index) => setState(() => _index = index),
            showSidebar: _showSidebar,
            onToggleSidebar: () => setState(() => _showSidebar = !_showSidebar),
            editTarget: _editTarget,
          ),
        ),
      )),
    );
  }

  FigureEditTarget? _findEditTarget() {
    final FigureEditTarget? target = ref.read(figureEditTargetProvider);
    return target != null && p.equals(target.path, widget.file.path)
        ? target
        : null;
  }
}

class TreeViewBody extends ConsumerStatefulWidget {
  const TreeViewBody({
    super.key,
    required this.path,
    required this.index,
    required this.treeCount,
    required this.onOpenTree,
    this.showSidebar = false,
    this.onToggleSidebar,
    this.editTarget,
  });

  final String path;
  final int index;
  final int? treeCount;
  final ValueChanged<int> onOpenTree;
  final bool showSidebar;
  final VoidCallback? onToggleSidebar;

  /// The figure panel being edited, if any.
  final FigureEditTarget? editTarget;

  @override
  ConsumerState<TreeViewBody> createState() => _TreeViewBodyState();
}

class _TreeViewBodyState extends ConsumerState<TreeViewBody> {
  // The last loaded tree, shown while the next one loads so the view does
  // not blank out.
  ({String path, int index})? _shownKey;
  // Quick loads skip the progress bar so the view does not flash.
  Timer? _slowTimer;
  bool _isSlow = false;

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  void _trackLoading(bool isLoading) {
    if (!isLoading) {
      _slowTimer?.cancel();
      _slowTimer = null;
      _isSlow = false;
    } else {
      _slowTimer ??= Timer(const Duration(seconds: 1), () {
        if (mounted) setState(() => _isSlow = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ({String path, int index}) key =
        (path: widget.path, index: widget.index);
    final AsyncValue<TreeViewData> data = ref.watch(treeDataProvider(key));
    if (data is AsyncData) _shownKey = key;
    final ({String path, int index})? shownKey = _shownKey;
    // Watching the shown tree keeps it from being freed while on screen.
    final TreeViewData? shown =
        shownKey == null ? null : ref.watch(treeDataProvider(shownKey)).value;
    if (data case AsyncError(:final error)) {
      return FileErrorView(
        file: File(widget.path),
        error: error,
        content: 'a tree',
        onRetry: () => ref.invalidate(treeDataProvider(key)),
      );
    }
    _trackLoading(data.isLoading);
    if (shown == null) return TreeLoadingIndicator(treeKey: key);
    return TreeExplorer(
      fileName: p.basename(widget.path),
      path: widget.path,
      data: shown,
      treeCount: widget.treeCount,
      onOpenTree: widget.onOpenTree,
      showSidebar: widget.showSidebar,
      onToggleSidebar: widget.onToggleSidebar,
      isLoading: _isSlow,
      comparison: widget.editTarget?.comparison,
      editTarget: widget.editTarget,
    );
  }
}
