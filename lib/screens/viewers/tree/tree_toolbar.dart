/// Toolbar controls for the tree: scale, zoom, size, layout, selection,
/// style, and layers.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';
import 'package:segui/screens/viewers/tree/tree_group_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_mark_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_match_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_overview.dart';
import 'package:segui/screens/viewers/tree/tree_sheets.dart';
import 'package:segui/screens/viewers/tree/tree_status.dart';
import 'package:segui/screens/viewers/tree/tree_style.dart';

/// Labeled groups of display controls: scale, zoom, size, layout,
/// selection, style, and compare. Compact toolbars, as on laptops, keep to
/// one line: scale is a menu, and zoom and the actions on selected branches
/// sit under the tree.
class TreeToolbar extends StatelessWidget {
  const TreeToolbar({
    super.key,
    required this.controller,
    required this.fittedRowHeight,
    required this.onRowHeight,
    required this.onFitHeight,
    required this.onPreset,
    required this.onRoot,
    required this.onRotate,
    required this.onCopy,
    required this.onEditName,
    this.onCompare,
    this.onAddClade,
    this.selection,
    this.isCompact = false,
  });

  final TreeViewController controller;

  /// Tree the selection actions act on, such as the compared tree selected
  /// last; null uses [controller].
  final TreeViewController? selection;

  /// Row height that fits every row in the panel, read on each rebuild.
  final double Function() fittedRowHeight;
  final ValueChanged<double> onRowHeight;

  /// Fits every row in the view height.
  final VoidCallback onFitHeight;
  final ValueChanged<TreeSizePreset> onPreset;
  final ValueChanged<TreeRootAction> onRoot;

  /// Rotates the selected branch.
  final VoidCallback onRotate;
  final VoidCallback onCopy;

  /// Edits the name of the selected tip.
  final VoidCallback onEditName;

  /// Opens the picker of a second tree to compare.
  final VoidCallback? onCompare;

  /// Adds the selected clade to the composer, or null when not offered.
  final VoidCallback? onAddClade;

  /// Whether the groups keep to one line, without zoom and the actions on
  /// selected branches.
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    return ViewerToolbar(
      isSingleLine: isCompact,
      children: [
        ViewerToolbarGroup(
          isFirst: true,
          label: 'Scale',
          child: isCompact
              ? TreeScaleMenu(controller: controller)
              : TreeScaleControl(controller: controller),
        ),
        if (!isCompact)
          ViewerToolbarGroup(
            label: 'Zoom',
            child: TreeZoomControls(controller: controller),
          ),
        ViewerToolbarGroup(
          label: 'Size',
          child: TreeSizeMenu(
            controller: controller,
            fittedRowHeight: fittedRowHeight,
            onRowHeight: onRowHeight,
            onFitHeight: onFitHeight,
            onPreset: onPreset,
          ),
        ),
        ViewerToolbarGroup(
          label: 'Layout',
          child: TreeLayoutControls(controller: controller),
        ),
        ViewerToolbarGroup(
          label: 'Selection',
          child: TreeSelectionControls(
            controller: selection ?? controller,
            onRoot: onRoot,
            onRotate: onRotate,
          ),
        ),
        ViewerToolbarGroup(
          label: 'Style',
          child: TreeStyleButtons.of(controller),
        ),
        if (onCompare case final VoidCallback compare)
          ViewerToolbarGroup(
            label: 'Compare',
            child: TreeCompareMenu(onCompare: compare),
          ),
        if (!isCompact && (selection ?? controller).isSelected)
          ViewerToolbarGroup(
            label: 'Selected',
            child: TreeSelectionActions(
              controller: selection ?? controller,
              onCopy: onCopy,
              onEditName: onEditName,
              onAddClade: onAddClade,
            ),
          ),
      ],
    );
  }
}

/// Names of tree scales.
const Map<TreeLayoutScale, String> treeScaleNames = {
  TreeLayoutScale.lengths: 'Lengths',
  TreeLayoutScale.heights: 'Heights',
  TreeLayoutScale.cladogram: 'Cladogram',
};

/// Why the tree of [summary] cannot use [scale], or null when it can.
String? treeScaleReason(TreeSummary summary, TreeLayoutScale scale) =>
    switch (scale) {
      TreeLayoutScale.lengths =>
        summary.hasLengths ? null : 'No branch lengths',
      TreeLayoutScale.heights => summary.hasHeights ? null : 'No node heights',
      TreeLayoutScale.cladogram => null,
    };

