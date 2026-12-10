import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_support.dart';
import 'package:segui/screens/viewers/tree/tree_timescale.dart';
import 'package:segui/services/keyboard.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

final NumberFormat _countFormat = NumberFormat('#,###');

/// Tips, rooting, and lengths of [summary] in one line.
String treeSummaryText(TreeSummary summary) {
  final List<String> parts = ['${_countFormat.format(summary.tips)} tips'];
  if (summary.rootedness != 'unknown') parts.add(summary.rootedness);
  if (summary.isRerooted) parts.add('rerooted');
  if (!summary.hasLengths) parts.add('no lengths');
  if (summary.isNetwork) parts.add('network');
  return parts.join(' · ');
}

/// Which tree is open, such as `Tree 2 of 12`, with `…` while counting.
String treePosition(int treeIndex, int? treeCount) {
  final String total = treeCount == null ? '…' : _countFormat.format(treeCount);
  return 'Tree ${_countFormat.format(treeIndex + 1)} of $total';
}

/// Whether a file with [treeCount] trees, or null while counting, has more
/// than one tree to step between.
bool treeHasMany(int? treeCount) => treeCount == null || treeCount > 1;

/// App bar title of the tree viewer: the file name, with the open tree
/// under it when [position] is given.
class TreeFileTitle extends StatelessWidget {
  const TreeFileTitle({super.key, required this.name, this.position});

  final String name;

  /// Which tree is open, such as `Tree 2 of 12`.
  final String? position;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? position = this.position;
    if (position == null) return Text(name);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(
          position,
          style: theme.textTheme.labelSmall!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Top row of the tree panel: the tree name and summary, the tree
/// navigator, the find field, the tree list toggle, and the button that
/// shows or hides the display settings. Stays visible when the settings are
/// hidden.
class TreeHeaderBar extends ConsumerWidget {
  const TreeHeaderBar({
    super.key,
    required this.fileName,
    required this.controller,
    required this.treeIndex,
    required this.treeCount,
    required this.onOpenTree,
    required this.findController,
    required this.findFocus,
    required this.matchCount,
    required this.onFind,
    required this.onFindNext,
    this.showSidebar,
    this.onToggleSidebar,
  });

  final String fileName;
  final TreeViewController controller;
  final int treeIndex;

  /// Trees in the file, or null while counting.
  final int? treeCount;
  final ValueChanged<int> onOpenTree;
  final TextEditingController findController;
  final FocusNode findFocus;

  /// Tips matching the find text, or null before a search.
  final int? matchCount;
  final ValueChanged<String> onFind;
  final VoidCallback onFindNext;
  final bool? showSidebar;
  final VoidCallback? onToggleSidebar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final TreeSummary summary = controller.summary;
    final bool showSettings =
        ref.watch(treeViewStyleProvider.select((s) => s.showSettings));
    // The buttons stay level with the first line when the rest wraps.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Wrap(
            spacing: SeguiSpacing.md,
            runSpacing: SeguiSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                summary.name ?? fileName,
                style: theme.textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                treeSummaryText(summary),
                style: theme.textTheme.labelSmall!.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              TreeFindField(
                controller: findController,
                focusNode: findFocus,
                matchCount: matchCount,
                onFind: onFind,
                onFindNext: onFindNext,
              ),
              if (treeHasMany(treeCount))
                TreeNavigator(
                  treeIndex: treeIndex,
                  treeCount: treeCount,
                  onOpenTree: onOpenTree,
                ),
            ],
          ),
        ),
        if (onToggleSidebar != null)
          IconButton(
            tooltip: showSidebar! ? 'Hide tree list' : 'Show tree list',
            isSelected: showSidebar,
            icon: const Icon(Icons.view_sidebar_outlined),
            selectedIcon: const Icon(Icons.view_sidebar_rounded),
            onPressed: onToggleSidebar,
          ),
        ViewerSettingsToggle(
          isShown: showSettings,
          onPressed: ref.read(treeViewStyleProvider.notifier).toggleSettings,
        ),
      ],
    );
  }
}

/// Previous and next tree, with the current one of the file's trees.
class TreeNavigator extends StatelessWidget {
  const TreeNavigator({
    super.key,
    required this.treeIndex,
    required this.treeCount,
    required this.onOpenTree,
  });

  final int treeIndex;

  /// Trees in the file, or null while counting.
  final int? treeCount;
  final ValueChanged<int> onOpenTree;

  @override
  Widget build(BuildContext context) {
    final VisualDensity density = controlDensity(context);
    final int? count = treeCount;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Previous tree',
          visualDensity: density,
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: treeIndex > 0 ? () => onOpenTree(treeIndex - 1) : null,
        ),
        Text(treePosition(treeIndex, count)),
        IconButton(
          tooltip: 'Next tree',
          visualDensity: density,
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: count == null || treeIndex + 1 < count
              ? () => onOpenTree(treeIndex + 1)
              : null,
        ),
      ],
    );
  }
}

/// Finds tips by name, with the number of matches.
class TreeFindField extends StatelessWidget {
  const TreeFindField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.matchCount,
    required this.onFind,
    required this.onFindNext,
    this.expand = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// Tips matching the find text, or null before a search.
  final int? matchCount;
  final ValueChanged<String> onFind;
  final VoidCallback onFindNext;

  /// Whether the field fills the width, as in the settings sheet.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final int? count = matchCount;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: expand ? double.infinity : SeguiTreeLayout.findFieldMax,
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Find tip',
          // Slim, so it fits the header row beside icon buttons.
          contentPadding: const EdgeInsets.symmetric(
            horizontal: SeguiSpacing.sm,
            vertical: SeguiSpacing.xs,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: SeguiControlSize.iconSmall,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: SeguiControlSize.iconSmall + SeguiSpacing.lg,
            minHeight: SeguiControlSize.iconSmall,
          ),
          suffixText: count == null
              ? null
              : count == 0
                  ? 'None'
                  : _countFormat.format(count),
        ),
        onChanged: onFind,
        onSubmitted: (_) {
          onFindNext();
          focusNode.requestFocus();
        },
      ),
    );
  }
}

/// Labeled groups of display controls: scale, zoom, size, layout,
/// selection, style, and the overview. Groups wrap onto more lines when
/// narrow.
class TreeToolbar extends StatelessWidget {
  const TreeToolbar({
    super.key,
    required this.controller,
    required this.rowHeight,
    required this.onRowStep,
    required this.onFitHeight,
    required this.onRoot,
    required this.onRotate,
    required this.onCopy,
  });

  final TreeViewController controller;

  /// Height of one tip row, to turn off the row buttons at their limits.
  final double rowHeight;

  /// Makes rows one step taller, or shorter with a negative step.
  final ValueChanged<int> onRowStep;

  /// Fits every row in the view height.
  final VoidCallback onFitHeight;
  final ValueChanged<TreeRootAction> onRoot;

  /// Rotates the selected branch.
  final VoidCallback onRotate;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      runSpacing: SeguiSpacing.md,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ViewerToolbarGroup(
          isFirst: true,
          label: 'Scale',
          child: TreeScaleControl(controller: controller),
        ),
        ViewerToolbarGroup(
          label: 'Size',
          child: TreeSizeControls(
            controller: controller,
            rowHeight: rowHeight,
            onRowStep: onRowStep,
            onFitHeight: onFitHeight,
          ),
        ),
        ViewerToolbarGroup(
          label: 'Layout',
          child: TreeLayoutControls(controller: controller),
        ),
        ViewerToolbarGroup(
          label: 'Selection',
          child: TreeSelectionControls(
            controller: controller,
            onRoot: onRoot,
            onRotate: onRotate,
            onCopy: onCopy,
          ),
        ),
        ViewerToolbarGroup(
          label: 'Style',
          child: TreeStyleMenu.of(controller),
        ),
        ViewerToolbarGroup(
          label: 'Overview',
          child: TreeOverviewMenu(controller: controller, showLabel: false),
        ),
      ],
    );
  }
}

/// Branch lengths, node heights, or a cladogram.
class TreeScaleControl extends StatelessWidget {
  const TreeScaleControl({
    super.key,
    required this.controller,
    this.expand = false,
  });

  final TreeViewController controller;

  /// Whether the segments fill the width, as in the settings sheet.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final TreeSummary summary = controller.summary;
    final Widget segments = SegmentedButton<TreeLayoutScale>(
      showSelectedIcon: false,
      style: ButtonStyle(visualDensity: controlDensity(context)),
      segments: [
        ButtonSegment(
          value: TreeLayoutScale.lengths,
          label: const Text('Lengths'),
          enabled: summary.hasLengths,
          tooltip: summary.hasLengths ? null : 'No branch lengths',
        ),
        ButtonSegment(
          value: TreeLayoutScale.heights,
          label: const Text('Heights'),
          enabled: summary.hasHeights,
          tooltip: summary.hasHeights
              ? 'Node ages, such as BEAST times'
              : 'No node heights',
        ),
        const ButtonSegment(
          value: TreeLayoutScale.cladogram,
          label: Text('Cladogram'),
        ),
      ],
      selected: {controller.scale},
      onSelectionChanged: (value) => controller.setScale(value.first),
    );
    if (expand) return SizedBox(width: double.infinity, child: segments);
    // Shrinks rather than overflows when the toolbar is narrow.
    return FittedBox(fit: BoxFit.scaleDown, child: segments);
  }
}

/// Zoom out, the zoom level, zoom in, and fit to window.
class TreeZoomControls extends StatelessWidget {
  const TreeZoomControls({super.key, required this.controller});

  final TreeViewController controller;

