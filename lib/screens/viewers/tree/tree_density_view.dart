/// Density trees: the trees of one file drawn over each other, colored by
/// topology or as a heatmap, with their controls and legend.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree_density.dart';
import 'package:segui/src/rust/api/tree_density.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:segui/styles/segui_icons.dart';

/// Colors of the topology groups: the three most common, then the rest.
List<Color> treeDensityColors(ColorScheme colors) => [
      colors.primary,
      colors.tertiary,
      colors.secondary,
      colors.outline,
    ];

/// The density tree of a file, with tip names on the right and an axis
/// below. Shows progress while loading and the reason when it fails.
class TreeDensityPanel extends ConsumerWidget {
  const TreeDensityPanel({
    super.key,
    required this.controller,
    required this.viewStyle,
  });

  final TreeDensityController controller;
  final TreeViewStyle viewStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The heatmap set under Settings › Colors, as the other views use.
    final List<Color> heatmap = SeguiColors.of(context).heatmap;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final TreeDensitySource? data = controller.data;
        final String? error = controller.error;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (controller.isLoading) const LinearProgressIndicator(),
            Expanded(
              child: data == null
                  ? Center(
                      child: error == null
                          ? const SizedBox.shrink()
                          : TreeDensityError(message: error),
                    )
                  : _TreeDensityBody(
                      key: ValueKey(data),
                      data: data,
                      controller: controller,
                      viewStyle: viewStyle,
                      heatmap: heatmap,
                    ),
            ),
            if (error != null && data != null)
              Padding(
                padding: const EdgeInsets.only(top: SeguiSpacing.xs),
                child: TreeDensityError(message: error),
              ),
          ],
        );
      },
    );
  }
}

/// Why a density tree could not be drawn.
class TreeDensityError extends StatelessWidget {
  const TreeDensityError({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Text(
      message,
      textAlign: TextAlign.center,
      style:
          theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.error),
    );
  }
}

// The canvas, names, and axis of a loaded density tree. Scrolls when zoom
// or tip spacing makes it bigger than the panel.
class _TreeDensityBody extends StatefulWidget {
  const _TreeDensityBody({
    super.key,
    required this.data,
    required this.controller,
    required this.viewStyle,
    required this.heatmap,
  });

  final TreeDensitySource data;
  final TreeDensityController controller;
  final TreeViewStyle viewStyle;
  final List<Color> heatmap;

  @override
  State<_TreeDensityBody> createState() => _TreeDensityBodyState();
}

