import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/file_error_view.dart';
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/alignment/alignment_axes.dart';
import 'package:segui/screens/viewers/alignment/alignment_edit.dart';
import 'package:segui/screens/viewers/alignment/alignment_files.dart';
import 'package:segui/screens/viewers/alignment/alignment_grid.dart';
import 'package:segui/screens/viewers/alignment/alignment_overview.dart';
import 'package:segui/screens/viewers/alignment/alignment_partitions.dart';
import 'package:segui/screens/viewers/alignment/alignment_toolbar.dart';
import 'package:segui/screens/viewers/alignment/window_sidebar.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/keyboard.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/alignment_edit.dart';
import 'package:segui/services/viewers/alignment_files.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/services/providers/viewer_format.dart';
import 'package:segui/services/viewers/inspector.dart';

final NumberFormat _siteFormat = NumberFormat('#,###');

/// How long the display settings take to open or close.
const Duration _settingsDuration = Duration(milliseconds: 200);

/// Colored, zoomable view of a FASTA, NEXUS, or PHYLIP file. With
/// [siblings], such as the other files of the list it was opened from, the
/// app bar steps between them and a file list can be shown beside the
/// viewer. Display settings carry over between files.
class AlignmentFileView extends ConsumerStatefulWidget {
  const AlignmentFileView({
    super.key,
    required this.file,
    this.siblings = const [],
  });

  final File file;
  final Iterable<File> siblings;

  @override
  ConsumerState<AlignmentFileView> createState() => _AlignmentFileViewState();
}

class _AlignmentFileViewState extends ConsumerState<AlignmentFileView> {
  late AlignmentFileList _files = _collectFiles();
  late int _index = _files.indexOf(widget.file);

  @override
  void didUpdateWidget(covariant AlignmentFileView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Siblings can arrive after the viewer opens; keep the shown file.
    if (oldWidget.siblings != widget.siblings) {
      final File shown = _files.files[_index];
      _files = _collectFiles();
      _index = math.max(0, _files.indexOf(shown));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watching keeps the settings alive while the next file loads.
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    final File file = _files.files[_index];
    final bool hasOtherFiles = _files.length > 1;
    final bool isCompact = isPhoneScreen(context);
    final bool showFileList =
        hasOtherFiles && settings.showFileList && !isCompact;
    final bool isEdited = ref.watch(
      alignmentEditProvider(file.path).select((s) => s?.isEdited ?? false),
    );
    return PopScope(
      canPop: !isEdited,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final NavigatorState navigator = Navigator.of(context);
        if (await _confirmLeave() && mounted) navigator.pop();
      },
      child: CallbackShortcuts(
        bindings: {
          viewerSettingsShortcut:
              ref.read(alignmentViewSettingsProvider.notifier).toggleSettings,
          if (hasOtherFiles) ...{
            const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
                _select(_files.step(_index, -1)),
            const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true):
                () => _select(_files.step(_index, 1)),
          },
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            appBar: AppBar(
              title: Text(p.basename(file.path)),
              backgroundColor: getSEGULBackgroundColor(context),
              actions: [
                ViewerActions(
                  file: file,
                  guideUrl: alignmentViewerGuideUrl,
                  kind: FileContentKind.alignment,
                  format: ref.watch(viewerFormatProvider)[file.path],
                ),
              ],
            ),
            backgroundColor: getSEGULBackgroundColor(context),
            body: ColorVisionFilter(
                child: SafeArea(
              child: Padding(
                // Phones keep more of the screen for the grid.
                padding: EdgeInsets.all(
                    isCompact ? SeguiSpacing.sm : SeguiSpacing.xl),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showFileList) ...[
                      SizedBox(
                        width: SeguiAlignmentLayout.fileList,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              // A Material panel, so list tiles keep their ink
                              // and color.
                              child: OutlinedPanel(
                                child: AlignmentFileRail(
                                  files: _files,
                                  index: _index,
                                  onSelected: _select,
                                ),
                              ),
                            ),
                            // Ends level with the status line under the grid.
                            const AlignmentFileHint(),
                          ],
                        ),
                      ),
                      const SizedBox(width: SeguiPanelGap.regular),
                    ],
                    Expanded(
                      child: AlignmentViewBody(
                        key: ValueKey(file.path),
                        path: file.path,
                        leading: hasOtherFiles
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: AlignmentFileSwitcher(
                                      files: _files,
                                      index: _index,
                                      onSelected: _select,
                                    ),
                                  ),
                                  const SizedBox(
                                    height: SeguiControlSize.iconMedium,
                                    child: VerticalDivider(
                                      width: SeguiSpacing.sm,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: settings.showFileList && !isCompact
                                        ? 'Hide file list'
                                        : 'Show file list',
                                    visualDensity: controlDensity(context),
                                    isSelected: showFileList,
                                    icon: const Icon(Icons.list_rounded),
                                    selectedIcon:
                                        const Icon(Icons.playlist_play_rounded),
                                    onPressed: isCompact
                                        ? _showFileSheet
                                        : ref
                                            .read(alignmentViewSettingsProvider
                                                .notifier)
                                            .toggleFileList,
                                  ),
                                ],
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            )),
          ),
        ),
      ),
    );
  }

  AlignmentFileList _collectFiles() {
    return AlignmentFileList(
      widget.file,
      widget.siblings,
      order: ref.read(fileOrderProvider),
    );
  }

  /// Opens the file at [index]. Sequence selections and the window belong
  /// to one file, so they reset.
  Future<void> _select(int index) async {
    if (index == _index) return;
    if (!await _confirmLeave() || !mounted) return;
    ref.read(alignmentRowSelectionProvider.notifier).clear();
    ref.read(alignmentSiteSelectionProvider.notifier).clear();
    ref.read(alignmentViewSettingsProvider.notifier).setWindow(0);
    setState(() => _index = index);
  }

  /// Whether the shown file can be left: it has no unsaved edits, or they
  /// were saved or discarded.
  Future<bool> _confirmLeave() async {
    final String path = _files.files[_index].path;
    final AlignmentEditState? edit = ref.read(alignmentEditProvider(path));
    if (edit == null || !edit.isEdited) return true;
    final AlignmentDiscardChoice? choice =
        await showDialog<AlignmentDiscardChoice>(
      context: context,
      builder: (context) => const AlignmentDiscardDialog(),
    );
    if (choice == null || !mounted) return false;
    if (choice == AlignmentDiscardChoice.discard) return true;
    final AlignmentViewData? data = ref.read(alignmentViewProvider(path)).value;
    if (data == null) return false;
    try {
      await ref
          .read(alignmentEditProvider(path).notifier)
          .apply(() => data.residues.save());
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(alignmentEditError(e))),
        );
      }
      return false;
    }
  }

  // Narrow screens show the file list as a sheet that closes on a pick.
  Future<void> _showFileSheet() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: SeguiSheetLayout.listHeight,
        child: SafeArea(
          top: false,
          child: AlignmentFileRail(
            files: _files,
            index: _index,
            width: double.infinity,
            onSelected: (index) {
              Navigator.of(context).pop();
              _select(index);
            },
          ),
        ),
      ),
    );
  }
}