/// Picks the scale from a menu, for toolbars too narrow for
/// [TreeScaleControl].
class TreeScaleMenu extends StatelessWidget {
  const TreeScaleMenu({super.key, required this.controller});

  final TreeViewController controller;

  @override
  Widget build(BuildContext context) {
    return TreeChoiceMenu<TreeLayoutScale>(
      key: const ValueKey('tree-scale-menu'),
      value: controller.scale,
      choices: [
        for (final MapEntry<TreeLayoutScale, String> scale
            in treeScaleNames.entries)
          (
            value: scale.key,
            label: scale.value,
            reason: treeScaleReason(controller.summary, scale.key),
          ),
      ],
      onSelected: controller.setScale,
    );
  }
}

/// A button as wide as the picked choice, which opens a menu of [choices],
/// for compact toolbars. Dropdowns take the width of their widest choice.
class TreeChoiceMenu<T> extends StatelessWidget {
  const TreeChoiceMenu({
    super.key,
    required this.value,
    required this.choices,
    required this.onSelected,
    this.maxLabelWidth = double.infinity,
  });

  final T value;

  /// Choices in order; one with a reason is turned off and says why.
  final List<({T value, String label, String? reason})> choices;
  final ValueChanged<T> onSelected;

  /// Widest label on the button; longer ones are cut.
  final double maxLabelWidth;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      // Taps in the menu count as the tree's, so they keep the selection.
      menuChildren: [
        for (final choice in choices)
          TapRegion(
            groupId: treeTapGroup,
            child: _TreeMenuItem(
              icon: choice.value == value ? Icons.check_rounded : null,
              label: choice.label,
              reason: choice.reason,
              onPressed: () => onSelected(choice.value),
            ),
          ),
      ],
      builder: (context, menu, _) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          visualDensity: controlDensity(context),
          padding: const EdgeInsets.symmetric(horizontal: SeguiSpacing.lg),
        ),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.arrow_drop_down_rounded),
        label: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxLabelWidth),
          child: Text(
            choices.firstWhere((choice) => choice.value == value).label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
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
          label: Text(treeScaleNames[TreeLayoutScale.lengths]!),
          enabled: summary.hasLengths,
          tooltip: treeScaleReason(summary, TreeLayoutScale.lengths),
        ),
        ButtonSegment(
          value: TreeLayoutScale.heights,
          label: Text(treeScaleNames[TreeLayoutScale.heights]!),
          enabled: summary.hasHeights,
          tooltip: treeScaleReason(summary, TreeLayoutScale.heights) ??
              'Node ages, such as BEAST times',
        ),
        ButtonSegment(
          value: TreeLayoutScale.cladogram,
          label: Text(treeScaleNames[TreeLayoutScale.cladogram]!),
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

/// Opens the tree size presets and sliders, as phones show in a sheet.
class TreeSizeMenu extends StatelessWidget {
  const TreeSizeMenu({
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
    return MenuAnchor(
      menuChildren: [
        TapRegion(
          groupId: treeTapGroup,
          child: SizedBox(
            width: SeguiTreeLayout.sizePanel,
            child: Padding(
              padding: const EdgeInsets.all(SeguiSpacing.lg),
              child: TreeSizeSheet(
                controller: controller,
                fittedRowHeight: fittedRowHeight,
                onRowHeight: onRowHeight,
                onFitHeight: onFitHeight,
                onPreset: onPreset,
              ),
            ),
          ),
        ),
      ],
      builder: (context, menu, _) => IconButton(
        tooltip: 'Size',
        visualDensity: controlDensity(context),
        icon: const Icon(SeguiIcons.treeSizeOutlined),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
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

/// Rooting, marks, and multiple selection, which work with or without a
/// selection.
class TreeSelectionControls extends StatelessWidget {
  const TreeSelectionControls({
    super.key,
    required this.controller,
    required this.onRoot,
    required this.onRotate,
  });

  final TreeViewController controller;
  final ValueChanged<TreeRootAction> onRoot;

  /// Rotates the selected branch.
  final VoidCallback onRotate;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RootMenu(controller: controller, onRoot: onRoot, onRotate: onRotate),
        TreeMarkMenu(controller: controller),
        TreeMultiSelectButton(controller: controller),
      ],
    );
  }
}

/// Actions on the selected branches, shown only while something is
/// selected: fold, copy, add to composer, rename, and clear. Actions that
/// do not fit the selection say why in their tooltip.
class TreeSelectionActions extends StatelessWidget {
  const TreeSelectionActions({
    super.key,
    required this.controller,
    required this.onCopy,
    required this.onEditName,
    this.onAddClade,
    this.showLabel = true,
  });

  final TreeViewController controller;
  final VoidCallback onCopy;

  /// Edits the name of the selected tip.
  final VoidCallback onEditName;

  /// Adds the selected clade to the composer, or null when not offered.
  final VoidCallback? onAddClade;

  /// Whether the selection is named here, or already is beside the actions.
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final VisualDensity density = controlDensity(context);
    final TreeNodeInfo? info =
        controller.isSelected ? controller.cursorInfo : null;
    final bool isTip = controller.selectedTipFileName != null;
    final int count = controller.selectionCount;
    final bool isClade = count == 1 && info != null && !info.isLeaf;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TreeFoldButton(controller: controller),
        IconButton(
          tooltip: 'Copy subtree as Newick',
          visualDensity: density,
          icon: const Icon(Icons.copy_rounded),
          onPressed: info == null ? null : onCopy,
        ),
        if (onAddClade case final VoidCallback onAddClade)
          IconButton(
            key: const ValueKey('tree-add-clade'),
            tooltip: isClade
                ? 'Add clade to composer'
                : 'Add clade to composer · select one clade',
            visualDensity: density,
            icon: const Icon(SeguiIcons.composerAddOutlined),
            onPressed: isClade ? onAddClade : null,
          ),
        IconButton(
          tooltip: isTip ? 'Edit name' : 'Edit name · select a named tip',
          visualDensity: density,
          icon: const Icon(Icons.edit_outlined),
          onPressed: isTip ? onEditName : null,
        ),
        if (showLabel && info != null) ...[
          const SizedBox(width: SeguiSpacing.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: SeguiTreeLayout.selectionLabel,
            ),
            child: Text(
              count > 1 ? '$count selected' : treeSelectionLabel(info),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium!.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
        IconButton(
          tooltip: 'Clear selection',
          visualDensity: density,
          iconSize: SeguiControlSize.iconSmall,
          icon: const Icon(Icons.close_rounded),
          onPressed: controller.clearSelection,
        ),
      ],
    );
  }
}

/// Turns Select multiple on or off: taps then add nodes to the selection,
/// as Ctrl or Cmd with a click does.
class TreeMultiSelectButton extends StatelessWidget {
  const TreeMultiSelectButton({super.key, required this.controller});

  final TreeViewController controller;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const ValueKey('tree-multi-select'),
      tooltip: controller.isMultiSelect
          ? 'Select one at a time'
          : 'Select multiple (Ctrl/Cmd-click)',
      isSelected: controller.isMultiSelect,
      visualDensity: controlDensity(context),
      // Outlined when off; filled, on the filled button background, when
      // on.
      icon: const Icon(Icons.library_add_check_outlined),
      selectedIcon: const Icon(Icons.library_add_check_rounded),
      onPressed: () => controller.setMultiSelect(!controller.isMultiSelect),
    );
  }
}