class _TreeDensityBodyState extends State<_TreeDensityBody> {
  final ScrollController _horizontal = ScrollController();
  final ScrollController _vertical = ScrollController();

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TreeDensitySource data = widget.data;
    final TreeViewStyle viewStyle = widget.viewStyle;
    final TreeDensityController controller = widget.controller;
    final TextStyle nameStyle = theme.textTheme.labelSmall!;
    final List<String> tips = [
      for (final String tip in data.summary.tips)
        viewStyle.tipFormat.spaces ? tip.replaceAll('_', ' ') : tip,
    ];
    final double nameWidth = viewStyle.showTipNames
        ? _nameWidth(context, tips, nameStyle)
        : SeguiSpacing.sm;
    return LayoutBuilder(
      builder: (context, constraints) {
        final double viewWidth = constraints.maxWidth;
        final double axisHeight =
            viewStyle.densityAxis ? SeguiTreeLayout.ruler + 1 : 0;
        final double viewHeight =
            math.max(0, constraints.maxHeight - axisHeight);
        final int rows = math.max(1, tips.length);
        controller.fittedRowHeight = viewHeight / rows;
        final double treeWidth = math.max(0, viewWidth - nameWidth);
        final double width = treeWidth * controller.zoom + nameWidth;
        final double height = math.max(
          viewHeight,
          (controller.rowHeight ?? 0) * rows,
        );
        return Listener(
          onPointerSignal: (event) => _zoomByWheel(event, viewWidth),
          child: Scrollbar(
            controller: _horizontal,
            child: SingleChildScrollView(
              controller: _horizontal,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                height: constraints.maxHeight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Scrollbar(
                        controller: _vertical,
                        child: SingleChildScrollView(
                          controller: _vertical,
                          // The horizontal bar is drawn by the outer view.
                          primary: false,
                          child: TreeDensityCanvas(
                            data: data,
                            controller: controller,
                            viewStyle: viewStyle,
                            heatmap: widget.heatmap,
                            tips: viewStyle.showTipNames ? tips : const [],
                            nameStyle: nameStyle,
                            nameWidth: nameWidth,
                            size: Size(width, height),
                          ),
                        ),
                      ),
                    ),
                    if (viewStyle.densityAxis) ...[
                      const Divider(height: SeguiStroke.thin),
                      SizedBox(
                        height: SeguiTreeLayout.ruler,
                        child: CustomPaint(
                          painter: TreeDensityAxisPainter(
                            xMax: data.summary.xMax,
                            isAge: data.summary.isTipAligned,
                            unit: viewStyle.axisUnit,
                            decimals: viewStyle.axisDecimals,
                            nameWidth: nameWidth,
                            style: nameStyle.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            lineColor: theme.colorScheme.outlineVariant,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // Ctrl (Cmd on macOS) with the wheel zooms, keeping the spot under the
  // pointer in place.
  void _zoomByWheel(PointerSignalEvent event, double viewWidth) {
    if (event is! PointerScrollEvent) return;
    final HardwareKeyboard keys = HardwareKeyboard.instance;
    if (!keys.isControlPressed && !keys.isMetaPressed) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final double delta = (event as PointerScrollEvent).scrollDelta.dy;
      if (delta == 0) return;
      final double before = widget.controller.zoom;
      widget.controller.zoomBy(delta < 0 ? 1 : -1);
      final double ratio = widget.controller.zoom / before;
      if (ratio == 1 || !_horizontal.hasClients) return;
      final double anchor = event.localPosition.dx;
      final double offset = (_horizontal.offset + anchor) * ratio - anchor;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_horizontal.hasClients) return;
        _horizontal.jumpTo(offset.clamp(
          0,
          _horizontal.position.maxScrollExtent,
        ));
      });
    });
  }

  // Room for the longest name, up to half the panel.
  double _nameWidth(BuildContext context, List<String> tips, TextStyle style) {
    final String longest = tips.fold('', (a, b) => b.length > a.length ? b : a);
    final TextPainter painter = TextPainter(
      text: TextSpan(text: longest, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final double width = painter.width + SeguiSpacing.md;
    painter.dispose();
    return math.min(
      width,
      MediaQuery.sizeOf(context).width * SeguiTreeLayout.nameShareMax / 2,
    );
  }
}

/// Paints the trees of [data] fitted to [size], with [tips] on the right.
/// Keeps its lines, and the heatmap image, until the size or look changes.
class TreeDensityCanvas extends StatefulWidget {
  const TreeDensityCanvas({
    super.key,
    required this.data,
    required this.controller,
    required this.viewStyle,
    required this.heatmap,
    required this.tips,
    required this.nameStyle,
    required this.nameWidth,
    required this.size,
  });

  final TreeDensitySource data;
  final TreeDensityController controller;
  final TreeViewStyle viewStyle;
  final List<Color> heatmap;
  final List<String> tips;
  final TextStyle nameStyle;
  final double nameWidth;
  final Size size;

  @override
  State<TreeDensityCanvas> createState() => _TreeDensityCanvasState();
}

class _TreeDensityCanvasState extends State<TreeDensityCanvas> {
  TreeDensityLines? _lines;
  Object? _linesKey;
  ui.Image? _heat;
  Object? _heatKey;
  int _heatGeneration = 0;

  @override
  void dispose() {
    _heat?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Size area = _treeArea;
    final bool slanted = widget.viewStyle.densitySlanted;
    final Object linesKey = (area, slanted);
    if (linesKey != _linesKey) {
      _linesKey = linesKey;
      _lines = treeDensityLines(
        widget.data,
        width: area.width,
        height: area.height,
        slanted: slanted,
      );
    }
    final bool isHeatmap =
        widget.viewStyle.densityColor == TreeDensityColor.heatmap;
    if (isHeatmap) _requestHeat(area);
    final List<Color> colors = treeDensityColors(theme.colorScheme);
    return RepaintBoundary(
      child: CustomPaint(
        size: widget.size,
        painter: TreeDensityPainter(
          lines: _lines!,
          colors: colors,
          opacity: treeDensityOpacity(
            widget.data.summary.keptTrees,
            widget.viewStyle.densityOpacity,
          ),
          strokeWidth: widget.viewStyle.branchWidth,
          highlight: widget.controller.highlight,
          heat: isHeatmap ? _heat : null,
          summaryColor: widget.viewStyle.densitySummary
              ? theme.colorScheme.onSurface
              : null,
          tips: widget.tips,
          nameStyle:
              widget.nameStyle.copyWith(color: theme.colorScheme.onSurface),
          nameWidth: widget.nameWidth,
          textScaler: MediaQuery.textScalerOf(context),
          // Tips that end apart lead to their names.
          leaderColor:
              widget.viewStyle.alignTips && !widget.data.summary.isTipAligned
                  ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)
                  : null,
        ),
      ),
    );
  }

  // Room left of the names, inset so lines stay clear of the edges.
  Size get _treeArea => Size(
        math.max(0, widget.size.width - widget.nameWidth - SeguiSpacing.xs),
        math.max(0, widget.size.height),
      );

  // Builds the heatmap image for [area] once per size and colormap.
  void _requestHeat(Size area) {
    final Object key = (area, widget.heatmap, widget.viewStyle.densitySlanted);
    if (key == _heatKey || area.isEmpty) return;
    _heatKey = key;
    final int generation = ++_heatGeneration;
    final TreeDensityLines lines = _lines!;
    final int kept = widget.data.summary.keptTrees;
    unawaited(
      treeDensityHeatImage(lines, area, widget.heatmap, kept).then((image) {
        if (!mounted || generation != _heatGeneration) {
          image.dispose();
          return;
        }
        setState(() {
          _heat?.dispose();
          _heat = image;
        });
      }),
    );
  }
}

/// Line opacity for [trees] drawn trees, times [factor]: faint for many
/// trees, so only shared paths add up.
double treeDensityOpacity(int trees, double factor) =>
    (1.5 / math.sqrt(math.max(1, trees)) * factor).clamp(0.02, 1).toDouble();

/// Counts how many lines cross each pixel of [area] and colors the counts
/// with [colormap], from sparse to dense.
Future<ui.Image> treeDensityHeatImage(
  TreeDensityLines lines,
  Size area,
  List<Color> colormap,
  int trees,
) async {
  // Large zoomed trees count at a lower resolution, drawn stretched.
  final double scale = math.min(
    1,
    math.sqrt(_heatPixelsMax / math.max(1, area.width * area.height)),
  );
  final int width = math.max(1, (area.width * scale).round());
  final int height = math.max(1, (area.height * scale).round());
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(recorder)..scale(scale);
  // Every line adds the same small amount, so overlaps count up.
  final int step = math.max(1, 255 ~/ math.max(1, trees));
  final Paint paint = Paint()
    ..color = Color.fromARGB(step, 255, 255, 255)
    ..blendMode = BlendMode.plus
    ..strokeWidth = 1;
  for (final Float32List group in lines.groups) {
    canvas.drawRawPoints(ui.PointMode.lines, group, paint);
  }
  final ui.Picture picture = recorder.endRecording();
  final ui.Image counts = await picture.toImage(width, height);
  picture.dispose();
  final ByteData? bytes =
      await counts.toByteData(format: ui.ImageByteFormat.rawRgba);
  counts.dispose();
  final Uint8List rgba = bytes!.buffer.asUint8List();
  final Uint8List alpha = Uint8List(width * height);
  for (int i = 0; i < alpha.length; i++) {
    alpha[i] = rgba[i * 4 + 3];
  }
  final Uint8List pixels = await treeDensityHeatPixelsAsync(
    alpha,
    [for (final Color c in colormap) c.toARGB32()],
  );
  final Completer<ui.Image> done = Completer();
  ui.decodeImageFromPixels(
    pixels,
    width,
    height,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}

// Most pixels a heatmap image counts.
const double _heatPixelsMax = 8e6;

/// Draws density lines by topology group, the rarest first, or the heatmap
/// image; then the summary tree and the tip names.
class TreeDensityPainter extends CustomPainter {
  TreeDensityPainter({
    required this.lines,
    required this.colors,
    required this.opacity,
    required this.strokeWidth,
    required this.highlight,
    required this.heat,
    required this.summaryColor,
    required this.tips,
    required this.nameStyle,
    required this.nameWidth,
    required this.textScaler,
    this.leaderColor,
  });

  final TreeDensityLines lines;
  final List<Color> colors;
  final double opacity;
  final double strokeWidth;

  /// Group drawn in front with the others faded, or null.
  final int? highlight;

  /// The heatmap image, drawn instead of colored lines, or null.
  final ui.Image? heat;

  /// Color of the summary tree, or null to leave it out.
  final Color? summaryColor;
  final List<String> tips;
  final TextStyle nameStyle;
  final double nameWidth;
  final TextScaler textScaler;

  /// Color of dotted leaders from each tip to its name, or null to leave
  /// them out.
  final Color? leaderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final ui.Image? heat = this.heat;
    if (heat != null) {
      canvas.drawImageRect(
        heat,
        Offset.zero & Size(heat.width.toDouble(), heat.height.toDouble()),
        Offset.zero &
            Size(
              math.max(0, size.width - nameWidth - SeguiSpacing.xs),
              size.height,
            ),
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      final Paint paint = Paint()
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      // Rare topologies first, so common ones read on top.
      for (int g = lines.groups.length - 1; g >= 0; g--) {
        if (g == highlight) continue;
        final double alpha = highlight == null ? opacity : opacity * 0.25;
        paint.color = colors[g].withValues(alpha: alpha);
        canvas.drawRawPoints(ui.PointMode.lines, lines.groups[g], paint);
      }
      if (highlight case final int g) {
        paint.color = colors[g].withValues(alpha: math.min(1, opacity * 2));
        canvas.drawRawPoints(ui.PointMode.lines, lines.groups[g], paint);
      }
    }
    if (summaryColor case final Color color) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        lines.summary,
        Paint()
          ..color = color
          ..strokeWidth = strokeWidth * 1.5
          ..strokeCap = StrokeCap.round,
      );
    }
    _paintNames(canvas, size);
  }

  void _paintNames(Canvas canvas, Size size) {
    if (tips.isEmpty) return;
    final double rowHeight = size.height / tips.length;
    // Names too small to read are left out.
    if (rowHeight < SeguiTreeLayout.densityNameMin) return;
    final double left = size.width - nameWidth + SeguiSpacing.xs;
    final Float32List? tipX = lines.tipX;
    final Color? leaderColor = this.leaderColor;
    final Paint? leader = leaderColor == null || tipX == null
        ? null
        : (Paint()
          ..color = leaderColor
          ..strokeWidth = SeguiStroke.thin);
    for (int row = 0; row < tips.length; row++) {
      final double y = (row + 0.5) * rowHeight;
      if (leader != null && row < tipX!.length) {
        final double from = tipX[row] + SeguiSpacing.xs;
        final double to = left - SeguiSpacing.xs;
        if (to - from > SeguiSpacing.xs) {
          paintDottedLine(canvas, Offset(from, y), Offset(to, y), leader);
        }
      }
      final TextPainter painter = TextPainter(
        text: TextSpan(text: tips[row], style: nameStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: math.max(0, nameWidth - SeguiSpacing.xs));
      painter.paint(
        canvas,
        Offset(left, y - painter.height / 2),
      );
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(TreeDensityPainter old) =>
      old.lines != lines ||
      old.heat != heat ||
      old.opacity != opacity ||
      old.strokeWidth != strokeWidth ||
      old.highlight != highlight ||
      old.summaryColor != summaryColor ||
      old.leaderColor != leaderColor ||
      old.nameWidth != nameWidth ||
      old.nameStyle != nameStyle ||
      old.colors.indexed.any((c) => colors[c.$1] != c.$2) ||
      old.tips != tips;
}

/// Ticks along the bottom of a density tree: ages back from the tips when
/// tips line up, else distance from the root, with [unit] at the end.
class TreeDensityAxisPainter extends CustomPainter {
  TreeDensityAxisPainter({
    required this.xMax,
    required this.isAge,
    required this.unit,
    required this.decimals,
    required this.nameWidth,
    required this.style,
    required this.lineColor,
  });

  final double xMax;
  final bool isAge;
  final String unit;
  final int? decimals;
  final double nameWidth;
  final TextStyle style;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final double width = size.width - nameWidth - SeguiSpacing.xs;
    if (width <= 0 || xMax <= 0) return;
    final double step = _niceStep(xMax / 5);
    final int places =
        decimals ?? math.max(0, -(math.log(step) / math.ln10).floor());
    final Paint tick = Paint()
      ..color = lineColor
      ..strokeWidth = SeguiStroke.thin;
    for (double v = 0; v <= xMax + step * 1e-6; v += step) {
      // Ages count back from the right edge.
      final double x = (isAge ? xMax - v : v) / xMax * width;
      canvas.drawLine(Offset(x, 0), Offset(x, SeguiSpacing.xs), tick);
      final TextPainter label = TextPainter(
        text: TextSpan(
          text: treeScaleBarText(v, places, ''),
          style: style,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final double left =
          (x - label.width / 2).clamp(0, math.max(0, width - label.width));
      label.paint(canvas, Offset(left, SeguiSpacing.xs));
      label.dispose();
    }
    if (unit.trim().isNotEmpty) {
      final TextPainter label = TextPainter(
        text: TextSpan(
          text: unit.trim(),
          style: style.copyWith(fontStyle: FontStyle.italic),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(width + SeguiSpacing.sm, SeguiSpacing.xs));
      label.dispose();
    }
  }

  // 1, 2, or 5 times a power of ten, near [rough].
  double _niceStep(double rough) {
    final double power =
        math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
    final double share = rough / power;
    return power *
        (share < 1.5
            ? 1
            : share < 3.5
                ? 2
                : share < 7.5
                    ? 5
                    : 10);
  }

  @override
  bool shouldRepaint(TreeDensityAxisPainter old) =>
      old.xMax != xMax ||
      old.isAge != isAge ||
      old.unit != unit ||
      old.decimals != decimals ||
      old.nameWidth != nameWidth ||
      old.style != style ||
      old.lineColor != lineColor;
}

/// Density tree settings as toolbar groups on larger screens, or stacked in
/// the phone sheet when [isStacked].
class TreeDensityControls extends ConsumerWidget {
  const TreeDensityControls({
    super.key,
    required this.controller,
    required this.onOpenTree,
    this.isStacked = false,
  });

  final TreeDensityController controller;

  /// Opens a tree of the file by its position, in the single tree view.
  final ValueChanged<int> onOpenTree;
  final bool isStacked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final TreeViewStyleNotifier styles =
        ref.read(treeViewStyleProvider.notifier);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final List<(String, Widget)> groups = [
          (
            'Trees',
            Wrap(
              spacing: SeguiSpacing.sm,
              runSpacing: SeguiSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TreeDensityBurnin(controller: controller),
                DropdownButton<int>(
                  key: const ValueKey('tree-density-trees'),
                  value: controller.maxTrees,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  padding: dropdownPadding,
                  items: [
                    for (final int cap in treeDensityTreeCaps)
                      DropdownMenuItem(
                        value: cap,
                        child: Text(cap == 0
                            ? 'All trees'
                            : 'Up to ${treeCountFormat.format(cap)}'),
                      ),
                  ],
                  onChanged: (cap) {
                    if (cap != null) controller.setMaxTrees(cap);
                  },
                ),
              ],
            ),
          ),
          ('Size', TreeDensitySizeControls(controller: controller)),
          (
            'Color by',
            Wrap(
              spacing: SeguiSpacing.sm,
              runSpacing: SeguiSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<TreeDensityColor>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(
                      value: TreeDensityColor.topology,
                      label: Text('Topology'),
                    ),
                    ButtonSegment(
                      value: TreeDensityColor.heatmap,
                      label: Text('Heatmap'),
                      tooltip: 'Colors by how many trees share a path',
                    ),
                  ],
                  selected: {style.densityColor},
                  onSelectionChanged: (value) => styles.update(
                    style.copyWith(densityColor: value.first),
                  ),
                ),
                if (style.densityColor == TreeDensityColor.topology)
                  Tooltip(
                    message: 'Line opacity',
                    child: SizedBox(
                      width: SeguiTreeLayout.densitySlider,
                      child: Slider(
                        key: const ValueKey('tree-density-opacity'),
                        min: 0.25,
                        max: 4,
                        value: style.densityOpacity.clamp(0.25, 4),
                        onChanged: (value) => styles.update(
                          style.copyWith(densityOpacity: value),
                        ),
                      ),
                    ),
                  ),
                FilterChip(
                  label: const Text('Summary tree'),
                  tooltip: 'Most common topology at mean node positions',
                  selected: style.densitySummary,
                  onSelected: (value) => styles.update(
                    style.copyWith(densitySummary: value),
                  ),
                ),
                FilterChip(
                  key: const ValueKey('tree-density-align-tips'),
                  label: const Text('Align tips'),
                  tooltip: 'Dotted lines to names',
                  selected: style.alignTips,
                  onSelected: style.showTipNames
                      ? (value) =>
                          styles.update(style.copyWith(alignTips: value))
                      : null,
                ),
              ],
            ),
          ),
          (
            'Shape',
            SegmentedButton<bool>(
              key: const ValueKey('tree-density-shape'),
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(
                  value: true,
                  label: Text('Slanted'),
                  tooltip: 'Straight lines from parent to child',
                ),
                ButtonSegment(
                  value: false,
                  label: Text('Rectangular'),
                  tooltip: 'Elbows at each node',
                ),
              ],
              selected: {style.densitySlanted},
              onSelectionChanged: (value) => styles.update(
                style.copyWith(densitySlanted: value.first),
              ),
            ),
          ),
          (
            'Axis',
            isStacked
                ? const TreeDensityAxisSettings()
                : const TreeStylePopover(
                    tooltip: 'Axis',
                    icon: Icons.straighten_rounded,
                    child: TreeDensityAxisSettings(isPopover: true),
                  ),
          ),
          (
            'Line up',
            SegmentedButton<TreeDensityAlign>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(
                  value: TreeDensityAlign.auto,
                  label: Text('Auto'),
                  tooltip: 'Tips for time trees, else the root',
                ),
                ButtonSegment(
                    value: TreeDensityAlign.tips, label: Text('Tips')),
                ButtonSegment(
                    value: TreeDensityAlign.root, label: Text('Root')),
              ],
              selected: {controller.align},
              onSelectionChanged: (value) => controller.setAlign(value.first),
            ),
          ),
          (
            'Tip order',
            SegmentedButton<TreeDensityOrder>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(
                  value: TreeDensityOrder.fewerCrossings,
                  label: Text('Fewer crossings'),
                  tooltip: 'Flip clades so fewer lines cross',
                ),
                ButtonSegment(
                  value: TreeDensityOrder.topTopology,
                  label: Text('Most common'),
                ),
                ButtonSegment(
                  value: TreeDensityOrder.firstTree,
                  label: Text('First tree'),
                ),
              ],
              selected: {controller.order},
              onSelectionChanged: (value) => controller.setOrder(value.first),
            ),
          ),
          if (style.densityColor == TreeDensityColor.topology &&
              controller.groupShares.isNotEmpty)
            (
              'Topologies',
              TreeDensityLegend(controller: controller, onOpenTree: onOpenTree),
            ),
        ];
        if (isStacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: SeguiSpacing.lg,
            children: [
              for (final (String label, Widget child) in groups)
                _StackedGroup(label: label, child: child),
            ],
          );
        }
        return ViewerToolbar(
          runSpacing: SeguiSpacing.sm,
          children: [
            for (final (int i, (String label, Widget child)) in groups.indexed)
              ViewerToolbarGroup(label: label, isFirst: i == 0, child: child),
          ],
        );
      },
    );
  }
}

