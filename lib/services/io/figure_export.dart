import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:path/path.dart' as p;
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/chart_figure.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as composer;
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/themes.dart' show SeguiColors;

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
  draft(72),
  screen(144),
  print(300),
  high(600);

  const FigureResolution(this.dpi);

  /// The resolution closest to [dpi].
  factory FigureResolution.nearest(int dpi) => values.reduce(
        (a, b) => (a.dpi - dpi).abs() <= (b.dpi - dpi).abs() ? a : b,
      );

  /// PNG pixels per inch.
  final int dpi;

  /// PNG pixels per logical pixel, of which an inch has 96.
  double get scale => dpi / 96;

  String get label => '$dpi dpi';
}

/// Most pixels a PNG figure may hold, about 400 MB in memory. Matches SEGUL.
const int maxPngPixels = 100000000;

/// Longest side of a PNG figure in pixels. Matches SEGUL.
const int maxPngSide = 32767;

const double _pointsPerMm = 72 / 25.4;
// Logical pixels per point, as SEGUL renders PNGs.
const double _pxToPt = 0.75;

/// Pixel size of a PNG figure.
typedef PngSize = ({int width, int height});

/// Size in points of a figure [width] wide, from its size fitted to the
/// content, [fitWidthPt] by [heightPt]. Only the width changes.
({double width, double height}) figureSizeAt(
  FigureWidth width, {
  required double fitWidthPt,
  required double heightPt,
}) {
  final num? mm = width.millimeters;
  return (
    width: mm == null ? fitWidthPt : mm * _pointsPerMm,
    height: heightPt,
  );
}

/// Pixel size of a PNG of a [widthPt] by [heightPt] figure at [resolution].
PngSize pngSize(double widthPt, double heightPt, FigureResolution resolution) {
  final double pixelPerPt = resolution.scale / _pxToPt;
  int side(double pt) => math.max(1, (pt * pixelPerPt).round());
  return (width: side(widthPt), height: side(heightPt));
}

/// Whether a PNG of [size] is too large to draw without running out of
/// memory.
bool isPngTooLarge(PngSize size) {
  return size.width * size.height > maxPngPixels ||
      math.max(size.width, size.height) > maxPngSide;
}

/// Resolutions that keep a PNG of a [widthPt] by [heightPt] figure within
/// the size limits, lowest first.
List<FigureResolution> pngResolutionsFor(double widthPt, double heightPt) {
  return [
    for (final FigureResolution resolution in FigureResolution.values)
      if (!isPngTooLarge(pngSize(widthPt, heightPt, resolution))) resolution,
  ];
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

/// Text size of the small tree legend in figures, in logical pixels.
const double treeFigureLegendFontSize = 10;

/// The legend of a tree figure, with the rows the viewer's legend shows
/// with [style], or null when the legend is off or has no rows. Rows come
/// from [support] symbols, branch [colors] by layer name, the [barLayer]
/// name, and the [collapseCutoff]; [fileName] is the file name title.
TreeFigureLegend? treeFigureLegend(
  TreeViewStyle style, {
  TreeSupportInfo? support,
  ({String layer, double min, double max})? colors,
  String? barLayer,
  double? collapseCutoff,
  String? fileName,
}) {
  if (!style.showLegend) return null;
  final Set<TreeLegendItem> items = style.legendItems;
  final List<TreeFigureLegendEntry> entries = [
    if (support != null &&
        support.hasSupport &&
        items.contains(TreeLegendItem.symbols))
      TreeFigureLegendEntry.symbols(
        strong: support.strongText,
        weak: support.weakText,
        // Labels with several values name the one used, such as UFboot.
        label: support.parts.length > 1 ? support.partName : support.label,
      ),
    if (collapseCutoff != null && items.contains(TreeLegendItem.collapse))
      TreeFigureLegendEntry.note(
        label: 'Collapsed',
        value: '< ${treeLegendValue(collapseCutoff)}',
      ),
    if (colors != null && items.contains(TreeLegendItem.colors))
      TreeFigureLegendEntry.colors(
        label: colors.layer,
        min: treeLegendValue(colors.min),
        max: treeLegendValue(colors.max),
      ),
    if (barLayer != null && items.contains(TreeLegendItem.bars))
      TreeFigureLegendEntry.bars(label: barLayer),
  ];
  if (entries.isEmpty) return null;
  return TreeFigureLegend(
    title: _textOrNull(switch (style.legendTitle) {
      TreeLegendTitle.none => null,
      TreeLegendTitle.fileName => fileName,
      TreeLegendTitle.custom => style.legendTitleText,
    }),
    entries: entries,
    corner: switch (style.legendCorner) {
      TreeLegendCorner.bottomLeft => TreeFigureLegendCorner.bottomLeft,
      TreeLegendCorner.bottomRight => TreeFigureLegendCorner.bottomRight,
      TreeLegendCorner.topLeft => TreeFigureLegendCorner.topLeft,
      TreeLegendCorner.topRight => TreeFigureLegendCorner.topRight,
    },
    background: switch (style.legendBackground) {
      TreeLegendBackground.card => TreeFigureLegendBackground.card,
      TreeLegendBackground.outline => TreeFigureLegendBackground.outline,
      TreeLegendBackground.none => TreeFigureLegendBackground.none,
    },
    isRow: style.legendLayout == TreeLegendLayout.row,
    namesLast: style.legendNames == TreeLegendNames.last,
    namesHidden: style.legendNames == TreeLegendNames.none,
    fontSize: treeFigureLegendFontSize * treeLegendScale(style),
    bold: style.legendBold,
    italic: style.legendItalic,
  );
}

/// The figure legend of the tree [controller] shows with [style], as the
/// viewer's legend shows it.
TreeFigureLegend? treeViewFigureLegend(
  TreeViewController controller,
  TreeViewStyle style, {
  String? fileName,
}) {
  final TreeColorBy? color = controller.colorBy;
  final int? bar = controller.cladogram ? null : controller.barLayer;
  return treeFigureLegend(
    style,
    support: controller.supportPreset == null ? null : controller.supportInfo(),
    colors: color == null
        ? null
        : (
            layer: controller.layers[color.layer],
            min: color.min,
            max: color.max,
          ),
    barLayer: bar == null ? null : controller.layers[bar],
    collapseCutoff: controller.collapseCutoff,
    fileName: fileName,
  );
}

/// Tree figure settings that draw the tree as the viewer shows it with
/// [style]. Branch colors use [colormap]; node bars use [barColor] as
/// `0xAARRGGBB`. [legend] is drawn only when [style] shows the legend.
TreeFigureSettings treeFigureSettings(
  TreeViewStyle style, {
  required String colormap,
  int? barColor,
  String? title,
  String? axisLabel,
  TreeFigureLegend? legend,
  TreeFigureTimescale? timescale,
}) {
  final bool isCircular = style.shape == TreeViewShape.circular;
  // A ruler has no straight line to follow around a circle.
  final bool hasRuler =
      !isCircular && (style.showTopRuler || style.showBottomRuler);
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
    scaleBarAlign: switch (style.scaleBarAlign) {
      TreeScaleBarAlign.left => TreeFigureScaleBarAlign.left,
      TreeScaleBarAlign.center => TreeFigureScaleBarAlign.center,
      TreeScaleBarAlign.right => TreeFigureScaleBarAlign.right,
    },
    axisUnit: style.axisUnit,
    axisLabel: _textOrNull(axisLabel),
    axisDecimals: style.axisDecimals,
    colormap: colormap,
    barColor: barColor,
    barOpacity: style.barOpacity,
    barThickness: style.barThickness,
    legend: style.showLegend ? legend : null,
    timescale: timescale,
    openAngle: isCircular ? style.openAngle : null,
  );
}

