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
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/alignment/alignment_axes.dart';
import 'package:segui/screens/viewers/alignment/alignment_grid.dart';
import 'package:segui/screens/viewers/alignment/alignment_toolbar.dart';
import 'package:segui/screens/viewers/maf/maf_block_list.dart';
import 'package:segui/screens/viewers/maf/maf_overview.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/keyboard.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/providers/maf_view.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/maf.dart';
import 'package:segui/src/rust/api/maf_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

final NumberFormat _countFormat = NumberFormat('#,###');

/// How long the display settings take to open or close.
const Duration _settingsDuration = Duration(milliseconds: 200);

/// Block browser for a MAF file: an overview of the blocks along the
/// reference, the list of blocks, and the residues of the block picked.
class MafFileView extends StatelessWidget {
  const MafFileView({super.key, required this.file});

  final File file;

  @override
  Widget build(BuildContext context) {
    final bool isCompact = isPhoneScreen(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(file.path)),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [
          ViewerActions(
            file: file,
            guideUrl: mafViewerGuideUrl,
            kind: FileContentKind.maf,
          ),
        ],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: ColorVisionFilter(
        child: SafeArea(
          child: Padding(
            padding:
                EdgeInsets.all(isCompact ? SeguiSpacing.sm : SeguiSpacing.xl),
            child: MafViewBody(path: file.path),
          ),
        ),
      ),
    );
  }
}

/// Opens the MAF file at [path] and shows its blocks, or why it failed.
class MafViewBody extends ConsumerWidget {
  const MafViewBody({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<MafViewFile> file = ref.watch(mafFileProvider(path));
    return file.when(
      data: (file) => MafExplorer(file: file),
      loading: () => const FileLoadingIndicator(label: 'Indexing blocks…'),
      error: (error, _) => FileErrorView(
        file: File(path),
        error: error,
        content: 'a MAF file',
        onRetry: () => ref.invalidate(mafFileProvider(path)),
      ),
    );
  }
}

/// Header, overview, block list, and grid of an open MAF file.
class MafExplorer extends ConsumerStatefulWidget {
  const MafExplorer({super.key, required this.file});

  final MafViewFile file;

  @override
  ConsumerState<MafExplorer> createState() => _MafExplorerState();
}

class _MafExplorerState extends ConsumerState<MafExplorer> {
  final ScrollController _horizontal = ScrollController();
  final ScrollController _vertical = ScrollController();
  final ScrollController _blockList = ScrollController();
  final TextEditingController _goTo = TextEditingController();
  final ValueNotifier<AlignmentCell?> _hover = ValueNotifier(null);
  final ValueNotifier<AlignmentCell?> _selection = ValueNotifier(null);
  int _index = 0;
  int? _pendingGoToPosition;