// A labeled setting in the phone sheet.
class _StackedGroup extends StatelessWidget {
  const _StackedGroup({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: SeguiSpacing.xs,
      children: [
        Text(label, style: theme.textTheme.labelMedium),
        child,
      ],
    );
  }
}

/// Axis settings that apply to density trees: whether it shows, its unit,
/// and its decimals.
class TreeDensityAxisSettings extends ConsumerWidget {
  const TreeDensityAxisSettings({super.key, this.isPopover = false});

  /// Whether it sits in a toolbar popover, which gets a set width.
  final bool isPopover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final TreeViewStyleNotifier notifier =
        ref.read(treeViewStyleProvider.notifier);
    final TextTheme text = Theme.of(context).textTheme;
    return SizedBox(
      width: isPopover ? SeguiTreeLayout.stylePanel : null,
      child: Padding(
        padding: isPopover
            ? const EdgeInsets.symmetric(
                horizontal: SeguiSpacing.lg,
                vertical: SeguiSpacing.sm,
              )
            : EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: SeguiSpacing.sm,
          children: [
            SwitchListTile(
              key: const ValueKey('tree-density-axis'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Show axis', style: text.bodyMedium),
              value: style.densityAxis,
              onChanged: (v) => notifier.update(style.copyWith(densityAxis: v)),
            ),
            if (style.densityAxis) ...[
              TreeAxisUnitSetting(
                unit: style.axisUnit,
                onChanged: (v) => notifier.update(style.copyWith(axisUnit: v)),
              ),
              TreeDecimalsField(
                label: 'Axis decimals',
                value: style.axisDecimals,
                onChanged: (v) =>
                    notifier.update(style.copyWith(axisDecimals: () => v)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Zoom across, tip spacing, and fit for a density tree.
class TreeDensitySizeControls extends StatelessWidget {
  const TreeDensitySizeControls({super.key, required this.controller});

  final TreeDensityController controller;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final VisualDensity density = controlDensity(context);
    final double fitted = controller.fittedRowHeight
        .clamp(treeDensityRowMin, treeDensityRowMax)
        .toDouble();
    final double spacing = (controller.rowHeight ?? fitted)
        .clamp(treeDensityRowMin, treeDensityRowMax)
        .toDouble();
    return Wrap(
      spacing: SeguiSpacing.xs,
      runSpacing: SeguiSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton(
          tooltip: 'Zoom out',
          visualDensity: density,
          icon: const Icon(Icons.zoom_out_rounded),
          onPressed: controller.zoom > 1 ? () => controller.zoomBy(-1) : null,
        ),
        Text(
          '${controller.zoom.toStringAsFixed(controller.zoom < 10 ? 1 : 0)}×',
          style: theme.textTheme.labelMedium,
        ),
        IconButton(
          tooltip: 'Zoom in',
          visualDensity: density,
          icon: const Icon(Icons.zoom_in_rounded),
          onPressed: controller.zoom < treeDensityZoomMax
              ? () => controller.zoomBy(1)
              : null,
        ),
        IconButton(
          tooltip: 'Fit to window',
          visualDensity: density,
          icon: const Icon(Icons.fit_screen_rounded),
          onPressed: controller.isFitted ? null : controller.fit,
        ),
        Tooltip(
          message: 'Tip spacing',
          child: SizedBox(
            width: SeguiTreeLayout.densitySlider,
            child: Slider(
              key: const ValueKey('tree-density-spacing'),
              min: treeDensityRowMin,
              max: treeDensityRowMax,
              value: spacing,
              onChanged: controller.setRowHeight,
            ),
          ),
        ),
      ],
    );
  }
}

/// Burn-in as a share of the file's trees, applied when the slider stops.
class TreeDensityBurnin extends StatefulWidget {
  const TreeDensityBurnin({super.key, required this.controller});

  final TreeDensityController controller;

  @override
  State<TreeDensityBurnin> createState() => _TreeDensityBurninState();
}

class _TreeDensityBurninState extends State<TreeDensityBurnin> {
  // Shown while dragging; trees load again only on release.
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double value = _dragging ?? widget.controller.burninPercent;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Burn-in ${value.round()}%', style: theme.textTheme.labelMedium),
        SizedBox(
          width: SeguiTreeLayout.densitySlider,
          child: Slider(
            key: const ValueKey('tree-density-burnin'),
            max: 50,
            divisions: 50,
            value: value,
            label: '${value.round()}%',
            onChanged: (v) => setState(() => _dragging = v),
            onChangeEnd: (v) {
              setState(() => _dragging = null);
              widget.controller.setBurnin(v.roundToDouble());
            },
          ),
        ),
      ],
    );
  }
}

/// The three most common topologies and the rest, with their share of the
/// trees. A click highlights one; its menu opens its first tree.
class TreeDensityLegend extends StatelessWidget {
  const TreeDensityLegend({
    super.key,
    required this.controller,
    required this.onOpenTree,
  });

  final TreeDensityController controller;
  final ValueChanged<int> onOpenTree;

  static const List<String> _names = ['1st', '2nd', '3rd', 'Other'];

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Color> colors = treeDensityColors(theme.colorScheme);
    final List<double> shares = controller.groupShares;
    final TreeDensitySource? data = controller.data;
    return Wrap(
      spacing: SeguiSpacing.xs,
      runSpacing: SeguiSpacing.xs,
      children: [
        for (int g = 0; g < shares.length; g++)
          InputChip(
            key: ValueKey('tree-density-topology-$g'),
            selected: controller.highlight == g,
            showCheckmark: false,
            tooltip: controller.highlight == g
                ? 'Show every topology'
                : 'Highlight this topology',
            avatar: Container(
              width: SeguiControlSize.iconSmall,
              height: SeguiControlSize.iconSmall,
              decoration: BoxDecoration(
                color: colors[g],
                borderRadius: BorderRadius.circular(SeguiRadius.xs),
              ),
            ),
            label: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: SeguiSpacing.xs,
              children: [
                Text('${_names[g]} ${(shares[g] * 100).round()}%'),
                _ShareBar(share: shares[g], color: colors[g]),
              ],
            ),
            onPressed: () => controller.toggleHighlight(g),
            // The rest are many topologies, with no one tree to open.
            deleteIcon: g < treeDensityGroups - 1
                ? const Icon(Icons.open_in_new_rounded)
                : null,
            deleteButtonTooltipMessage: 'Open this tree',
            onDeleted: g < treeDensityGroups - 1 && data != null
                ? () {
                    final int? index = data.firstTreeOf(g);
                    if (index != null) onOpenTree(index);
                  }
                : null,
          ),
      ],
    );
  }
}

// A small bar as long as [share] of its track.
class _ShareBar extends StatelessWidget {
  const _ShareBar({required this.share, required this.color});