  @override
  Widget build(BuildContext context) {
    final VisualDensity density = controlDensity(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Zoom out',
          visualDensity: density,
          icon: const Icon(Icons.zoom_out_rounded),
          onPressed: controller.zoom > treeZoomMin
              ? () => controller.zoomBy(-1)
              : null,
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: SeguiSpacing.xxxl),
          child: Text(
            _zoomText(controller.zoom),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        IconButton(
          tooltip: 'Zoom in',
          visualDensity: density,
          icon: const Icon(Icons.zoom_in_rounded),
          onPressed:
              controller.zoom < treeZoomMax ? () => controller.zoomBy(1) : null,
        ),
        IconButton(
          tooltip: 'Fit to window',
          visualDensity: density,
          icon: const Icon(Icons.fit_screen_rounded),
          onPressed: controller.zoom > treeZoomMin ? controller.fit : null,
        ),
      ],
    );
  }

  // Whole numbers without decimals, such as `2×` or `1.5×`.
  static String _zoomText(double zoom) => zoom == zoom.roundToDouble()
      ? '${zoom.toStringAsFixed(0)}×'
      : '${zoom.toStringAsFixed(1)}×';
}

/// The overview plot in its own tinted box, apart from the controls above
/// it. The plot names itself.
class TreeOverviewPanel extends StatelessWidget {
  const TreeOverviewPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(SeguiRadius.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SeguiSpacing.sm,
          vertical: SeguiSpacing.xs,
        ),
        child: child,
      ),
    );
  }
}

/// Ways to size the tree in one tap.
enum TreeSizePreset { shape, fitPanel, readable }

/// Row height and tree width in a sheet on phones: presets for the tree's
/// outline without names, every row in the panel, or readable rows, then
/// sliders.
class TreeSizeSheet extends StatelessWidget {
  const TreeSizeSheet({
    super.key,
    required this.controller,
    required this.fittedRowHeight,
    required this.onRowHeight,
    required this.onFitHeight,
    required this.onPreset,
  });

  final TreeViewController controller;

  /// Row height that fits every row in the panel, read on each rebuild.
  final double Function() fittedRowHeight;
  final ValueChanged<double> onRowHeight;
  final VoidCallback onFitHeight;
  final ValueChanged<TreeSizePreset> onPreset;

  @override
  Widget build(BuildContext context) {
    // The sheet is its own route, so it follows the tree here.
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Consumer(
        builder: (context, ref, _) {
          final double rowHeight =
              ref.watch(treeViewStyleProvider.select((s) => s.rowHeight));
          final bool hasNames =
              ref.watch(treeViewStyleProvider.select((s) => s.showTipNames));
          final bool isFitted =
              controller.widthFactor == 1 && controller.zoom == treeZoomMin;
          final bool rowsFit = (rowHeight - fittedRowHeight()).abs() < 0.5;
          final TreeSizePreset? preset = !isFitted
              ? null
              : !hasNames
                  ? (rowsFit ? TreeSizePreset.shape : null)
                  : rowsFit
                      ? TreeSizePreset.fitPanel
                      : rowHeight == SeguiTreeLayout.row
                          ? TreeSizePreset.readable
                          : null;
          // Fitted rows can be shorter than the usual minimum.
          final double rowMin = math.min(treeRowHeightMin, rowHeight);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: SeguiSpacing.lg,
            children: [
              // Cards share one height, the tallest card's.
              IntrinsicHeight(
                child: Row(
                  spacing: SeguiSpacing.sm,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: TreeSizePresetCard(
                        icon: Icons.account_tree_outlined,
                        label: 'Shape',
                        description: 'Outline, no names',
                        isSelected: preset == TreeSizePreset.shape,
                        onTap: () => onPreset(TreeSizePreset.shape),
                      ),
                    ),
                    Expanded(
                      child: TreeSizePresetCard(
                        icon: Icons.fit_screen_rounded,
                        label: 'Fit to panel',
                        description: 'All rows, named',
                        isSelected: preset == TreeSizePreset.fitPanel,
                        onTap: () => onPreset(TreeSizePreset.fitPanel),
                      ),
                    ),
                    Expanded(
                      child: TreeSizePresetCard(
                        icon: Icons.text_fields_rounded,
                        label: 'Readable',
                        description: 'Full-size names',
                        isSelected: preset == TreeSizePreset.readable,
                        onTap: () => onPreset(TreeSizePreset.readable),
                      ),
                    ),
                  ],
                ),
              ),
              SheetSection(
                label: 'Row height · ${rowHeight.toStringAsFixed(0)} px',
                child: Row(
                  children: [
                    Expanded(
                      child: Slider(
                        min: rowMin,
                        max: treeRowHeightMax,
                        value: rowHeight.clamp(rowMin, treeRowHeightMax),
                        onChanged: onRowHeight,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fit height',
                      icon: const Icon(Icons.height_rounded),
                      onPressed: onFitHeight,
                    ),
                  ],
                ),
              ),
              SheetSection(
                label: 'Tree width · '
                    '${controller.widthFactor.toStringAsFixed(2)}×',
                child: Slider(
                  min: treeWidthMin,
                  max: treeWidthMax,
                  value: controller.widthFactor,
                  onChanged: controller.setWidthFactor,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A tree size preset as a card: an icon, the name, and what it does. The
/// picked one is tinted and outlined.
class TreeSizePresetCard extends StatelessWidget {
  const TreeSizePresetCard({
    super.key,
    required this.icon,
    required this.label,
    required this.description,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String description;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Color foreground =
        isSelected ? colors.onSecondaryContainer : colors.onSurface;
    return Semantics(
      selected: isSelected,
      button: true,
      child: Material(
        color:
            isSelected ? colors.secondaryContainer : colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SeguiRadius.md),
          side: BorderSide(
            color: isSelected ? colors.primary : colors.outlineVariant,
            width: isSelected ? SeguiStroke.regular : SeguiStroke.thin,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(SeguiSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: SeguiSpacing.xs,
              children: [
                Icon(icon, color: isSelected ? colors.primary : foreground),
                Text(
                  label,
                  style: theme.textTheme.titleSmall!.copyWith(
                    color: foreground,
                  ),
                ),
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: isSelected
                        ? colors.onSecondaryContainer
                        : colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Zoom folded to one button showing the zoom level, which opens the zoom
/// controls; phones start with it folded.
class TreeZoomToggle extends StatefulWidget {
  const TreeZoomToggle({super.key, required this.controller});

  final TreeViewController controller;

  @override
  State<TreeZoomToggle> createState() => _TreeZoomToggleState();
}

class _TreeZoomToggleState extends State<TreeZoomToggle> {
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) {
    if (!_isOpen) {
      return TextButton.icon(
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
        icon: const Icon(Icons.zoom_in_rounded),
        label: Text(TreeZoomControls._zoomText(widget.controller.zoom)),
        onPressed: () => setState(() => _isOpen = true),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TreeZoomControls(controller: widget.controller),
        IconButton(
          tooltip: 'Hide zoom',
          visualDensity: controlDensity(context),
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: () => setState(() => _isOpen = false),
        ),
      ],
    );
  }
}

/// Row height and tree width.
class TreeSizeControls extends StatelessWidget {
  const TreeSizeControls({
    super.key,
    required this.controller,
    required this.rowHeight,
    required this.onRowStep,
    required this.onFitHeight,
  });

  final TreeViewController controller;

  /// Height of one tip row, to turn off the row buttons at their limits.
  final double rowHeight;

  /// Makes rows one step taller, or shorter with a negative step.
  final ValueChanged<int> onRowStep;

  /// Fits every row in the view height.
  final VoidCallback onFitHeight;

  @override
  Widget build(BuildContext context) {
    final VisualDensity density = controlDensity(context);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton(
          tooltip: 'Shorter rows',
          visualDensity: density,
          icon: const Icon(Icons.density_small_rounded),
          onPressed: rowHeight > treeRowHeightMin ? () => onRowStep(-1) : null,
        ),
        IconButton(
          tooltip: 'Taller rows',
          visualDensity: density,
          icon: const Icon(Icons.density_large_rounded),
          onPressed: rowHeight < treeRowHeightMax ? () => onRowStep(1) : null,
        ),
        IconButton(
          tooltip: 'Fit height',
          visualDensity: density,
          icon: const Icon(Icons.height_rounded),
          onPressed: onFitHeight,
        ),
        IconButton(
          tooltip: 'Narrower tree',
          visualDensity: density,
          icon: const Icon(Icons.width_normal_rounded),
          onPressed: controller.widthFactor > treeWidthMin
              ? () => controller.stepWidth(-1)
              : null,
        ),
        IconButton(
          tooltip: 'Wider tree',
          visualDensity: density,
          icon: const Icon(Icons.width_wide_rounded),
          onPressed: controller.widthFactor < treeWidthMax
              ? () => controller.stepWidth(1)
              : null,
        ),
      ],
    );
  }
}

/// Tree shape, clade order, and unfold all.
class TreeLayoutControls extends StatelessWidget {
  const TreeLayoutControls({super.key, required this.controller});

  final TreeViewController controller;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const TreeShapeMenu(),
        TreeLadderMenu(controller: controller),
        IconButton(
          tooltip: 'Unfold all',
          visualDensity: controlDensity(context),
          icon: const Icon(Icons.unfold_more_rounded),
          onPressed: controller.unfoldAll,
        ),
      ],
    );
  }
}

/// Rooting and rotating the selected branch, and copying its subtree.
class TreeSelectionControls extends StatelessWidget {
  const TreeSelectionControls({
    super.key,
    required this.controller,
    required this.onRoot,
    required this.onRotate,
    required this.onCopy,
  });

  final TreeViewController controller;
  final ValueChanged<TreeRootAction> onRoot;

  /// Rotates the selected branch.
  final VoidCallback onRotate;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RootMenu(controller: controller, onRoot: onRoot, onRotate: onRotate),
        IconButton(
          tooltip: 'Copy subtree as Newick',
          visualDensity: controlDensity(context),
          icon: const Icon(Icons.copy_rounded),
          onPressed: onCopy,
        ),
      ],
    );
  }
}

/// Tree shape and clade order as radio buttons, and unfold all, for the
/// settings sheet.
class TreeLayoutList extends ConsumerWidget {
  const TreeLayoutList({super.key, required this.controller});

  final TreeViewController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final TreeViewStyleNotifier notifier =
        ref.read(treeViewStyleProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: SeguiSpacing.xl,
      children: [
        SheetSection(
          label: 'Shape',
          child: SheetRadioChoice<TreeViewShape>(
            value: style.shape,
            choices: [
              for (final MapEntry<TreeViewShape, String> shape
                  in treeShapeNames.entries)
                (value: shape.key, label: shape.value),
            ],
            onSelected: (shape) =>
                notifier.update(style.copyWith(shape: shape)),
          ),
        ),
        SheetSection(
          label: 'Clade order',
          child: SheetRadioChoice<TreeLadder>(
            value: style.ladder,
            choices: [
              for (final MapEntry<TreeLadder, String> order
                  in treeLadderNames.entries)
                (value: order.key, label: order.value),
            ],
            onSelected: (ladder) {
              notifier.update(style.copyWith(ladder: ladder));
              controller.setLadder(ladder);
            },
          ),
        ),
        TreeActionTile(
          icon: Icons.unfold_more_rounded,
          label: 'Unfold all',
          onTap: controller.unfoldAll,
        ),
      ],
    );
  }
}

/// Rooting, rotating, and copying the selection as rows, for the settings
/// sheet. Rows that cannot run say why.
class TreeSelectionList extends StatelessWidget {
  const TreeSelectionList({
    super.key,
    required this.controller,
    required this.onRoot,
    required this.onRotate,
    required this.onCopy,
  });

  final TreeViewController controller;
  final ValueChanged<TreeRootAction> onRoot;
  final VoidCallback onRotate;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    // In a sheet, its own route, so it follows the tree here.
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final TreeNodeInfo? info = controller.cursorInfo;
        final TreeSummary summary = controller.summary;
        final bool isSelected = info != null && controller.isSelected;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TreeActionTile(
              icon: Icons.call_split_rounded,
              label: 'Root on selected branch',
              reason: !isSelected
                  ? 'Select a branch first'
                  : info.isRoot
                      ? 'Already the root'
                      : null,
              onTap: () => onRoot(TreeRootAction.branch),
            ),
            TreeActionTile(
              icon: Icons.vertical_align_center_rounded,
              label: 'Midpoint root',
              reason: summary.hasLengths ? null : 'No branch lengths',
              onTap: () => onRoot(TreeRootAction.midpoint),
            ),
            TreeActionTile(
              icon: Icons.restore_rounded,
              label: 'Restore original root',
              reason: summary.isRerooted ? null : 'Not rerooted',
              onTap: () => onRoot(TreeRootAction.original),
            ),
            TreeActionTile(
              icon: Icons.swap_vert_rounded,
              label: 'Rotate selected branch',
              reason: !isSelected
                  ? 'Select a branch first'
                  : info.isLeaf
                      ? 'Tips have nothing to rotate'
                      : null,
              onTap: onRotate,
            ),
            TreeActionTile(
              icon: Icons.copy_rounded,
              label: 'Copy subtree as Newick',
              onTap: onCopy,
            ),
          ],
        );
      },
    );
  }
}