  MafViewFile get _file => widget.file;

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    _blockList.dispose();
    _goTo.dispose();
    _hover.dispose();
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    final MafViewSettings mafSettings = ref.watch(mafViewSettingsProvider);
    final bool isCompact = isPhoneScreen(context);
    final bool showBlockList = settings.showWindowList && !isCompact;
    final AsyncValue<MafBlockView> block = ref.watch(mafBlockProvider((
      file: _file,
      index: _index,
      hideReferenceGaps: mafSettings.hideReferenceGaps,
    )));
    if (_pendingGoToPosition != null && block.hasValue) {
      final int targetPosition = _pendingGoToPosition!;
      final MafBlockView view = block.requireValue;
      _pendingGoToPosition = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _jumpToPositionInView(view, targetPosition);
      });
    }
    final Widget header = OutlinedPanel(
      padding: EdgeInsets.all(isCompact ? SeguiSpacing.md : SeguiSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MafHeaderBar(
            file: _file,
            goToController: _goTo,
            canShowBlockList: !isCompact,
            onGoTo: _goToText,
            onPrevious: _index > 0 ? () => _select(_index - 1) : null,
            onNext: _index < _file.blockCount - 1
                ? () => _select(_index + 1)
                : null,
          ),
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
                      MafToolbar(file: _file),
                      const SizedBox(height: SeguiSpacing.lg),
                      MafOverviewStrip(
                        file: _file,
                        current: _index,
                        measure: mafSettings.overview,
                        onJump: _select,
                        height: isCompact
                            ? SeguiAlignmentLayout.overviewCompact
                            : SeguiAlignmentLayout.overview,
                      ),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
    final Widget gridPanel = OutlinedPanel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showBlockList) ...[
            MafBlockList(
              file: _file,
              current: _index,
              controller: _blockList,
              onSelected: _select,
            ),
            const VerticalDivider(width: SeguiStroke.thin),
          ],
          Expanded(
            child: block.when(
              data: (view) => MafBlockPanel(
                file: _file,
                index: _index,
                view: view,
                settings: settings,
                hideReferenceGaps: mafSettings.hideReferenceGaps,
                isCompact: isCompact,
                horizontal: _horizontal,
                vertical: _vertical,
                hover: _hover,
                selection: _selection,
              ),
              loading: () => const FileLoadingIndicator(isWaiting: false),
              error: (error, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(SeguiSpacing.lg),
                  child: Text('Could not read block ${_index + 1}: $error'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return CallbackShortcuts(
      bindings: {
        viewerSettingsShortcut:
            ref.read(alignmentViewSettingsProvider.notifier).toggleSettings,
        const SingleActivator(LogicalKeyboardKey.arrowUp): () {
          if (!_isEditingText()) _select(_index - 1);
        },
        const SingleActivator(LogicalKeyboardKey.arrowDown): () {
          if (!_isEditingText()) _select(_index + 1);
        },
      },
      child: Focus(
        autofocus: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            SizedBox(
              height: isCompact ? SeguiPanelGap.compact : SeguiPanelGap.regular,
            ),
            Expanded(child: gridPanel),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SeguiSpacing.lg,
                SeguiSpacing.xs,
                SeguiSpacing.lg,
                0,
              ),
              child: block.hasValue
                  ? MafStatusBar(
                      block: block.requireValue,
                      blockCount: _file.blockCount,
                      hover: _hover,
                      selection: _selection,
                      isTouch: isCompact,
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  bool _isEditingText() {
    final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
    return focused != null &&
        (focused.widget is EditableText ||
            focused.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  void _select(int index, {int? targetPosition}) {
    if (index < 0 || index >= _file.blockCount) return;
    if (index == _index) {
      if (targetPosition != null) {
        final AsyncValue<MafBlockView> block = ref.read(mafBlockProvider((
          file: _file,
          index: _index,
          hideReferenceGaps:
              ref.read(mafViewSettingsProvider).hideReferenceGaps,
        )));
        if (block.hasValue) {
          _jumpToPositionInView(block.requireValue, targetPosition);
        } else {
          _pendingGoToPosition = targetPosition;
        }
      }
      return;
    }
    setState(() {
      _index = index;
      _pendingGoToPosition = targetPosition;
    });
    _hover.value = null;
    _selection.value = null;
    if (targetPosition == null) {
      for (final ScrollController c in [_horizontal, _vertical]) {
        if (c.hasClients) c.jumpTo(0);
      }
    }
    _revealInList(index);
  }

  void _jumpToPositionInView(MafBlockView view, int oneBasedPosition) {
    final int? site = view.siteOfPosition(oneBasedPosition);
    if (site == null) return;
    _selection.value = AlignmentCell(0, site);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_horizontal.hasClients) return;
      final double cellSize = ref.read(alignmentViewSettingsProvider).cellSize;
      final ScrollPosition pos = _horizontal.position;
      final double viewport =
          pos.hasViewportDimension ? pos.viewportDimension : 0;
      final double target = (site + 0.5) * cellSize - viewport / 2;
      pos.jumpTo(target.clamp(pos.minScrollExtent, pos.maxScrollExtent));
      if (_vertical.hasClients) _vertical.jumpTo(0);
    });
  }

  // Scrolls the block list just enough to show block [index].
  void _revealInList(int index) {
    if (!_blockList.hasClients) return;
    const double extent = SeguiAlignmentLayout.mafBlockTile;
    final ScrollPosition position = _blockList.position;
    final double top = index * extent;
    final double bottom = top + extent;
    double? target;
    if (top < position.pixels) {
      target = top;
    } else if (bottom > position.pixels + position.viewportDimension) {
      target = bottom - position.viewportDimension;
    }
    if (target != null) {
      _blockList.jumpTo(target.clamp(0, position.maxScrollExtent));
    }
  }

  void _goToText(String text) {
    final MafGoTo? goTo = parseMafGoTo(text);
    final int? index = switch (goTo) {
      MafGoToBlock(:final index) => index < _file.blockCount ? index : null,
      MafGoToPosition(:final position, :final sequence) =>
        _file.handle.findBlock(
          reference: sequence,
          position: BigInt.from(position),
        ),
      null => null,
    };
    if (index == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(goTo == null
            ? 'Type a block, such as #12, or a position, such as chr1:1500.'
            : 'No block found at $text.'),
      ));
      return;
    }
    final int? targetPosition = switch (goTo) {
      MafGoToPosition(:final position) => position + 1,
      _ => null,
    };
    _select(index, targetPosition: targetPosition);
  }
}

/// Residue grid, ruler, sequence names, and block notes for one MAF block.
class MafBlockPanel extends ConsumerStatefulWidget {
  const MafBlockPanel({
    super.key,
    required this.file,
    required this.index,
    required this.view,
    required this.settings,
    required this.hideReferenceGaps,
    required this.isCompact,
    required this.horizontal,
    required this.vertical,
    required this.hover,
    required this.selection,
  });

  final MafViewFile file;
  final int index;
  final MafBlockView view;
  final AlignmentViewSettings settings;
  final bool hideReferenceGaps;
  final bool isCompact;
  final ScrollController horizontal;
  final ScrollController vertical;
  final ValueNotifier<AlignmentCell?> hover;
  final ValueNotifier<AlignmentCell?> selection;

  @override
  ConsumerState<MafBlockPanel> createState() => _MafBlockPanelState();
}

class _MafBlockPanelState extends ConsumerState<MafBlockPanel> {
  double _pinchStartSize = SeguiAlignmentLayout.cellDefault;

  @override
  Widget build(BuildContext context) {
    final double nameWidth = widget.settings.nameWidth ??
        (widget.isCompact
            ? SeguiAlignmentLayout.nameColumnCompact
            : SeguiAlignmentLayout.nameColumn);
    final AlignmentViewData data = widget.view.data;
    final List<int> order = widget.view.rowOrder;
    final AlignmentSiteRange range = AlignmentSiteRange(0, data.length);
    final AlignmentViewSettingsNotifier notifier =
        ref.read(alignmentViewSettingsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MafBlockHeader(
          block: widget.file.blockAt(widget.index),
          speciesCount: widget.file.summary.species.length,
          shownColumns: data.length,
        ),
        const Divider(height: SeguiStroke.thin),
        Row(
          children: [
            SizedBox(width: nameWidth + SeguiAlignmentLayout.nameDivider),
            Expanded(
              child: AlignmentRuler(
                controller: widget.horizontal,
                siteRange: range,
                cellSize: widget.settings.cellSize,
                columnOf:
                    widget.hideReferenceGaps ? widget.view.columnOf : null,
              ),
            ),
            const SizedBox(width: SeguiControlSize.scrollbarGutter),
          ],
        ),
        const Divider(height: SeguiStroke.thin),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(
                  bottom: SeguiControlSize.scrollbarGutter,
                ),
                child: AlignmentNames(
                  names: data.names,
                  rowOrder: order,
                  selectedRows: const {},
                  controller: widget.vertical,
                  rowHeight: widget.settings.rowHeight,
                  width: nameWidth,
                  selection: widget.selection,
                  onRowTap: (_, {required extend, required toggle}) {},
                ),
              ),
              AlignmentNameDivider(
                onDrag: (dx) => notifier.setNameWidth(nameWidth + dx),
                onReset: notifier.resetNameWidth,
              ),
              Expanded(
                child: AlignmentGrid(
                  data: data,
                  rowOrder: order,
                  selectedRows: const {},
                  siteRange: range,
                  cellSize: widget.settings.cellSize,
                  rowHeight: widget.settings.rowHeight,
                  colorMode: widget.settings.colorMode,
                  showLetters: widget.settings.showLetters,
                  windowSize: math.max(1, data.length),
                  showWindowBoundaries: false,
                  horizontalController: widget.horizontal,
                  verticalController: widget.vertical,
                  hover: widget.hover,
                  selection: widget.selection,
                  onZoom: (step) =>
                      step > 0 ? notifier.zoomIn() : notifier.zoomOut(),
                  onPinchStart: () =>
                      _pinchStartSize = widget.settings.cellSize,
                  onPinch: (scale) =>
                      notifier.setCellSize(_pinchStartSize * scale),
                ),
              ),
            ],
          ),
        ),
        if (widget.view.block.emptyRows.isNotEmpty ||
            widget.view.block.contexts.isNotEmpty) ...[
          const Divider(height: SeguiStroke.thin),
          MafBlockNotes(block: widget.view.block),
        ],
      ],
    );
  }
}

