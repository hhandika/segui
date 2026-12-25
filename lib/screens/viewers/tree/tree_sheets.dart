/// Phone sheets for tree settings, size, layout, and selection.
library;

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';
import 'package:segui/screens/viewers/tree/tree_header.dart';
import 'package:segui/screens/viewers/tree/tree_match_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_toolbar.dart';
import 'package:segui/screens/viewers/tree/tree_overview.dart';
import 'package:segui/screens/viewers/tree/tree_status.dart';

/// An icon in the outline of [shape], for the Shape preset.
IconData treeShapeIcon(TreeViewShape shape) => switch (shape) {
      TreeViewShape.rectangular ||
      TreeViewShape.vertical ||
      TreeViewShape.verticalUp =>
        SeguiIcons.treeRectangularOutlined,
      TreeViewShape.slanted => SeguiIcons.treeSlantedOutlined,
      TreeViewShape.curved => SeguiIcons.treeCurvedOutlined,
      TreeViewShape.circular => SeguiIcons.treeCircularOutlined,
      TreeViewShape.unrooted => SeguiIcons.treeUnrootedOutlined,
    };

/// The icon of [shape], turned the way the tree grows.
class TreeShapeIcon extends StatelessWidget {
  const TreeShapeIcon({super.key, required this.shape, this.color});

  final TreeViewShape shape;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return RotatedBox(
      quarterTurns: treeQuarterTurns(shape),
      child: Icon(treeShapeIcon(shape), color: color),
    );
  }
}

/// Ways to size the tree in one tap.
enum TreeSizePreset { shape, fitPanel, readable }

