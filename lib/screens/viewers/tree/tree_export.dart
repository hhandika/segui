import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/providers/phylopic.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/src/rust/api/timescale.dart';

/// Asks how to export the tree of [controller], then writes the figure or
/// adds it with [onAddToFigure]. With [tangle], the figure draws both
/// compared trees with their lines.
Future<void> askAndExportTreeFigure(
  BuildContext context,
  WidgetRef ref, {
  required String path,
  required String? fileName,
  required TreeViewController controller,
  required TreeCompareController? tangle,
  required Future<void> Function(
    String title,
    String? axisLabel, {
    TreeCompareController? tangle,
    List<int> colors,
  }) onAddToFigure,
}) async {
  final ThemeData theme = Theme.of(context);
  final List<int> colors =
      tangle == null ? const [] : treeLinkColors(context, tangle);
  final TreeViewStyle style = ref.read(treeViewStyleProvider);
  final TreeFigureSettings sizeSettings = await treeFigureSettingsOf(
    context,
    ref,
    controller: controller,
    tangle: tangle,
    fileName: fileName,
  );
  final FigureSize? size = tangle == null
      ? await controller.figureSize(sizeSettings)
      : await tangle.figureSize(sizeSettings, colors: colors);
  if (!context.mounted) return;
  final List<FigureSilhouette> silhouettes = [
    ...controller.source.silhouettes,
    if (tangle != null) ...tangle.secondary.source.silhouettes,
  ];
  final FigureRequest? request = await showFigureSheet(
    context,
    name: figureStem(path),
    directory: p.dirname(path),
    isDark: theme.brightness == Brightness.dark,
    background: switch (ref.read(treeViewStyleProvider).background) {
      final int color => Color(color),
      null => null,
    },
    showAxisLabel: true,
    note: tangle != null
        ? 'Figures draw both trees with their lines.'
        : switch (style.shape) {
            TreeViewShape.rectangular => null,
            TreeViewShape.circular => controller.hasOtherMarks
                ? 'Highlights, boxes, and labels are left out.'
                : null,
            _ => 'Figures draw the tree rectangular.',
          },
    size: size,
    credits: silhouettes.isEmpty
        ? null
        : ref.read(silhouetteToolsProvider).credits(silhouettes),
    onAddToFigure: (title, axisLabel) =>
        onAddToFigure(title, axisLabel, tangle: tangle, colors: colors),
  );
  if (request == null || !context.mounted) return;
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final TreeFigureSettings settings = await treeFigureSettingsOf(
    context,
    ref,
    controller: controller,
    tangle: tangle,
    fileName: fileName,
    title: request.title,
    axisLabel: request.axisLabel,
  );
  await runFigureExport(messenger, request.path, (exportId) async {
    final String? error = tangle == null
        ? await controller.exportFigure(
            request.path,
            settings: settings,
            options: request.options,
            exportId: exportId,
          )
        : await tangle.exportFigure(
            request.path,
            settings: settings,
            options: request.options,
            colors: colors,
            exportId: exportId,
          );
    return (path: request.path, error: error);
  });
}

/// Line colors as the side-by-side view draws them. Lines in the theme
/// color get [figureLineColor], so the figure picks one for its theme.
List<int> treeLinkColors(BuildContext context, TreeCompareController compare) {
  final TreeCanvasStyle style = TreeCanvasStyle.of(Theme.of(context));
  return compare.linkColors(
    plain: figureLineColor,
    moved: style.conflict.toARGB32(),
  );
}

/// Figure settings that draw the tree of [controller] as the viewer does,
/// or both trees of [tangle].
Future<TreeFigureSettings> treeFigureSettingsOf(
  BuildContext context,
  WidgetRef ref, {
  required TreeViewController controller,
  required String? fileName,
  TreeCompareController? tangle,
  String? title,
  String? axisLabel,
}) async {
  final TreeViewStyle viewed = ref.read(treeViewStyleProvider);
  // Figures other than circles are rectangular, so they start with its axis.
  // Compared trees always are.
  final bool isCircular =
      tangle == null && viewed.shape == TreeViewShape.circular;
  final TreeViewStyle style = viewed.copyWith(
    shape: isCircular ? TreeViewShape.circular : TreeViewShape.rectangular,
    isDated: controller.isDated,
  );
  final ColorScheme scheme = Theme.of(context).colorScheme;
  // Bars that follow branch colors use the primary color in figures.
  final Color barColor = switch (style.barColor) {
    TreeBarColor.primary || TreeBarColor.branch => scheme.primary,
    TreeBarColor.secondary => scheme.secondary,
    TreeBarColor.tertiary => scheme.tertiary,
    TreeBarColor.error => scheme.error,
  };
  final String colormap = ref.read(heatmapColormapProvider);
  final TreeFigureLegend? legend =
      treeViewFigureLegend(controller, style, fileName: fileName);
  final TreeFigureTimescale? timescale = await _figureTimescale(
    ref,
    [controller, if (tangle != null) tangle.secondary],
  );
  return treeFigureSettings(
    style,
    colormap: colormap,
    barColor: barColor.toARGB32(),
    title: title,
    axisLabel: axisLabel,
    legend: legend,
    timescale: timescale,
  );
}

// Timescale bands as old as the oldest of [trees], or null when none is
// dated or bands are off. Waits for the chart, so figures never miss it.
Future<TreeFigureTimescale?> _figureTimescale(
  WidgetRef ref,
  List<TreeViewController> trees,
) async {
  final TimescaleSettings settings = ref.read(timescaleSettingsProvider);
  final List<double> ages = [
    for (final TreeViewController tree in trees)
      // Node bars may be older than the root.
      if (tree.isDated) tree.ageAt(tree.xRange.$1),
  ];
  if (!settings.show || ages.isEmpty) return null;
  final AsyncValue<TimescaleChart> state = ref.read(timescaleChartProvider);
  if (state.hasError) return null;
  final TimescaleChart chart;
  try {
    chart = state.value ?? await ref.read(timescaleChartProvider.future);
  } catch (e) {
    if (kDebugMode) print('Failed loading the timescale: $e');
    return null;
  }
  final double oldest = ages.reduce(math.max);
  return chart.figureTimescale(
    theme: settings.theme,
    ranks: settings.ranks,
    ages: settings.ages(oldest),
    oldest: oldest,
    isShaded: settings.shading,
  );
}
