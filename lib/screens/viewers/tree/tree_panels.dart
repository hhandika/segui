import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/keyboard.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

final NumberFormat _countFormat = NumberFormat('#,###');

/// File name, tree navigator, scale, zoom, rooting, and find field.
class TreeHeaderBar extends StatelessWidget {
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
    required this.onCopy,
    required this.onRoot,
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
  final VoidCallback onCopy;
  final ValueChanged<TreeRootAction> onRoot;
  final bool? showSidebar;
  final VoidCallback? onToggleSidebar;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final VisualDensity density = controlDensity(context);
    final TreeSummary summary = controller.summary;
    final String total =
        treeCount == null ? '…' : _countFormat.format(treeCount);
    final bool hasMoreTrees = treeCount == null || treeCount! > 1;
    return Wrap(
      spacing: SeguiSpacing.md,
      runSpacing: SeguiSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              summary.name ?? fileName,
              style: theme.textTheme.titleSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              _summaryText(summary),
              style: theme.textTheme.bodySmall!.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        if (hasMoreTrees)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Previous tree',
                visualDensity: density,
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed:
                    treeIndex > 0 ? () => onOpenTree(treeIndex - 1) : null,
              ),
              Text('Tree ${_countFormat.format(treeIndex + 1)} of $total'),
              IconButton(
                tooltip: 'Next tree',
                visualDensity: density,
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: treeCount == null || treeIndex + 1 < treeCount!
                    ? () => onOpenTree(treeIndex + 1)
                    : null,
              ),
            ],
          ),
        SegmentedButton<TreeLayoutScale>(
          showSelectedIcon: false,
          style: ButtonStyle(visualDensity: density),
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
        ),
        Row(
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
                style: theme.textTheme.labelMedium,
              ),
            ),
            IconButton(
              tooltip: 'Zoom in',
              visualDensity: density,
              icon: const Icon(Icons.zoom_in_rounded),
              onPressed: controller.zoom < treeZoomMax
                  ? () => controller.zoomBy(1)
                  : null,
            ),
            IconButton(
              tooltip: 'Fit to window',
              visualDensity: density,
              icon: const Icon(Icons.fit_screen_rounded),
              onPressed: controller.zoom > treeZoomMin ? controller.fit : null,
            ),
            _RootMenu(controller: controller, onRoot: onRoot),
            IconButton(
              tooltip: 'Unfold all',
              visualDensity: density,
              icon: const Icon(Icons.unfold_more_rounded),
              onPressed: controller.unfoldAll,
            ),
            IconButton(
              tooltip: 'Copy subtree as Newick',
              visualDensity: density,
              icon: const Icon(Icons.copy_rounded),
              onPressed: onCopy,
            ),
            if (onToggleSidebar != null)
              IconButton(
                tooltip: showSidebar! ? 'Hide tree list' : 'Show tree list',
                visualDensity: density,
                isSelected: showSidebar,
                icon: const Icon(Icons.view_sidebar_outlined),
                selectedIcon: const Icon(Icons.view_sidebar_rounded),
                onPressed: onToggleSidebar,
              ),
          ],
        ),
        ConstrainedBox(
          constraints:
              const BoxConstraints(maxWidth: SeguiTreeLayout.findFieldMax),
          child: TextField(
            controller: findController,
            focusNode: findFocus,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Find tip',
              prefixIcon: const Icon(
                Icons.search_rounded,
                size: SeguiControlSize.iconSmall,
              ),
              suffixText: matchCount == null
                  ? null
                  : matchCount == 0
                      ? 'None'
                      : _countFormat.format(matchCount),
              border: const OutlineInputBorder(),
            ),
            onChanged: onFind,
            onSubmitted: (_) {
              onFindNext();
              findFocus.requestFocus();
            },
          ),
        ),
      ],
    );
  }

  String _summaryText(TreeSummary summary) {
    final List<String> parts = ['${_countFormat.format(summary.tips)} tips'];
    if (summary.rootedness != 'unknown') parts.add(summary.rootedness);
    if (summary.isRerooted) parts.add('rerooted');
    if (!summary.hasLengths) parts.add('no lengths');
    if (summary.isNetwork) parts.add('network');
    return parts.join(' · ');
  }

  // Whole numbers without decimals, such as `2×` or `1.5×`.
  static String _zoomText(double zoom) => zoom == zoom.roundToDouble()
      ? '${zoom.toStringAsFixed(0)}×'
      : '${zoom.toStringAsFixed(1)}×';
}

/// Menu of ways to root the tree.
class _RootMenu extends StatelessWidget {
  const _RootMenu({required this.controller, required this.onRoot});

  final TreeViewController controller;
  final ValueChanged<TreeRootAction> onRoot;