class AlignmentViewBody extends ConsumerWidget {
  const AlignmentViewBody({super.key, required this.path, this.leading});

  final String path;

  /// Shown at the start of the header, such as the file switcher. Stays in
  /// place while the file loads.
  final Widget? leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<AlignmentViewData> data =
        ref.watch(alignmentViewProvider(path));
    final Widget? leading = this.leading;
    return data.when(
      data: (data) => data.rowCount == 0
          ? const Center(child: Text('This file has no sequences.'))
          : AlignmentExplorer(
              fileName: p.basename(path),
              path: path,
              data: data,
              leading: leading,
            ),
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Keeps the file switcher in place while the file loads.
          if (leading != null) _LeadingHeader(child: leading),
          const Expanded(child: FileLoadingIndicator()),
        ],
      ),
      error: (error, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Keeps the file switcher, so other files can still be opened.
          if (leading != null) _LeadingHeader(child: leading),
          Expanded(
            child: FileErrorView(
              file: File(path),
              error: error,
              content: 'an alignment',
              onRetry: () => ref.invalidate(alignmentDataProvider(path)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Header panel holding only [child], such as the file switcher, while the
/// file loads or after it fails.
class _LeadingHeader extends StatelessWidget {
  const _LeadingHeader({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return OutlinedPanel(
      padding: const EdgeInsets.all(SeguiSpacing.lg),
      child: Align(alignment: Alignment.centerLeft, child: child),
    );
  }
}

/// Toolbars, overview, window list, and grid of a loaded alignment.
class AlignmentExplorer extends ConsumerStatefulWidget {
  const AlignmentExplorer({
    super.key,
    required this.fileName,
    required this.data,
    this.path,
    this.leading,
  });

  final String fileName;
  final AlignmentViewData data;

  /// File the alignment was opened from. Partition files can be loaded for
  /// it when given.
  final String? path;

  /// Shown at the start of the header in place of the file name.
  final Widget? leading;

  @override
  ConsumerState<AlignmentExplorer> createState() => _AlignmentExplorerState();
}

class _AlignmentExplorerState extends ConsumerState<AlignmentExplorer> {
  final ScrollController _horizontal = ScrollController();
  final ScrollController _vertical = ScrollController();
  final ValueNotifier<AlignmentCell?> _hover = ValueNotifier(null);
  final ValueNotifier<AlignmentCell?> _selection = ValueNotifier(null);
  final TextEditingController _siteController = TextEditingController();

  /// What the last edit did, shown in the edit bar.
  final ValueNotifier<String?> _editNote = ValueNotifier(null);

  /// Partition at the left edge of the grid, or the last one before it.
  final ValueNotifier<int?> _partition = ValueNotifier(null);
  _ScrollTarget? _pending;
  RowSelection? _orderSelection;
  AlignmentViewData? _orderData;

  // Edits of an alignment shown without a file, as in tests; with a file,
  // the edited alignment comes in as [AlignmentExplorer.data].
  AlignmentEditState? _localEdit;
  AlignmentViewData? _localData;

  /// Cell size when the current pinch began.
  double _pinchStartSize = SeguiAlignmentLayout.cellDefault;
  List<int> _order = const [];

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onEditKey);
    _horizontal.addListener(_syncWindow);
    if (_data.hasPartitions) _partition.value = 0;
  }

  @override
  void didUpdateWidget(AlignmentExplorer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.data.partitions, widget.data.partitions)) {
      // Partitions loaded from a file or edited replace the old ones.
      _partition.value = widget.data.hasPartitions ? _partitionAtLeft() : null;
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onEditKey);
    _horizontal.dispose();
    _vertical.dispose();
    _hover.dispose();
    _selection.dispose();
    _siteController.dispose();
    _editNote.dispose();
    _partition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    ref.listen(alignmentViewSettingsProvider, _keepCenter);
    ref.watch(alignmentEditProvider(_editKey));
    final RowSelection rowSelection = ref.watch(alignmentRowSelectionProvider);
    final SiteSelection siteSelection =
        ref.watch(alignmentSiteSelectionProvider);
    final AlignmentViewData data = _data;
    final bool isEditing = settings.isEditing;
    final AlignmentEditActions editActions = _editActions;
    final List<int> order = _orderOf(rowSelection);
    final AlignmentSiteRange siteRange = _siteRange;
    final bool isCompact = isPhoneScreen(context);
    final bool showWindowList = settings.showWindowList && !isCompact;
    final double nameWidth = settings.nameWidth ??
        (isCompact
            ? SeguiAlignmentLayout.nameColumnCompact
            : SeguiAlignmentLayout.nameColumn);
    final bool isTranslated = data.isDna && settings.translation.isOn;
    final AlignmentOverviewMode overviewMode =
        !data.isDna && settings.overviewMode == AlignmentOverviewMode.stops
            ? AlignmentOverviewMode.residues
            : settings.overviewMode;
    final AlignmentCodonSettings codonSettings = settings.codonSettings;
    final List<int>? stopCounts = isTranslated && settings.stopsInNames
        ? ref
            .watch(alignmentStopSummaryProvider(
              (data: data, settings: codonSettings),
            ))
            .value
            ?.perRow
        : null;
    final AlignmentOverview overview = AlignmentOverview(
      data: data,
      rowOrder: order,
      selectedRows: rowSelection.rows,
      siteRange: siteRange,
      cellSize: settings.cellSize,
      rowHeight: settings.rowHeight,
      horizontalController: _horizontal,
      verticalController: _vertical,
      onJump: (site, row) => _goToSite(site, row: row),
      mode: overviewMode,
      codonSettings: data.isDna ? codonSettings : null,
      height: isCompact
          ? SeguiAlignmentLayout.overviewCompact
          : SeguiAlignmentLayout.overview,
    );
    final AlignmentStatusBar status = AlignmentStatusBar(
      data: data,
      siteRange: siteRange,
      cellSize: settings.cellSize,
      horizontalController: _horizontal,
      hover: _hover,
      selection: _selection,
      codonSettings: isTranslated ? codonSettings : null,
      isTouch: isCompact,
    );
    final WindowSidebar windowList = WindowSidebar(
      data: data,
      windowSize: settings.windowSizeFor(data.length),
      currentWindow: settings.window,
      onSelected: _goToWindow,
    );
    final Widget gridPanel = OutlinedPanel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showWindowList) ...[
            AlignmentSideList(
              data: data,
              windows: windowList,
              partitions: PartitionSidebar(
                data: data,
                current: _partition,
                onSelected: _goToPartition,
              ),
            ),
            const VerticalDivider(width: SeguiStroke.thin),
          ],
          Expanded(
            child: Column(
              children: [
                if (data.hasPartitions)
                  _GridHeaderRow(
                    nameWidth: nameWidth,
                    label: 'Partitions',
                    child: AlignmentPartitionTrack(
                      index: data.partitionIndex,
                      controller: _horizontal,
                      siteRange: siteRange,
                      cellSize: settings.cellSize,
                      current: _partition,
                      onSelected: _goToPartition,
                    ),
                  ),
                _GridHeaderRow(
                  nameWidth: nameWidth,
                  child: AlignmentRuler(
                    controller: _horizontal,
                    siteRange: siteRange,
                    cellSize: settings.cellSize,
                    selectedSites:
                        isEditing ? siteSelection : const SiteSelection(),
                    onSiteTap: isEditing
                        ? (site, {required extend, required toggle}) => ref
                            .read(alignmentSiteSelectionProvider.notifier)
                            .tap(
                              site,
                              extend: extend,
                              toggle: toggle || isCompact,
                            )
                        : null,
                  ),
                ),
                const Divider(height: SeguiStroke.thin),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Ends level with the grid, above its scrollbar lane.
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: SeguiControlSize.scrollbarGutter,
                        ),
                        child: AlignmentNames(
                          names: data.names,
                          rowOrder: order,
                          selectedRows: rowSelection.rows,
                          controller: _vertical,
                          rowHeight: settings.rowHeight,
                          width: nameWidth,
                          selection: _selection,
                          stopCounts: stopCounts,
                          onRowTap: (row, {required extend, required toggle}) =>
                              _rowSelectionNotifier.tap(
                            row,
                            order,
                            extend: extend,
                            // Phones have no keys to hold, so taps add
                            // and remove names.
                            toggle: toggle || isCompact,
                          ),
                        ),
                      ),
                      AlignmentNameDivider(
                        onDrag: (dx) => _notifier.setNameWidth(nameWidth + dx),
                        onReset: _notifier.resetNameWidth,
                      ),
                      Expanded(
                        child: AlignmentGrid(
                          data: data,
                          rowOrder: order,
                          selectedRows: rowSelection.rows,
                          selectedSites:
                              isEditing ? siteSelection : const SiteSelection(),
                          siteRange: siteRange,
                          cellSize: settings.cellSize,
                          rowHeight: settings.rowHeight,
                          colorMode: settings.colorMode,
                          showLetters: settings.showLetters,
                          windowSize: settings.windowSizeFor(data.length),
                          showWindowBoundaries: true,
                          partitionStarts: data.partitionIndex.starts,
                          translation: settings.translation,
                          codonSettings: codonSettings,
                          stopsOnly: settings.stopsOnly,
                          horizontalController: _horizontal,
                          verticalController: _vertical,
                          hover: _hover,
                          selection: _selection,
                          onZoom: _zoom,
                          onPinchStart: () =>
                              _pinchStartSize = _settings.cellSize,
                          onPinch: (scale) =>
                              _notifier.setCellSize(_pinchStartSize * scale),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (isCompact) {
      // Nothing outside the grid scrolls, so every drag moves the residues.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedPanel(
            padding: const EdgeInsets.fromLTRB(
              SeguiSpacing.md,
              SeguiSpacing.xxs,
              SeguiSpacing.xxs,
              SeguiSpacing.xxs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AlignmentPhoneHeader(
                  leading: widget.leading,
                  onShowWindows: _showWindowSheet,
                  onShowSettings: _showSettingsSheet,
                ),
                // Folding the overview leaves the view more room.
                AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : _settingsDuration,
                  curve: Curves.easeInOut,
                  alignment: Alignment.topCenter,
                  child: settings.showSettings
                      ? Padding(
                          padding: const EdgeInsets.only(
                            right: SeguiSpacing.sm,
                            bottom: SeguiSpacing.sm,
                          ),
                          child: overview,
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
          const SizedBox(height: SeguiPanelGap.compact),
          Expanded(child: gridPanel),
          Padding(
            padding: const EdgeInsets.only(left: SeguiSpacing.md),
            child: SizedBox(
              height: SeguiControlSize.touchTarget,
              child: Row(
                children: [
                  Expanded(child: status),
                  if (isEditing)
                    TextButton.icon(
                      icon: Badge(
                        isLabelVisible: data.isEdited,
                        smallSize: SeguiSpacing.sm,
                        child: const Icon(
                          Icons.edit_outlined,
                          size: SeguiControlSize.iconSmall,
                        ),
                      ),
                      label: const Text('Edit'),
                      onPressed: _showEditSheet,
                    )
                  else if (!rowSelection.isEmpty)
                    TextButton.icon(
                      icon: const Icon(
                        Icons.checklist_rounded,
                        size: SeguiControlSize.iconSmall,
                      ),
                      label: Text(
                        '${_siteFormat.format(rowSelection.rows.length)} '
                        'selected',
                      ),
                      onPressed: _showSelectionSheet,
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return CustomScrollView(
      // The grid and window list scroll on their own. This only scrolls the
      // header away when the window is too short for it and the grid, so it
      // draws no scrollbar over the grid's own.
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
                AlignmentHeaderBar(
                  fileName: widget.fileName,
                  data: data,
                  leading: widget.leading,
                  canShowWindowList: true,
                  siteController: _siteController,
                  onGoToSite: _goToText,
                  onGoToPartition: _goToPartition,
                  onLoadPartitions:
                      widget.path == null ? null : _loadPartitions,
                  onSave: _save,
                  partitionNavigator: data.hasPartitions
                      ? AlignmentPartitionNavigator(
                          data: data,
                          current: _partition,
                          onSelected: _goToPartition,
                        )
                      : null,
                ),
                // Hiding the settings leaves the grid more room.
                AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : _settingsDuration,
                  curve: Curves.easeInOut,
                  alignment: Alignment.topCenter,
                  child: settings.showSettings
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: SeguiSpacing.md),
                            const Divider(height: SeguiStroke.thin),
                            const SizedBox(height: SeguiSpacing.md),
                            AlignmentToolbar(
                              data: data,
                              onPrevious: () =>
                                  _goToWindow(settings.window - 1),
                              onNext: () => _goToWindow(settings.window + 1),
                              onStepStop: _stepStop,
                              editActions: editActions,
                              editNote: _editNote,
                            ),
                            const SizedBox(height: SeguiSpacing.lg),
                            overview,
                            const SizedBox(height: SeguiSpacing.sm),
                            AlignmentLegend(
                              isDna: data.isDna,
                              isTranslated: isTranslated,
                              overviewMode: overviewMode,
                            ),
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
                SeguiAlignmentLayout.gridMin,
                constraints.viewportMainAxisExtent -
                    constraints.precedingScrollExtent,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: SeguiPanelGap.regular),
                  Expanded(child: gridPanel),
                  // The text sits at the bottom, level with the file list's
                  // bottom edge, inset like the panels' content.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SeguiSpacing.lg,
                      SeguiSpacing.xs,
                      SeguiSpacing.lg,
                      0,
                    ),
                    child: Wrap(
                      spacing: SeguiSpacing.lg,
                      runSpacing: SeguiSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        status,
                        if (!isEditing && !rowSelection.isEmpty)
                          AlignmentSelectionBar(data: data),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Phones show the display settings in a sheet.
  Future<void> _showSettingsSheet() {
    return showResponsiveSheet<void>(
      context: context,
      builder: (context) => SheetContent(
        title: 'View settings',
        hasDone: true,
        child: AlignmentSettingsSheet(
          data: _data,
          siteController: _siteController,
          onPrevious: () => _goToWindow(_settings.window - 1),
          onNext: () => _goToWindow(_settings.window + 1),
          onGoToSite: _goToText,
          onGoToPartition: _goToPartition,
          onLoadPartitions: widget.path == null ? null : _loadPartitions,
          onStepStop: _stepStop,
        ),
      ),
    );
  }

  /// Phones show the window list in a sheet that closes on a pick.
  Future<void> _showWindowSheet() {
    final AlignmentViewSettings settings = _settings;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: SeguiAlignmentLayout.windowSheetHeight,
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SeguiSpacing.xxl,
                  0,
                  SeguiSpacing.xxl,
                  SeguiSpacing.md,
                ),
                child: Text(
                  _data.hasPartitions ? 'Windows and partitions' : 'Windows',
                  style: Theme.of(sheetContext).textTheme.headlineSmall,
                ),
              ),
              Expanded(
                child: AlignmentSideList(
                  data: _data,
                  width: double.infinity,
                  windows: WindowSidebar(
                    data: _data,
                    width: double.infinity,
                    windowSize: settings.windowSizeFor(_data.length),
                    currentWindow: _windowsOf(settings).clamp(settings.window),
                    onSelected: (window) {
                      Navigator.of(sheetContext).pop();
                      _goToWindow(window);
                    },
                  ),
                  partitions: PartitionSidebar(
                    data: _data,
                    width: double.infinity,
                    current: _partition,
                    onSelected: (index) {
                      Navigator.of(sheetContext).pop();
                      _goToPartition(index);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Phones show what to do with selected sequences in a sheet.
  Future<void> _showSelectionSheet() {
    return showResponsiveSheet<void>(
      context: context,
      builder: (sheetContext) => SheetContent(
        title: 'Selected sequences',
        child: AlignmentSelectionSheet(
          onCopy: () {
            Navigator.of(sheetContext).pop();
            _copySequences(
              context,
              _data,
              ref.read(alignmentRowSelectionProvider),
            );
          },
        ),
      ),
    );
  }

  AlignmentViewSettings get _settings =>
      ref.read(alignmentViewSettingsProvider);

  AlignmentViewSettingsNotifier get _notifier =>
      ref.read(alignmentViewSettingsProvider.notifier);

  AlignmentRowSelectionNotifier get _rowSelectionNotifier =>
      ref.read(alignmentRowSelectionProvider.notifier);

  /// Display order for [selection], kept while the selection is unchanged
  /// so the grid and overview are not rebuilt.
  List<int> _orderOf(RowSelection selection) {
    final AlignmentViewData data = _data;
    if (!identical(selection, _orderSelection) ||
        !identical(data, _orderData)) {
      _orderSelection = selection;
      _orderData = data;
      _order = selection.orderOf(data.rowCount);
    }
    return _order;
  }

  String get _editKey => widget.path ?? widget.fileName;

  /// The alignment shown, after any edits.
  AlignmentViewData get _data {
    if (widget.path != null) return widget.data;
    final AlignmentEditState? edit = ref.read(alignmentEditProvider(_editKey));
    if (edit == null) return widget.data;
    if (!identical(edit, _localEdit)) {
      _localEdit = edit;
      _localData = widget.data.withEdit(edit);
    }
    return _localData!;
  }

  AlignmentEditActions get _editActions => AlignmentEditActions(
        onDeleteRows: _deleteRows,
        onRename: _renameRow,
        onMove: _moveRows,
        onDeleteSites: _deleteSites,
        onTrim: () => _runEdit(
          (residues) => residues.trimGapSites(),
          (count) => count == 0
              ? 'No gap-only sites.'
              : 'Trimmed ${_siteFormat.format(count)} gap-only '
                  '${count == 1 ? 'site' : 'sites'}.',
        ),
        onUndo: () => _runEdit((residues) => residues.undo(), (_) => ''),
        onRedo: () => _runEdit((residues) => residues.redo(), (_) => ''),
        onSave: _save,
      );

  /// Runs [edit] on the alignment and notes [message] of the rows or sites
  /// changed in the edit bar, or shows why it failed. Saves say so in a
  /// snack bar, as they may close the edit tools.
  Future<void> _runEdit(
    Future<AlignmentEditState> Function(AlignmentResidues residues) edit,
    String Function(int changed) message, {
    bool isSave = false,
  }) async {
    final AlignmentResidues residues = _data.residues;
    try {
      final int changed = await ref
          .read(alignmentEditProvider(_editKey).notifier)
          .apply(() => edit(residues));
      final String text = message(changed);
      // Rows and sites moved, so the picked cell may be gone.
      _selection.value = null;
      _hover.value = null;
      _editNote.value = isSave || text.isEmpty ? null : text;
      if (isSave && mounted) _showMessage(text);
    } catch (e) {
      if (mounted) _showMessage(alignmentEditError(e));
    }
  }

  // Replaces any message still showing, so quick edits do not queue them.
  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  List<int> get _selectedRows =>
      ref.read(alignmentRowSelectionProvider).rows.toList()..sort();

  void _deleteRows() {
    final List<int> rows = _selectedRows;
    if (rows.isEmpty) return;
    _runEdit(
      (residues) => residues.deleteRows(rows),
      (count) => 'Deleted ${_siteFormat.format(count)} '
          '${count == 1 ? 'taxon' : 'taxa'}.',
    );
  }

  Future<void> _renameRow() async {
    final List<int> rows = _selectedRows;
    if (rows.length != 1) return;
    final String? name = await showResponsiveSheet<String>(
      context: context,
      builder: (context) => AlignmentRenameSheet(name: _data.names[rows.first]),
    );
    if (name == null || !mounted) return;
    await _runEdit(
      (residues) => residues.renameRow(rows.first, name),
      (_) => '',
    );
  }

  /// Moves the picked taxa one place, keeping them picked.
  Future<void> _moveRows(int delta) async {
    final List<int> rows = _selectedRows;
    if (rows.isEmpty) return;
    final int count = _data.rowCount;
    final int at = (rows.first + delta).clamp(0, count - rows.length);
    await _runEdit((residues) => residues.moveRows(rows, delta), (_) => '');
    if (!mounted) return;
    final List<int> order = _orderOf(ref.read(alignmentRowSelectionProvider));
    final AlignmentRowSelectionNotifier notifier = _rowSelectionNotifier;
    notifier.tap(at, order);
    if (rows.length > 1) {
      notifier.tap(at + rows.length - 1, order, extend: true);
    }
  }

  void _deleteSites() {
    final SiteSelection sites = ref.read(alignmentSiteSelectionProvider);
    if (sites.isEmpty) return;
    _runEdit(
      (residues) => residues.deleteSites(sites.spans),
      (count) => 'Deleted ${_siteFormat.format(count)} '
          '${count == 1 ? 'site' : 'sites'}.',
    );
  }

  /// Saves over the file or to a new one, as picked in the save sheet.
  Future<void> _save() async {
    final AlignmentViewData data = _data;
    final AlignmentSaveRequest? request = await showAlignmentSaveSheet(
      context,
      path: _editKey,
      hasPartitions: data.hasPartitions,
      isEdited: data.isEdited,
    );
    if (request == null || !mounted) return;
    if (request.isOverwrite) {
      await _runEdit(
        (residues) => residues.save(),
        (_) => 'Saved ${p.basename(request.path)}.',
        isSave: true,
      );
      return;
    }
    String text;
    try {
      await data.residues.saveAs(
        request.path,
        request.format.bridgeName(interleaved: request.interleaved),
        request.partitions.bridgeName,
      );
      text = 'Saved to ${p.basename(request.path)}.';
    } catch (e) {
      text = alignmentEditError(e);
    }
    if (mounted) _showMessage(text);
  }

  /// Edit keys: Delete removes the picked sites or taxa, F2 renames, Alt+↑
  /// and Alt+↓ move taxa, and Ctrl (Cmd) with Z, Shift+Z, Y, or S undoes,
  /// redoes, or saves. Text fields and dialogs keep their keys.
  bool _onEditKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (!mounted || !_settings.isEditing) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    if (_isEditingText()) return false;
    final LogicalKeyboardKey key = event.logicalKey;
    final bool isPrimary = PlatformKeys.isPrimaryPressed;
    final bool isShift = HardwareKeyboard.instance.isShiftPressed;
    final bool isAlt = HardwareKeyboard.instance.isAltPressed;
    final bool hasRows = !ref.read(alignmentRowSelectionProvider).isEmpty;
    final bool hasSites = !ref.read(alignmentSiteSelectionProvider).isEmpty;
    final AlignmentEditActions actions = _editActions;
    if (isPrimary && key == LogicalKeyboardKey.keyZ) {
      isShift ? actions.onRedo() : actions.onUndo();
    } else if (isPrimary && key == LogicalKeyboardKey.keyY) {
      actions.onRedo();
    } else if (isPrimary && key == LogicalKeyboardKey.keyS) {
      actions.onSave();
    } else if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (hasSites) {
        actions.onDeleteSites();
      } else if (hasRows) {
        actions.onDeleteRows();
      } else {
        return false;
      }
    } else if (key == LogicalKeyboardKey.f2 && hasRows) {
      actions.onRename();
    } else if (isAlt && hasRows && key == LogicalKeyboardKey.arrowUp) {
      actions.onMove(-1);
    } else if (isAlt && hasRows && key == LogicalKeyboardKey.arrowDown) {
      actions.onMove(1);
    } else {
      return false;
    }
    return true;
  }

  bool _isEditingText() {
    final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
    return focused != null &&
        (focused.widget is EditableText ||
            focused.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  /// Phones show the edit tools in a sheet.
  Future<void> _showEditSheet() {
    final AlignmentEditActions actions = _editActions;
    return showResponsiveSheet<void>(
      context: context,
      builder: (sheetContext) => SheetContent(
        title: 'Edit',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Consumer(
              builder: (context, ref, _) {
                ref.watch(alignmentEditProvider(_editKey));
                return Row(
                  children: [
                    AlignmentEditHistoryButtons(data: _data, actions: actions),
                    AlignmentSaveButton(
                      isEdited: _data.isEdited,
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        actions.onSave();
                      },
                    ),
                  ],
                );
              },
            ),
            AlignmentEditSheet(actions: actions, note: _editNote),
          ],
        ),
      ),
    );
  }

  AlignmentWindows _windowsOf(AlignmentViewSettings settings) {
    return AlignmentWindows(
      length: _data.length,
      size: settings.windowSizeFor(_data.length),
    );
  }

  /// Sites the grid spans: the whole alignment.
  AlignmentSiteRange get _siteRange => AlignmentSiteRange(0, _data.length);

  double _viewportOf(ScrollController controller) {
    if (!controller.hasClients || !controller.position.hasViewportDimension) {
      return 0;
    }
    return controller.position.viewportDimension;
  }

  double _offsetOf(ScrollController controller) {
    return controller.hasClients ? controller.offset : 0;
  }

  /// Zero-based site at the middle of the grid.
  int _centerSite(AlignmentViewSettings settings) {
    final double x = _offsetOf(_horizontal) + _viewportOf(_horizontal) / 2;
    return (_siteRange.start + x ~/ settings.cellSize)
        .clamp(0, _data.length - 1);
  }

  int _centerRow(AlignmentViewSettings settings) {
    final double y = _offsetOf(_vertical) + _viewportOf(_vertical) / 2;
    final int rows = _order.isEmpty ? 1 : _order.length;
    return (y ~/ settings.rowHeight).clamp(0, rows - 1);
  }

  // Zoom changes the grid size; keep the same site in the middle.
  void _keepCenter(
      AlignmentViewSettings? previous, AlignmentViewSettings next) {
    if (previous == null) return;
    if (previous.cellSize == next.cellSize) return;
    // A scroll still waiting for layout has not moved the grid yet.
    final _ScrollTarget? pending = _pending;
    final int site = pending == null || pending.alignStart
        ? _centerSite(previous)
        : pending.site;
    final int row = pending?.row ?? _centerRow(previous);
    _scrollAfterLayout(site: site, row: row);
  }

  // The window follows the middle of the grid, and the current partition
  // its left edge.
  void _syncWindow() {
    final AlignmentViewSettings settings = _settings;
    if (_data.hasPartitions) _partition.value = _partitionAtLeft();
    final int window = _windowsOf(settings).windowOf(_centerSite(settings));
    if (window != settings.window) _notifier.setWindow(window);
  }

  /// Partition at the left edge of the grid, or the last one before it.
  int _partitionAtLeft() {
    final int left =
        _siteRange.start + _offsetOf(_horizontal) ~/ _settings.cellSize;
    return _data.partitionIndex.nearest(left) ?? 0;
  }

  /// Asks for a partition file and shows its partitions, or says why it
  /// could not.
  Future<void> _loadPartitions() async {
    final String? path = widget.path;
    if (path == null) return;
    final String? file = await ref.read(partitionFilePickerProvider)(path);
    if (file == null || !mounted) return;
    final String? error = await ref
        .read(alignmentLoadedPartitionsProvider(path).notifier)
        .load(_data, file);
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error)),
      );
      return;
    }
    _notifier.showPartitionList();
  }

  void _zoom(int direction) {
    direction > 0 ? _notifier.zoomIn() : _notifier.zoomOut();
  }

  void _goToWindow(int window) {
    final AlignmentWindows windows = _windowsOf(_settings);
    final int target = windows.clamp(window);
    _notifier.setWindow(target);
    _scrollAfterLayout(site: windows.startOf(target), alignStart: true);
  }

  /// Shows partition [index] from its first site.
  void _goToPartition(int index) {
    final List<AlignmentPartition> partitions = _data.partitions;
    if (partitions.isEmpty) return;
    final int target = index.clamp(0, partitions.length - 1);
    final int site = partitions[target].start;
    _partition.value = target;
    _scrollAfterLayout(site: site, alignStart: true);
  }

  void _goToSite(int site, {int? row}) {
    final int dataRow = row != null && row < _order.length
        ? _order[row]
        : _selection.value?.row ?? _order.first;
    _selection.value = AlignmentCell(dataRow, site);
    _scrollAfterLayout(site: site, row: row);
  }

  /// Selects the next stop codon after the selected cell, or the previous
  /// one when [forward] is false.
  Future<void> _stepStop(bool forward) async {
    final AlignmentViewData data = _data;
    final AlignmentCell? from = _selection.value;
    final Set<int>? visibleRows =
        ref.read(alignmentRowSelectionProvider).showOnlySelected
            ? _order.toSet()
            : null;
    int row = from?.row ?? (forward ? 0 : data.rowCount - 1);
    int site = from?.site ?? (forward ? 0 : data.length - 1);
    bool inclusive = from == null;
    AlignmentStop? stop;
    while (true) {
      stop = await data.residues.nextStop(
        _settings.codonSettings,
        row,
        site,
        forward: forward,
        inclusive: inclusive,
      );
      if (!mounted) return;
      if (stop == null) break;
      if (visibleRows == null || visibleRows.contains(stop.row)) break;
      row = stop.row;
      site = stop.site;
      inclusive = false;
    }
    if (stop == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            forward
                ? 'No stop codon after this.'
                : 'No stop codon before this.',
          ),
        ),
      );
      return;
    }
    final int index = _order.indexOf(stop.row);
    _selection.value = AlignmentCell(stop.row, stop.site);
    _scrollAfterLayout(site: stop.site, row: index < 0 ? null : index);
  }

  /// Goes to a site, partition, `partition:site`, or taxon.
  void _goToText(String text) {
    final GoToTarget target = parseGoTo(_data, text);
    final String? error = target.error;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error)),
      );
      return;
    }
    final int? partition = target.partition;
    if (partition != null) {
      _goToPartition(partition);
      return;
    }
    final int? dataRow = target.row;
    // A hidden sequence keeps the current row.
    final int? row = dataRow == null ? null : _order.indexOf(dataRow);
    final int site = target.site ?? _selection.value?.site ?? 0;
    _goToSite(site, row: row == null || row < 0 ? null : row);
  }

  /// Scrolls to [site] and [row] once the grid has laid out with the latest
  /// settings. Sites are centered unless [alignStart] is true. A later call
  /// before that layout replaces the target.
  void _scrollAfterLayout({
    required int site,
    int? row,
    bool alignStart = false,
  }) {
    final bool isScheduled = _pending != null;
    _pending = _ScrollTarget(site, row, alignStart);
    if (isScheduled) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final _ScrollTarget? target = _pending;
      _pending = null;
      if (!mounted || target == null) return;
      final AlignmentViewSettings settings = _settings;
      final AlignmentSiteRange siteRange = _siteRange;
      final double cellX = (target.site - siteRange.start) * settings.cellSize;
      _jump(
        _horizontal,
        target.alignStart
            ? cellX
            : cellX + settings.cellSize / 2 - _viewportOf(_horizontal) / 2,
      );
      final int? row = target.row;
      if (row != null) {
        _jump(
          _vertical,
          (row + 0.5) * settings.rowHeight - _viewportOf(_vertical) / 2,
        );
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _jump(ScrollController controller, double offset) {
    if (!controller.hasClients) return;
    final ScrollPosition position = controller.position;
    position.jumpTo(
      offset.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }
}

/// A row above the grid: [label] in the name column, and [child] over the
/// residues, ending above the grid's scrollbar lane.
class _GridHeaderRow extends StatelessWidget {
  const _GridHeaderRow({
    required this.nameWidth,
    required this.child,
    this.label,
  });

  final double nameWidth;
  final Widget child;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? label = this.label;
    return Row(
      children: [
        SizedBox(
          width: nameWidth + SeguiAlignmentLayout.nameDivider,
          child: label == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(left: SeguiSpacing.sm),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall!.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
        ),
        Expanded(child: child),
        const SizedBox(width: SeguiControlSize.scrollbarGutter),
      ],
    );
  }
}

/// Count of selected sequences and what to do with them.
class AlignmentSelectionBar extends ConsumerWidget {
  const AlignmentSelectionBar({super.key, required this.data});

  final AlignmentViewData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RowSelection selection = ref.watch(alignmentRowSelectionProvider);
    final AlignmentRowSelectionNotifier notifier =
        ref.read(alignmentRowSelectionProvider.notifier);
    final int count = selection.rows.length;
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '${_siteFormat.format(count)} selected',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        TextButton.icon(
          icon:
              const Icon(Icons.copy_rounded, size: SeguiControlSize.iconSmall),
          label: const Text('Copy as FASTA'),
          onPressed: () => _copySequences(context, data, selection),
        ),
        FilterChip(
          label: const Text('Only selected'),
          visualDensity: controlDensity(context),
          selected: selection.showOnlySelected,
          onSelected: notifier.setShowOnlySelected,
        ),
        FilterChip(
          label: const Text('Pin to top'),
          visualDensity: controlDensity(context),
          selected: selection.pinSelected,
          onSelected: notifier.setPinSelected,
        ),
        TextButton(onPressed: notifier.clear, child: const Text('Clear')),
      ],
    );
  }
}