String? _textOrNull(String? text) {
  final String? trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// A report chart as a figure source in JSON, or the error message.
/// [report] is the report kind, such as `read-summary`. [palette] is the
/// chart palette in use, with its [colors]; it is recorded when [chart]
/// uses one of them.
Future<({String? source, String? error})> chartFigureSourceFor({
  String? reportPath,
  required String report,
  required FigureChart chart,
  required String palette,
  required SeguiColors colors,
}) async {
  try {
    final String json = await composer.chartFigureSource(
      reportPath: reportPath,
      report: report,
      chart: chartFigureName(null, chart.title),
      palette: chartUsesColors(chart, [...colors.series, ...colors.seriesLines])
          ? palette
          : null,
      data: chart,
    );
    return (source: json, error: null);
  } on AnyhowException catch (e) {
    return (source: null, error: e.message);
  }
}

/// Exports the composed figure [recipe] to [path] with a report beside
/// it. Returns the files written, or the error message. [exportId] lets
/// [FigureExportJob.cancel] stop it.
Future<({List<String> paths, String? error})> exportComposedFigure(
  String recipe,
  String path,
  composer.FigureExportOptions options, {
  int? exportId,
}) async {
  try {
    final List<String> paths = await composer.exportFigure(
      recipe: recipe,
      path: path,
      options: options,
      exportId: exportId,
    );
    return (paths: paths, error: null);
  } on AnyhowException catch (e) {
    return (paths: const <String>[], error: e.message);
  }
}

/// Message of a figure export stopped with [FigureExportJob.cancel].
const String figureExportCancelled = 'Export cancelled';

/// A figure export that can be stopped. Cancelling stops waiting at once;
/// Rust ends the export at its next step without writing files.
class FigureExportJob {
  FigureExportJob({this.stop = _stopInRust}) : id = _nextId++;

  static int _nextId = 1;

  /// Id passed to the export, which [cancel] names.
  final int id;

  /// Asks the export with an id to stop.
  final void Function(int exportId) stop;
  final Completer<void> _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;

  void cancel() {
    if (isCancelled) return;
    _cancelled.complete();
    stop(id);
  }

  /// Runs [export] with [id]. Returns its result, or null when cancelled.
  Future<T?> run<T>(Future<T> Function(int exportId) export) async {
    final Future<T> work = export(id);
    final T? result = await Future.any<T?>([
      work,
      _cancelled.future.then((_) => null),
    ]);
    if (isCancelled) {
      // The export may still end, with its result or an error, unheard.
      work.ignore();
      return null;
    }
    return result;
  }
}

void _stopInRust(int exportId) => cancelFigureExport(exportId: exportId);
