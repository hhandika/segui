import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:path/path.dart' as p;
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as composer;

/// Names of the formats figures are exported in.
const Map<FigureFormat, String> figureFormatNames = {
  FigureFormat.pdf: 'PDF',
  FigureFormat.svg: 'SVG',
  FigureFormat.png: 'PNG',
  FigureFormat.typst: 'Typst',
};

/// File extension of each figure format, without the dot.
const Map<FigureFormat, String> figureFormatExtensions = {
  FigureFormat.pdf: 'pdf',
  FigureFormat.svg: 'svg',
  FigureFormat.png: 'png',
  FigureFormat.typst: 'typ',
};

/// Figure widths offered for export.
enum FigureWidth {
  /// As wide as the figure needs.
  fit(null, 'Fit'),

  /// One journal column.
  single(85, 'Single column · 85 mm'),

  /// One and a half journal columns.
  oneAndHalf(120, '1.5 column · 120 mm'),

  /// The full page width.
  full(180, 'Full width · 180 mm');

  const FigureWidth(this.millimeters, this.label);

  final num? millimeters;
  final String label;
}

/// PNG resolutions offered for export.
enum FigureResolution {
  screen(2, '144 dpi'),
  print(4, '288 dpi'),
  high(600 / 72, '600 dpi');

  const FigureResolution(this.scale, this.label);

  /// PNG pixels per point.
  final double scale;
  final String label;
}

/// [path] with the extension of [format], adding it when missing.
String figureSavePath(String path, FigureFormat format) {
  final String ext = figureFormatExtensions[format]!;
  return p.extension(path).toLowerCase() == '.$ext' ? path : '$path.$ext';
}

/// [path], or the first of `name-1.ext`, `name-2.ext`, ... beside it for
/// which [exists] is false, so a figure never replaces another file.
String unusedFigurePath(String path, {required bool Function(String) exists}) {
  if (!exists(path)) return path;
  final String stem = p.withoutExtension(path);
  final String ext = p.extension(path);
  int index = 1;
  while (exists('$stem-$index$ext')) {
    index++;
  }
  return '$stem-$index$ext';
}

/// The name of [source] without its folder and extension, such as `tree`
/// for `data/tree.nwk.gz`.
String figureStem(String source) {
  String stem = p.basename(source);
  if (p.extension(stem).toLowerCase() == '.gz') stem = p.withoutExtension(stem);
  return p.withoutExtension(stem);
}

/// A figure file name for [source] in [format], such as `tree.pdf`. Drops a
/// `.gz` ending first.
String figureFileName(String source, FigureFormat format) {
  return '${figureStem(source)}.${figureFormatExtensions[format]!}';
}

/// A file name, without an extension, for the chart titled [title] in the
/// report at [source], such as `summary-site-types`.
String chartFigureName(String? source, String title) {
  final String slug = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final String chart = slug.isEmpty ? 'chart' : slug;
  return source == null ? chart : '${figureStem(source)}-$chart';
}

/// Writes [chart] as a figure to [path]. Returns the error message, or null
/// when it worked.
Future<String?> exportChartFigure(
  String path,
  FigureChart chart,
  FigureOptions options,
) async {
  try {
    await exportChart(path: path, chart: chart, options: options);
    return null;
  } on AnyhowException catch (e) {
    return e.message;
  }
}

/// Asks where to save a figure in [format], starting from [suggestedName]
/// in [directory]. Returns the path with the format's extension, or null.
///
/// Phones have no save dialog, so the figure goes into [directory], or the
/// SEGUI folder without one, under a name no other file there uses.
Future<String?> pickFigureSaveLocation({
  required String suggestedName,
  required FigureFormat format,
  String? directory,
}) async {
  if (Platform.isAndroid || Platform.isIOS) {
    final String folder = directory ?? (await getSeguiDirectory()).path;
    return unusedFigurePath(
      figureSavePath(p.join(folder, suggestedName), format),
      exists: (path) => File(path).existsSync(),
    );
  }
  final FileSaveLocation? location = await getSaveLocation(
    suggestedName: suggestedName,
    initialDirectory: directory,
    acceptedTypeGroups: [
      XTypeGroup(
        label: figureFormatNames[format],
        extensions: [figureFormatExtensions[format]!],
      ),
    ],
  );
  if (location == null) return null;
  return figureSavePath(location.path, format);
}

/// Font size of tip names when the viewer uses the theme size.
const double treeFigureTipFontSize = 12;

/// Tree figure settings that draw the tree as the viewer shows it with
/// [style]. Branch colors use [colormap]; node bars use [barColor] as
/// `0xAARRGGBB`.
TreeFigureSettings treeFigureSettings(
  TreeViewStyle style, {
  required String colormap,
  int? barColor,
  String? title,
  String? axisLabel,
}) {
  final bool hasRuler = style.showTopRuler || style.showBottomRuler;
  return TreeFigureSettings(
    title: _textOrNull(title),
    rowHeight: style.rowHeight,
    branchWidth: style.branchWidth,
    tipFontSize: style.tipFontSize ?? treeFigureTipFontSize,
    showTipNames: style.showTipNames,
    boldTips: style.boldTips,
    alignTips: style.alignTips,
    showNodeLabels: style.showBranchLabels,
    axis: hasRuler
        ? TreeFigureAxis.ruler
        : style.showScaleBar
            ? TreeFigureAxis.scaleBar
            : TreeFigureAxis.none,
    grid: style.showGrid,
    scaleBarLength: style.scaleBarLength,
    axisUnit: style.axisUnit,
    axisLabel: _textOrNull(axisLabel),
    axisDecimals: style.axisDecimals,
    colormap: colormap,
    barColor: barColor,
    barOpacity: style.barOpacity,
    barThickness: style.barThickness,
  );
}

String? _textOrNull(String? text) {
  final String? trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// A report chart as a figure source in JSON, or the error message.
/// [report] is the report kind, such as `read-summary`.
Future<({String? source, String? error})> chartFigureSourceFor({
  String? reportPath,
  required String report,
  required FigureChart chart,
}) async {
  try {
    final String json = await composer.chartFigureSource(
      reportPath: reportPath,
      report: report,
      chart: chartFigureName(null, chart.title),
      data: chart,
    );
    return (source: json, error: null);
  } on AnyhowException catch (e) {
    return (source: null, error: e.message);
  }
}

/// Exports the composed figure [recipe] to [path] with its recipe beside
/// it. Returns the files written, or the error message.
Future<({List<String> paths, String? error})> exportComposedFigure(
  String recipe,
  String path,
  composer.FigureExportOptions options,
) async {
  try {
    final List<String> paths = await composer.exportFigure(
      recipe: recipe,
      path: path,
      options: options,
    );
    return (paths: paths, error: null);
  } on AnyhowException catch (e) {
    return (paths: const <String>[], error: e.message);
  }
}