/// Tip spacing and tree width in a sheet on phones: presets for the tree's
/// outline without names, every tip in the panel, or readable tips, then
/// sliders. Circular and unrooted trees are drawn whole, so they get the
/// outline and fit presets only.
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
          final TreeViewShape shape =
              ref.watch(treeViewStyleProvider.select((s) => s.shape));
          final bool isWhole = shape.isWhole;
          final bool isFitted =
              controller.widthFactor == 1 && controller.zoom == treeZoomMin;
          // Whole shapes always fit every tip, so only rows need checking.
          final bool rowsFit =
              isWhole || (rowHeight - fittedRowHeight()).abs() < 0.5;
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
                        icon: treeShapeIcon(shape),
                        iconTurns: treeQuarterTurns(shape),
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
                        description: 'Every tip, named',
                        isSelected: preset == TreeSizePreset.fitPanel,
                        onTap: () => onPreset(TreeSizePreset.fitPanel),
                      ),
                    ),
                    if (!isWhole)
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
              // Whole shapes have no tip spacing or depth to set.
              if (!isWhole) ...[
                SheetSection(
                  label: 'Tip spacing · ${rowHeight.toStringAsFixed(0)} px',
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
                        tooltip: 'Fit all tips',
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
    this.iconTurns = 0,
    required this.label,
    required this.description,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;

  /// Quarter turns for [icon], so it points the way the tree grows.
  final int iconTurns;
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
                RotatedBox(
                  quarterTurns: iconTurns,
                  child: Icon(
                    icon,
                    color: isSelected ? colors.primary : foreground,
                  ),
                ),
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

/// Selecting several nodes, rooting, rotating, folding, marking, and copying the
/// selection as rows, for the selection sheet. Rows that cannot run say
/// why.
class TreeSelectionList extends StatelessWidget {
  const TreeSelectionList({
    super.key,
    required this.controller,
    required this.onRoot,
    required this.onRotate,
    required this.onCopy,
    required this.onEditName,
    this.onAddClade,
    required this.onMark,
    required this.onEditMarks,
    required this.onGroup,
    required this.onMatch,
  });

  final TreeViewController controller;
  final ValueChanged<TreeRootAction> onRoot;
  final VoidCallback onRotate;
  final VoidCallback onCopy;
  final VoidCallback onEditName;

  /// Adds the selected clade to the composer, or null when not offered.
  final VoidCallback? onAddClade;

  /// Marks the selected clades with a mark of this style.
  final ValueChanged<TreeMarkStyle> onMark;

  /// Edits the marks of the selected clades.
  final VoidCallback onEditMarks;

  /// Labels runs of tips that share their first words.
  final VoidCallback onGroup;
  final VoidCallback onMatch;

  @override
  Widget build(BuildContext context) {
    // In a sheet, its own route, so it follows the tree here.
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final TreeNodeInfo? info = controller.cursorInfo;
        final TreeSummary summary = controller.summary;
        final bool isSelected = info != null && controller.isSelected;
        final String? markReason = isSelected ? null : 'Select a branch first';
        final String? foldReason = treeFoldReason(controller);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              key: const ValueKey('tree-multi-select-switch'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              secondary: const Icon(Icons.library_add_check_rounded),
              title: const Text('Select multiple'),
              subtitle: controller.selectionCount > 1
                  ? Text('${controller.selectionCount} selected')
                  : null,
              value: controller.isMultiSelect,
              onChanged: controller.setMultiSelect,
            ),
            // Folding and marks share a row, so the sheet stays short.
            Wrap(
              key: const ValueKey('tree-mark-actions'),
              spacing: SeguiSpacing.xs,
              runSpacing: SeguiSpacing.xs,
              children: [
                ActionChip(
                  key: const ValueKey('tree-fold-chip'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: Text(controller.isSelectionFolded ? 'Unfold' : 'Fold'),
                  tooltip: foldReason ?? treeFoldLabel(controller),
                  onPressed: foldReason == null
                      ? controller.toggleSelectionFold
                      : null,
                ),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Text('Highlight'),
                  tooltip: markReason,
                  onPressed: markReason == null
                      ? () => onMark(TreeMarkStyle.branches)
                      : null,
                ),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  key: const ValueKey('tree-box-chip'),
                  label: const Text('Box'),
                  tooltip: markReason,
                  onPressed: markReason == null
                      ? () => onMark(TreeMarkStyle.box)
                      : null,
                ),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Text('Label'),
                  tooltip: markReason,
                  onPressed: markReason == null
                      ? () => onMark(TreeMarkStyle.label)
                      : null,
                ),
                ActionChip(
                  key: const ValueKey('tree-silhouette-chip'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  // An icon, so the chips stay on two rows.
                  label: const Icon(
                    Icons.pets_outlined,
                    size: SeguiControlSize.iconSmall,
                    semanticLabel: 'Silhouette',
                  ),
                  tooltip: markReason ?? 'Add silhouette',
                  onPressed: markReason == null
                      ? () => onMark(TreeMarkStyle.silhouette)
                      : null,
                ),
                ActionChip(
                  key: const ValueKey('tree-match-chip'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Icon(
                    SeguiIcons.treeTipImagesOutlined,
                    size: SeguiControlSize.iconSmall,
                    semanticLabel: 'Match silhouettes to tips',
                  ),
                  tooltip: treeMatchReason(controller) ??
                      'Match silhouettes to tips',
                  onPressed:
                      treeMatchReason(controller) == null ? onMatch : null,
                ),
                ActionChip(
                  key: const ValueKey('tree-group-chip'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Text('Group'),
                  tooltip: 'Label shared names',
                  onPressed: onGroup,
                ),
                ActionChip(
                  key: const ValueKey('tree-mark-edit-chip'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Icon(
                    Icons.edit_outlined,
                    size: SeguiControlSize.iconSmall,
                    semanticLabel: 'Edit marks',
                  ),
                  tooltip: 'Edit marks of the selection',
                  onPressed: markReason == null && controller.selectionHasMarks
                      ? onEditMarks
                      : null,
                ),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Text('Remove'),
                  tooltip: 'Remove marks of the selection',
                  onPressed: markReason == null && controller.selectionHasMarks
                      ? controller.removeSelectionMarks
                      : null,
                ),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Text('Clear all'),
                  tooltip: 'Clear all marks',
                  onPressed: controller.hasCladeMarks
                      ? controller.clearCladeMarks
                      : null,
                ),
              ],
            ),
            TreeActionTile(
              icon: SeguiIcons.treeRootBranchOutlined,
              label: 'Root on selected branch',
              reason: !isSelected
                  ? 'Select a branch first'
                  : info.isRoot
                      ? 'Already the root'
                      : null,
              onTap: () => onRoot(TreeRootAction.branch),
            ),
            TreeActionTile(
              icon: SeguiIcons.treeRootMidpointOutlined,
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
              icon: SeguiIcons.treeRotateOutlined,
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
              reason: isSelected ? null : 'Select a branch first',
              onTap: onCopy,
            ),
            if (onAddClade case final VoidCallback onAddClade)
              TreeActionTile(
                icon: SeguiIcons.composerAddOutlined,
                label: 'Add clade to composer',
                reason:
                    isSelected && !info.isLeaf && controller.selectionCount == 1
                        ? null
                        : 'Select one clade',
                onTap: onAddClade,
              ),
            TreeActionTile(
              icon: Icons.edit_outlined,
              label: 'Edit tip name',
              reason: controller.selectedTipFileName == null
                  ? 'Select a named tip'
                  : null,
              onTap: onEditName,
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

/// Display settings in a sheet on phones: the summary, tree, scale,
/// shape, clade order, layers, the overview, and compare.
class TreeSettingsSheet extends StatelessWidget {
  const TreeSettingsSheet({
    super.key,
    required this.controller,
    required this.treeIndex,
    required this.treeCount,
    required this.onOpenTree,
    this.path,
    this.onCompare,
    this.onDensity,
  });

  final TreeViewController controller;

  /// The tree file, recorded with overview plots added to the composer.
  final String? path;

  /// Opens the picker of a second tree to compare.
  final VoidCallback? onCompare;

  /// Draws every tree of the file at once, or null for one tree files.
  final VoidCallback? onDensity;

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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TreeOverviewMenu(controller: controller, isSheet: true),
                    TreeOverviewFigureButton(
                      controller: controller,
                      path: path,
                      isSheet: true,
                    ),
                  ],
                ),
              ),
              if (onCompare case final VoidCallback compare)
                TreeActionTile(
                  icon: SeguiIcons.treeCompareOutlined,
                  label: 'Compare with another tree',
                  onTap: compare,
                ),
              if (onDensity case final VoidCallback density)
                TreeActionTile(
                  icon: SeguiIcons.treeDensityOutlined,
                  label: 'Density tree',
                  onTap: density,
                ),
            ],
          );
        },
      ),
    );
  }
}
