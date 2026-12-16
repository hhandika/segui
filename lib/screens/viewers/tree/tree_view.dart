import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/figure_background.dart';
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/screens/shared/file_error_view.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_compare_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_save_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_tip_name_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_compare_view.dart';
import 'package:segui/screens/viewers/tree/tree_density_view.dart';
import 'package:segui/screens/viewers/tree/tree_loading.dart';
import 'package:segui/screens/viewers/tree/tree_mark_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/screens/viewers/tree/tree_shape.dart';
import 'package:segui/screens/viewers/tree/tree_support.dart';
import 'package:segui/screens/viewers/tree/tree_timescale.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/services/viewers/tree_density.dart';
import 'package:segui/services/viewers/tree_save.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/services/providers/viewer_format.dart';
import 'package:segui/services/viewers/inspector.dart';

/// How long showing or hiding the display settings takes.
const Duration _settingsDuration = Duration(milliseconds: 200);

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

/// Toolbars, overview, tree list, and canvas of a loaded tree.
class TreeExplorer extends ConsumerStatefulWidget {
  const TreeExplorer({
    super.key,
    required this.fileName,
    required this.data,
    this.treeCount,
    this.onOpenTree,
    this.showSidebar = false,
    this.onToggleSidebar,
    this.isLoading = false,
    this.path,
    this.densityLoader = loadTreeDensity,
    this.comparison,
    this.editTarget,
    this.compareLoader = loadTreeView,
    this.compareSource,
  });

  final String fileName;

  /// The open file, to save the tree to; null hides Save.
  final String? path;

  /// Reads the density tree of the file.
  final TreeDensityLoader densityLoader;

  /// A second tree compared with this one once, when the view opens.
  final FigureTreeComparison? comparison;

  /// The figure panel being edited. It opens as the panel draws it, and
  /// leaving after a change updates the panel.
  final FigureEditTarget? editTarget;

  /// Opens the second tree, and compares the two; faked in tests.
  final Future<TreeViewData> Function(String path, int index) compareLoader;
  final TreeCompareSource? compareSource;
  final TreeViewData data;

  /// Trees in the file, or null while counting.
  final int? treeCount;
  final ValueChanged<int>? onOpenTree;

  /// Whether the tree list shows, owned by the parent so it survives
  /// opening another tree.
  final bool showSidebar;
  final VoidCallback? onToggleSidebar;

  /// Shows a progress bar on the tree panel while another tree loads.
  final bool isLoading;

  @override
  ConsumerState<TreeExplorer> createState() => _TreeExplorerState();
}

