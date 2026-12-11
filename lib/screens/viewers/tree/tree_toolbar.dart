/// Toolbar controls for the tree: scale, zoom, size, layout, selection,
/// and layers.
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
import 'package:segui/screens/viewers/tree/tree_overview.dart';
import 'package:segui/screens/viewers/tree/tree_style.dart';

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
    this.onCompare,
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

  /// Opens a second tree to compare, with a table of tip links when true.
  final ValueChanged<bool>? onCompare;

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
        if (onCompare case final ValueChanged<bool> compare)
          ViewerToolbarGroup(
            label: 'Compare',
            child: TreeCompareMenu(onCompare: compare),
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
          tooltip: 'Closer tips',
          visualDensity: density,
          icon: const Icon(Icons.density_small_rounded),
          onPressed: rowHeight > treeRowHeightMin ? () => onRowStep(-1) : null,
        ),
        IconButton(
          tooltip: 'Farther tips',
          visualDensity: density,
          icon: const Icon(Icons.density_large_rounded),
          onPressed: rowHeight < treeRowHeightMax ? () => onRowStep(1) : null,
        ),
        IconButton(
          tooltip: 'Fit all tips',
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
      // Taps in the menu count as the tree's, so they keep the selection.
      menuChildren: [
        for (final Widget item in [
          MenuItemButton(
            leadingIcon: const Icon(Icons.call_split_rounded),
            onPressed: info == null || info.isRoot || !controller.isSelected
                ? null
                : () => onRoot(TreeRootAction.branch),
            child: const Text('Root on selected branch'),
          ),
          MenuItemButton(
            leadingIcon: const Icon(Icons.vertical_align_center_rounded),
            onPressed: summary.hasLengths
                ? () => onRoot(TreeRootAction.midpoint)
                : null,
            child: const Text('Midpoint root'),
          ),
          MenuItemButton(
            leadingIcon: const Icon(Icons.restore_rounded),
            onPressed: summary.isRerooted
                ? () => onRoot(TreeRootAction.original)
                : null,
            child: const Text('Restore original root'),
          ),
          MenuItemButton(
            leadingIcon: const Icon(Icons.swap_vert_rounded),
            onPressed: info == null || info.isLeaf || !controller.isSelected
                ? null
                : onRotate,
            child: const Text('Rotate selected branch'),
          ),
        ])
          TapRegion(groupId: treeTapGroup, child: item),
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

/// Tap region group of the tree and the controls that act on its
/// selection. Taps outside the group clear the selection.
const Symbol treeTapGroup = #treeExplorer;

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

/// Opens a second tree to compare, linking tips by name or by a table.
class TreeCompareMenu extends StatelessWidget {
  const TreeCompareMenu({super.key, required this.onCompare});

  /// Runs with true to also pick a table of tip links.
  final ValueChanged<bool> onCompare;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          onPressed: () => onCompare(false),
          child: const Text('Same tip names'),
        ),
        MenuItemButton(
          onPressed: () => onCompare(true),
          child: const Text('Tip links from a table'),
        ),
      ],
      builder: (context, menu, _) => IconButton(
        tooltip: 'Compare with another tree',
        visualDensity: controlDensity(context),
        icon: const Icon(Icons.compare_arrows_rounded),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}