/// File summary, go to, block steps, and view toggles.
class MafHeaderBar extends ConsumerWidget {
  const MafHeaderBar({
    super.key,
    required this.file,
    required this.goToController,
    required this.canShowBlockList,
    required this.onGoTo,
    required this.onPrevious,
    required this.onNext,
  });

  final MafViewFile file;
  final TextEditingController goToController;
  final bool canShowBlockList;
  final ValueChanged<String> onGoTo;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    final AlignmentViewSettingsNotifier notifier =
        ref.read(alignmentViewSettingsProvider.notifier);
    final bool isPhone = isPhoneScreen(context);
    final Widget goTo = _GoToField(controller: goToController, onGoTo: onGoTo);
    final Row controls = Row(
      mainAxisSize: isPhone ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (isPhone)
          Expanded(child: goTo)
        else
          SizedBox(width: SeguiAlignmentLayout.siteFieldMax, child: goTo),
        IconButton(
          tooltip: 'Previous block (↑)',
          visualDensity: controlDensity(context),
          icon: const Icon(Icons.keyboard_arrow_up_rounded),
          onPressed: onPrevious,
        ),
        IconButton(
          tooltip: 'Next block (↓)',
          visualDensity: controlDensity(context),
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          onPressed: onNext,
        ),
        if (canShowBlockList)
          IconButton(
            tooltip:
                settings.showWindowList ? 'Hide block list' : 'Show block list',
            isSelected: settings.showWindowList,
            visualDensity: controlDensity(context),
            icon: const Icon(Icons.view_sidebar_rounded),
            onPressed: notifier.toggleWindowList,
          ),
        ViewerSettingsToggle(
          isShown: settings.showSettings,
          onPressed: notifier.toggleSettings,
        ),
      ],
    );
    // The name and the controls do not fit one row on phones.
    if (isPhone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FileSummary(file: file),
          const SizedBox(height: SeguiSpacing.sm),
          controls,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: _FileSummary(file: file)),
        const SizedBox(width: SeguiSpacing.md),
        controls,
      ],
    );
  }
}