  final double share;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      width: SeguiTreeLayout.densityShareBar,
      height: SeguiSpacing.xs,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(SeguiRadius.xs),
      ),
      child: FractionallySizedBox(
        widthFactor: share.clamp(0, 1),
        child: Container(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(SeguiRadius.xs),
          ),
        ),
      ),
    );
  }
}

/// The status line of a density tree.
class TreeDensityStatus extends StatelessWidget {
  const TreeDensityStatus({super.key, required this.controller});

  final TreeDensityController controller;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final TreeDensitySummary? summary = controller.data?.summary;
        return Text(
          summary == null
              ? 'Reading trees…'
              : treeDensityStatus(summary, treeCountFormat.format),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        );
      },
    );
  }
}

/// Switches between one tree and the density of every tree in the file.
class TreeDensitySwitch extends StatelessWidget {
  const TreeDensitySwitch({
    super.key,
    required this.isDensity,
    required this.onChanged,
  });

  final bool isDensity;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    if (isPhoneScreen(context)) {
      return IconButton(
        tooltip: isDensity ? 'Show one tree' : 'Density tree',
        isSelected: isDensity,
        icon: const Icon(SeguiIcons.treeDensityOutlined),
        onPressed: () => onChanged(!isDensity),
      );
    }
    return SegmentedButton<bool>(
      key: const ValueKey('tree-density-switch'),
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: const [
        ButtonSegment(value: false, label: Text('Tree')),
        ButtonSegment(
          value: true,
          label: Text('Density'),
          tooltip: 'Every tree over each other',
        ),
      ],
      selected: {isDensity},
      onSelectionChanged: (value) => onChanged(value.first),
    );
  }
}
