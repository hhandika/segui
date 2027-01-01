/// The overview plot above the tree and its picker.
library;

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/screens/viewers/tree/tree_toolbar.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_overview_figure.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:segui/styles/segui_icons.dart';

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
    this.markColumns = const TreeMarkRoom(),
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

  /// Clade bar columns after the names, as [treeMarkColumns] gives them.
  final TreeMarkRoom markColumns;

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
    final bool alignsWithTree = !style.shape.isWhole &&
        !style.shape.isVertical &&
        _canvas != null &&
        (_plot?.aligns ?? false);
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
                        style.shape.isWhole || style.shape.isVertical
                            ? null
                            : _canvas;
                    final bool aligns =
                        canvas != null && (plot?.aligns ?? false);
                    final TreeGeometry? geometry = aligns
                        ? TreeGeometry(
                            controller: controller,
                            viewportWidth: canvas.$2,
                            nameWidth: widget.nameWidth,
                            markColumns: widget.markColumns,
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

/// Picks the overview plot from those the tree has: a dropdown, or on
/// phones a sheet of choices.
class TreeOverviewMenu extends ConsumerWidget {
  const TreeOverviewMenu({
    super.key,
    required this.controller,
    this.showLabel = true,
    this.isSheet = false,
    this.isCompact = false,
  });

  final TreeViewController controller;

  /// Whether "Overview" shows before the choice.
  final bool showLabel;

  /// Whether the choices list as radio buttons, as in the settings sheet.
  final bool isSheet;

  /// Whether the button is only as wide as the picked plot's name.
  final bool isCompact;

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
    if (isCompact) {
      return TreeChoiceMenu<TreeOverviewKind>(
        value: treeOverviewKind(style, kinds),
        choices: [
          for (final TreeOverviewKind kind in kinds)
            (
              value: kind,
              label: treeOverviewNames[kind] ?? kind.name,
              reason: null,
            ),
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

/// Adds the overview plot shown to the composer as a chart: an icon button
/// in the toolbar, or a list tile in the settings sheet, which closes it.
/// Off for tip depth along rows, which only guides scrolling.
class TreeOverviewFigureButton extends ConsumerWidget {
  const TreeOverviewFigureButton({
    super.key,
    required this.controller,
    this.path,
    this.isSheet = false,
  });

  final TreeViewController controller;

  /// The tree file, recorded with the panel.
  final String? path;
  final bool isSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final TreeOverviewKind kind =
        treeOverviewKind(style, controller.summary.overviews);
    final bool canAdd = controller.rowCount > 0 && isTreeOverviewGraph(kind);
    if (isSheet) {
      return ListTile(
        key: const ValueKey('tree-overview-figure'),
        contentPadding: EdgeInsets.zero,
        enabled: canAdd,
        leading: const Icon(SeguiIcons.composerAddOutlined),
        title: const Text('Add overview to composer'),
        subtitle: canAdd ? null : const Text('Select another overview'),
        onTap: () async {
          final NavigatorState navigator = Navigator.of(context);
          await _add(context, ref, kind);
          if (context.mounted) navigator.pop();
        },
      );
    }
    return IconButton(
      key: const ValueKey('tree-overview-figure'),
      tooltip: canAdd
          ? 'Add overview to composer'
          : 'Add overview to composer · select another overview',
      visualDensity: controlDensity(context),
      icon: const Icon(SeguiIcons.composerAddOutlined),
      onPressed: canAdd ? () => _add(context, ref, kind) : null,
    );
  }

  // Draws the plot as a chart and adds it to the figure tray.
  Future<void> _add(
    BuildContext context,
    WidgetRef ref,
    TreeOverviewKind kind,
  ) async {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final NavigatorState navigator = Navigator.of(context);
    final SeguiColors colors = SeguiColors.of(context);
    final TreeLayoutScale scale = controller.scale;
    final FigureChart? chart;
    try {
      final TreeOverviewPlot plot = await controller.source
          .overviewPlot(kind, treeOverviewFigureBins, scale);
      chart = treeOverviewFigure(
        plot: plot,
        kind: kind,
        scale: scale,
        title: treeOverviewNames[kind] ?? kind.name,
        color: colors.seriesAt(0).toARGB32(),
        secondColor: colors.seriesAt(1).toARGB32(),
      );
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    if (chart == null) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('No overview values to add')),
      );
      return;
    }
    final ({String? source, String? error}) result = await chartFigureSourceFor(
      reportPath: path,
      report: 'tree-overview',
      chart: chart,
      palette: ref.read(chartPaletteProvider),
      colors: colors,
    );
    if (!context.mounted) return;
    addToFigureTray(
      ref,
      messenger: messenger,
      navigator: navigator,
      json: result.source,
      error: result.error,
      isNew: true,
    );
  }
}