/// Name of a MAF file and what it holds.
class _FileSummary extends StatelessWidget {
  const _FileSummary({required this.file});

  final MafViewFile file;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Wrap(
      spacing: SeguiSpacing.md,
      runSpacing: SeguiSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(p.basename(file.path), style: theme.textTheme.titleSmall),
        Text(
          mafFileLabel(file.summary),
          style: theme.textTheme.labelSmall!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Field that opens a block by its number or a reference position.
class _GoToField extends StatelessWidget {
  const _GoToField({required this.controller, required this.onGoTo});

  final TextEditingController controller;
  final ValueChanged<String> onGoTo;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // As tall as the alignment and tree viewers' find fields and the icon
    // buttons beside it, except on phones.
    final double? fieldHeight = isPhoneScreen(context)
        ? null
        : SeguiControlSize.control + theme.visualDensity.baseSizeAdjustment.dy;
    return FormFieldTheme(
      child: TextField(
        controller: controller,
        textInputAction: TextInputAction.go,
        textAlignVertical: TextAlignVertical.center,
        style: theme.textTheme.bodyMedium,
        // The cursor spans the letters, not the whole line.
        cursorHeight: theme.textTheme.bodyLarge?.fontSize,
        decoration: InputDecoration(
          isDense: true,
          hintStyle: theme.textTheme.bodyMedium!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          constraints: fieldHeight == null
              ? null
              : BoxConstraints.tightFor(height: fieldHeight),
          hintText: '#12 or chr1:1500',
          contentPadding: const EdgeInsets.symmetric(
            horizontal: SeguiSpacing.sm,
            vertical: SeguiSpacing.xs,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: SeguiControlSize.iconSmall,
          ),
          // As tall as the field, so empty text centers like typed
          // text.
          prefixIconConstraints: BoxConstraints(
            minWidth: SeguiControlSize.iconSmall + SeguiSpacing.xl,
            minHeight: fieldHeight ?? SeguiControlSize.iconSmall,
          ),
        ),
        onSubmitted: onGoTo,
      ),
    );
  }
}

/// Block count, species, aligned bases, and reference of a MAF file, such as
/// `1,284 blocks · 7 species · 25.4 Mb aligned · reference hg38.chr22`.
String mafFileLabel(MafFileSummary summary) {
  final int blocks = summary.blockCount;
  final int species = summary.species.length;
  final int aligned = summary.alignedBases.toInt();
  final int refLength = summary.referenceLength.toInt();
  final String alignedPart = aligned > 0
      ? ' · ${formatBases(aligned)} aligned'
          '${summary.reference != null && refLength > 0 ? ' (${(aligned / refLength * 100).toStringAsFixed(1)}%)' : ''}'
      : '';
  return '${_countFormat.format(blocks)} ${blocks == 1 ? 'block' : 'blocks'}'
      ' · ${_countFormat.format(species)} species'
      '$alignedPart'
      '${summary.reference == null ? '' : ' · reference ${summary.reference}'}';
}

/// Color, zoom, reference gaps, and overview measure, with a button that
/// adds the overview to the composer.
class MafToolbar extends ConsumerWidget {
  const MafToolbar({super.key, required this.file});

  final MafViewFile file;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MafViewSettings settings = ref.watch(mafViewSettingsProvider);
    final MafViewSettingsNotifier notifier =
        ref.read(mafViewSettingsProvider.notifier);
    return ViewerToolbar(
      wrapWidth: mediumScreenSize,
      children: [
        const ViewerToolbarGroup(
          isFirst: true,
          label: 'Color',
          child: AlignmentColorControls(),
        ),
        const ViewerToolbarGroup(label: 'Zoom', child: AlignmentZoomControls()),
        ViewerToolbarGroup(
          label: 'Reference gaps',
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            style: ButtonStyle(visualDensity: controlDensity(context)),
            segments: const [
              ButtonSegment(value: false, label: Text('Show')),
              ButtonSegment(value: true, label: Text('Hide')),
            ],
            selected: {settings.hideReferenceGaps},
            onSelectionChanged: (s) => notifier.setHideReferenceGaps(s.first),
          ),
        ),
        ViewerToolbarGroup(
          label: 'Overview',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: SeguiSpacing.xs,
            children: [
              DropdownButton<MafOverviewMeasure>(
                value: settings.overview,
                isDense: true,
                underline: const SizedBox.shrink(),
                padding: dropdownPadding,
                borderRadius: BorderRadius.circular(SeguiRadius.sm),
                items: [
                  for (final MafOverviewMeasure m in MafOverviewMeasure.values)
                    DropdownMenuItem(value: m, child: Text(m.label)),
                ],
                onChanged: (m) {
                  if (m != null) notifier.setOverview(m);
                },
              ),
              MafOverviewFigureButton(file: file),
            ],
          ),
        ),
      ],
    );
  }
}