class _TreeExplorerState extends ConsumerState<TreeExplorer> {
  late TreeViewController _controller = _newController();
  final ScrollController _vertical = ScrollController();
  final ScrollController _horizontal = ScrollController();
  final TextEditingController _find = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  final FocusNode _canvasFocus = FocusNode();
  // The canvas column, which the overview measures to line plots up with.
  final GlobalKey _canvasKey = GlobalKey();
  Set<int> _matches = const {};
  int? _matchCount;
  // On phones, the header row holds the find field while finding.
  bool _isFinding = false;
  int _revealed = 0;
  late double _shownZoom = _controller.stretch;
  // A second tree compared with this one, or null.
  TreeCompareController? _compare;
  // Every tree of the file drawn at once, kept while trees switch.
  TreeDensityController? _density;
  bool _isDensity = false;
  // A figure export is running, so taps on Export start no other. The
  // button stays shown: the header hides it without a callback.
  bool _isExporting = false;
  // Whether the open tree was picked in the density legend.
  bool _isFromDensity = false;
  // What the edited panel would draw as the viewer opened, to tell changes.
  FigureSource? _editStart;
  bool _isLeaving = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    if (widget.comparison case final FigureTreeComparison comparison) {
      // Messages need the first frame.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _compareWith(
            comparison.rightPath,
            index: comparison.rightIndex,
            tipLinks: comparison.tipLinks,
            untangle: comparison.untangle,
            isEditStart: true,
          );
        }
      });
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) => _markEditStart());
    }
  }

  // A controller for the open tree, with the chosen decimals and clade
  // order.
  TreeViewController _newController() {
    final FigureSource? edited = widget.editTarget?.source;
    return _controllerFor(
      widget.data.source,
      // Other trees of the file open as usual.
      panelSettings:
          edited?.treeIndex == widget.data.index ? edited?.treeSettings : null,
    );
  }

  // A controller for [source] set up with the view settings, as the open
  // tree and a compared tree both are. With [panelSettings], it shows the
  // tree as a figure panel does.
  TreeViewController _controllerFor(
    TreeSource source, {
    Map<String, dynamic>? panelSettings,
  }) {
    final TreeViewStyle style = ref.read(treeViewStyleProvider);
    source.labelDecimals = style.labelDecimals;
    final TreeViewController controller = TreeViewController(source)
      ..setLadder(style.ladder)
      // The chosen order is how the tree opens, not a change to save.
      ..hasUnsavedChanges = false;
    // An invalid format keeps names as they are.
    controller.setTipFormat(style.tipFormat);
    // A value key the tree lacks leaves support where it is found.
    final String? support = style.supportSource;
    if (support != null && controller.supportSources.contains(support)) {
      controller.setSupportSource(support);
    }
    controller
      ..setSupportNames(style.supportNames)
      ..setSupportSymbols(
        style.supportPreset,
        weak: style.supportWeak,
        strong: style.supportStrong,
        part: style.supportPart,
      );
    if (panelSettings != null) {
      final String? error = controller.restoreFigure(jsonEncode(panelSettings));
      if (error != null) {
        // Messages need the first frame.
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(content: Text('Failed restoring the panel view: $error')),
          );
        });
      }
    }
    return controller;
  }

  @override
  void didUpdateWidget(TreeExplorer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _density?.dispose();
      _density = null;
      _isDensity = false;
      _isFromDensity = false;
    }
    if (!identical(oldWidget.data, widget.data)) {
      // Compared with the tree that was open; no setState while updating.
      _compare?.dispose();
      _compare = null;
      _controller.removeListener(_onChanged);
      _controller.dispose();
      _controller = _newController()..addListener(_onChanged);
      _matches = const {};
      _matchCount = null;
      _shownZoom = _controller.stretch;
      _revealed = _controller.revealVersion;
      // A new tree starts at the top left, as a freshly opened one does.
      if (_vertical.hasClients) _vertical.jumpTo(0);
      if (_horizontal.hasClients) _horizontal.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _density?.dispose();
    _compare?.dispose();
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
    final FigureEditTarget? target = widget.editTarget;
    final bool isEditing =
        target != null && ref.watch(figureEditTargetProvider) == target;
    final bool isCompact = isPhoneScreen(context);
    final TreeViewController controller = _controller;
    final TreeViewStyle viewStyle = ref.watch(treeViewStyleProvider);
    final double nameWidth =
        treeNameWidth(context, controller.summary, viewStyle);
    final List<double> markColumns =
        treeMarkColumns(context, controller.cladeMarks, viewStyle);
    ref.listen<TreeViewStyle>(treeViewStyleProvider, (previous, next) {
      final String? error = _applyStyle(_controller, previous, next);
      // A compared tree follows the same settings.
      final TreeCompareController? compare = _compare;
      if (compare != null) _applyStyle(compare.secondary, previous, next);
      if (error != null) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(error)));
      }
    });
    final Widget overview = TreeOverview(
      controller: controller,
      vertical: _vertical,
      horizontal: _horizontal,
      canvasKey: _canvasKey,
      nameWidth: nameWidth,
      markColumns: markColumns,
      rowHeight: viewStyle.rowHeight,
      height: isCompact
          ? SeguiTreeLayout.overviewCompact
          : SeguiTreeLayout.overview,
    );
    // A Material, not a decorated box, so sidebar tiles can paint their
    // selection and ink.
    // Tapping away from the tree and its controls clears the selection.
    final Widget canvasPanel = TapRegion(
      groupId: treeTapGroup,
      onTapOutside: _onTapOutside,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        shape: getContainerShape(context),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
                child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.showSidebar && !isCompact) ...[
                  TreeSidebar(
                    controller: controller,
                    treeIndex: widget.data.index,
                    treeCount: widget.treeCount,
                    onOpenTree: _openTree,
                  ),
                  const VerticalDivider(width: SeguiStroke.thin),
                ],
                Expanded(
                  // Inset, so the tree stays clear of the panel's outline.
                  child: FigureBackgroundTheme(
                    color: viewStyle.background == null
                        ? null
                        : Color(viewStyle.background!),
                    child: Padding(
                      padding: const EdgeInsets.all(SeguiTreeLayout.panelInset),
                      child: CallbackShortcuts(
                        bindings: _shortcuts(),
                        child: Focus(
                          focusNode: _canvasFocus,
                          autofocus: true,
                          child: Listener(
                            // Clicks give the canvas the keyboard back from the field.
                            onPointerDown: (_) => _canvasFocus.requestFocus(),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: _isDensity && _density != null
                                      ? TreeDensityPanel(
                                          controller: _density!,
                                          viewStyle: viewStyle,
                                        )
                                      : _compare != null
                                          ? TreeComparePanel(
                                              compare: _compare!,
                                              viewStyle: viewStyle,
                                              onClose: _closeCompare,
                                            )
                                          : viewStyle.shape.isWhole
                                              ? TreeShapeView(
                                                  controller: controller,
                                                  shape: viewStyle.shape,
                                                  nameWidth: nameWidth,
                                                  openAngle:
                                                      viewStyle.openAngle,
                                                  branchWidth:
                                                      viewStyle.branchWidth,
                                                  showSelection:
                                                      viewStyle.showSelection,
                                                  viewStyle: viewStyle,
                                                  timescale: _timescaleLayer(),
                                                  onNodeLongPress: isCompact
                                                      ? _showSelectionSheet
                                                      : null,
                                                  onTipEdit: _editTipName,
                                                  onRectangular: () => ref
                                                      .read(
                                                          treeViewStyleProvider
                                                              .notifier)
                                                      .update(
                                                        viewStyle.copyWith(
                                                          shape: TreeViewShape
                                                              .rectangular,
                                                        ),
                                                      ),
                                                )
                                              // Vertical trees are the rectangular tree
                                              // turned, so they size and scroll alike.
                                              : RotatedBox(
                                                  quarterTurns:
                                                      treeQuarterTurns(
                                                          viewStyle.shape),
                                                  child: Column(
                                                    key: _canvasKey,
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      // Rulers come and go with the axis style.
                                                      if (viewStyle
                                                          .showTopRuler) ...[
                                                        TreeRuler(
                                                          unit: viewStyle
                                                              .axisUnit,
                                                          controller:
                                                              controller,
                                                          horizontal:
                                                              _horizontal,
                                                          nameWidth: nameWidth,
                                                          markColumns:
                                                              markColumns,
                                                          decimals: viewStyle
                                                              .axisDecimals,
                                                        ),
                                                        const Divider(
                                                            height: SeguiStroke
                                                                .thin),
                                                      ],
                                                      // Keyed, so the canvas and its scroll views stay when
                                                      // the rulers around it come and go.
                                                      Expanded(
                                                        key: const ValueKey(
                                                            'tree-canvas'),
                                                        child: TreeCanvas(
                                                          controller:
                                                              controller,
                                                          vertical: _vertical,
                                                          horizontal:
                                                              _horizontal,
                                                          nameWidth: nameWidth,
                                                          markColumns:
                                                              markColumns,
                                                          matches: _matches,
                                                          viewStyle: viewStyle,
                                                          shades:
                                                              _timescaleShades(),
                                                          onNodeLongPress: isCompact
                                                              ? _showSelectionSheet
                                                              : null,
                                                          onTipEdit:
                                                              _editTipName,
                                                          onRowHeight: (height,
                                                                  anchorY) =>
                                                              _setRowHeight(
                                                                  height,
                                                                  anchorY:
                                                                      anchorY),
                                                        ),
                                                      ),
                                                      // Cladograms have no lengths to measure.
                                                      if (viewStyle
                                                              .showBottomRuler &&
                                                          !controller
                                                              .cladogram) ...[
                                                        const Divider(
                                                            height: SeguiStroke
                                                                .thin),
                                                        TreeRuler(
                                                          unit: viewStyle
                                                              .axisUnit,
                                                          controller:
                                                              controller,
                                                          horizontal:
                                                              _horizontal,
                                                          nameWidth: nameWidth,
                                                          markColumns:
                                                              markColumns,
                                                          edge: TreeRulerEdge
                                                              .bottom,
                                                          decimals: viewStyle
                                                              .axisDecimals,
                                                        ),
                                                      ],
                                                      // Geologic timescale under dated trees.
                                                      TreeTimescaleBand(
                                                        controller: controller,
                                                        horizontal: _horizontal,
                                                        nameWidth: nameWidth,
                                                        markColumns:
                                                            markColumns,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                ),
                                if (viewStyle.showLegend && !_isDensity)
                                  Align(
                                    alignment: treeLegendAlignment(
                                        viewStyle.legendCorner),
                                    child: Padding(
                                      padding:
                                          const EdgeInsets.all(SeguiSpacing.md),
                                      // Taps reach the tree below.
                                      child: IgnorePointer(
                                        child: TreeLegend(
                                          controller: controller,
                                          viewStyle: viewStyle,
                                          compare: _compare,
                                          fileName: widget.fileName,
                                        ),
                                      ),
                                    ),
                                  ),
                                // A tree opened from the density legend leads
                                // back to it.
                                if (_isFromDensity && !_isDensity)
                                  Align(
                                    alignment: Alignment.topLeft,
                                    child: Padding(
                                      padding:
                                          const EdgeInsets.all(SeguiSpacing.sm),
                                      child: FilledButton.tonalIcon(
                                        key: const ValueKey(
                                            'tree-back-to-density'),
                                        icon: const Icon(
                                            Icons.arrow_back_rounded),
                                        label: const Text('Back to density'),
                                        onPressed: () => _setDensity(true),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            )),
            // Clipped by the panel, so it follows the rounded corners.
            if (widget.isLoading)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: LinearProgressIndicator(),
              ),
          ],
        ),
      ),
    );
    final Widget editScope = PopScope(
      // Leaving updates the edited panel first.
      canPop: !isEditing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leaveEdit();
      },
      child: canvasPanel,
    );
    final VoidCallback? onAddToComposer =
        widget.path == null || _isDensity ? null : _addShownToComposer;
    final VoidCallback? onAddClade =
        widget.path == null ? null : _addCladeToComposer;
    final Widget status = _isDensity && _density != null
        ? TreeDensityStatus(controller: _density!)
        : TreeStatusBar(
            controller: controller,
            isTouch: isCompact,
            // Zoom is in the toolbar while it shows.
            showZoom: isCompact || !viewStyle.showSettings,
          );
    // Switching needs the file, and more than one tree in it.
    final ValueChanged<bool>? onDensity =
        widget.path == null ? null : _setDensity;
    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedPanel(
            // Icon buttons sit at both edges, so the padding stays slim.
            padding: const EdgeInsets.all(SeguiSpacing.xxs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TapRegion(
                  groupId: treeTapGroup,
                  child: TreePhoneHeader(
                    controller: controller,
                    onShowTrees: _showTreesSheet,
                    onShowSettings: _showSettingsSheet,
                    onShowSize: _showSizeSheet,
                    onShowSelection: _showSelectionSheet,
                    isFinding: _isFinding,
                    onStartFind: _startFind,
                    findController: _find,
                    findFocus: _findFocus,
                    matchCount: _matchCount,
                    onFind: _onFind,
                    onFindNext: () => controller.findNext(_find.text),
                    onFindPrevious: () =>
                        controller.findNext(_find.text, forward: false),
                    onCloseFind: _closeFind,
                    onSave: widget.path == null ? null : _save,
                    onExportFigure: widget.path == null || _isDensity
                        ? null
                        : _exportFigure,
                    onAddToComposer: onAddToComposer,
                    isEditingPanel: isEditing,
                    isDensity: _isDensity,
                    onDensity: (widget.treeCount ?? 0) > 1 ? onDensity : null,
                    onShowDensitySettings: _showDensitySheet,
                  ),
                ),
                // Folding the overview leaves the view more room.
                AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : _settingsDuration,
                  curve: Curves.easeInOut,
                  alignment: Alignment.topCenter,
                  child: viewStyle.showSettings && !_isDensity
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(
                            SeguiSpacing.xs,
                            SeguiSpacing.xxs,
                            SeguiSpacing.xs,
                            SeguiSpacing.xs,
                          ),
                          child: TreeOverviewPanel(child: overview),
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
          const SizedBox(height: SeguiPanelGap.compact),
          Expanded(child: editScope),
          Padding(
            padding: const EdgeInsets.only(left: SeguiSpacing.md),
            child: status,
          ),
        ],
      );
    }
    return CustomScrollView(
      // The canvas scrolls on its own. This only scrolls the header away
      // when the window is too short for it and the tree, so it draws no
      // scrollbar over the canvas's own.
      primary: false,
      scrollBehavior:
          ScrollConfiguration.of(context).copyWith(scrollbars: false),
      slivers: [
        SliverToBoxAdapter(
          child: OutlinedPanel(
            padding: const EdgeInsets.all(SeguiSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TapRegion(
                  groupId: treeTapGroup,
                  child: TreeHeaderBar(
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
                    onFindPrevious: () =>
                        controller.findNext(_find.text, forward: false),
                    showSidebar: widget.showSidebar,
                    onToggleSidebar: widget.onToggleSidebar,
                    onSave: widget.path == null ? null : _save,
                    onExportFigure: widget.path == null || _isDensity
                        ? null
                        : _exportFigure,
                    onAddToComposer: onAddToComposer,
                    isEditingPanel: isEditing,
                    isDensity: _isDensity,
                    onDensity: onDensity,
                  ),
                ),
                // Hiding the settings leaves the tree more room.
                AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : _settingsDuration,
                  curve: Curves.easeInOut,
                  alignment: Alignment.topCenter,
                  child: viewStyle.showSettings
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: SeguiSpacing.md),
                            const Divider(height: SeguiStroke.thin),
                            const SizedBox(height: SeguiSpacing.md),
                            if (_isDensity && _density != null)
                              TreeDensityControls(
                                controller: _density!,
                                onOpenTree: _openTreeFromDensity,
                              )
                            else ...[
                              TapRegion(
                                groupId: treeTapGroup,
                                child: TreeToolbar(
                                  controller: controller,
                                  fittedRowHeight: _fittedRowHeight,
                                  onRowHeight: _setRowHeight,
                                  onFitHeight: _fitHeight,
                                  onPreset: _applySizePreset,
                                  onRoot: _root,
                                  onRotate: _rotate,
                                  onCopy: _copySubtree,
                                  onEditName: _editTipName,
                                  onCompare: _startCompare,
                                  onAddClade: onAddClade,
                                  selection: _selected,
                                ),
                              ),
                              const SizedBox(height: SeguiSpacing.md),
                              TreeLayerBar(controller: controller),
                              const SizedBox(height: SeguiSpacing.md),
                              TreeOverviewPanel(child: overview),
                            ],
                          ],
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
        ),
        SliverLayoutBuilder(
          builder: (context, constraints) => SliverToBoxAdapter(
            child: SizedBox(
              height: math.max(
                SeguiTreeLayout.canvasMin,
                constraints.viewportMainAxisExtent -
                    constraints.precedingScrollExtent,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: SeguiPanelGap.regular),
                  Expanded(child: editScope),
                  // Inset like the panels' content.
                  Padding(
                    padding: const EdgeInsets.only(left: SeguiSpacing.lg),
                    child: status,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // Applies the view settings that changed from [previous] to [next] to
  // [tree]. Returns why support could not be read, if it could not.
  String? _applyStyle(
    TreeViewController tree,
    TreeViewStyle? previous,
    TreeViewStyle next,
  ) {
    String? error;
    if (previous?.labelDecimals != next.labelDecimals) {
      tree.setLabelDecimals(next.labelDecimals);
    }
    if (previous?.ladder != next.ladder) tree.setLadder(next.ladder);
    if (previous?.tipFormat != next.tipFormat) {
      tree.setTipFormat(next.tipFormat);
    }
    if (!listEquals(previous?.supportNames, next.supportNames)) {
      tree.setSupportNames(next.supportNames);
    }
    if (previous?.supportSource != next.supportSource) {
      error = tree.setSupportSource(next.supportSource ?? 'auto');
    }
    if (previous?.supportPreset != next.supportPreset ||
        previous?.supportWeak != next.supportWeak ||
        previous?.supportStrong != next.supportStrong ||
        previous?.supportPart != next.supportPart ||
        !listEquals(previous?.supportNames, next.supportNames)) {
      tree.setSupportSymbols(
        next.supportPreset,
        weak: next.supportWeak,
        strong: next.supportStrong,
        part: next.supportPart,
      );
    }
    return error;
  }

  // The tree selection actions act on: while comparing, the one selected
  // last.
  TreeViewController get _selected => _compare?.active ?? _controller;

  /// Phones show the display settings in a sheet.
  Future<void> _showSettingsSheet() {
    return showResponsiveSheet<void>(
      context: context,
      builder: (context) => SheetContent(
        title: 'View settings',
        hasDone: true,
        child: TreeSettingsSheet(
          controller: _controller,
          treeIndex: () => widget.data.index,
          treeCount: widget.treeCount,
          // The sheet follows this tree's controller, so it closes before
          // another tree opens.
          onOpenTree: (index) {
            Navigator.of(context).pop();
            _openTree(index);
          },
          // Closes first, so the compare sheet opens over the tree.
          onCompare: () {
            Navigator.of(context).pop();
            _startCompare();
          },
          // Closes first, so the density tree shows.
          onDensity: widget.path != null && (widget.treeCount ?? 0) > 1
              ? () {
                  Navigator.of(context).pop();
                  _setDensity(true);
                }
              : null,
        ),
      ),
    );
  }

  /// Phones root, rotate, and copy the selection from a short sheet, with
  /// the tree in view above.
  Future<void> _showSelectionSheet() {
    return showResponsiveSheet<void>(
      context: context,
      builder: (sheetContext) => SheetContent(
        title: 'Selection',
        hasDone: true,
        child: TreeSelectionList(
          controller: _selected,
          onRoot: _root,
          onRotate: _rotate,
          // Closes first, so the copied note shows.
          onCopy: () {
            Navigator.of(sheetContext).pop();
            _copySubtree();
          },
          // Closes first, so the name dialog opens over the tree.
          onEditName: () {
            Navigator.of(sheetContext).pop();
            _editTipName();
          },
          // Closes first, so the added note shows.
          onAddClade: widget.path == null
              ? null
              : () {
                  Navigator.of(sheetContext).pop();
                  _addCladeToComposer();
                },
          onMark: (style) {
            Navigator.of(sheetContext).pop();
            showTreeMarkSheet(context, _selected, style: style);
          },
          onEditMarks: () {
            Navigator.of(sheetContext).pop();
            showTreeMarkEditSheet(context, _selected);
          },
        ),
      ),
    );
  }

  /// Phones size the tree from a short sheet, with the tree in view above.
  Future<void> _showSizeSheet() {
    return showResponsiveSheet<void>(
      context: context,
      builder: (context) => SheetContent(
        title: 'Tree size',
        hasDone: true,
        child: TreeSizeSheet(
          controller: _controller,
          fittedRowHeight: _fittedRowHeight,
          onRowHeight: _setRowHeight,
          onFitHeight: _fitHeight,
          onPreset: _applySizePreset,
        ),
      ),
    );
  }

  // Shows the tree's outline, every tip in the panel, or readable tips, all
  // at the fitted width.
  void _applySizePreset(TreeSizePreset preset) {
    final TreeViewStyleNotifier styles =
        ref.read(treeViewStyleProvider.notifier);
    // The outline drops names and labels; the others bring them back.
    final bool hasLabels = preset != TreeSizePreset.shape;
    styles.update(
      ref.read(treeViewStyleProvider).copyWith(
            showTipNames: hasLabels,
            showBranchLabels: hasLabels,
          ),
    );
    _controller.fit();
    // Whole shapes fit every tip at once, so they have no rows to set.
    if (ref.read(treeViewStyleProvider).shape.isWhole) return;
    switch (preset) {
      case TreeSizePreset.shape:
      case TreeSizePreset.fitPanel:
        _fitHeight();
      case TreeSizePreset.readable:
        _setRowHeight(SeguiTreeLayout.row);
    }
  }

  // Clears the selection when a tap lands away from the tree, unless a
  // sheet or dialog above the tree took it.
  void _onTapOutside(PointerDownEvent event) {
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _controller.clearSelection();
    _compare?.secondary.clearSelection();
  }

  /// Phones show the trees and named clades in a sheet that closes on a
  /// pick.
  Future<void> _showTreesSheet() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: SeguiTreeLayout.sheetHeight,
        child: SafeArea(
          top: false,
          child: TreeSidebar(
            controller: _controller,
            treeIndex: widget.data.index,
            treeCount: widget.treeCount,
            onOpenTree: _openTree,
            width: double.infinity,
            onPicked: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      ),
    );
  }

  // Chart and settings for timescale bands of a dated tree.
  TimescaleLayer? _timescaleLayer() {
    // Only dated trees read the timescale.
    final double? ageTop = treeAgeTop(_controller);
    if (ageTop == null) return null;
    final TimescaleChart? chart = ref.watch(timescaleChartProvider).value;
    if (chart == null) return null;
    return TimescaleLayer(
      chart: chart,
      settings: ref.watch(timescaleSettingsProvider),
      ageTop: ageTop,
    );
  }

  // Timescale columns behind a dated tree, when shading is on.
  TreeShadeBuilder? _timescaleShades() {
    // Only dated trees read the timescale.
    final double? ageTop = treeAgeTop(_controller);
    if (ageTop == null) return null;
    final TimescaleChart? chart = ref.watch(timescaleChartProvider).value;
    final TimescaleSettings settings = ref.watch(timescaleSettingsProvider);
    if (chart == null || !settings.shading) return null;
    final Color background = Theme.of(context).colorScheme.surface;
    return (xMin, xMax, treeWidth) => timescaleShades(
          chart: chart,
          settings: settings,
          ageTop: ageTop,
          xMin: xMin,
          xMax: xMax,
          treeWidth: treeWidth,
          background: background,
        );
  }

  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    if (_isDensity && _density != null) return _densityShortcuts(_density!);
    final TreeViewController c = _selected;
    final int page = _vertical.hasClients
        ? math.max(
            1,
            _vertical.position.viewportDimension ~/ _rowHeight - 1,
          )
        : 10;
    return {
      viewerSettingsShortcut:
          ref.read(treeViewStyleProvider.notifier).toggleSettings,
      const SingleActivator(LogicalKeyboardKey.escape): c.clearSelection,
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
      // Enter edits a selected tip's name and folds clades.
      const SingleActivator(LogicalKeyboardKey.enter): () =>
          c.selectedTipFileName != null ? _editTipName() : c.toggleFold(),
      const SingleActivator(LogicalKeyboardKey.f2): _editTipName,
      const SingleActivator(LogicalKeyboardKey.keyD): () {
        if (widget.path != null && (widget.treeCount ?? 0) > 1) {
          _setDensity(!_isDensity);
        }
      },
      const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
      const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
      const SingleActivator(LogicalKeyboardKey.equal,
          control: true, shift: true): () => _stepRows(1),
      const SingleActivator(LogicalKeyboardKey.equal, meta: true, shift: true):
          () => _stepRows(1),
      const SingleActivator(LogicalKeyboardKey.minus,
          control: true, shift: true): () => _stepRows(-1),
      const SingleActivator(LogicalKeyboardKey.minus, meta: true, shift: true):
          () => _stepRows(-1),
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
      const SingleActivator(LogicalKeyboardKey.keyT): _rotate,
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
    // Zoom and tree width both stretch the tree; hold its anchor in place.
    if (_controller.stretch != _shownZoom) {
      final double from = _shownZoom;
      final double? anchorX = _controller.zoomAnchorX;
      // Read now: zooming out clamps the offset during the next layout.
      final double pixels = _horizontal.hasClients ? _horizontal.offset : 0;
      _shownZoom = _controller.stretch;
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
    // The scale bar has room above the first row, or covers the bottom of
    // the view.
    final bool isBarTop = ref.read(treeViewStyleProvider).scaleBarTop;
    final double space = _barSpace;
    final double top = (isBarTop ? space : 0) + row * _rowHeight;
    final double bottom = top + _rowHeight + (isBarTop ? 0 : space);
    double? target;
    if (top < position.pixels) {
      target = top - (isBarTop ? space : 0);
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
    final double moved = inset + (content - inset) * _controller.stretch / from;
    _horizontal.jumpTo((moved - x).clamp(0, position.maxScrollExtent));
  }

  double get _rowHeight => ref.read(treeViewStyleProvider).rowHeight;

  void _stepRows(int step) =>
      _setRowHeight(_rowHeight + step * treeRowHeightStep);

  // Sets the row height, keeping the row at viewport y [anchorY], or the
  // middle of the view, in place.
  void _setRowHeight(double height, {double? anchorY}) {
    final double old = _rowHeight;
    ref.read(treeViewStyleProvider.notifier).setRowHeight(height);
    final double next = _rowHeight;
    if (next == old || !_vertical.hasClients) return;
    // Read now: shorter rows clamp the offset during the next layout.
    final double pixels = _vertical.offset;
    final double y = anchorY ?? _vertical.position.viewportDimension / 2;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_vertical.hasClients) return;
      final ScrollPosition position = _vertical.position;
      final double target = (pixels + y) * next / old - y;
      _vertical.jumpTo(target.clamp(0, position.maxScrollExtent));
    });
  }

  // Room the scale bar takes at the bottom of the view.
  double get _barSpace => _controller.cladogram
      ? 0
      : scaleBarSpace(
          ref.read(treeViewStyleProvider),
          TreeCanvasStyle.of(Theme.of(context)),
          MediaQuery.textScalerOf(context),
        );

  // Rows as tall as fits every row in the view above the scale bar, within
  // the allowed range.
  // Row height that fits every row in the view, or the current height
  // before the view has a size.
  double _fittedRowHeight() {
    if (!_vertical.hasClients || _controller.rowCount == 0) return _rowHeight;
    final double view = _vertical.position.viewportDimension - _barSpace;
    return (view / _controller.rowCount)
        .clamp(treeRowHeightFloor, treeRowHeightMax)
        .toDouble();
  }

  void _fitHeight() {
    if (!_vertical.hasClients || _controller.rowCount == 0) return;
    ref.read(treeViewStyleProvider.notifier).setRowHeight(_fittedRowHeight());
    _vertical.jumpTo(0);
  }

  Future<void> _root(TreeRootAction action) async {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final TreeCompareController? compare = _compare;
    final String? error =
        compare == null ? _controller.root(action) : await compare.root(action);
    if (error == null) return;
    messenger?.showSnackBar(SnackBar(content: Text(error)));
  }

  // Keys of the density tree: zoom, fit, clear the highlight, and back to
  // one tree.
  Map<ShortcutActivator, VoidCallback> _densityShortcuts(
    TreeDensityController d,
  ) =>
      {
        viewerSettingsShortcut:
            ref.read(treeViewStyleProvider.notifier).toggleSettings,
        const SingleActivator(LogicalKeyboardKey.keyD): () =>
            _setDensity(false),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (d.highlight case final int g) d.toggleHighlight(g);
        },
        const SingleActivator(LogicalKeyboardKey.equal): () => d.zoomBy(1),
        const SingleActivator(LogicalKeyboardKey.minus): () => d.zoomBy(-1),
        const SingleActivator(LogicalKeyboardKey.digit0): d.fit,
        const SingleActivator(LogicalKeyboardKey.equal, control: true): () =>
            d.zoomBy(1),
        const SingleActivator(LogicalKeyboardKey.equal, meta: true): () =>
            d.zoomBy(1),
        const SingleActivator(LogicalKeyboardKey.minus, control: true): () =>
            d.zoomBy(-1),
        const SingleActivator(LogicalKeyboardKey.minus, meta: true): () =>
            d.zoomBy(-1),
        const SingleActivator(LogicalKeyboardKey.digit0, control: true): d.fit,
        const SingleActivator(LogicalKeyboardKey.digit0, meta: true): d.fit,
      };

  // Draws every tree of the file at once, or one tree again.
  void _setDensity(bool on) {
    if (on == _isDensity) return;
    if (on && _density == null) {
      final String? path = widget.path;
      if (path == null) return;
      _density = TreeDensityController(
        path: path,
        loader: widget.densityLoader,
      )..load();
    }
    if (on) {
      _compare?.dispose();
      _compare = null;
    }
    setState(() {
      _isDensity = on;
      _isFromDensity = false;
    });
    _canvasFocus.requestFocus();
  }

  // Opens a tree picked in the density legend, as a single tree.
  void _openTreeFromDensity(int index) {
    setState(() {
      _isDensity = false;
      _isFromDensity = true;
    });
    _openTree(index);
  }

  /// Phones set the density tree from a sheet.
  Future<void> _showDensitySheet() async {
    final TreeDensityController? density = _density;
    if (density == null) return;
    await showResponsiveSheet<void>(
      context: context,
      builder: (sheetContext) => SheetContent(
        title: 'Density settings',
        hasDone: true,
        child: TreeDensityControls(
          controller: density,
          isStacked: true,
          onOpenTree: (index) {
            Navigator.of(sheetContext).pop();
            _openTreeFromDensity(index);
          },
        ),
      ),
    );
  }

  // Edits the selected tip's name; does nothing for clades.
  Future<void> _editTipName() async {
    if (_isDensity) return;
    await showTipNameSheet(context, _selected);
    if (mounted) _canvasFocus.requestFocus();
  }

  // Asks how to save, then saves the tree as shown.
  Future<void> _save() async {
    final String? path = widget.path;
    if (path == null || _isDensity) return;
    final TreeSource source = _controller.source;
    final TreeSaveRequest? request = await showTreeSaveSheet(
      context,
      path: path,
      sourceFormat: source.sourceFormat,
      formats: source.saveFormats(),
      treeCount: widget.treeCount,
    );
    if (request == null || !mounted) return;
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final String? error = await _controller.save(
      request.path,
      request.format,
      allTrees: request.allTrees,
      isOverwrite: request.isOverwrite,
    );
    messenger?.showSnackBar(SnackBar(
      content: Text(error == null
          ? 'Saved to ${p.basename(request.path)}'
          : 'Failed saving: $error'),
    ));
  }

  // Asks how to export, then draws the tree as shown as a figure.
  Future<void> _exportFigure() async {
    final String? path = widget.path;
    if (path == null || _isDensity || _isExporting) return;
    setState(() => _isExporting = true);
    try {
      await _askAndExportFigure(path);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _askAndExportFigure(String path) async {
    final ThemeData theme = Theme.of(context);
    // Side by side, the figure draws both trees with their lines.
    final TreeCompareController? tangle =
        _compare?.view == TreeCompareView.sideBySide ? _compare : null;
    final List<int> colors = tangle == null ? const [] : _linkColors(tangle);
    final bool isRectangular =
        ref.read(treeViewStyleProvider).shape == TreeViewShape.rectangular;
    final TreeFigureSettings sizeSettings =
        _figureSettings(theme, ref.read(treeViewStyleProvider));
    final FigureSize? size = tangle == null
        ? await _controller.figureSize(sizeSettings)
        : await tangle.figureSize(sizeSettings, colors: colors);
    if (!mounted) return;
    final FigureRequest? request = await showFigureSheet(
      context,
      name: figureStem(path),
      directory: p.dirname(path),
      isDark: theme.brightness == Brightness.dark,
      background: switch (ref.read(treeViewStyleProvider).background) {
        final int color => Color(color),
        null => null,
      },
      showAxisLabel: true,
      note: tangle != null
          ? 'Figures draw both trees with their lines.'
          : isRectangular
              ? null
              : 'Figures draw the tree rectangular.',
      size: size,
      onAddToFigure: (title, axisLabel) =>
          _addToFigure(title, axisLabel, tangle: tangle, colors: colors),
    );
    if (request == null || !mounted) return;
    final TreeViewStyle style = ref.read(treeViewStyleProvider);
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final TreeFigureSettings settings = _figureSettings(
      theme,
      style,
      title: request.title,
      axisLabel: request.axisLabel,
    );
    await runFigureExport(messenger, request.path, (exportId) async {
      final String? error = tangle == null
          ? await _controller.exportFigure(
              request.path,
              settings: settings,
              options: request.options,
              exportId: exportId,
            )
          : await tangle.exportFigure(
              request.path,
              settings: settings,
              options: request.options,
              colors: colors,
              exportId: exportId,
            );
      return (path: request.path, error: error);
    });
  }

  // Line colors as the side-by-side view draws them. Lines in the theme
  // color get [figureLineColor], so the figure picks one for its theme.
  List<int> _linkColors(TreeCompareController compare) {
    final TreeCanvasStyle style = TreeCanvasStyle.of(Theme.of(context));
    return compare.linkColors(
      plain: figureLineColor,
      moved: style.conflict.toARGB32(),
    );
  }

  TreeFigureSettings _figureSettings(
    ThemeData theme,
    TreeViewStyle style, {
    String? title,
    String? axisLabel,
    TreeViewController? tree,
  }) {
    return treeFigureSettings(
      style,
      colormap: ref.read(heatmapColormapProvider),
      barColor: _barColor(theme.colorScheme, style.barColor).toARGB32(),
      title: title,
      axisLabel: axisLabel,
      legend: treeViewFigureLegend(
        tree ?? _controller,
        style,
        fileName: widget.fileName,
      ),
    );
  }

  // Adds the tree as shown to the figure tray; with [tangle], both trees
  // with their lines in [colors].
  Future<void> _addToFigure(
    String title,
    String? axisLabel, {
    TreeCompareController? tangle,
    List<int> colors = const [],
  }) async {
    final ThemeData theme = Theme.of(context);
    final TreeViewStyle style = ref.read(treeViewStyleProvider);
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final NavigatorState navigator = Navigator.of(context);
    final TreeFigureSettings settings = _figureSettings(
      theme,
      style,
      title: title,
      axisLabel: axisLabel,
    );
    final ({String? source, String? error}) result = tangle == null
        ? await _controller.figureSource(
            settings: settings,
            clade: _isEditing ? widget.editTarget?.source?.clade : null,
          )
        : await tangle.figureSource(settings: settings, colors: colors);
    if (!mounted) return;
    // Leaving now has nothing more to update.
    if (result.source case final String json when _isEditing) {
      _editStart = FigureSource.parse(json);
    }
    addToFigureTray(
      ref,
      messenger: messenger,
      navigator: navigator,
      json: result.source,
      error: result.error,
    );
  }

  // Adds the tree as shown without asking, or updates the edited panel.
  Future<void> _addShownToComposer() {
    final TreeCompareController? tangle =
        _compare?.view == TreeCompareView.sideBySide ? _compare : null;
    final FigureSource? edited = _isEditing ? widget.editTarget?.source : null;
    return _addToFigure(
      edited?.treeTitle ?? '',
      edited?.treeAxisLabel,
      tangle: tangle,
      colors: tangle == null ? const [] : _linkColors(tangle),
    );
  }

  // Adds the selected clade alone, always as a new tree.
  Future<void> _addCladeToComposer() async {
    final TreeViewController tree = _selected;
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final List<String> tips = tree.selectedClade;
    if (tips.isEmpty) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Select one clade with named tips')),
      );
      return;
    }
    final NavigatorState navigator = Navigator.of(context);
    final ({String? source, String? error}) result = await tree.figureSource(
      settings: _figureSettings(
        Theme.of(context),
        ref.read(treeViewStyleProvider),
        tree: tree,
      ),
      clade: tips,
    );
    if (!mounted) return;
    addToFigureTray(
      ref,
      messenger: messenger,
      navigator: navigator,
      json: result.source,
      error: result.error,
      isNew: true,
    );
  }

  bool get _isEditing =>
      widget.editTarget != null &&
      ref.read(figureEditTargetProvider) == widget.editTarget;

  // What the edited panel draws when updated now. Null source and error
  // when its two trees are no longer compared.
  Future<({String? source, String? error})> _editedSource() async {
    final FigureEditTarget target = widget.editTarget!;
    final TreeFigureSettings settings = _figureSettings(
      Theme.of(context),
      ref.read(treeViewStyleProvider),
      title: target.source?.treeTitle,
      axisLabel: target.source?.treeAxisLabel,
    );
    if (target.comparison == null) {
      return _controller.figureSource(
        settings: settings,
        clade: target.source?.clade,
      );
    }
    final TreeCompareController? compare = _compare;
    if (compare == null) return (source: null, error: null);
    return compare.figureSource(
      settings: settings,
      colors: _linkColors(compare),
    );
  }

  // Remembers what the panel would draw before any edit.
  Future<void> _markEditStart() async {
    if (!mounted || !_isEditing) return;
    final String? json = (await _editedSource()).source;
    if (mounted && json != null) _editStart ??= FigureSource.parse(json);
  }

  // Updates the edited panel if anything changed, then leaves the viewer.
  Future<void> _leaveEdit() async {
    if (_isLeaving) return;
    _isLeaving = true;
    final FigureEditTarget target = widget.editTarget!;
    final FigureSource? start = _editStart;
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    // Buttons of earlier messages act on the viewer.
    messenger?.hideCurrentSnackBar();
    try {
      if (start == null) return;
      final ({String? source, String? error}) result = await _editedSource();
      if (!mounted) return;
      final String? json = result.source;
      // Files saved since the panel was drawn count as a change.
      final bool isChanged = json == null ||
          !start.sameAs(FigureSource.parse(json)) ||
          start.hasNewerFileThan(target.source);
      if (!isChanged) return;
      updateFigurePanel(
        ref,
        messenger: messenger,
        target: target,
        json: json,
        error: result.error,
      );
    } finally {
      if (mounted) navigator.pop();
    }
  }

  // Node bar color as the canvas draws it; bars that follow branch colors
  // use the primary color in figures.
  Color _barColor(ColorScheme scheme, TreeBarColor color) => switch (color) {
        TreeBarColor.primary || TreeBarColor.branch => scheme.primary,
        TreeBarColor.secondary => scheme.secondary,
        TreeBarColor.tertiary => scheme.tertiary,
        TreeBarColor.error => scheme.error,
      };

  void _rotate() {
    final String? error = _selected.rotate();
    if (error == null) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(error)));
  }

  // Asks for a second tree and an optional tip link table, then compares.
  Future<void> _startCompare() async {
    final TreeCompareFiles? files = await showTreeCompareSheet(context);
    if (files == null || !mounted) return;
    await _compareWith(files.tree, tipLinks: files.tipLinks);
  }

  // Compares the open tree with tree [index] of the file at [path].
  Future<void> _compareWith(
    String path, {
    int index = 0,
    String? tipLinks,
    bool untangle = true,
    bool isEditStart = false,
  }) async {
    final TreeViewController primary = _controller;
    try {
      final TreeViewData data = await widget.compareLoader(path, index);
      // Another tree may have opened meanwhile.
      if (!mounted || !identical(primary, _controller)) {
        data.source.dispose();
        return;
      }
      final TreeViewController secondary = _controllerFor(
        data.source,
        panelSettings:
            isEditStart ? widget.editTarget?.source?.rightTreeSettings : null,
      );
      final TreeCompareController compare = TreeCompareController(
        primary: _controller,
        secondary: secondary,
        secondaryName: p.basename(path),
        associationPath: tipLinks,
        untangle: untangle,
        source: widget.compareSource,
      )..addListener(_onCompareChanged);
      if (!mounted) {
        compare.dispose();
        return;
      }
      _compare?.dispose();
      setState(() => _compare = compare);
      await compare.refresh();
      final String? error = compare.error;
      if (error != null && mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(error)));
      }
      if (isEditStart) await _markEditStart();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Could not open ${p.basename(path)}: $e')));
    }
  }

  // Selection and settings of the compared tree show in the toolbar.
  void _onCompareChanged() {
    if (mounted) setState(() {});
  }

  void _closeCompare() {
    final TreeCompareController? compare = _compare;
    if (compare == null) return;
    _compare = null;
    compare.dispose();
    if (mounted) setState(() {});
  }

  void _openTree(int index) {
    final int? count = widget.treeCount;
    if (index < 0 || (count != null && index >= count)) return;
    widget.onOpenTree?.call(index);
  }

  // Swaps the phone header's controls for the find field.
  void _startFind() {
    setState(() => _isFinding = true);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _findFocus.requestFocus();
    });
  }

  // Clears the search and brings the phone header's controls back.
  void _closeFind() {
    _find.clear();
    _findFocus.unfocus();
    setState(() => _isFinding = false);
    _onFind('');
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
    final TreeViewController tree = _selected;
    if (!tree.isSelected) return;
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final TreeNodeInfo? info = tree.cursorInfo;
    final String? newick = await tree.source.subtreeNewick(tree.cursor);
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