/// A full-width action row, as tall as the sheet's radio rows. A [reason]
/// turns it off and shows below the label.
class TreeActionTile extends StatelessWidget {
  const TreeActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.reason,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? reason;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      leading: Icon(icon),
      title: Text(label),
      subtitle: reason == null ? null : Text(reason!),
      enabled: reason == null,
      onTap: onTap,
    );
  }
}

/// Phone header, like the alignment viewer's: find tips, then buttons
/// that open the tree list, selection, tree size, style, and display
/// settings as sheets,
/// and fold the overview away. Zoom sits in the status bar under the tree. While finding, the row holds the find field,
/// so the tree stays in view. The app bar names the file and tree.
class TreePhoneHeader extends ConsumerWidget {
  const TreePhoneHeader({
    super.key,
    required this.controller,
    required this.onShowTrees,
    required this.onShowSettings,
    required this.onShowSize,
    required this.onShowSelection,
    required this.isFinding,
    required this.onStartFind,
    required this.findController,
    required this.findFocus,
    required this.matchCount,
    required this.onFind,
    required this.onFindNext,
    required this.onFindPrevious,
    required this.onCloseFind,
  });

  final TreeViewController controller;
  final VoidCallback onShowTrees;
  final VoidCallback onShowSettings;
  final VoidCallback onShowSize;
  final VoidCallback onShowSelection;

  /// Whether the row holds the find field in place of the controls.
  final bool isFinding;
  final VoidCallback onStartFind;
  final TextEditingController findController;
  final FocusNode findFocus;

  /// Tips matching the find text, or null before a search.
  final int? matchCount;
  final ValueChanged<String> onFind;
  final VoidCallback onFindNext;
  final VoidCallback onFindPrevious;
  final VoidCallback onCloseFind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isFinding) {
      final bool hasMatches = (matchCount ?? 0) > 0;
      return Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: SeguiSpacing.sm),
              child: TreeFindField(
                controller: findController,
                focusNode: findFocus,
                matchCount: matchCount,
                onFind: onFind,
                onFindNext: onFindNext,
                expand: true,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Previous match',
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
            onPressed: hasMatches ? onFindPrevious : null,
          ),
          IconButton(
            tooltip: 'Next match',
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: hasMatches ? onFindNext : null,
          ),
          IconButton(
            tooltip: 'Close find',
            icon: const Icon(Icons.close_rounded),
            onPressed: onCloseFind,
          ),
        ],
      );
    }
    final bool showOverview =
        ref.watch(treeViewStyleProvider.select((s) => s.showSettings));
    return Row(
      children: [
        IconButton(
          tooltip: 'Find tip',
          icon: const Icon(Icons.search_rounded),
          onPressed: onStartFind,
        ),
        const Spacer(),
        IconButton(
          tooltip: 'Trees and clades',
          icon: const Icon(Icons.view_agenda_outlined),
          onPressed: onShowTrees,
        ),
        IconButton(
          tooltip: 'Selection',
          icon: const Icon(Icons.ads_click_rounded),
          onPressed: onShowSelection,
        ),
        IconButton(
          tooltip: 'Tree size',
          icon: const Icon(Icons.straighten_rounded),
          onPressed: onShowSize,
        ),
        TreeStyleMenu.of(controller),
        ReportSettingsButton(onPressed: onShowSettings),
        ViewerFoldToggle(
          isShown: showOverview,
          onPressed: ref.read(treeViewStyleProvider.notifier).toggleSettings,
        ),
      ],
    );
  }
}

/// Display settings in a sheet on phones: the summary, tree, scale,
/// shape, clade order, layers, and the overview.
class TreeSettingsSheet extends StatelessWidget {
  const TreeSettingsSheet({
    super.key,
    required this.controller,
    required this.treeIndex,
    required this.treeCount,
    required this.onOpenTree,
  });

  final TreeViewController controller;

