import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Foldable, zoomable view of a Newick, NEXUS, PhyloXML, or NeXML tree
/// file. Files with several trees step between them.
class TreeFileView extends ConsumerStatefulWidget {
  const TreeFileView({super.key, required this.file});

  final File file;

  @override
  ConsumerState<TreeFileView> createState() => _TreeFileViewState();
}

class _TreeFileViewState extends ConsumerState<TreeFileView> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final String path = widget.file.path;
    final int? count = ref.watch(treeCountProvider(path)).value;
    final bool isCompact = isPhoneScreen(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(path)),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [InfoButton(file: widget.file)],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: SafeArea(
        child: Padding(
          padding:
              EdgeInsets.all(isCompact ? SeguiSpacing.sm : SeguiSpacing.xl),
          child: TreeViewBody(
            key: ValueKey((path, _index)),
            path: path,
            index: _index,
            treeCount: count,
            onOpenTree: (index) => setState(() => _index = index),
          ),
        ),
      ),
    );
  }
}

class TreeViewBody extends ConsumerWidget {
  const TreeViewBody({
    super.key,
    required this.path,
    required this.index,
    required this.treeCount,
    required this.onOpenTree,
  });

  final String path;
  final int index;
  final int? treeCount;
  final ValueChanged<int> onOpenTree;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<TreeViewData> data =
        ref.watch(treeDataProvider((path: path, index: index)));
    return data.when(
      data: (data) => TreeExplorer(
        fileName: p.basename(path),
        data: data,
        treeCount: treeCount,
        onOpenTree: onOpenTree,
      ),
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Text(
          'Could not open this file as a tree. $error',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

/// Toolbars, overview, tree list, and canvas of a loaded tree.
class TreeExplorer extends StatefulWidget {
  const TreeExplorer({
    super.key,
    required this.fileName,
    required this.data,
    this.treeCount,
    this.onOpenTree,
  });

  final String fileName;
  final TreeViewData data;

  /// Trees in the file, or null while counting.
  final int? treeCount;
  final ValueChanged<int>? onOpenTree;

  @override
  State<TreeExplorer> createState() => _TreeExplorerState();
}

class _TreeExplorerState extends State<TreeExplorer> {
  late TreeViewController _controller = TreeViewController(widget.data.source);
  final ScrollController _vertical = ScrollController();
  final ScrollController _horizontal = ScrollController();
  final TextEditingController _find = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  final FocusNode _canvasFocus = FocusNode();
  Set<int> _matches = const {};
  int? _matchCount;
  bool _showSidebar = false;
  int _revealed = 0;
  late double _shownZoom = _controller.zoom;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(TreeExplorer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.data, widget.data)) {
      _controller.removeListener(_onChanged);
      _controller.dispose();
      _controller = TreeViewController(widget.data.source)
        ..addListener(_onChanged);
      _matches = const {};
      _matchCount = null;
      _shownZoom = _controller.zoom;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    _vertical.dispose();
    _horizontal.dispose();
    _find.dispose();
    _findFocus.dispose();
    _canvasFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isCompact = isPhoneScreen(context);
    final TreeViewController controller = _controller;
    final double nameWidth = treeNameWidth(context, controller.summary);
    final Widget header = Container(
      decoration: getContainerDecoration(context),
      padding: EdgeInsets.all(isCompact ? SeguiSpacing.md : SeguiSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TreeHeaderBar(
            fileName: widget.fileName,
            controller: controller,
            treeIndex: widget.data.index,
            treeCount: widget.treeCount,
            onOpenTree: _openTree,
            findController: _find,
            findFocus: _findFocus,
            matchCount: _matchCount,
            onFind: _onFind,
            onFindNext: () => controller.findNext(_find.text),
            onCopy: _copySubtree,
            onRoot: _root,
            showSidebar: isCompact ? null : _showSidebar,
            onToggleSidebar: isCompact
                ? null
                : () => setState(() => _showSidebar = !_showSidebar),
          ),
          const SizedBox(height: SeguiSpacing.sm),
          TreeLayerBar(controller: controller),
          const SizedBox(height: SeguiSpacing.sm),
          TreeOverview(
            controller: controller,
            vertical: _vertical,
            height: isCompact
                ? SeguiTreeLayout.overviewCompact
                : SeguiTreeLayout.overview,
          ),
        ],
      ),
    );
    // A Material, not a decorated box, so sidebar tiles can paint their
    // selection and ink.
    final Widget canvasPanel = Material(
      color: Theme.of(context).colorScheme.surface,
      shape: getContainerShape(context),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_showSidebar && !isCompact) ...[
            TreeSidebar(
              controller: controller,
              treeIndex: widget.data.index,
              treeCount: widget.treeCount,
              onOpenTree: _openTree,
            ),
            const VerticalDivider(width: SeguiStroke.thin),
          ],
          Expanded(
            child: CallbackShortcuts(
              bindings: _shortcuts(),
              child: Focus(
                focusNode: _canvasFocus,
                autofocus: true,
                child: Listener(
                  // Clicks give the canvas the keyboard back from the field.
                  onPointerDown: (_) => _canvasFocus.requestFocus(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TreeRuler(
                        controller: controller,
                        horizontal: _horizontal,
                        nameWidth: nameWidth,
                      ),
                      const Divider(height: SeguiStroke.thin),
                      Expanded(
                        child: TreeCanvas(
                          controller: controller,
                          vertical: _vertical,
                          horizontal: _horizontal,
                          nameWidth: nameWidth,
                          matches: _matches,
                        ),
                      ),
                      // Cladograms have no lengths to measure.
                      if (!controller.cladogram) ...[
                        const Divider(height: SeguiStroke.thin),
                        TreeRuler(
                          controller: controller,
                          horizontal: _horizontal,
                          nameWidth: nameWidth,
                          edge: TreeRulerEdge.bottom,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: SeguiSpacing.sm),
        Expanded(child: canvasPanel),
        Padding(
          padding: const EdgeInsets.only(
            left: SeguiSpacing.md,
            top: SeguiSpacing.xs,
          ),
          child: TreeStatusBar(controller: controller, isTouch: isCompact),
        ),
      ],
    );
  }

  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    final TreeViewController c = _controller;
    final int page = _vertical.hasClients
        ? math.max(
            1,
            _vertical.position.viewportDimension ~/ SeguiTreeLayout.row - 1,
          )
        : 10;
    return {
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => c.moveRow(-1),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () => c.moveRow(1),
      const SingleActivator(LogicalKeyboardKey.arrowLeft): c.goParent,
      const SingleActivator(LogicalKeyboardKey.arrowRight): c.goChild,
      const SingleActivator(LogicalKeyboardKey.pageUp): () => c.moveRow(-page),
      const SingleActivator(LogicalKeyboardKey.pageDown): () => c.moveRow(page),
      const SingleActivator(LogicalKeyboardKey.home): () =>
          c.moveRow(-c.rowCount),
      const SingleActivator(LogicalKeyboardKey.end): () =>
          c.moveRow(c.rowCount),
      const SingleActivator(LogicalKeyboardKey.space): c.toggleFold,
      const SingleActivator(LogicalKeyboardKey.enter): c.toggleFold,
      const SingleActivator(LogicalKeyboardKey.equal): () => c.zoomBy(1),
      const SingleActivator(LogicalKeyboardKey.minus): () => c.zoomBy(-1),
      const SingleActivator(LogicalKeyboardKey.digit0): c.fit,
      const SingleActivator(LogicalKeyboardKey.equal, control: true): () =>
          c.zoomBy(1),
      const SingleActivator(LogicalKeyboardKey.equal, meta: true): () =>
          c.zoomBy(1),
      const SingleActivator(LogicalKeyboardKey.minus, control: true): () =>
          c.zoomBy(-1),
      const SingleActivator(LogicalKeyboardKey.minus, meta: true): () =>
          c.zoomBy(-1),
      const SingleActivator(LogicalKeyboardKey.digit0, control: true): c.fit,
      const SingleActivator(LogicalKeyboardKey.digit0, meta: true): c.fit,
      const SingleActivator(LogicalKeyboardKey.keyR): () =>
          _root(TreeRootAction.branch),
      const SingleActivator(LogicalKeyboardKey.keyR, shift: true): () =>
          _root(TreeRootAction.midpoint),
      const SingleActivator(LogicalKeyboardKey.keyR, control: true): () =>
          _root(TreeRootAction.original),
      const SingleActivator(LogicalKeyboardKey.keyR, meta: true): () =>
          _root(TreeRootAction.original),
      const SingleActivator(LogicalKeyboardKey.bracketLeft): () =>
          _openTree(widget.data.index - 1),
      const SingleActivator(LogicalKeyboardKey.bracketRight): () =>
          _openTree(widget.data.index + 1),
      const SingleActivator(LogicalKeyboardKey.keyF, control: true):
          _findFocus.requestFocus,
      const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
          _findFocus.requestFocus,
      const SingleActivator(LogicalKeyboardKey.keyC, control: true):
          _copySubtree,
      const SingleActivator(LogicalKeyboardKey.keyC, meta: true): _copySubtree,
      const SingleActivator(LogicalKeyboardKey.f3): () =>
          c.findNext(_find.text),
      const SingleActivator(LogicalKeyboardKey.f3, shift: true): () =>
          c.findNext(_find.text, forward: false),
    };
  }

  void _onChanged() {
    setState(() {});
    if (_controller.zoom != _shownZoom) {
      final double from = _shownZoom;
      final double? anchorX = _controller.zoomAnchorX;
      // Read now: zooming out clamps the offset during the next layout.
      final double pixels = _horizontal.hasClients ? _horizontal.offset : 0;
      _shownZoom = _controller.zoom;
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => _holdZoomAnchor(from, pixels, anchorX),
      );
    }
    if (_controller.revealVersion != _revealed) {
      _revealed = _controller.revealVersion;
      // After the next layout, when the canvas knows its new size.
      SchedulerBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  // Scrolls the cursor into view.
  void _reveal() {
    if (!mounted || !_vertical.hasClients) return;
    final int row = _controller.cursorRow;
    final ScrollPosition position = _vertical.position;
    final double top = row * SeguiTreeLayout.row;
    final double bottom = top + SeguiTreeLayout.row;
    double? target;
    if (top < position.pixels) {
      target = top;
    } else if (bottom > position.pixels + position.viewportDimension) {
      target = bottom - position.viewportDimension;
    }
    if (target != null) {
      _vertical.jumpTo(target.clamp(0, position.maxScrollExtent));
    }
  }

  // Scrolls sideways so the tree at viewport x [anchorX], or the middle of
  // the view, stays put after zooming from [from] at offset [pixels].
  void _holdZoomAnchor(double from, double pixels, double? anchorX) {
    if (!mounted || !_horizontal.hasClients) return;
    final ScrollPosition position = _horizontal.position;
    final double x = anchorX ?? position.viewportDimension / 2;
    const double inset = SeguiTreeLayout.inset;
    final double content = pixels + x;
    final double moved = inset + (content - inset) * _controller.zoom / from;
    _horizontal.jumpTo((moved - x).clamp(0, position.maxScrollExtent));
  }

  void _root(TreeRootAction action) {
    final String? error = _controller.root(action);
    if (error == null) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(error)));
  }

  void _openTree(int index) {
    final int? count = widget.treeCount;
    if (index < 0 || (count != null && index >= count)) return;
    widget.onOpenTree?.call(index);
  }

  Future<void> _onFind(String query) async {
    final List<int> matches = await _controller.source.findTips(query);
    if (!mounted || query != _find.text) return;
    setState(() {
      _matches = matches.toSet();
      _matchCount = query.isEmpty ? null : matches.length;
    });
    if (matches.isNotEmpty) _controller.goTo(matches.first);
  }

  Future<void> _copySubtree() async {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final TreeNodeInfo? info = _controller.cursorInfo;
    final String? newick =
        await _controller.source.subtreeNewick(_controller.cursor);
    if (newick == null) return;
    await Clipboard.setData(ClipboardData(text: newick));
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          'Copied subtree of ${info?.tips ?? 1} tip(s) as Newick',
        ),
      ),
    );
  }
}