/// Number, reference range, score, and size of the block shown.
class MafBlockHeader extends StatelessWidget {
  const MafBlockHeader({
    super.key,
    required this.block,
    required this.speciesCount,
    required this.shownColumns,
  });

  final MafBlockSummary block;
  final int speciesCount;
  final int shownColumns;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int columns = block.columns;
    final String seqLabel = block.sequenceCount <= speciesCount
        ? '${block.sequenceCount} of $speciesCount species'
        : '${block.sequenceCount} sequences';
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SeguiSpacing.lg,
        vertical: SeguiSpacing.md,
      ),
      child: Wrap(
        spacing: SeguiSpacing.md,
        runSpacing: SeguiSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Block ${_countFormat.format(block.index + 1)}',
            style: theme.textTheme.titleSmall,
          ),
          Text(
            '${mafRangeLabel(block)} · score ${mafScoreLabel(block.score)} · '
            '${_countFormat.format(columns)} columns'
            '${shownColumns < columns ? ' (${_countFormat.format(shownColumns)} shown)' : ''}'
            ' · $seqLabel',
            style: theme.textTheme.labelSmall!.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Species missing from the block, from `e` lines, and how sequences join
/// the blocks around it, from `i` lines.
class MafBlockNotes extends StatelessWidget {
  const MafBlockNotes({super.key, required this.block});

  final MafBlock block;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle style = theme.textTheme.labelSmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final List<String> lines = [
      for (final MafEmptyRow row in block.emptyRows) mafEmptyRowLabel(row),
      for (final MafContext context in block.contexts) mafContextLabel(context),
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(
        maxHeight: SeguiAlignmentLayout.mafNotesMax,
      ),
      child: ListView(
        shrinkWrap: true,
        primary: false,
        padding: const EdgeInsets.symmetric(
          horizontal: SeguiSpacing.lg,
          vertical: SeguiSpacing.sm,
        ),
        children: [for (final String line in lines) Text(line, style: style)],
      ),
    );
  }
}