/// What to do with selected sequences, in a sheet on phones.
class AlignmentSelectionSheet extends ConsumerWidget {
  const AlignmentSelectionSheet({super.key, required this.onCopy});

  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RowSelection selection = ref.watch(alignmentRowSelectionProvider);
    final AlignmentRowSelectionNotifier notifier =
        ref.read(alignmentRowSelectionProvider.notifier);
    final int count = selection.rows.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.copy_rounded),
          title: Text(
            'Copy ${_siteFormat.format(count)} as FASTA',
          ),
          onTap: onCopy,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.filter_list_rounded),
          title: const Text('Only selected'),
          value: selection.showOnlySelected,
          onChanged: notifier.setShowOnlySelected,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.vertical_align_top_rounded),
          title: const Text('Pin to top'),
          value: selection.pinSelected,
          onChanged: notifier.setPinSelected,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.clear_rounded),
          title: const Text('Clear selection'),
          onTap: () {
            Navigator.of(context).pop();
            notifier.clear();
          },
        ),
      ],
    );
  }
}

/// Copies the [selection] of [data] as FASTA and confirms with a snack bar.
Future<void> _copySequences(
  BuildContext context,
  AlignmentViewData data,
  RowSelection selection,
) async {
  final String fasta = await data.residues.fasta(selection.rows);
  await Clipboard.setData(ClipboardData(text: fasta));
  if (!context.mounted) return;
  final int count = selection.rows.length;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(
      'Copied ${_siteFormat.format(count)} '
      '${count == 1 ? 'sequence' : 'sequences'}',
    ),
  ));
}

