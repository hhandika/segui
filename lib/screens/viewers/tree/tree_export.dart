import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/src/rust/api/figure.dart';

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
  final bool isRectangular = style.shape == TreeViewShape.rectangular;
  final TreeFigureSettings sizeSettings = treeFigureSettingsOf(
    context,
    ref,
    controller: controller,
    fileName: fileName,
  );
  final FigureSize? size = tangle == null
      ? await controller.figureSize(sizeSettings)
      : await tangle.figureSize(sizeSettings, colors: colors);
  if (!context.mounted) return;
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
        : isRectangular
            ? null
            : 'Figures draw the tree rectangular.',
    size: size,
    onAddToFigure: (title, axisLabel) =>
        onAddToFigure(title, axisLabel, tangle: tangle, colors: colors),
  );
  if (request == null || !context.mounted) return;
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final TreeFigureSettings settings = treeFigureSettingsOf(
    context,
    ref,
    controller: controller,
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

/// Figure settings that draw the tree of [controller] as the viewer does.
TreeFigureSettings treeFigureSettingsOf(
  BuildContext context,
  WidgetRef ref, {
  required TreeViewController controller,
  required String? fileName,
  String? title,
  String? axisLabel,
}) {
  final TreeViewStyle style = ref.read(treeViewStyleProvider);
  final ColorScheme scheme = Theme.of(context).colorScheme;
  // Bars that follow branch colors use the primary color in figures.
  final Color barColor = switch (style.barColor) {
    TreeBarColor.primary || TreeBarColor.branch => scheme.primary,
    TreeBarColor.secondary => scheme.secondary,
    TreeBarColor.tertiary => scheme.tertiary,
    TreeBarColor.error => scheme.error,
  };
  return treeFigureSettings(
    style,
    colormap: ref.read(heatmapColormapProvider),
    barColor: barColor.toARGB32(),
    title: title,
    axisLabel: axisLabel,
    legend: treeViewFigureLegend(controller, style, fileName: fileName),
  );
}