/// Folds the selected clades, or unfolds them once all are folded.
class TreeFoldButton extends StatelessWidget {
  const TreeFoldButton({super.key, required this.controller});

  final TreeViewController controller;

  @override
  Widget build(BuildContext context) {
    final String? reason = treeFoldReason(controller);
    final String label = treeFoldLabel(controller);
    return IconButton(
      key: const ValueKey('tree-fold-button'),
      tooltip: reason == null ? label : '$label · ${reason.toLowerCase()}',
      visualDensity: controlDensity(context),
      icon: Icon(
        controller.isSelectionFolded
            ? SeguiIcons.treeUnfoldOutlined
            : SeguiIcons.treeFoldOutlined,
      ),
      onPressed: reason == null ? controller.toggleSelectionFold : null,
    );
  }
}

/// Menu that highlights, boxes, or labels the selected clades, adds
/// silhouettes, or removes marks.
/// Items that cannot run say why.
class TreeMarkMenu extends StatelessWidget {
  const TreeMarkMenu({super.key, required this.controller});

  final TreeViewController controller;

  @override
  Widget build(BuildContext context) {
    final String? reason =
        controller.isSelected ? null : 'Select a branch first';
    return MenuAnchor(
      // Taps in the menu count as the tree's, so they keep the selection.
      menuChildren: [
        for (final Widget item in [
          _TreeMenuItem(
            icon: SeguiIcons.cladeHighlightOutlined,
            label: 'Highlight branches…',
            reason: reason,
            onPressed: () => showTreeMarkSheet(context, controller),
          ),
          _TreeMenuItem(
            key: const ValueKey('tree-box-item'),
            icon: SeguiIcons.cladeBoxOutlined,
            label: 'Add box…',
            reason: reason,
            onPressed: () => showTreeMarkSheet(
              context,
              controller,
              style: TreeMarkStyle.box,
            ),
          ),
          _TreeMenuItem(
            icon: SeguiIcons.cladeLabelOutlined,
            label: 'Add clade label…',
            reason: reason,
            onPressed: () => showTreeMarkSheet(
              context,
              controller,
              style: TreeMarkStyle.label,
            ),
          ),
          _TreeMenuItem(
            key: const ValueKey('tree-silhouette-item'),
            icon: Icons.pets_outlined,
            label: 'Add silhouette…',
            reason: reason,
            onPressed: () => showTreeMarkSheet(
              context,
              controller,
              style: TreeMarkStyle.silhouette,
            ),
          ),
          _TreeMenuItem(
            key: const ValueKey('tree-match-item'),
            icon: SeguiIcons.treeTipImagesOutlined,
            label: 'Match silhouettes to tips…',
            reason: treeMatchReason(controller),
            onPressed: () => showTreeMatchSheet(context, controller),
          ),
          _TreeMenuItem(
            key: const ValueKey('tree-group-item'),
            icon: SeguiIcons.cladeGroupOutlined,
            label: 'Label shared names…',
            reason: null,
            onPressed: () => showTreeGroupSheet(context, controller),
          ),
          _TreeMenuItem(
            icon: Icons.edit_outlined,
            label: 'Edit mark…',
            reason: reason ??
                (controller.selectionHasMarks ? null : 'No marks selected'),
            onPressed: () => showTreeMarkEditSheet(context, controller),
          ),
          _TreeMenuItem(
            icon: Icons.format_color_reset_outlined,
            label: 'Remove marks',
            reason: reason ??
                (controller.selectionHasMarks ? null : 'No marks selected'),
            onPressed: controller.removeSelectionMarks,
          ),
          _TreeMenuItem(
            icon: Icons.clear_all_rounded,
            label: 'Clear all marks',
            reason: controller.hasCladeMarks ? null : 'No marks',
            onPressed: controller.clearCladeMarks,
          ),
        ])
          TapRegion(groupId: treeTapGroup, child: item),
      ],
      builder: (context, menu, _) => IconButton(
        key: const ValueKey('tree-mark-menu'),
        tooltip: 'Highlight, box, and label',
        visualDensity: controlDensity(context),
        icon: const Icon(Icons.format_paint_outlined),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// Menu of ways to root the tree. Items that cannot run say why.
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
    final TreeNodeInfo? info =
        controller.isSelected ? controller.cursorInfo : null;
    final TreeSummary summary = controller.summary;
    final String? rootReason = info == null
        ? 'Select a branch first'
        : info.isRoot
            ? 'Already the root'
            : null;
    final String? rotateReason = info == null
        ? 'Select a branch first'
        : info.isLeaf
            ? 'Tips have nothing to rotate'
            : null;
    return MenuAnchor(
      // Taps in the menu count as the tree's, so they keep the selection.
      menuChildren: [
        for (final Widget item in [
          _TreeMenuItem(
            icon: SeguiIcons.treeRootBranchOutlined,
            label: 'Root on selected branch',
            reason: rootReason,
            onPressed: () => onRoot(TreeRootAction.branch),
          ),
          _TreeMenuItem(
            icon: SeguiIcons.treeRootMidpointOutlined,
            label: 'Midpoint root',
            reason: summary.hasLengths ? null : 'No branch lengths',
            onPressed: () => onRoot(TreeRootAction.midpoint),
          ),
          _TreeMenuItem(
            icon: Icons.restore_rounded,
            label: 'Restore original root',
            reason: summary.isRerooted ? null : 'Not rerooted',
            onPressed: () => onRoot(TreeRootAction.original),
          ),
          _TreeMenuItem(
            icon: SeguiIcons.treeRotateOutlined,
            label: 'Rotate selected branch',
            reason: rotateReason,
            onPressed: onRotate,
          ),
        ])
          TapRegion(groupId: treeTapGroup, child: item),
      ],
      builder: (context, menu, _) => IconButton(
        tooltip: 'Root',
        visualDensity: controlDensity(context),
        icon: const Icon(SeguiIcons.treeRootOutlined),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// A tree menu item, turned off with its [reason] shown after the label.
class _TreeMenuItem extends StatelessWidget {
  const _TreeMenuItem({
    super.key,
    required this.icon,
    required this.label,
    required this.reason,
    required this.onPressed,
  });

  /// Icon before the label, or null to leave its room empty.
  final IconData? icon;
  final String label;
  final String? reason;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return MenuItemButton(
      leadingIcon: Icon(icon),
      onPressed: reason == null ? onPressed : null,
      trailingIcon: reason == null
          ? null
          : Text(
              reason!,
              style: theme.textTheme.bodySmall!.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
      child: Text(label),
    );
  }
}

/// Tap region group of the tree and the controls that act on its
/// selection. Taps outside the group clear the selection.
const Symbol treeTapGroup = #treeExplorer;

/// Layers to show as labels, the layer coloring the branches, the
/// overview plot, and the layer drawn as node bars: toolbar groups, or
/// sheet sections on phones, where the overview has its own section.
class TreeLayerBar extends StatelessWidget {
  const TreeLayerBar({
    super.key,
    required this.controller,
    this.path,
    this.isSheet = false,
    this.isCompact = false,
  });

  final TreeViewController controller;

  /// The tree file, recorded with overview plots added to the composer.
  final String? path;

  /// Whether the groups stack as sections, as in the settings sheet.
  final bool isSheet;

  /// Whether the groups keep to one line, with fewer value chips and
  /// choices as wide as the picked one.
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<String> layers = controller.layers;
    final Widget chips = TreeValueChips(
      controller: controller,
      isCompact: isCompact && !isSheet,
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
          SheetSection(label: 'Values', child: chips),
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
    if (isCompact) {
      return ViewerToolbar(
        isSingleLine: true,
        children: [
          ViewerToolbarGroup(isFirst: true, label: 'Values', child: chips),
          ViewerToolbarGroup(
            label: 'Color by',
            // The legend shows the range too.
            child: Tooltip(
              message: range ?? '',
              child: TreeChoiceMenu<int?>(
                key: const ValueKey('tree-color-by'),
                maxLabelWidth: SeguiTreeLayout.layerLabel,
                value: color?.layer,
                choices: [
                  (value: null, label: 'None', reason: null),
                  for (int i = 0; i < layers.length; i++)
                    (value: i, label: layers[i], reason: null),
                ],
                onSelected: controller.setColorLayer,
              ),
            ),
          ),
          ViewerToolbarGroup(
            label: 'Overview',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: SeguiSpacing.xs,
              children: [
                TreeOverviewMenu(controller: controller, isCompact: true),
                TreeOverviewFigureButton(controller: controller, path: path),
              ],
            ),
          ),
          if (hasBars)
            ViewerToolbarGroup(
              label: 'Node bars',
              child: TreeChoiceMenu<int?>(
                key: const ValueKey('tree-node-bars'),
                maxLabelWidth: SeguiTreeLayout.layerLabel,
                value: controller.barLayer,
                choices: [
                  (value: null, label: 'None', reason: null),
                  for (final int i in controller.summary.barLayers)
                    (value: i, label: layers[i], reason: null),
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
          padding: dropdownPadding,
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
      padding: dropdownPadding,
      borderRadius: BorderRadius.circular(SeguiRadius.sm),
      value: controller.barLayer,
      items: [
        const DropdownMenuItem(value: null, child: Text('None')),
        for (final int i in controller.summary.barLayers)
          DropdownMenuItem(value: i, child: Text(layers[i])),
      ],
      onChanged: controller.setBarLayer,
    );
    return ViewerToolbar(
      children: [
        ViewerToolbarGroup(isFirst: true, label: 'Values', child: chips),
        ViewerToolbarGroup(label: 'Color by', child: colorBy),
        ViewerToolbarGroup(
          label: 'Overview',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: SeguiSpacing.xs,
            children: [
              TreeOverviewMenu(controller: controller, showLabel: false),
              TreeOverviewFigureButton(controller: controller, path: path),
            ],
          ),
        ),
        if (hasBars) ViewerToolbarGroup(label: 'Node bars', child: bars),
      ],
    );
  }

  static String _value(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';
}

/// Most values shown as chips; the rest are listed under More.
const int treeValueChipsMax = 5;

/// Most values shown as chips in compact toolbars.
const int treeValueChipsCompact = 2;

/// Chips that show or hide the values of the tree of [controller].
class TreeValueChips extends StatelessWidget {
  const TreeValueChips({
    super.key,
    required this.controller,
    this.isCompact = false,
  });

  final TreeViewController controller;

  /// Whether fewer chips show, with long names cut.
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final List<String> layers = controller.layers;
    final int most = isCompact ? treeValueChipsCompact : treeValueChipsMax;
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.xs,
      children: [
        for (int i = 0; i < layers.length && i < most; i++)
          FilterChip(
            label: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth:
                    isCompact ? SeguiTreeLayout.layerLabel : double.infinity,
              ),
              child: Text(layers[i], overflow: TextOverflow.ellipsis),
            ),
            visualDensity: VisualDensity.compact,
            selected: controller.visibleLayers.contains(i),
            onSelected: (_) => controller.toggleLayer(i),
          ),
        if (layers.length > most)
          TreeMoreValues(controller: controller, first: most),
      ],
    );
  }
}

/// A chip that lists the values from [first] on with checkboxes,
/// and counts the ones shown.
class TreeMoreValues extends StatelessWidget {
  const TreeMoreValues({
    super.key,
    required this.controller,
    required this.first,
  });

  final TreeViewController controller;

  /// Index of the first value listed.
  final int first;

  @override
  Widget build(BuildContext context) {
    final List<String> layers = controller.layers;
    final int shown = controller.visibleLayers.where((i) => i >= first).length;
    return MenuAnchor(
      menuChildren: [
        for (int i = first; i < layers.length; i++)
          // Picking values keeps the selection in the tree.
          TapRegion(
            groupId: treeTapGroup,
            child: CheckboxMenuButton(
              closeOnActivate: false,
              value: controller.visibleLayers.contains(i),
              onChanged: (_) => controller.toggleLayer(i),
              child: Text(layers[i]),
            ),
          ),
      ],
      builder: (context, menu, _) => FilterChip(
        key: const ValueKey('tree-more-values'),
        avatar: const Icon(Icons.expand_more_rounded),
        showCheckmark: false,
        label: Text(shown == 0 ? 'More' : 'More ($shown)'),
        tooltip: 'More values',
        visualDensity: VisualDensity.compact,
        selected: shown > 0,
        onSelected: (_) => menu.isOpen ? menu.close() : menu.open(),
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
      icon: TreeShapeIcon(shape: style.shape),
      initialValue: style.shape,
      onSelected: (shape) => ref
          .read(treeViewStyleProvider.notifier)
          .update(style.copyWith(shape: shape)),
      itemBuilder: (context) => [
        for (final MapEntry<TreeViewShape, String> shape
            in treeShapeNames.entries)
          PopupMenuItem(
            value: shape.key,
            child: Row(
              spacing: SeguiSpacing.md,
              children: [
                TreeShapeIcon(shape: shape.key),
                Flexible(child: Text(shape.value)),
              ],
            ),
          ),
      ],
    );
  }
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
      icon: const Icon(SeguiIcons.treeLadderizeOutlined),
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

/// Opens the picker of a second tree to compare.
class TreeCompareMenu extends StatelessWidget {
  const TreeCompareMenu({super.key, required this.onCompare});

  final VoidCallback onCompare;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Compare with another tree',
      visualDensity: controlDensity(context),
      icon: const Icon(SeguiIcons.treeCompareOutlined),
      onPressed: onCompare,
    );
  }
}