/// Where to scroll once the grid lays out.
class _ScrollTarget {
  const _ScrollTarget(this.site, this.row, this.alignStart);

  final int site;
  final int? row;
  final bool alignStart;
}

/// Taxon, site, residue, and partition under the pointer or selection,
/// otherwise the sites in view.
class AlignmentStatusBar extends StatelessWidget {
  const AlignmentStatusBar({
    super.key,
    required this.data,
    required this.siteRange,
    required this.cellSize,
    required this.horizontalController,
    required this.hover,
    required this.selection,
    this.codonSettings,
    this.isTouch = false,
  });

  final AlignmentViewData data;

  /// Codon layout when translating, to name the codon under the pointer.
  final AlignmentCodonSettings? codonSettings;
  final AlignmentSiteRange siteRange;
  final double cellSize;
  final ScrollController horizontalController;
  final ValueNotifier<AlignmentCell?> hover;
  final ValueNotifier<AlignmentCell?> selection;

  /// Hints at pinching instead of scrolling with a key to zoom.
  final bool isTouch;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(
        [hover, selection, horizontalController, data.residues],
      ),
      // Codon tiles load through the same notifier as residues.
      builder: (context, _) => Text(
        _status(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  String _status() {
    final AlignmentCell? cell = hover.value ?? selection.value;
    if (cell != null && cell.row < data.rowCount) {
      final bool pastEnd = cell.site >= data.lengths[cell.row];
      final int? code = pastEnd ? null : data.residueAt(cell.row, cell.site);
      final String residue = code == null ? '' : String.fromCharCode(code);
      final int? position =
          pastEnd ? null : data.residues.ungappedPosition(cell.row, cell.site);
      return '${data.names[cell.row]} · site ${_siteFormat.format(cell.site + 1)}'
          ' · ${pastEnd ? 'past end' : position == null ? 'gap' : 'ungapped ${_siteFormat.format(position)}'}'
          '${residue.isEmpty ? '' : ' · $residue'}'
          '${pastEnd ? '' : _codonStatus(cell)}'
          '${_partitionStatus(cell.site)}';
    }
    final double offset =
        horizontalController.hasClients ? horizontalController.offset : 0;
    final double extent = horizontalController.hasClients &&
            horizontalController.position.hasViewportDimension
        ? horizontalController.position.viewportDimension
        : 0;
    final VisibleRange cols = VisibleRange.of(
      offset: offset,
      extent: extent,
      itemSize: cellSize,
      count: siteRange.length,
    );
    final String zoomHint = isTouch
        ? 'Pinch to zoom'
        : '${PlatformKeys.primaryLabel} + scroll to zoom';
    if (cols.length == 0) return zoomHint;
    if (data.partitionError != null) return data.partitionError!;
    return 'Showing sites ${_siteFormat.format(siteRange.start + cols.first + 1)}–'
        '${_siteFormat.format(siteRange.start + cols.last)} of '
        '${_siteFormat.format(data.length)} · $zoomHint';
  }

  // Codon under [cell] and its amino acid, such as ` · TAA → stop`.
  String _codonStatus(AlignmentCell cell) {
    final AlignmentCodonSettings? settings = codonSettings;
    if (settings == null || cell.site >= data.lengths[cell.row]) return '';
    final CodonBlock? block =
        data.residues.codonBlockAt(cell.row, cell.site, settings);
    if (block == null || cell.site >= block.end) return '';
    final int code = block.codeAt(cell.site);
    if (code == 0) return '';
    final int phase = block.phaseAt(cell.site);
    if (code == noCodon || phase >= noCodonPhase) return ' · no codon';
    final int start = cell.site - phase;
    final String bases = [
      for (int s = start; s < start + 3; s++)
        String.fromCharCode(data.residueAt(cell.row, s) ?? 0x20),
    ].join().trim();
    final String amino = switch (code) {
      stopCodon => 'stop',
      0x21 => 'broken codon',
      _ => String.fromCharCode(code),
    };
    return ' · $bases → $amino';
  }

  // Partition at [site] and the site within it, such as
  // ` · locus_08 (8/42) site 13 of 650`.
  String _partitionStatus(int site) {
    final int? index = data.partitionIndex.indexAt(site);
    if (index == null) return '';
    final AlignmentPartition partition = data.partitions[index];
    return ' · ${data.partitionNameAt(site)} '
        '(${_siteFormat.format(index + 1)}/${_siteFormat.format(data.partitions.length)})'
        ' site ${_siteFormat.format(site - partition.start + 1)} of '
        '${_siteFormat.format(partition.end - partition.start)}';
  }
}