  @override
  Widget build(BuildContext context) {
    final TreeNodeInfo? info = controller.cursorInfo;
    final TreeSummary summary = controller.summary;
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(Icons.call_split_rounded),
          onPressed: info == null || info.isRoot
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

/// Layers to show as labels, and the layer coloring the branches.
class TreeLayerBar extends StatelessWidget {
  const TreeLayerBar({super.key, required this.controller});

  final TreeViewController controller;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<String> layers = controller.layers;
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Layers',
          style: theme.textTheme.labelMedium!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        for (int i = 0; i < layers.length; i++)
          FilterChip(
            label: Text(layers[i]),
            visualDensity: VisualDensity.compact,
            selected: controller.visibleLayers.contains(i),
            onSelected: (_) => controller.toggleLayer(i),
          ),
        const SizedBox(
          height: SeguiControlSize.iconMedium,
          child: VerticalDivider(width: SeguiSpacing.lg),
        ),
        Text(
          'Color by',
          style: theme.textTheme.labelMedium!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        DropdownButton<int?>(
          isDense: true,
          underline: const SizedBox.shrink(),
          value: controller.colorBy?.layer,
          items: [
            const DropdownMenuItem(value: null, child: Text('None')),
            for (int i = 0; i < layers.length; i++)
              DropdownMenuItem(value: i, child: Text(layers[i])),
          ],
          onChanged: controller.setColorLayer,
        ),
        if (controller.colorBy case final TreeColorBy color)
          Text(
            '${_value(color.min)} – ${_value(color.max)}',
            style: theme.textTheme.bodySmall,
          ),
        if (controller.summary.barLayers.isNotEmpty) ...[
          const SizedBox(
            height: SeguiControlSize.iconMedium,
            child: VerticalDivider(width: SeguiSpacing.lg),
          ),
          Text(
            'Node bars',
            style: theme.textTheme.labelMedium!.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          DropdownButton<int?>(
            key: const ValueKey('tree-node-bars'),
            isDense: true,
            underline: const SizedBox.shrink(),
            value: controller.barLayer,
            items: [
              const DropdownMenuItem(value: null, child: Text('None')),
              for (final int i in controller.summary.barLayers)
                DropdownMenuItem(value: i, child: Text(layers[i])),
            ],
            onChanged: controller.setBarLayer,
          ),
        ],
      ],
    );
  }

  static String _value(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';
}

/// Mean tip distance from the root along the rows, with the rows in view
/// marked. Tap or drag to jump.
class TreeOverview extends StatefulWidget {
  const TreeOverview({
    super.key,
    required this.controller,
    required this.vertical,
    required this.height,
  });

  final TreeViewController controller;
  final ScrollController vertical;
  final double height;

  @override
  State<TreeOverview> createState() => _TreeOverviewState();
}

class _TreeOverviewState extends State<TreeOverview> {
  List<double> _bins = const [];
  (int, int, TreeLayoutScale)? _loadedFor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _load(constraints.maxWidth);
          return GestureDetector(
            onTapDown: (d) => _jump(d.localPosition.dx, constraints.maxWidth),
            onHorizontalDragUpdate: (d) =>
                _jump(d.localPosition.dx, constraints.maxWidth),
            child: CustomPaint(
              size: Size(constraints.maxWidth, widget.height),
              painter: _OverviewPainter(
                bins: _bins,
                rowCount: widget.controller.rowCount,
                vertical: widget.vertical,
                bar: scheme.primary.withValues(alpha: 0.45),
                window: scheme.primary,
              ),
            ),
          );
        },
      ),
    );
  }

  // One bin per two pixels, reloaded when the rows or the scale change.
  void _load(double width) {
    final TreeViewController controller = widget.controller;
    final int bins = math.max(1, width ~/ 2);
    final (int, int, TreeLayoutScale) key =
        (bins, controller.layoutVersion, controller.scale);
    if (key == _loadedFor) return;
    _loadedFor = key;
    controller.source.overview(bins, scale: controller.scale).then((bins) {
      if (mounted && _loadedFor == key) setState(() => _bins = bins);
    }).catchError((_) {});
  }

  void _jump(double x, double width) {
    final ScrollController vertical = widget.vertical;
    if (!vertical.hasClients || width <= 0) return;
    final ScrollPosition position = vertical.position;
    final double fraction = (x / width).clamp(0, 1);
    final double target =
        fraction * widget.controller.rowCount * SeguiTreeLayout.row -
            position.viewportDimension / 2;
    vertical.jumpTo(target.clamp(0, position.maxScrollExtent));
  }
}

class _OverviewPainter extends CustomPainter {
  _OverviewPainter({
    required this.bins,
    required this.rowCount,
    required this.vertical,
    required this.bar,
    required this.window,
  }) : super(repaint: vertical);

  final List<double> bins;
  final int rowCount;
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
    final double total = rowCount * SeguiTreeLayout.row;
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
  });

  final TreeViewController controller;
  final int treeIndex;
  final int? treeCount;
  final ValueChanged<int> onOpenTree;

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
      width: SeguiTreeLayout.sidebar,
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
                      onTap: () => widget.onOpenTree(i),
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
                          onTap: () => widget.controller.goTo(clades[i].node),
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
    return Text(
      treeNodeStatus(controller.cursorInfo, isTouch: isTouch),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall!.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Status line for [info], such as `Clade · 12 tips · Support 98`.
String treeNodeStatus(TreeNodeInfo? info, {bool isTouch = false}) {
  final String hint = isTouch
      ? 'Tap a clade twice to fold it'
      : 'Click a clade twice to fold it · ${PlatformKeys.primaryLabel}+F finds tips';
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