/// Sequence, position, and residue under the pointer, or the block shown.
class MafStatusBar extends StatelessWidget {
  const MafStatusBar({
    super.key,
    required this.block,
    required this.blockCount,
    required this.hover,
    required this.selection,
    this.isTouch = false,
  });

  final MafBlockView block;
  final int blockCount;
  final ValueNotifier<AlignmentCell?> hover;
  final ValueNotifier<AlignmentCell?> selection;
  final bool isTouch;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([hover, selection]),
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
    final AlignmentViewData data = block.data;
    if (cell != null && cell.row < data.rowCount && cell.site < data.length) {
      final MafRow row = block.block.rows[cell.row];
      final int? position = block.positionOf(cell.row, cell.site);
      final int? code = data.residueAt(cell.row, cell.site);
      return '${row.source}'
          '${position == null ? ' · gap' : ':${_countFormat.format(position)} (${row.isReverse ? '−' : '+'})'}'
          ' · column ${_countFormat.format(block.columnOf(cell.site) + 1)} of '
          '${_countFormat.format(block.block.columns)}'
          '${code == null ? '' : ' · ${String.fromCharCode(code)}'}';
    }
    final String zoomHint = isTouch
        ? 'Pinch to zoom'
        : '${PlatformKeys.primaryLabel} + scroll to zoom';
    return 'Block ${_countFormat.format(block.block.index + 1)} of '
        '${_countFormat.format(blockCount)} · ↑ ↓ step through blocks · '
        '$zoomHint';
  }
}