  /// Open tree, and trees in the file or null while counting.
  final int Function() treeIndex;
  final int? treeCount;
  final ValueChanged<int> onOpenTree;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // The sheet is its own route, so it follows the tree here.
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Consumer(
        builder: (context, ref, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: SeguiSpacing.xl,
            children: [
              Text(
                treeSummaryText(controller.summary),
                style: theme.textTheme.bodySmall!.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (treeHasMany(treeCount))
                SheetSection(
                  label: 'Tree',
                  child: TreeNavigator(
                    treeIndex: treeIndex(),
                    treeCount: treeCount,
                    onOpenTree: onOpenTree,
                  ),
                ),
              SheetSection(
                label: 'Scale',
                child: TreeScaleControl(controller: controller, expand: true),
              ),
              TreeLayoutList(controller: controller),
              TreeLayerBar(controller: controller, isSheet: true),
              SheetSection(
                label: 'Overview',
                child: TreeOverviewMenu(controller: controller, isSheet: true),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Menu of ways to root the tree.
class _RootMenu extends StatelessWidget {
  const _RootMenu({
    required this.controller,
    required this.onRoot,
    required this.onRotate,
  });

  final TreeViewController controller;
  final ValueChanged<TreeRootAction> onRoot;
  final VoidCallback onRotate;

  @override
  Widget build(BuildContext context) {
    final TreeNodeInfo? info = controller.cursorInfo;
    final TreeSummary summary = controller.summary;
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(Icons.call_split_rounded),
          onPressed: info == null || info.isRoot || !controller.isSelected
              ? null
              : () => onRoot(TreeRootAction.branch),
          child: const Text('Root on selected branch'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.vertical_align_center_rounded),
          onPressed:
              summary.hasLengths ? () => onRoot(TreeRootAction.midpoint) : null,
          child: const Text('Midpoint root'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.restore_rounded),
          onPressed:
              summary.isRerooted ? () => onRoot(TreeRootAction.original) : null,
          child: const Text('Restore original root'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.swap_vert_rounded),
          onPressed: info == null || info.isLeaf || !controller.isSelected
              ? null
              : onRotate,
          child: const Text('Rotate selected branch'),
        ),
      ],
      builder: (context, menu, _) => IconButton(
        tooltip: 'Root',
        visualDensity: controlDensity(context),
        icon: const Icon(Icons.account_tree_outlined),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// Layers to show as labels, the layer coloring the branches, and the
/// layer drawn as node bars: toolbar groups, or sheet sections on phones.
class TreeLayerBar extends StatelessWidget {
  const TreeLayerBar({
    super.key,
    required this.controller,
    this.isSheet = false,
  });

  final TreeViewController controller;

  /// Whether the groups stack as sections, as in the settings sheet.
  final bool isSheet;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<String> layers = controller.layers;
    final Widget chips = Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.xs,
      children: [
        for (int i = 0; i < layers.length; i++)
          FilterChip(
            label: Text(layers[i]),
            visualDensity: VisualDensity.compact,
            selected: controller.visibleLayers.contains(i),
            onSelected: (_) => controller.toggleLayer(i),
          ),
      ],
    );
    final bool hasBars = controller.summary.barLayers.isNotEmpty;
    final TreeColorBy? color = controller.colorBy;
    final String? range =
        color == null ? null : '${_value(color.min)} – ${_value(color.max)}';
    if (isSheet) {
      // Sheets have the height to list every choice as a radio button.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: SeguiSpacing.xl,
        children: [
          SheetSection(label: 'Layers', child: chips),
          SheetSection(
            label: range == null ? 'Color by' : 'Color by · $range',
            child: SheetRadioChoice<int?>(
              value: color?.layer,
              choices: [
                (value: null, label: 'None'),
                for (int i = 0; i < layers.length; i++)
                  (value: i, label: layers[i]),
              ],
              onSelected: controller.setColorLayer,
            ),
          ),
          if (hasBars)
            SheetSection(
              label: 'Node bars',
              child: SheetRadioChoice<int?>(
                value: controller.barLayer,
                choices: [
                  (value: null, label: 'None'),
                  for (final int i in controller.summary.barLayers)
                    (value: i, label: layers[i]),
                ],
                onSelected: controller.setBarLayer,
              ),
            ),
        ],
      );
    }
    final Widget colorBy = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: SeguiSpacing.sm,
      children: [
        DropdownButton<int?>(
          isDense: true,
          underline: const SizedBox.shrink(),
          borderRadius: BorderRadius.circular(SeguiRadius.sm),
          value: controller.colorBy?.layer,
          items: [
            const DropdownMenuItem(value: null, child: Text('None')),
            for (int i = 0; i < layers.length; i++)
              DropdownMenuItem(value: i, child: Text(layers[i])),
          ],
          onChanged: controller.setColorLayer,
        ),
        if (range != null) Text(range, style: theme.textTheme.bodySmall),
      ],
    );
    final Widget bars = DropdownButton<int?>(
      key: const ValueKey('tree-node-bars'),
      isDense: true,
      underline: const SizedBox.shrink(),
      borderRadius: BorderRadius.circular(SeguiRadius.sm),
      value: controller.barLayer,
      items: [
        const DropdownMenuItem(value: null, child: Text('None')),
        for (final int i in controller.summary.barLayers)
          DropdownMenuItem(value: i, child: Text(layers[i])),
      ],
      onChanged: controller.setBarLayer,
    );
    return Wrap(
      runSpacing: SeguiSpacing.md,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ViewerToolbarGroup(isFirst: true, label: 'Layers', child: chips),
        ViewerToolbarGroup(label: 'Color by', child: colorBy),
        if (hasBars) ViewerToolbarGroup(label: 'Node bars', child: bars),
      ],
    );
  }

  static String _value(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';
}

/// Mean tip distance from the root along the rows, with the rows in view
/// marked. Tap or drag to jump.
/// Names of overview plots.
const Map<TreeOverviewKind, String> treeOverviewNames = {
  TreeOverviewKind.profile: 'Root-to-tip',
  TreeOverviewKind.lineages: 'Lineages through time',
  TreeOverviewKind.tipDepths: 'Tip depth density',
  TreeOverviewKind.branchLengths: 'Branch lengths',
  TreeOverviewKind.support: 'Support',
  TreeOverviewKind.nodeAges: 'Node age density',
};

/// Note shown after an overview's name, or empty when the plot's note only
/// repeats its axis, as for lineages through time.
String treeOverviewNote(TreeOverviewKind kind, String note) =>
    kind == TreeOverviewKind.lineages ? '' : note;

/// A plot of the whole tree above the canvas: tip depth along the rows,
/// with the rows in view marked (tap or drag to jump), or a summary such as
/// lineages through time, picked with [TreeOverviewMenu].
class TreeOverview extends ConsumerStatefulWidget {
  const TreeOverview({
    super.key,
    required this.controller,
    required this.vertical,
    required this.height,
    this.rowHeight = SeguiTreeLayout.row,
    this.horizontal,
    this.canvasKey,
    this.nameWidth = 0,
  });

  final TreeViewController controller;
  final ScrollController vertical;
  final double height;

  /// Horizontal scroll of the tree canvas, so plots along the tree follow
  /// it.
  final ScrollController? horizontal;

  /// The tree canvas, measured to line plots up with it. Without it, plots
  /// fill the strip.
  final GlobalKey? canvasKey;

  /// Room for tip names on the canvas, from [treeNameWidth].
  final double nameWidth;

  /// Height of one tip row on the canvas.
  final double rowHeight;

  @override
  ConsumerState<TreeOverview> createState() => _TreeOverviewState();
}

class _TreeOverviewState extends ConsumerState<TreeOverview> {
  TreeOverviewPlot? _plot;
  (int, int, TreeLayoutScale, TreeOverviewKind)? _loadedFor;

  // Left edge and width of the tree canvas, relative to the plot strip.
  (double, double)? _canvas;
  final GlobalKey _stripKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TreeViewController controller = widget.controller;
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final List<TreeOverviewKind> kinds = controller.summary.overviews;
    final TreeOverviewKind kind = treeOverviewKind(style, kinds);
    final bool isProfile = kind == TreeOverviewKind.profile;
    // Plots along the tree use the rulers, so only the others need room
    // under the bars for their range.
    final bool alignsWithTree =
        !style.shape.isWhole && _canvas != null && (_plot?.aligns ?? false);
    final double height = isProfile || alignsWithTree
        ? widget.height
        : widget.height + SeguiTreeLayout.overviewLabels;
    final TextStyle labelStyle = theme.textTheme.labelSmall!.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final String note =
        isProfile || _plot == null ? '' : treeOverviewNote(kind, _plot!.note);
    final String name = treeOverviewNames[kind] ?? kind.name;
    // The plot is named once, here, not again on the plot itself.
    final Widget label = Text(
      note.isEmpty ? name : '$name · $note',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: labelStyle,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: SeguiSpacing.xxs,
      children: [
        label,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SizedBox(
                key: _stripKey,
                height: height,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final TreeOverviewPlot? plot = _plot;
                    // Plots along the tree line up with the canvas, unless the
                    // whole tree is drawn in another shape.
                    final (double, double)? canvas =
                        style.shape.isWhole ? null : _canvas;
                    final bool aligns =
                        canvas != null && (plot?.aligns ?? false);
                    final TreeGeometry? geometry = aligns
                        ? TreeGeometry(
                            controller: controller,
                            viewportWidth: canvas.$2,
                            nameWidth: widget.nameWidth,
                          )
                        : null;
                    _load(
                      geometry == null
                          ? constraints.maxWidth
                          : math.min(geometry.treeWidth, treeOverviewMaxWidth),
                      kind,
                    );
                    if (!isProfile) {
                      _measureCanvas();
                      return CustomPaint(
                        size: Size(constraints.maxWidth, height),
                        painter: _PlotPainter(
                          plot: plot,
                          kind: kind,
                          geometry: geometry,
                          canvasLeft: canvas?.$1 ?? 0,
                          horizontal: widget.horizontal,
                          bar: scheme.primary.withValues(alpha: 0.45),
                          second: scheme.primary,
                          axis: scheme.outline,
                          background: theme.colorScheme.surfaceContainerLow,
                          labelStyle: labelStyle,
                          textScaler: MediaQuery.textScalerOf(context),
                        ),
                      );
                    }
                    return GestureDetector(
                      onTapDown: (d) =>
                          _jump(d.localPosition.dx, constraints.maxWidth),
                      onHorizontalDragUpdate: (d) =>
                          _jump(d.localPosition.dx, constraints.maxWidth),
                      child: CustomPaint(
                        size: Size(constraints.maxWidth, height),
                        painter: _OverviewPainter(
                          bins: _plot?.bars ?? const [],
                          rowCount: controller.rowCount,
                          rowHeight: widget.rowHeight,
                          vertical: widget.vertical,
                          bar: scheme.primary.withValues(alpha: 0.45),
                          window: scheme.primary,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // Finds where the tree canvas sits beside the strip after layout, so
  // plots along the tree can line up with it.
  void _measureCanvas() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final RenderObject? canvas =
          widget.canvasKey?.currentContext?.findRenderObject();
      final RenderObject? strip = _stripKey.currentContext?.findRenderObject();
      if (canvas is! RenderBox || strip is! RenderBox) {
        if (_canvas != null) setState(() => _canvas = null);
        return;
      }
      if (!canvas.hasSize || !strip.hasSize) return;
      final double left = canvas.localToGlobal(Offset.zero).dx -
          strip.localToGlobal(Offset.zero).dx;
      final (double, double) next = (left, canvas.size.width);
      if (next != _canvas) setState(() => _canvas = next);
    });
  }

  // One bar per two pixels, reloaded when the rows, scale, or plot change.
  void _load(double width, TreeOverviewKind kind) {
    final TreeViewController controller = widget.controller;
    final int bins = math.max(1, width ~/ 2);
    final (int, int, TreeLayoutScale, TreeOverviewKind) key =
        (bins, controller.layoutVersion, controller.scale, kind);
    if (key == _loadedFor) return;
    _loadedFor = key;
    controller.source.overviewPlot(kind, bins, controller.scale).then((plot) {
      if (mounted && _loadedFor == key) setState(() => _plot = plot);
    }).catchError((_) {});
  }

  void _jump(double x, double width) {
    final ScrollController vertical = widget.vertical;
    if (!vertical.hasClients || width <= 0) return;
    final ScrollPosition position = vertical.position;
    final double fraction = (x / width).clamp(0, 1);
    final double target =
        fraction * widget.controller.rowCount * widget.rowHeight -
            position.viewportDimension / 2;
    vertical.jumpTo(target.clamp(0, position.maxScrollExtent));
  }
}

/// Widest a plot along the tree is drawn at, in pixels, so deep zooms stay
/// quick.
const double treeOverviewMaxWidth = 8000;

/// Top value of a y-axis: whole numbers for counts, a few significant
/// digits for densities.
String treeAxisValue(double value) {
  if (value >= 10 || value == value.roundToDouble()) {
    return value.toStringAsFixed(0);
  }
  if (value >= 1) return value.toStringAsFixed(1);
  final int digits = -(math.log(value) / math.ln10).floor() + 1;
  return value.toStringAsFixed(digits.clamp(1, 6));
}

/// Whether a plot [plotHeight] tall has room for the y-axis title at the
/// top and the zero at the bottom without them overlapping.
bool treeAxisFitsZero(
  double plotHeight,
  double titleHeight,
  double zeroHeight,
) =>
    plotHeight >= titleHeight + zeroHeight + SeguiSpacing.xxs;

/// The y-axis title of [plot], such as "31 Lineages, log".
String treeAxisTitle(TreeOverviewPlot plot) =>
    '${treeAxisValue(plot.yHi)} ${plot.yLabel}${plot.yLog ? ', log' : ''}';

// Bars or a filled curve with a y-axis. Plots along the tree are drawn on
// the canvas's scale ([geometry]), so they line up with the branches and
// follow zoom and scroll, with the y-axis after the tips. Other plots fill
// the strip, less room for the y-axis, with their range at both ends.
class _PlotPainter extends CustomPainter {
  _PlotPainter({
    required this.plot,
    required this.kind,
    required this.geometry,
    required this.canvasLeft,
    required this.horizontal,
    required this.bar,
    required this.second,
    required this.axis,
    required this.background,
    required this.labelStyle,
    required this.textScaler,
  }) : super(repaint: geometry == null ? null : horizontal);

  final TreeOverviewPlot? plot;
  final TreeOverviewKind kind;

  /// Canvas layout when the plot lines up with the tree; null otherwise.
  final TreeGeometry? geometry;

  /// Left edge of the canvas in the strip.
  final double canvasLeft;
  final ScrollController? horizontal;
  final Color bar;
  final Color second;
  final Color axis;
  final Color background;
  final TextStyle labelStyle;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    final TreeOverviewPlot? data = plot;
    if (data == null || data.bars.isEmpty) return;
    final double plotHeight = size.height - SeguiTreeLayout.overviewLabels;
    final TextPainter axisTitle = _text(treeAxisTitle(data))..layout();
    final TextPainter zero = _text('0')..layout();
    const double gap = SeguiSpacing.xs;
    final TreeGeometry? layout = geometry;
    // Screen x of each bar's left and right edge.
    final double left;
    final double right;
    double axisX;
    if (layout != null) {
      final double scroll =
          horizontal?.hasClients ?? false ? horizontal!.offset : 0;
      left = canvasLeft + layout.scale.toPixel(data.lo) - scroll;
      right = canvasLeft + layout.scale.toPixel(data.hi) - scroll;
      axisX = right + gap;
    } else {
      left = 0;
      right = size.width - axisTitle.width - gap * 3;
      axisX = right + gap;
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, plotHeight));
    _paintBars(canvas, data, left, right, plotHeight);
    canvas.restore();

    // Kept in view, over the bars, when the tips are past the right edge.
    final double maxAxisX = size.width - axisTitle.width - gap * 2;
    if (axisX > maxAxisX) {
      axisX = maxAxisX;
      canvas.drawRect(
        Rect.fromLTRB(axisX, 0, size.width, plotHeight),
        Paint()..color = background,
      );
    }
    final Paint line = Paint()
      ..color = axis
      ..strokeWidth = SeguiStroke.thin;
    canvas.drawLine(Offset(axisX, 0), Offset(axisX, plotHeight), line);
    for (final double y in [0.5, plotHeight - 0.5]) {
      canvas.drawLine(Offset(axisX, y), Offset(axisX + gap, y), line);
    }
    // Short plots, as on phones, only have room for the top value, so it
    // centers on the axis and the zero is left out.
    if (treeAxisFitsZero(plotHeight, axisTitle.height, zero.height)) {
      axisTitle.paint(canvas, Offset(axisX + gap * 1.5, 0));
      zero.paint(canvas, Offset(axisX + gap * 1.5, plotHeight - zero.height));
    } else {
      axisTitle.paint(
        canvas,
        Offset(axisX + gap * 1.5, (plotHeight - axisTitle.height) / 2),
      );
    }
    axisTitle.dispose();
    zero.dispose();
    _paintLabels(canvas, size, data, right);
  }

  void _paintBars(
    Canvas canvas,
    TreeOverviewPlot data,
    double left,
    double right,
    double plotHeight,
  ) {
    final double width = (right - left) / data.bars.length;
    final bool isCurve = kind == TreeOverviewKind.lineages ||
        kind == TreeOverviewKind.tipDepths ||
        kind == TreeOverviewKind.nodeAges;
    if (isCurve) {
      final Path path = Path()..moveTo(left, plotHeight);
      for (int i = 0; i < data.bars.length; i++) {
        final double y = plotHeight * (1 - data.bars[i]);
        final double x = left + i * width;
        if (kind == TreeOverviewKind.lineages) {
          // Lineage counts change in steps.
          path
            ..lineTo(x, y)
            ..lineTo(x + width, y);
        } else {
          path.lineTo(x + width / 2, y);
        }
      }
      path
        ..lineTo(right, plotHeight)
        ..close();
      canvas.drawPath(path, Paint()..color = bar);
      return;
    }
    void bars(List<double> values, Color color) {
      final Paint paint = Paint()..color = color;
      for (int i = 0; i < values.length; i++) {
        final double h = values[i] * plotHeight;
        if (h <= 0) continue;
        canvas.drawRect(
          Rect.fromLTWH(left + i * width, plotHeight - h, width, h),
          paint,
        );
      }
    }

    bars(data.bars, bar);
    // Internal branches over all branches.
    bars(data.second, second);
  }

  // The name and note in the middle; plots that do not line up with the
  // tree also show their range at both ends, as the rulers do not apply.
  void _paintLabels(
    Canvas canvas,
    Size size,
    TreeOverviewPlot data,
    double right,
  ) {
    // Plots along the tree are measured by the rulers.
    if (geometry != null) return;
    final double y = size.height - SeguiTreeLayout.overviewLabels;
    String format(double v) {
      final int digits = v.abs() >= 100 ? 0 : (v.abs() >= 1 ? 2 : 3);
      return v.toStringAsFixed(digits);
    }

    final double width = math.max(0, right);
    final TextPainter low = _text(format(data.lo))..layout();
    final TextPainter high = _text(format(data.hi))..layout();
    low.paint(canvas, Offset(0, y));
    high.paint(canvas, Offset(width - high.width, y));
    low.dispose();
    high.dispose();
  }

  TextPainter _text(String value) => TextPainter(
        text: TextSpan(text: value, style: labelStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
        ellipsis: '…',
      );

  @override
  bool shouldRepaint(_PlotPainter oldDelegate) => true;
}

class _OverviewPainter extends CustomPainter {
  _OverviewPainter({
    required this.bins,
    required this.rowCount,
    required this.rowHeight,
    required this.vertical,
    required this.bar,
    required this.window,
  }) : super(repaint: vertical);

  final List<double> bins;
  final int rowCount;
  final double rowHeight;
  final ScrollController vertical;
  final Color bar;
  final Color window;

  @override
  void paint(Canvas canvas, Size size) {
    if (bins.isNotEmpty) {
      final double width = size.width / bins.length;
      final Paint paint = Paint()..color = bar;
      for (int i = 0; i < bins.length; i++) {
        final double h = math.max(SeguiStroke.thin, bins[i] * size.height);
        canvas.drawRect(
          Rect.fromLTWH(i * width, size.height - h, width, h),
          paint,
        );
      }
    }
    if (!vertical.hasClients || rowCount == 0) return;
    final ScrollPosition position = vertical.position;
    if (!position.hasViewportDimension) return;
    final double total = rowCount * rowHeight;
    // Inset by half the stroke and clamped, so the box stays inside the
    // strip even when the whole tree fits in view.
    const double half = SeguiStroke.regular / 2;
    final double right = size.width - half;
    final double from =
        (position.pixels / total * size.width).clamp(half, right);
    final double to =
        ((position.pixels + position.viewportDimension) / total * size.width)
            .clamp(from, right);
    canvas.drawRect(
      Rect.fromLTRB(
        from,
        half,
        math.max(to, math.min(from + SeguiStroke.regular, right)),
        size.height - half,
      ),
      Paint()
        ..color = window
        ..style = PaintingStyle.stroke
        ..strokeWidth = SeguiStroke.regular,
    );
  }

  @override
  bool shouldRepaint(_OverviewPainter oldDelegate) =>
      !identical(oldDelegate.bins, bins) || oldDelegate.rowCount != rowCount;
}

/// Trees in the file and named clades.
class TreeSidebar extends StatefulWidget {
  const TreeSidebar({
    super.key,
    required this.controller,
    required this.treeIndex,
    required this.treeCount,
    required this.onOpenTree,
    this.width = SeguiTreeLayout.sidebar,
    this.onPicked,
  });

  final TreeViewController controller;
  final int treeIndex;
  final int? treeCount;
  final ValueChanged<int> onOpenTree;
  final double width;

  /// Called after a tree or clade is picked, such as to close a sheet.
  final VoidCallback? onPicked;

  @override
  State<TreeSidebar> createState() => _TreeSidebarState();
}

class _TreeSidebarState extends State<TreeSidebar> {
  late Future<List<TreeClade>> _clades = widget.controller.source.namedClades();
  late int _rootVersion = widget.controller.rootVersion;

  @override
  void didUpdateWidget(TreeSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Rooting renumbers nodes, so clades are read again.
    if (!identical(oldWidget.controller.source, widget.controller.source) ||
        widget.controller.rootVersion != _rootVersion) {
      _rootVersion = widget.controller.rootVersion;
      _clades = widget.controller.source.namedClades();
    }
  }

  @override
  Widget build(BuildContext context) {
    final int trees = widget.treeCount ?? widget.treeIndex + 1;
    return SizedBox(
      width: widget.width,
      child: DefaultTabController(
        length: 2,
        child: Column(
          children: [
            const TabBar(tabs: [Tab(text: 'Trees'), Tab(text: 'Clades')]),
            Expanded(
              child: TabBarView(
                children: [
                  ListView.builder(
                    itemCount: trees,
                    itemBuilder: (context, i) => ListTile(
                      dense: true,
                      selected: i == widget.treeIndex,
                      title: Text('Tree ${_countFormat.format(i + 1)}'),
                      onTap: () {
                        widget.onPicked?.call();
                        widget.onOpenTree(i);
                      },
                    ),
                  ),
                  FutureBuilder<List<TreeClade>>(
                    future: _clades,
                    builder: (context, snapshot) {
                      final List<TreeClade>? clades = snapshot.data;
                      if (clades == null) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (clades.isEmpty) {
                        return const Center(child: Text('No named clades'));
                      }
                      return ListView.builder(
                        itemCount: clades.length,
                        itemBuilder: (context, i) => ListTile(
                          dense: true,
                          selected: clades[i].node == widget.controller.cursor,
                          title: Text(
                            clades[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Text(_countFormat.format(clades[i].tips)),
                          onTap: () {
                            widget.onPicked?.call();
                            widget.controller.goTo(clades[i].node);
                          },
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Details of the node at the cursor.
class TreeStatusBar extends StatelessWidget {
  const TreeStatusBar({
    super.key,
    required this.controller,
    this.isTouch = false,
  });

  final TreeViewController controller;
  final bool isTouch;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool hasSelection =
        controller.isSelected && controller.cursorInfo != null;
    return Row(
      children: [
        Expanded(
          child: Text(
            // Without a selection, the hint shows how to select.
            treeNodeStatus(
              hasSelection ? controller.cursorInfo : null,
              isTouch: isTouch,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // The selected node reads first; the hint stays muted.
            style: theme.textTheme.bodySmall!.copyWith(
              color: hasSelection
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        // Zoom sits under the tree, so it never covers tip names. Phones
        // fold it to one button, leaving the status more room.
        if (isTouch)
          TreeZoomToggle(controller: controller)
        else
          TreeZoomControls(controller: controller),
      ],
    );
  }
}

/// Status line for [info], such as `Clade · 12 tips · Support 98`.
String treeNodeStatus(TreeNodeInfo? info, {bool isTouch = false}) {
  final String hint = isTouch
      ? 'Tap to select · tap again to fold · hold for actions'
      : 'Click a node to select it, twice to fold a clade · '
          '${PlatformKeys.primaryLabel}+F finds tips';
  if (info == null) return hint;
  final List<String> parts = [];
  final String? label =
      info.label == null || info.label!.isEmpty ? null : info.label;
  if (info.isLeaf) {
    parts.add(label ?? 'Unnamed tip');
  } else {
    final String kind = info.isRoot ? 'Root' : 'Clade';
    // Numeric labels are support values, listed with the layers.
    parts.add(label != null && double.tryParse(label) == null
        ? '$kind $label'
        : kind);
    parts.add('${_countFormat.format(info.tips)} tips'
        '${info.isFolded ? ' (folded)' : ''}');
  }
  if (info.hybrid != null) parts.add('hybrid ${info.hybrid}');
  for (final TreeLayerValue value in info.values) {
    parts.add('${value.name} ${value.value}');
  }
  return parts.join(' · ');
}

/// Opens the [TreeStylePanel] from the header.
class TreeStyleMenu extends StatelessWidget {
  const TreeStyleMenu({
    super.key,
    required this.hasBars,
    this.hasAges = false,
    this.checkTipFormat,
    this.supportInfo,
    this.controller,
  });

  /// Whether the tree has intervals to draw as node bars.
  final bool hasBars;

  /// Whether the tree has node ages, for the geologic timescale.
  final bool hasAges;

  /// Returns the error of an invalid tip format, or null.
  final String? Function(TreeTipFormat format)? checkTipFormat;

  /// Support cutoffs of the open tree, for node symbol settings.
  final TreeSupportInfo Function(TreeSupportPreset? preset, [int? part])?
      supportInfo;

  /// The open tree, for collapsing weak branches.
  final TreeViewController? controller;

  /// Style menu for the tree of [controller].
  factory TreeStyleMenu.of(TreeViewController controller, {Key? key}) {
    final TreeSummary summary = controller.summary;
    return TreeStyleMenu(
      key: key,
      hasBars: summary.barLayers.isNotEmpty,
      hasAges: summary.hasHeights,
      checkTipFormat: controller.source.tipFormatError,
      supportInfo: controller.supportInfo,
      controller: controller,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isPhoneScreen(context)) {
      return IconButton(
        tooltip: 'Style',
        icon: const Icon(Icons.palette_outlined),
        onPressed: () => showResponsiveSheet<void>(
          context: context,
          builder: (context) => SheetContent(
            title: 'Style',
            hasDone: true,
            child: TreeStylePanel(
              hasBars: hasBars,
              hasAges: hasAges,
              checkTipFormat: checkTipFormat,
              supportInfo: supportInfo,
              controller: controller,
              isSheet: true,
            ),
          ),
        ),
      );
    }
    return MenuAnchor(
      menuChildren: [
        TreeStylePanel(
          hasBars: hasBars,
          hasAges: hasAges,
          checkTipFormat: checkTipFormat,
          supportInfo: supportInfo,
          controller: controller,
        ),
      ],
      builder: (context, menu, _) => IconButton(
        tooltip: 'Style',
        visualDensity: controlDensity(context),
        icon: const Icon(Icons.palette_outlined),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// Tip names, branch width, node bars, axis, and decimals of the tree
/// viewer.
class TreeStylePanel extends ConsumerWidget {
  const TreeStylePanel({
    super.key,
    required this.hasBars,
    this.hasAges = false,
    this.checkTipFormat,
    this.supportInfo,
    this.controller,
    this.isSheet = false,
  });

  /// Whether the panel fills a sheet rather than a menu.
  final bool isSheet;

  /// Whether the tree has intervals to draw as node bars.
  final bool hasBars;

  /// Whether the tree has node ages, for the geologic timescale.
  final bool hasAges;

  /// Returns the error of an invalid tip format, or null.
  final String? Function(TreeTipFormat format)? checkTipFormat;

  /// Support cutoffs of the open tree, for node symbol settings.
  final TreeSupportInfo Function(TreeSupportPreset? preset, [int? part])?
      supportInfo;

  /// The open tree, for collapsing weak branches.
  final TreeViewController? controller;

  static const Map<TreeItalicRule, String> _italicRules = {
    TreeItalicRule.off: 'Off',
    TreeItalicRule.genusSpecies: 'Genus species',
    TreeItalicRule.withSubspecies: 'With subspecies',
    TreeItalicRule.firstWords: 'First words',
    TreeItalicRule.pattern: 'Regex',
  };

  static const Map<TreeBarColor, String> _barColors = {
    TreeBarColor.primary: 'Primary',
    TreeBarColor.secondary: 'Secondary',
    TreeBarColor.tertiary: 'Tertiary',
    TreeBarColor.error: 'Red',
    TreeBarColor.branch: 'Branch colors',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final TreeViewStyleNotifier notifier =
        ref.read(treeViewStyleProvider.notifier);
    final TextTheme text = Theme.of(context).textTheme;
    final TextStyle helper = text.bodySmall!.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    // The first section has no divider above it.
    final String first =
        style.shape == TreeViewShape.circular ? 'Circular tree' : 'Selection';
    return SizedBox(
      width: isSheet ? double.infinity : SeguiTreeLayout.stylePanel,
      child: Padding(
        padding: isSheet
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(
                horizontal: SeguiSpacing.lg,
                vertical: SeguiSpacing.sm,
              ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (style.shape == TreeViewShape.circular) ...[
              ViewerSectionHeading('Circular tree',
                  isFirst: first == 'Circular tree'),
              TreeStyleSlider(
                label: 'Opening',
                value: style.openAngle,
                min: 30,
                max: 360,
                divisions: 11,
                shown: '${style.openAngle.round()}°',
                onChanged: (v) => notifier.update(style.copyWith(openAngle: v)),
              ),
            ],
            ViewerSectionHeading('Selection', isFirst: first == 'Selection'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Show selection', style: text.bodyMedium),
              subtitle: Text(
                'Off draws the selected node like the others.',
                style: helper,
              ),
              value: style.showSelection,
              onChanged: (v) =>
                  notifier.update(style.copyWith(showSelection: v)),
            ),
            ViewerSectionHeading('Branches', isFirst: first == 'Branches'),
            TreeStyleSlider(
              label: 'Width',
              value: style.branchWidth,
              min: 0.5,
              max: 4,
              divisions: 14,
              shown: style.branchWidth.toStringAsFixed(2),
              onChanged: (v) => notifier.update(style.copyWith(branchWidth: v)),
            ),
            ViewerSectionHeading('Labels', isFirst: first == 'Labels'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Tip names', style: text.bodyMedium),
              value: style.showTipNames,
              onChanged: (v) =>
                  notifier.update(style.copyWith(showTipNames: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Branch labels', style: text.bodyMedium),
              subtitle: Text('Layer values on branches', style: helper),
              value: style.showBranchLabels,
              onChanged: (v) =>
                  notifier.update(style.copyWith(showBranchLabels: v)),
            ),
            if (style.showTipNames)
              TreeTipNameSettings(
                style: style,
                notifier: notifier,
                check: checkTipFormat ?? (_) => null,
              ),
            if (hasBars) ...[
              ViewerSectionHeading('Node bars', isFirst: first == 'Node bars'),
              Wrap(
                spacing: SeguiSpacing.xs,
                runSpacing: SeguiSpacing.xs,
                children: [
                  for (final MapEntry<TreeBarColor, String> color
                      in _barColors.entries)
                    ChoiceChip(
                      label: Text(color.value),
                      visualDensity: VisualDensity.compact,
                      selected: style.barColor == color.key,
                      onSelected: (_) =>
                          notifier.update(style.copyWith(barColor: color.key)),
                    ),
                ],
              ),
              TreeStyleSlider(
                label: 'Opacity',
                value: style.barOpacity,
                min: 0.1,
                max: 1,
                divisions: 9,
                shown: '${(style.barOpacity * 100).round()}%',
                onChanged: (v) =>
                    notifier.update(style.copyWith(barOpacity: v)),
              ),
              TreeStyleSlider(
                label: 'Thickness',
                value: style.barThickness,
                min: 0.2,
                max: 1,
                divisions: 8,
                shown: '${(style.barThickness * 100).round()}%',
                onChanged: (v) =>
                    notifier.update(style.copyWith(barThickness: v)),
              ),
            ],
            if (supportInfo != null)
              TreeSupportSettings(
                supportInfo: supportInfo!,
                controller: controller,
              ),
            if (hasAges) const TreeTimescaleSettings(),
            ViewerSectionHeading('Axis', isFirst: first == 'Axis'),
            Wrap(
              spacing: SeguiSpacing.xs,
              runSpacing: SeguiSpacing.xs,
              children: [
                FilterChip(
                  label: const Text('Top ruler'),
                  visualDensity: VisualDensity.compact,
                  selected: style.showTopRuler,
                  onSelected: (v) =>
                      notifier.update(style.copyWith(showTopRuler: v)),
                ),
                FilterChip(
                  label: const Text('Bottom ruler'),
                  visualDensity: VisualDensity.compact,
                  selected: style.showBottomRuler,
                  onSelected: (v) =>
                      notifier.update(style.copyWith(showBottomRuler: v)),
                ),
                FilterChip(
                  label: const Text('Grid'),
                  visualDensity: VisualDensity.compact,
                  selected: style.showGrid,
                  onSelected: (v) =>
                      notifier.update(style.copyWith(showGrid: v)),
                ),
                FilterChip(
                  label: const Text('Scale bar'),
                  visualDensity: VisualDensity.compact,
                  selected: style.showScaleBar,
                  onSelected: (v) =>
                      notifier.update(style.copyWith(showScaleBar: v)),
                ),
              ],
            ),
            if (style.showScaleBar) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('End marks', style: text.bodyMedium),
                value: style.scaleBarEnds,
                onChanged: (v) =>
                    notifier.update(style.copyWith(scaleBarEnds: v)),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TreeControlLabel('Length position'),
                  const SizedBox(height: SeguiSpacing.xxs),
                  SegmentedButton<TreeScaleBarLabel>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(
                        value: TreeScaleBarLabel.right,
                        label: Text('Right'),
                      ),
                      ButtonSegment(
                        value: TreeScaleBarLabel.above,
                        label: Text('Above'),
                      ),
                      ButtonSegment(
                        value: TreeScaleBarLabel.below,
                        label: Text('Below'),
                      ),
                    ],
                    selected: {style.scaleBarLabel},
                    onSelectionChanged: (value) => notifier
                        .update(style.copyWith(scaleBarLabel: value.first)),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TreeControlLabel('Place'),
                  const SizedBox(height: SeguiSpacing.xxs),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(value: true, label: Text('Top')),
                      ButtonSegment(value: false, label: Text('Bottom')),
                    ],
                    selected: {style.scaleBarTop},
                    onSelectionChanged: (value) => notifier
                        .update(style.copyWith(scaleBarTop: value.first)),
                  ),
                ],
              ),
              const SizedBox(height: SeguiSpacing.xs),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TreeControlLabel('Align'),
                  const SizedBox(height: SeguiSpacing.xxs),
                  SegmentedButton<TreeScaleBarAlign>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(
                        value: TreeScaleBarAlign.left,
                        label: Text('Left'),
                      ),
                      ButtonSegment(
                        value: TreeScaleBarAlign.center,
                        label: Text('Center'),
                      ),
                      ButtonSegment(
                        value: TreeScaleBarAlign.right,
                        label: Text('Right'),
                      ),
                    ],
                    selected: {style.scaleBarAlign},
                    onSelectionChanged: (value) => notifier
                        .update(style.copyWith(scaleBarAlign: value.first)),
                  ),
                ],
              ),
              TreeScaleBarLengthField(
                value: style.scaleBarLength,
                onChanged: (v) =>
                    notifier.update(style.copyWith(scaleBarLength: () => v)),
              ),
            ],
            TreeDecimalsField(
              label: 'Axis decimals',
              value: style.axisDecimals,
              onChanged: (v) =>
                  notifier.update(style.copyWith(axisDecimals: () => v)),
            ),
            ViewerSectionHeading('Values', isFirst: first == 'Values'),
            TreeDecimalsField(
              label: 'Value decimals',
              value: style.labelDecimals,
              onChanged: (v) =>
                  notifier.update(style.copyWith(labelDecimals: () => v)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tip name size, weight, alignment, renaming, and italics.
class TreeTipNameSettings extends StatelessWidget {
  const TreeTipNameSettings({
    super.key,
    required this.style,
    required this.notifier,
    required this.check,
  });

  final TreeViewStyle style;
  final TreeViewStyleNotifier notifier;

  /// Error of a tip format, or null when it is valid.
  final String? Function(TreeTipFormat format) check;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double themeSize = text.bodySmall?.fontSize ?? 12;
    // Errors of the rename and the italic pattern, checked apart.
    final String? renameError =
        check(style.copyWith(italicRule: TreeItalicRule.off).tipFormat);
    final String? italicError = style.italicRule == TreeItalicRule.pattern
        ? check(style.copyWith(tipFind: '').tipFormat)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const ViewerSectionHeading('Tip names'),
        TreeStyleSlider(
          label: 'Size',
          value: style.tipFontSize ?? themeSize,
          min: treeTipFontMin,
          max: treeTipFontMax,
          divisions: (treeTipFontMax - treeTipFontMin).round(),
          shown: '${(style.tipFontSize ?? themeSize).round()}',
          // Rows grow to fit larger names.
          onChanged: (v) => notifier.update(style.copyWith(
            tipFontSize: () => v,
            rowHeight: math.max(style.rowHeight, v + SeguiSpacing.sm),
          )),
        ),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            FilterChip(
              label: const Text('Bold'),
              visualDensity: VisualDensity.compact,
              selected: style.boldTips,
              onSelected: (v) => notifier.update(style.copyWith(boldTips: v)),
            ),
            FilterChip(
              label: const Text('Align'),
              visualDensity: VisualDensity.compact,
              selected: style.alignTips,
              onSelected: (v) => notifier.update(style.copyWith(alignTips: v)),
            ),
            FilterChip(
              label: const Text('_ as space'),
              visualDensity: VisualDensity.compact,
              selected: style.tipSpaces,
              onSelected: (v) => notifier.update(style.copyWith(tipSpaces: v)),
            ),
          ],
        ),
        const SizedBox(height: SeguiSpacing.sm),
        TreeControlLabel('Italic'),
        const SizedBox(height: SeguiSpacing.xxs),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            for (final MapEntry<TreeItalicRule, String> rule
                in TreeStylePanel._italicRules.entries)
              ChoiceChip(
                label: Text(rule.value),
                visualDensity: VisualDensity.compact,
                selected: style.italicRule == rule.key,
                onSelected: (_) =>
                    notifier.update(style.copyWith(italicRule: rule.key)),
              ),
          ],
        ),
        if (style.italicRule == TreeItalicRule.firstWords)
          Row(
            children: [
              const Expanded(child: TreeControlLabel('Words')),
              IconButton(
                tooltip: 'Fewer words',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_rounded),
                onPressed: style.italicWords > 1
                    ? () => notifier.update(
                        style.copyWith(italicWords: style.italicWords - 1))
                    : null,
              ),
              SizedBox(
                width: SeguiSpacing.xxxl,
                child: Text(
                  '${style.italicWords}',
                  textAlign: TextAlign.center,
                  style: TreeStyleSlider.valueStyle(context),
                ),
              ),
              IconButton(
                tooltip: 'More words',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_rounded),
                onPressed: () => notifier
                    .update(style.copyWith(italicWords: style.italicWords + 1)),
              ),
            ],
          ),
        if (style.italicRule == TreeItalicRule.pattern)
          TreeTipTextField(
            fieldKey: const ValueKey('tree-italic-pattern'),
            label: 'Italic regex',
            value: style.italicPattern,
            errorText: italicError == null ? null : 'Invalid regex',
            onChanged: (v) => notifier.update(style.copyWith(italicPattern: v)),
          ),
        TreeTipTextField(
          fieldKey: const ValueKey('tree-tip-find'),
          label: 'Find',
          value: style.tipFind,
          errorText: renameError == null ? null : 'Invalid regex',
          onChanged: (v) => notifier.update(style.copyWith(tipFind: v)),
        ),
        TreeTipTextField(
          fieldKey: const ValueKey('tree-tip-replace'),
          label: 'Replace',
          value: style.tipReplace,
          hint: style.tipRegex ? r'Text or $1' : 'Text',
          onChanged: (v) => notifier.update(style.copyWith(tipReplace: v)),
        ),
        const SizedBox(height: SeguiSpacing.xs),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            FilterChip(
              label: const Text('Regex'),
              visualDensity: VisualDensity.compact,
              selected: style.tipRegex,
              onSelected: (v) => notifier.update(style.copyWith(tipRegex: v)),
            ),
            if (style.tipRegex)
              FilterChip(
                label: const Text('All matches'),
                visualDensity: VisualDensity.compact,
                selected: style.tipAllMatches,
                onSelected: (v) =>
                    notifier.update(style.copyWith(tipAllMatches: v)),
              ),
          ],
        ),
      ],
    );
  }
}

/// A setting's name above or beside its control, a step below section
/// headings.
class TreeControlLabel extends StatelessWidget {
  const TreeControlLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(label, style: Theme.of(context).textTheme.bodyMedium);
  }
}

/// A named slider with its value after it, for style settings.
class TreeStyleSlider extends StatelessWidget {
  const TreeStyleSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.shown,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;

  /// The value as shown, such as `24°` or `50%`.
  final String shown;
  final ValueChanged<double> onChanged;

  /// Muted figures that line up, for setting values.
  static TextStyle valueStyle(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.textTheme.labelMedium!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: SeguiTreeLayout.styleLabel,
          child: TreeControlLabel(label),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: shown,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: SeguiSpacing.xxxl,
          child: Text(shown, style: valueStyle(context)),
        ),
      ],
    );
  }
}

/// A labeled text field for tip name settings, following changes made
/// elsewhere without fighting typing.
class TreeTipTextField extends StatefulWidget {
  const TreeTipTextField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.fieldKey,
    this.hint,
    this.errorText,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final Key? fieldKey;
  final String? hint;
  final String? errorText;

  @override
  State<TreeTipTextField> createState() => _TreeTipTextFieldState();
}

class _TreeTipTextFieldState extends State<TreeTipTextField> {
  late final TextEditingController _text =
      TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(TreeTipTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _text.text) _text.text = widget.value;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: SeguiSpacing.sm),
      child: TextField(
        key: widget.fieldKey,
        controller: _text,
        style: Theme.of(context).textTheme.bodySmall,
        decoration: InputDecoration(
          isDense: true,
          labelText: widget.label,
          hintText: widget.hint,
          errorText: widget.errorText,
          suffixIcon: widget.value.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    _text.clear();
                    widget.onChanged('');
                  },
                ),
        ),
        onChanged: widget.onChanged,
      ),
    );
  }
}

/// Steps decimals from Auto through 0 to [treeDecimalsMax].
class TreeDecimalsField extends StatelessWidget {
  const TreeDecimalsField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;

  /// Decimals, or null for Auto.
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final int? current = value;
    return Row(
      children: [
        Expanded(child: Text(label, style: text.bodySmall)),
        IconButton(
          tooltip: 'Fewer $label',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove_rounded),
          // Below 0 is Auto.
          onPressed: current == null
              ? null
              : () => onChanged(current == 0 ? null : current - 1),
        ),
        SizedBox(
          width: SeguiSpacing.xxxl,
          child: Text(
            current == null ? 'Auto' : '$current',
            textAlign: TextAlign.center,
            style: text.labelMedium,
          ),
        ),
        IconButton(
          tooltip: 'More $label',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add_rounded),
          onPressed: current != null && current >= treeDecimalsMax
              ? null
              : () => onChanged(current == null ? 0 : current + 1),
        ),
      ],
    );
  }
}

/// Scale bar length in tree units, or empty for a round one picked from the
/// zoom.
class TreeScaleBarLengthField extends StatefulWidget {
  const TreeScaleBarLengthField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  /// The length set, or null for Auto.
  final double? value;
  final ValueChanged<double?> onChanged;

  @override
  State<TreeScaleBarLengthField> createState() =>
      _TreeScaleBarLengthFieldState();
}

class _TreeScaleBarLengthFieldState extends State<TreeScaleBarLengthField> {
  late final TextEditingController _text =
      TextEditingController(text: _format(widget.value));

  static String _format(double? value) => value == null ? '' : '$value';

  @override
  void didUpdateWidget(TreeScaleBarLengthField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follow changes made elsewhere, such as Auto, without fighting typing.
    if (widget.value != double.tryParse(_text.text.trim())) {
      _text.text = _format(widget.value);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double? parsed = double.tryParse(_text.text.trim());
    final bool isInvalid =
        _text.text.trim().isNotEmpty && (parsed == null || parsed <= 0);
    return Padding(
      padding: const EdgeInsets.only(top: SeguiSpacing.sm),
      child: Row(
        children: [
          Expanded(child: Text('Length', style: text.bodySmall)),
          SizedBox(
            width: SeguiTreeLayout.styleLengthField,
            child: TextField(
              key: const ValueKey('tree-scale-bar-length'),
              controller: _text,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Auto',
                errorText: isInvalid ? 'Above 0' : null,
              ),
              onChanged: (value) {
                setState(() {});
                final double? length = double.tryParse(value.trim());
                if (value.trim().isEmpty) {
                  widget.onChanged(null);
                } else if (length != null && length > 0) {
                  widget.onChanged(length);
                }
              },
            ),
          ),
          IconButton(
            tooltip: 'Auto length',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.restart_alt_rounded),
            onPressed: widget.value == null
                ? null
                : () {
                    _text.clear();
                    widget.onChanged(null);
                  },
          ),
        ],
      ),
    );
  }
}

/// Names of tree shapes.
const Map<TreeViewShape, String> treeShapeNames = {
  TreeViewShape.rectangular: 'Rectangular',
  TreeViewShape.vertical: 'Vertical',
  TreeViewShape.verticalUp: 'Vertical, root at bottom',
  TreeViewShape.slanted: 'Slanted',
  TreeViewShape.curved: 'Curved',
  TreeViewShape.circular: 'Circular',
  TreeViewShape.unrooted: 'Unrooted',
};

/// Picks how the tree is drawn.
class TreeShapeMenu extends ConsumerWidget {
  const TreeShapeMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    return PopupMenuButton<TreeViewShape>(
      tooltip: 'Shape: ${treeShapeNames[style.shape]}',
      icon: const Icon(Icons.account_tree_rounded),
      initialValue: style.shape,
      onSelected: (shape) => ref
          .read(treeViewStyleProvider.notifier)
          .update(style.copyWith(shape: shape)),
      itemBuilder: (context) => [
        for (final MapEntry<TreeViewShape, String> shape
            in treeShapeNames.entries)
          PopupMenuItem(value: shape.key, child: Text(shape.value)),
      ],
    );
  }
}

/// Picks the overview plot from those the tree has: a dropdown, or on
/// phones a sheet of choices.
class TreeOverviewMenu extends ConsumerWidget {
  const TreeOverviewMenu({
    super.key,
    required this.controller,
    this.showLabel = true,
    this.isSheet = false,
  });

