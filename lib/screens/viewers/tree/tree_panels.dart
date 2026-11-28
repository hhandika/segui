import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/keyboard.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

final NumberFormat _countFormat = NumberFormat('#,###');

/// File name, tree navigator, scale, zoom, and find field.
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
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: ButtonStyle(visualDensity: density),
          segments: [
            ButtonSegment(
              value: false,
              label: const Text('Lengths'),
              enabled: summary.hasLengths,
              tooltip: summary.hasLengths ? null : 'No branch lengths',
            ),
            const ButtonSegment(value: true, label: Text('Cladogram')),
          ],
          selected: {controller.cladogram},
          onSelectionChanged: (value) => controller.setCladogram(value.first),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Zoom out',
              visualDensity: density,
              icon: const Icon(Icons.zoom_out_rounded),
              onPressed: controller.zoom > treeZoomLevels.first
                  ? () => controller.zoomBy(-1)
                  : null,
            ),
            IconButton(
              tooltip: 'Zoom in',
              visualDensity: density,
              icon: const Icon(Icons.zoom_in_rounded),
              onPressed: controller.zoom < treeZoomLevels.last
                  ? () => controller.zoomBy(1)
                  : null,
            ),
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
    if (!summary.hasLengths) parts.add('no lengths');
    if (summary.isNetwork) parts.add('network');
    return parts.join(' · ');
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
  (int, int, bool)? _loadedFor;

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
    final (int, int, bool) key =
        (bins, controller.layoutVersion, controller.cladogram);
    if (key == _loadedFor) return;
    _loadedFor = key;
    controller.source
        .overview(bins, cladogram: controller.cladogram)
        .then((bins) {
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
    final double from = position.pixels / total * size.width;
    final double to =
        (position.pixels + position.viewportDimension) / total * size.width;
    canvas.drawRect(
      Rect.fromLTRB(
          from, 0, math.max(to, from + SeguiStroke.regular), size.height),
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

  @override
  void didUpdateWidget(TreeSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller.source, widget.controller.source)) {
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
