import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';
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
    required this.onRotate,
    required this.rowHeight,
    required this.onRowStep,
    required this.onFitHeight,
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

  /// Rotates the selected branch.
  final VoidCallback onRotate;

  /// Height of one tip row, to turn off the row buttons at their limits.
  final double rowHeight;

  /// Makes rows one step taller, or shorter with a negative step.
  final ValueChanged<int> onRowStep;

  /// Fits every row in the view height.
  final VoidCallback onFitHeight;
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
        // Wraps onto more lines on narrow screens, such as phones.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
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
            IconButton(
              tooltip: 'Shorter rows',
              visualDensity: density,
              icon: const Icon(Icons.density_small_rounded),
              onPressed:
                  rowHeight > treeRowHeightMin ? () => onRowStep(-1) : null,
            ),
            IconButton(
              tooltip: 'Taller rows',
              visualDensity: density,
              icon: const Icon(Icons.density_large_rounded),
              onPressed:
                  rowHeight < treeRowHeightMax ? () => onRowStep(1) : null,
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
            const TreeShapeMenu(),
            TreeLadderMenu(controller: controller),
            _RootMenu(
              controller: controller,
              onRoot: onRoot,
              onRotate: onRotate,
            ),
            TreeStyleMenu(
              hasBars: summary.barLayers.isNotEmpty,
              hasAges: summary.hasHeights,
              checkTipFormat: controller.source.tipFormatError,
              supportInfo: controller.supportInfo,
              controller: controller,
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
        TreeOverviewMenu(controller: controller),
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
/// Names of overview plots.
const Map<TreeOverviewKind, String> treeOverviewNames = {
  TreeOverviewKind.profile: 'Tip depth along rows',
  TreeOverviewKind.lineages: 'Lineages through time',
  TreeOverviewKind.tipDepths: 'Tip depth density',
  TreeOverviewKind.branchLengths: 'Branch lengths',
  TreeOverviewKind.support: 'Support',
  TreeOverviewKind.nodeAges: 'Node age density',
};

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
    final double height = isProfile
        ? widget.height
        : widget.height + SeguiTreeLayout.overviewLabels;
    final TextStyle labelStyle = theme.textTheme.labelSmall!.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Row(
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
                final bool aligns = canvas != null && (plot?.aligns ?? false);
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
                      title: treeOverviewNames[kind] ?? '',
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
    required this.title,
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
  final String title;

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
    axisTitle.paint(canvas, Offset(axisX + gap * 1.5, 0));
    zero.paint(canvas, Offset(axisX + gap * 1.5, plotHeight - zero.height));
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
    final double y = size.height - SeguiTreeLayout.overviewLabels;
    final String name = data.note.isEmpty ? title : '$title · ${data.note}';
    if (geometry != null) {
      final TextPainter middle = _text(name)..layout(maxWidth: size.width);
      middle.paint(canvas, Offset((size.width - middle.width) / 2, y));
      middle.dispose();
      return;
    }
    String format(double v) {
      final int digits = v.abs() >= 100 ? 0 : (v.abs() >= 1 ? 2 : 3);
      return v.toStringAsFixed(digits);
    }

    final double width = math.max(0, right);
    final TextPainter low = _text(format(data.lo))..layout();
    final TextPainter high = _text(format(data.hi))..layout();
    low.paint(canvas, Offset(0, y));
    high.paint(canvas, Offset(width - high.width, y));
    final double room =
        math.max(0, width - low.width - high.width - SeguiSpacing.lg);
    final TextPainter middle = _text(name)..layout(maxWidth: room);
    middle.paint(canvas, Offset((width - middle.width) / 2, y));
    for (final TextPainter p in [low, high, middle]) {
      p.dispose();
    }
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
      // Without a selection, the hint shows how to select.
      treeNodeStatus(
        controller.isSelected ? controller.cursorInfo : null,
        isTouch: isTouch,
      ),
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
      ? 'Tap a node to select it, twice to fold a clade'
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

  @override
  Widget build(BuildContext context) {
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
        icon: const Icon(Icons.tune_rounded),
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
    Widget heading(String label) => Padding(
          padding: const EdgeInsets.only(top: SeguiSpacing.md),
          child: Text(label, style: text.titleSmall),
        );
    Widget slider({
      required String label,
      required double value,
      required double min,
      required double max,
      required int divisions,
      required String shown,
      required ValueChanged<double> onChanged,
    }) {
      return Row(
        children: [
          SizedBox(
            width: SeguiTreeLayout.styleLabel,
            child: Text(label, style: text.bodySmall),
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
            child: Text(shown, style: text.bodySmall),
          ),
        ],
      );
    }

    return SizedBox(
      width: SeguiTreeLayout.stylePanel,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SeguiSpacing.lg,
          vertical: SeguiSpacing.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (style.shape == TreeViewShape.circular) ...[
              heading('Circular tree'),
              slider(
                label: 'Opening',
                value: style.openAngle,
                min: 30,
                max: 360,
                divisions: 11,
                shown: '${style.openAngle.round()}°',
                onChanged: (v) => notifier.update(style.copyWith(openAngle: v)),
              ),
            ],
            heading('Selection'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Show selection', style: text.bodySmall),
              subtitle: Text(
                'Off draws the selected node like the others.',
                style: text.bodySmall,
              ),
              value: style.showSelection,
              onChanged: (v) =>
                  notifier.update(style.copyWith(showSelection: v)),
            ),
            heading('Branches'),
            slider(
              label: 'Width',
              value: style.branchWidth,
              min: 0.5,
              max: 4,
              divisions: 14,
              shown: style.branchWidth.toStringAsFixed(2),
              onChanged: (v) => notifier.update(style.copyWith(branchWidth: v)),
            ),
            ..._tipNames(
              context,
              style,
              notifier,
              heading,
              slider,
              checkTipFormat ?? (_) => null,
            ),
            if (hasBars) ...[
              heading('Node bars'),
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
              slider(
                label: 'Opacity',
                value: style.barOpacity,
                min: 0.1,
                max: 1,
                divisions: 9,
                shown: '${(style.barOpacity * 100).round()}%',
                onChanged: (v) =>
                    notifier.update(style.copyWith(barOpacity: v)),
              ),
              slider(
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
            heading('Axis'),
            const SizedBox(height: SeguiSpacing.xs),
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
                title: Text('End marks', style: text.bodySmall),
                value: style.scaleBarEnds,
                onChanged: (v) =>
                    notifier.update(style.copyWith(scaleBarEnds: v)),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Length position', style: text.bodySmall),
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
                  Text('Place', style: text.bodySmall),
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
                  Text('Align', style: text.bodySmall),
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
            heading('Values'),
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

// Tip name size, weight, alignment, renaming, and italics.
List<Widget> _tipNames(
  BuildContext context,
  TreeViewStyle style,
  TreeViewStyleNotifier notifier,
  Widget Function(String) heading,
  Widget Function({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String shown,
    required ValueChanged<double> onChanged,
  }) slider,
  String? Function(TreeTipFormat format) check,
) {
  final TextTheme text = Theme.of(context).textTheme;
  final double themeSize = text.bodySmall?.fontSize ?? 12;
  // Errors of the rename and the italic pattern, checked apart.
  final String? renameError =
      check(style.copyWith(italicRule: TreeItalicRule.off).tipFormat);
  final String? italicError = style.italicRule == TreeItalicRule.pattern
      ? check(style.copyWith(tipFind: '').tipFormat)
      : null;
  Widget chip(String label, bool selected, ValueChanged<bool> onSelected) =>
      FilterChip(
        label: Text(label),
        visualDensity: VisualDensity.compact,
        selected: selected,
        onSelected: onSelected,
      );
  return [
    heading('Tip names'),
    slider(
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
        chip('Bold', style.boldTips,
            (v) => notifier.update(style.copyWith(boldTips: v))),
        chip('Align', style.alignTips,
            (v) => notifier.update(style.copyWith(alignTips: v))),
        chip('_ as space', style.tipSpaces,
            (v) => notifier.update(style.copyWith(tipSpaces: v))),
      ],
    ),
    const SizedBox(height: SeguiSpacing.sm),
    Text('Italic', style: text.bodySmall),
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
          Expanded(child: Text('Words', style: text.bodySmall)),
          IconButton(
            tooltip: 'Fewer words',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove_rounded),
            onPressed: style.italicWords > 1
                ? () => notifier
                    .update(style.copyWith(italicWords: style.italicWords - 1))
                : null,
          ),
          SizedBox(
            width: SeguiSpacing.xxxl,
            child: Text(
              '${style.italicWords}',
              textAlign: TextAlign.center,
              style: text.labelMedium,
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
        chip('Regex', style.tipRegex,
            (v) => notifier.update(style.copyWith(tipRegex: v))),
        if (style.tipRegex)
          chip('All matches', style.tipAllMatches,
              (v) => notifier.update(style.copyWith(tipAllMatches: v))),
      ],
    ),
  ];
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
          border: const OutlineInputBorder(),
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
                border: const OutlineInputBorder(),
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
  const TreeOverviewMenu({super.key, required this.controller});

  final TreeViewController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final List<TreeOverviewKind> kinds = controller.summary.overviews;
    return AdaptiveChoice<TreeOverviewKind>(
      title: 'Overview',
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

/// Orders sister clades by size, or back to the file order.
class TreeLadderMenu extends ConsumerWidget {
  const TreeLadderMenu({super.key, required this.controller});

  /// Applies the order, even when it is already picked, to drop rotations.
  final TreeViewController controller;

  static const Map<TreeLadder, String> _names = {
    TreeLadder.fileOrder: 'File order',
    TreeLadder.largerFirst: 'Larger clades first',
    TreeLadder.smallerFirst: 'Smaller clades first',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    return PopupMenuButton<TreeLadder>(
      tooltip: 'Ladderize: ${_names[style.ladder]}',
      icon: const Icon(Icons.sort_rounded),
      initialValue: style.ladder,
      onSelected: (ladder) {
        ref
            .read(treeViewStyleProvider.notifier)
            .update(style.copyWith(ladder: ladder));
        controller.setLadder(ladder);
      },
      itemBuilder: (context) => [
        for (final MapEntry<TreeLadder, String> order in _names.entries)
          PopupMenuItem(value: order.key, child: Text(order.value)),
      ],
    );
  }
}