  final TreeViewController controller;

  /// Whether "Overview" shows before the choice.
  final bool showLabel;

  /// Whether the choices list as radio buttons, as in the settings sheet.
  final bool isSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final List<TreeOverviewKind> kinds = controller.summary.overviews;
    final TreeViewStyleNotifier notifier =
        ref.read(treeViewStyleProvider.notifier);
    if (isSheet) {
      return SheetRadioChoice<TreeOverviewKind>(
        value: treeOverviewKind(style, kinds),
        choices: [
          for (final TreeOverviewKind kind in kinds)
            (value: kind, label: treeOverviewNames[kind] ?? kind.name),
        ],
        onSelected: (kind) => notifier.update(style.copyWith(overview: kind)),
      );
    }
    return AdaptiveChoice<TreeOverviewKind>(
      title: 'Overview',
      showLabel: showLabel,
      value: treeOverviewKind(style, kinds),
      choices: [
        for (final TreeOverviewKind kind in kinds)
          (value: kind, label: treeOverviewNames[kind] ?? kind.name),
      ],
      onSelected: (kind) => ref
          .read(treeViewStyleProvider.notifier)
          .update(style.copyWith(overview: kind)),
    );
  }
}

/// Overview plot shown for [style]: its pick when the tree has it, else
/// tip depth along rows.
TreeOverviewKind treeOverviewKind(
  TreeViewStyle style,
  List<TreeOverviewKind> kinds,
) {
  return kinds.contains(style.overview)
      ? style.overview
      : TreeOverviewKind.profile;
}

/// Names of clade orders.
const Map<TreeLadder, String> treeLadderNames = {
  TreeLadder.fileOrder: 'File order',
  TreeLadder.largerFirst: 'Larger clades first',
  TreeLadder.smallerFirst: 'Smaller clades first',
};

/// Orders sister clades by size, or back to the file order.
class TreeLadderMenu extends ConsumerWidget {
  const TreeLadderMenu({super.key, required this.controller});

  /// Applies the order, even when it is already picked, to drop rotations.
  final TreeViewController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    return PopupMenuButton<TreeLadder>(
      tooltip: 'Ladderize: ${treeLadderNames[style.ladder]}',
      icon: const Icon(Icons.sort_rounded),
      initialValue: style.ladder,
      onSelected: (ladder) {
        ref
            .read(treeViewStyleProvider.notifier)
            .update(style.copyWith(ladder: ladder));
        controller.setLadder(ladder);
      },
      itemBuilder: (context) => [
        for (final MapEntry<TreeLadder, String> order
            in treeLadderNames.entries)
          PopupMenuItem(value: order.key, child: Text(order.value)),
      ],
    );
  }
}
