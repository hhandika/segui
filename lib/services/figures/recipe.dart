/// Figure recipes: the SEGUL `segul-figure` JSON that records how a composed
/// figure is laid out and what each panel draws.
///
/// The layout and pages are edited here. Sources stay as the JSON Rust
/// wrote, since only Rust reads their settings.
library;

import 'dart:convert';
import 'dart:ui' show Color;

import 'package:path/path.dart' as p;
import 'package:segui/src/rust/api/silhouette.dart' show FigureSilhouette;
import 'package:segui/services/figures/items.dart';

/// File name ending of figure recipes, without the leading dot.
const String figureRecipeExtension = 'segul-figure.json';

/// Paper sizes of composed figures.
enum FigurePageSize {
  /// As large as the panels need. Pages without panels are A4.
  fit('Fit', 210, 297),
  a4('A4', 210, 297),
  usLetter('US Letter', 215.9, 279.4),
  custom('Custom', 0, 0);

  const FigurePageSize(this.label, this.widthMm, this.heightMm);

  final String label;

  /// Portrait width and height in millimeters; unused for [custom].
  final double widthMm;
  final double heightMm;
}

/// Smallest side of a custom page, in millimeters.
const double figureMinPageMm = 30;

/// Largest side of a custom page, in millimeters.
const double figureMaxPageMm = 1000;

/// How panels are labeled.
enum FigurePanelLabels {
  none('None', 'none'),
  lowerParen('(a)', 'lower-paren'),
  lower('a', 'lower'),
  upper('A', 'upper'),
  lowerRoman('i', 'lower-roman'),
  upperRoman('I', 'upper-roman');

  const FigurePanelLabels(this.label, this.key);

  final String label;

  /// Name in the recipe.
  final String key;

  static FigurePanelLabels fromKey(Object? key) =>
      values.firstWhere((v) => v.key == key, orElse: () => lowerParen);
}

/// Where panel titles go.
enum FigurePanelTitle {
  center('Above, centered', 'center'),
  left('Above, left', 'left'),
  afterLabel('After label', 'label');

  const FigurePanelTitle(this.label, this.key);

  final String label;

  /// Name in the recipe.
  final String key;

  static FigurePanelTitle fromKey(Object? key) =>
      values.firstWhere((v) => v.key == key, orElse: () => center);
}

/// Space around the panels of a page, in millimeters.
class FigureMargins {
  const FigureMargins({
    required this.top,
    required this.right,
    required this.bottom,
    required this.left,
  });

  /// The same margin on every side.
  const FigureMargins.all(double mm)
      : top = mm,
        right = mm,
        bottom = mm,
        left = mm;

  /// Reads one number for every side, or a number for each.
  factory FigureMargins.fromJson(Object? json) {
    const double fallback = 12;
    if (json is! Map) return FigureMargins.all(_number(json, fallback));
    return FigureMargins(
      top: _number(json['top'], fallback),
      right: _number(json['right'], fallback),
      bottom: _number(json['bottom'], fallback),
      left: _number(json['left'], fallback),
    );
  }

  final double top;
  final double right;
  final double bottom;
  final double left;

  bool get isUniform => right == top && bottom == top && left == top;

  FigureMargins copyWith({
    double? top,
    double? right,
    double? bottom,
    double? left,
  }) =>
      FigureMargins(
        top: top ?? this.top,
        right: right ?? this.right,
        bottom: bottom ?? this.bottom,
        left: left ?? this.left,
      );

  Object toJson() => isUniform
      ? top
      : {'top': top, 'right': right, 'bottom': bottom, 'left': left};

  @override
  bool operator ==(Object other) =>
      other is FigureMargins &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.left == left;

  @override
  int get hashCode => Object.hash(top, right, bottom, left);
}

/// Page settings of a composed figure. Lengths are millimeters, and text
/// sizes points.
class FigureLayout {
  const FigureLayout({
    this.pageSize = FigurePageSize.fit,
    this.customWidthMm = 180,
    this.customHeightMm = 240,
    this.landscape = false,
    this.margins = const FigureMargins.all(12),
    this.columnGutterMm = 4,
    this.rowGutterMm = 6,
    this.title,
    this.panelLabels = FigurePanelLabels.none,
    this.labelSuffix,
    this.panelTitle = FigurePanelTitle.center,
    this.labelSizePt = 10,
    this.captionSizePt = 8,
    this.isDark = false,
    this.background,
    this.extra = const {},
  });

  factory FigureLayout.fromJson(Map<String, dynamic> json) {
    final Object? page = json['page'];
    FigurePageSize size = FigurePageSize.a4;
    double width = 180;
    double height = 240;
    if (page == 'fit') {
      size = FigurePageSize.fit;
    } else if (page == 'us-letter') {
      size = FigurePageSize.usLetter;
    } else if (page is Map && page['custom'] is Map) {
      final Map custom = page['custom'] as Map;
      size = FigurePageSize.custom;
      width = _number(custom['width_mm'], width);
      height = _number(custom['height_mm'], height);
    }
    // A custom page is stored as drawn, so its width and height are what
    // the page shows. Recipes that turned a custom page sideways are
    // turned upright here, which draws the same page.
    bool landscape = json['landscape'] == true;
    if (size == FigurePageSize.custom && landscape) {
      (width, height) = (height, width);
      landscape = false;
    }
    return FigureLayout(
      pageSize: size,
      customWidthMm: width,
      customHeightMm: height,
      landscape: landscape,
      margins: FigureMargins.fromJson(json['margin_mm']),
      columnGutterMm: _number(json['column_gutter_mm'], 4),
      rowGutterMm: _number(json['row_gutter_mm'], 6),
      title: json['title'] as String?,
      panelLabels: FigurePanelLabels.fromKey(json['panel_labels']),
      labelSuffix: json['label_suffix'] as String?,
      panelTitle: FigurePanelTitle.fromKey(json['panel_title']),
      labelSizePt: _number(json['label_size_pt'], 10),
      captionSizePt: _number(json['caption_size_pt'], 8),
      isDark: json['theme'] == 'dark',
      background: figureColorFromJson(json['background']),
      extra: {
        for (final MapEntry<String, dynamic> e in json.entries)
          if (!_layoutKeys.contains(e.key)) e.key: e.value,
      },
    );
  }

  final FigurePageSize pageSize;
  final double customWidthMm;
  final double customHeightMm;
  final bool landscape;
  final FigureMargins margins;
  final double columnGutterMm;
  final double rowGutterMm;
  final String? title;
  final FigurePanelLabels panelLabels;

  /// Text after every automatic label, such as `.` for `a.`.
  final String? labelSuffix;
  final FigurePanelTitle panelTitle;
  final double labelSizePt;
  final double captionSizePt;
  final bool isDark;

  /// Page background as `0xAARRGGBB`; null uses the light or dark one.
  final int? background;

  /// The page color as drawn.
  Color get pageColor => switch (background) {
        final int color => Color(color),
        null => isDark ? const Color(0xFF121212) : const Color(0xFFFFFFFF),
      };

  /// Layout fields this version does not edit, such as a font family.
  final Map<String, dynamic> extra;

  static const Set<String> _layoutKeys = {
    'page',
    'landscape',
    'margin_mm',
    'column_gutter_mm',
    'row_gutter_mm',
    'title',
    'panel_labels',
    'label_suffix',
    'panel_title',
    'label_size_pt',
    'caption_size_pt',
    'theme',
    'background',
  };

  /// Page width and height in millimeters, as the page is drawn. A fit page
  /// gives its size without panels; see [FigureComposerState.pageSizeMm].
  (double, double) get pageSizeMm {
    if (pageSize == FigurePageSize.custom) {
      return (customWidthMm, customHeightMm);
    }
    final double w = pageSize.widthMm;
    final double h = pageSize.heightMm;
    if (pageSize == FigurePageSize.fit) return (w, h);
    return landscape ? (h, w) : (w, h);
  }

  /// Whether the page is wider than tall. Custom pages follow their width
  /// and height.
  bool get isLandscape {
    final (double w, double h) = pageSizeMm;
    return w > h;
  }

  /// This layout on paper of [size]. A custom page starts as the page
  /// drawn now, [drawnMm] large when it is a fit one; a preset keeps the
  /// orientation of the page drawn now.
  FigureLayout withPageSize(FigurePageSize size, {(double, double)? drawnMm}) {
    if (size == pageSize) return this;
    final (double w, double h) = drawnMm ?? pageSizeMm;
    return switch (size) {
      FigurePageSize.custom => withCustomSize(
          widthMm: (w * 10).roundToDouble() / 10,
          heightMm: (h * 10).roundToDouble() / 10,
        ),
      FigurePageSize.fit => copyWith(pageSize: size, landscape: false),
      _ => copyWith(pageSize: size, landscape: w > h),
    };
  }

  /// This layout turned to [isLandscape]. A custom page swaps its width
  /// and height, so they keep matching the page.
  FigureLayout withOrientation(bool isLandscape) {
    if (isLandscape == this.isLandscape) return this;
    if (pageSize == FigurePageSize.custom) {
      return copyWith(
        customWidthMm: customHeightMm,
        customHeightMm: customWidthMm,
      );
    }
    return copyWith(landscape: isLandscape);
  }

  /// This layout with a custom page of [widthMm] by [heightMm], each kept
  /// between [figureMinPageMm] and [figureMaxPageMm].
  FigureLayout withCustomSize({double? widthMm, double? heightMm}) {
    return copyWith(
      pageSize: FigurePageSize.custom,
      customWidthMm: (widthMm ?? customWidthMm)
          .clamp(figureMinPageMm, figureMaxPageMm)
          .toDouble(),
      customHeightMm: (heightMm ?? customHeightMm)
          .clamp(figureMinPageMm, figureMaxPageMm)
          .toDouble(),
      landscape: false,
    );
  }

  FigureLayout copyWith({
    FigurePageSize? pageSize,
    double? customWidthMm,
    double? customHeightMm,
    bool? landscape,
    FigureMargins? margins,
    double? columnGutterMm,
    double? rowGutterMm,
    String? Function()? title,
    FigurePanelLabels? panelLabels,
    String? Function()? labelSuffix,
    FigurePanelTitle? panelTitle,
    double? labelSizePt,
    double? captionSizePt,
    bool? isDark,
    int? Function()? background,
  }) {
    return FigureLayout(
      pageSize: pageSize ?? this.pageSize,
      customWidthMm: customWidthMm ?? this.customWidthMm,
      customHeightMm: customHeightMm ?? this.customHeightMm,
      landscape: landscape ?? this.landscape,
      margins: margins ?? this.margins,
      columnGutterMm: columnGutterMm ?? this.columnGutterMm,
      rowGutterMm: rowGutterMm ?? this.rowGutterMm,
      title: title == null ? this.title : title(),
      panelLabels: panelLabels ?? this.panelLabels,
      labelSuffix: labelSuffix == null ? this.labelSuffix : labelSuffix(),
      panelTitle: panelTitle ?? this.panelTitle,
      labelSizePt: labelSizePt ?? this.labelSizePt,
      captionSizePt: captionSizePt ?? this.captionSizePt,
      isDark: isDark ?? this.isDark,
      background: background == null ? this.background : background(),
      extra: extra,
    );
  }

  /// The settings of a page with this layout of its own. The title and
  /// [extra] stay with the figure.
  Map<String, dynamic> toPageJson() => {
        for (final MapEntry<String, dynamic> e in toJson().entries)
          if (_layoutKeys.contains(e.key) &&
              e.key != 'title' &&
              e.value != null)
            e.key: e.value,
        // Empty, so the page does not take the suffix of the figure.
        'label_suffix': labelSuffix ?? '',
      };

  /// The layout of a page read from [page], over the figure's [layout], or
  /// null when the page has no settings of its own.
  static FigureLayout? fromPageJson(
    Map<String, dynamic> page,
    Map<String, dynamic> layout,
  ) {
    final Map<String, dynamic> own = {
      for (final String key in _layoutKeys)
        if (key != 'title' && page[key] != null) key: page[key],
    };
    if (own.isEmpty) return null;
    return FigureLayout.fromJson({
      ...layout,
      // A theme of the page replaces the background of the figure.
      if (own.containsKey('theme')) 'background': null,
      ...own,
    });
  }

  /// Whether [other] draws pages the same way.
  bool sameAs(FigureLayout other) =>
      jsonEncode(toPageJson()) == jsonEncode(other.toPageJson());

  Map<String, dynamic> toJson() => {
        ...extra,
        'page': switch (pageSize) {
          FigurePageSize.fit => 'fit',
          FigurePageSize.a4 => 'a4',
          FigurePageSize.usLetter => 'us-letter',
          FigurePageSize.custom => {
              'custom': {
                'width_mm': customWidthMm,
                'height_mm': customHeightMm,
              },
            },
        },
        'landscape': landscape,
        'margin_mm': margins.toJson(),
        'column_gutter_mm': columnGutterMm,
        'row_gutter_mm': rowGutterMm,
        'title': _textOrNull(title),
        'panel_labels': panelLabels.key,
        // Spaces count in a suffix, so only an empty one is left out.
        'label_suffix':
            labelSuffix == null || labelSuffix!.isEmpty ? null : labelSuffix,
        'panel_title': panelTitle.key,
        'label_size_pt': labelSizePt,
        'caption_size_pt': captionSizePt,
        'theme': isDark ? 'dark' : 'light',
        'background': figureColorToJson(background),
      };
}

/// A panel: the source it draws, the cells it covers, its title, and its
/// caption.
class FigurePanel {
  const FigurePanel({
    required this.source,
    this.colSpan = 1,
    this.rowSpan = 1,
    this.title,
    this.caption,
    this.label,
    this.hideLabel = false,
    this.border,
  });

  factory FigurePanel.fromJson(Map<String, dynamic> json) => FigurePanel(
        source: json['source'] as String,
        colSpan: _count(json['col_span']),
        rowSpan: _count(json['row_span']),
        title: json['title'] as String?,
        caption: json['caption'] as String?,
        label: json['label'] as String?,
        hideLabel: json['hide_label'] == true,
        border: FigurePanelBorder.fromJson(json['border']),
      );

  final String source;
  final int colSpan;
  final int rowSpan;

  /// Title drawn above the panel.
  final String? title;
  final String? caption;

  /// Label in place of the automatic one, such as `A1`.
  final String? label;

  /// Leaves the panel without a label.
  final bool hideLabel;

  /// Frame around the panel, if any.
  final FigurePanelBorder? border;

  FigurePanel copyWith({
    String? source,
    int? colSpan,
    int? rowSpan,
    String? Function()? title,
    String? Function()? caption,
    String? Function()? label,
    bool? hideLabel,
    FigurePanelBorder? Function()? border,
  }) {
    return FigurePanel(
      source: source ?? this.source,
      colSpan: colSpan ?? this.colSpan,
      rowSpan: rowSpan ?? this.rowSpan,
      title: title == null ? this.title : title(),
      caption: caption == null ? this.caption : caption(),
      label: label == null ? this.label : label(),
      hideLabel: hideLabel ?? this.hideLabel,
      border: border == null ? this.border : border(),
    );
  }

  Map<String, dynamic> toJson() => {
        'source': source,
        'col_span': colSpan,
        'row_span': rowSpan,
        if (_textOrNull(title) case final String title) 'title': title,
        'caption': _textOrNull(caption),
        if (_textOrNull(label) case final String label) 'label': label,
        if (hideLabel) 'hide_label': true,
        if (border case final FigurePanelBorder border)
          'border': border.toJson(),
      };
}

/// A page: its grid, its own layout, panels in reading order, and items
/// over them.
class FigurePage {
  const FigurePage({
    this.columns = 1,
    this.rows = 1,
    this.layout,
    this.panels = const [],
    this.items = const [],
  });

  /// Reads a page of a figure with [layout], as JSON.
  factory FigurePage.fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic> layout = const {},
  }) =>
      FigurePage(
        columns: _count(json['columns']),
        rows: _count(json['rows']),
        layout: FigureLayout.fromPageJson(json, layout),
        panels: [
          for (final Object? panel in (json['panels'] as List? ?? const []))
            FigurePanel.fromJson(panel as Map<String, dynamic>),
        ],
        items: [
          for (final Object? item in (json['items'] as List? ?? const []))
            if (FigureItem.fromJson(item as Map<String, dynamic>)
                case final FigureItem item)
              item,
        ],
      );

  final int columns;
  final int rows;

  /// Settings of this page alone; null uses the figure's.
  final FigureLayout? layout;
  final List<FigurePanel> panels;

  /// Text, lines, shapes, and images, in drawing order.
  final List<FigureItem> items;

  bool get isEmpty => panels.isEmpty && items.isEmpty;

  FigurePage copyWith({
    int? columns,
    int? rows,
    FigureLayout? Function()? layout,
    List<FigurePanel>? panels,
    List<FigureItem>? items,
  }) {
    return FigurePage(
      columns: columns ?? this.columns,
      rows: rows ?? this.rows,
      layout: layout == null ? this.layout : layout(),
      panels: panels ?? this.panels,
      items: items ?? this.items,
    );
  }

  Map<String, dynamic> toJson() => {
        'columns': columns,
        'rows': rows,
        ...?layout?.toPageJson(),
        'panels': [for (final FigurePanel panel in panels) panel.toJson()],
        if (items.isNotEmpty)
          'items': [for (final FigureItem item in items) item.toJson()],
      };
}

/// Where a panel draws the legend of its tree or chart.
enum FigureLegendPosition {
  topRight('top-right', 'Top right'),
  topLeft('top-left', 'Top left'),
  bottomLeft('bottom-left', 'Bottom left'),
  bottomRight('bottom-right', 'Bottom right'),
  hidden('hidden', 'Hidden');

  const FigureLegendPosition(this.key, this.label);

  /// Name in the recipe JSON.
  final String key;
  final String label;

  static FigureLegendPosition? fromKey(Object? key) {
    for (final FigureLegendPosition position in values) {
      if (position.key == key) return position;
    }
    return null;
  }
}

/// What a panel changes in how its source draws: text in place of the
/// source's and where the legend sits. Null keeps the source's; empty text
/// draws none.
class FigurePanelOverrides {
  const FigurePanelOverrides({
    this.title,
    this.xLabel,
    this.yLabel,
    this.legend,
  });

  factory FigurePanelOverrides.fromJson(Object? json) => json is Map
      ? FigurePanelOverrides(
          title: json['title'] as String?,
          xLabel: json['x_label'] as String?,
          yLabel: json['y_label'] as String?,
          legend: FigureLegendPosition.fromKey(json['legend']),
        )
      : const FigurePanelOverrides();

  final String? title;

  /// Chart x axis or tree axis title.
  final String? xLabel;

  /// Chart y axis title.
  final String? yLabel;
  final FigureLegendPosition? legend;

  bool get isEmpty =>
      title == null && xLabel == null && yLabel == null && legend == null;

  FigurePanelOverrides copyWith({
    String? Function()? title,
    String? Function()? xLabel,
    String? Function()? yLabel,
    FigureLegendPosition? Function()? legend,
  }) {
    return FigurePanelOverrides(
      title: title == null ? this.title : title(),
      xLabel: xLabel == null ? this.xLabel : xLabel(),
      yLabel: yLabel == null ? this.yLabel : yLabel(),
      legend: legend == null ? this.legend : legend(),
    );
  }

  Map<String, dynamic> toJson() => {
        if (title != null) 'title': title,
        if (xLabel != null) 'x_label': xLabel,
        if (yLabel != null) 'y_label': yLabel,
        if (legend != null) 'legend': legend!.key,
      };
}

/// A tree or chart a panel draws, as Rust recorded it.
class FigureSource {
  const FigureSource(this.json);

  factory FigureSource.parse(String json) =>
      FigureSource(jsonDecode(json) as Map<String, dynamic>);

  final Map<String, dynamic> json;

  /// `tree`, `tanglegram`, `chart`, or `image`.
  String get kind => json['kind'] as String? ?? '';
  String get path => json['path'] as String? ?? '';
  String? get sha256 => json['sha256'] as String?;

  /// Display name: the chart title or tree file name.
  String get name {
    final String? name = json['name'] as String?;
    if (name != null && name.isNotEmpty) return name;
    return switch (kind) {
      'tree' => 'Tree',
      'tanglegram' => 'Trees',
      'image' => 'Image',
      _ => 'Chart',
    };
  }

  /// The files the source reads: one, both compared trees, or none.
  List<String> get filePaths => [
        if (path.isNotEmpty) path,
        if (comparison case final FigureTreeComparison trees) trees.rightPath,
      ];

  /// How the two trees of a `tanglegram` were compared; null for other
  /// sources.
  FigureTreeComparison? get comparison {
    final Object? settings = json['settings'];
    if (kind != 'tanglegram' || settings is! Map) return null;
    final Object? right = settings['right_path'];
    if (right is! String || right.isEmpty) return null;
    int index(String side) => switch (settings[side]) {
          {'tree_index': final num index} => index.toInt(),
          _ => 0,
        };
    return FigureTreeComparison(
      // Stored relative to the left tree's folder when inside it.
      rightPath: p.normalize(p.join(p.dirname(path), right)),
      rightSha256: settings['right_sha256'] as String?,
      leftIndex: index('left'),
      rightIndex: index('right'),
      tipLinks: settings['association_path'] as String?,
      untangle: settings['untangle'] != false,
      lines: [
        if (settings['links'] case final List<dynamic> links)
          for (final Object? link in links)
            if (link
                case {'left': final String left, 'right': final String right})
              (
                left: left,
                right: right,
                color: _colorOf(link['color']),
                width: (link['width'] as num?)?.toDouble(),
              ),
      ],
    );
  }

  static int? _colorOf(Object? color) => switch (color) {
        {'r': final int r, 'g': final int g, 'b': final int b} =>
          0xFF000000 | r << 16 | g << 8 | b,
        _ => null,
      };

  /// How the tree is shown: its root, folds, marks, and more. Of two trees,
  /// the left one. Null for other sources.
  Map<String, dynamic>? get treeSettings => switch (kind) {
        'tree' => _settingsOf(json['settings']),
        'tanglegram' => _settingsOf(_settingsOf(json['settings'])?['left']),
        _ => null,
      };

  /// How the right tree of a `tanglegram` is shown.
  Map<String, dynamic>? get rightTreeSettings => kind == 'tanglegram'
      ? _settingsOf(_settingsOf(json['settings'])?['right'])
      : null;

  /// Whether silhouettes mark its trees.
  bool get hasSilhouettes => [treeSettings, rightTreeSettings].any(
        (settings) => switch (settings?['marks']) {
          final List<dynamic> marks => marks.any(
              (mark) => mark is Map && mark['kind'] == 'silhouette',
            ),
          _ => false,
        },
      );

  /// Zero-based position of the tree in its file.
  int get treeIndex => switch (treeSettings?['tree_index']) {
        final num index => index.toInt(),
        _ => 0,
      };

  /// Tips of the clade drawn alone, or null for a whole tree.
  List<String>? get clade => switch (treeSettings?['clade']) {
        final List<dynamic> tips => tips.cast<String>(),
        _ => null,
      };

  /// Title drawn with the tree.
  String? get treeTitle =>
      _settingsOf(treeSettings?['figure'])?['title'] as String?;

  /// Axis title drawn with the tree.
  String? get treeAxisLabel =>
      _settingsOf(treeSettings?['figure'])?['axis_label'] as String?;

  /// The chart as the report shows it; null for other sources.
  Map<String, dynamic>? get _chartData => kind == 'chart'
      ? _settingsOf(_settingsOf(json['settings'])?['data'])
      : null;

  /// Title the source draws, before the panel's overrides.
  String get drawnTitle => switch (kind) {
        'chart' => _chartData?['title'] as String? ?? '',
        _ => treeTitle ?? '',
      };

  /// X axis title of a chart or axis title of a tree, before the panel's
  /// overrides.
  String get drawnXLabel => switch (kind) {
        'chart' => _chartData?['x_label'] as String? ?? '',
        _ => treeAxisLabel ?? '',
      };

  /// Y axis title of a chart, before the panel's overrides.
  String get drawnYLabel => _chartData?['y_label'] as String? ?? '';

  /// Whether the source draws a legend: a chart of several series or a
  /// tree with a key.
  bool get hasLegend => switch (kind) {
        'chart' => ((_chartData?['series'] as List?)?.length ?? 0) > 1,
        _ => _settingsOf(treeSettings?['figure'])?['legend'] != null,
      };

  /// Changes the panel makes to how this source draws.
  FigurePanelOverrides get overrides => FigurePanelOverrides.fromJson(
      _settingsOf(json['settings'])?['overrides']);

  /// This source drawn with [overrides].
  FigureSource withOverrides(FigurePanelOverrides overrides) {
    if (overrides.isEmpty && this.overrides.isEmpty) return this;
    final Map<String, dynamic> settings = {
      ...?_settingsOf(json['settings']),
    }..remove('overrides');
    if (!overrides.isEmpty) settings['overrides'] = overrides.toJson();
    return FigureSource({...json, 'settings': settings});
  }

  static Map<String, dynamic>? _settingsOf(Object? value) =>
      value is Map<String, dynamic> ? value : null;

  /// This source reading its file as it is now, with checksum [sha256]. A
  /// single tree takes the clade order of the file.
  FigureSource withFileChecksum(String sha256) {
    final Map<String, dynamic>? settings = _settingsOf(json['settings']);
    final Map<String, dynamic>? view = _settingsOf(settings?['view']);
    return FigureSource({
      ...json,
      'sha256': sha256,
      if (kind == 'tree' && view != null)
        'settings': {
          ...settings!,
          'view': {...view, 'tip_order': const <String>[]},
        },
    });
  }

  /// Whether the source draws the tree file at [file].
  bool drawsFile(String file) =>
      p.equals(path, file) ||
      switch (comparison) {
        final FigureTreeComparison c => p.equals(c.rightPath, file),
        null => false,
      };

  /// This source with its right tree read from [file].
  FigureSource withRightTree(String file, {String? sha256}) => FigureSource({
        ...json,
        'settings': {
          ...json['settings'] as Map<String, dynamic>,
          'right_path': file,
          'right_sha256': sha256,
        },
      });

  /// Whether the source draws one tree or two facing trees.
  bool get isTree => kind == 'tree' || kind == 'tanglegram';

  /// Whether a file this source reads changed since [other] was made.
  bool hasNewerFileThan(FigureSource? other) {
    if (other == null) return false;
    bool differs(String? a, String? b) =>
        a != null && b != null && a.toLowerCase() != b.toLowerCase();
    // Trees may have changed sides.
    if (!p.equals(path, other.path)) return false;
    return differs(sha256, other.sha256) ||
        differs(comparison?.rightSha256, other.comparison?.rightSha256);
  }

  /// Whether [other] draws the same thing.
  bool sameAs(FigureSource other) => jsonEncode(json) == jsonEncode(other.json);
}

/// The second tree of a tanglegram and how the trees were compared.
class FigureTreeComparison {
  const FigureTreeComparison({
    required this.rightPath,
    this.rightSha256,
    this.leftIndex = 0,
    this.rightIndex = 0,
    this.tipLinks,
    this.untangle = true,
    this.lines = const [],
  });

  final String rightPath;
  final String? rightSha256;

  /// Zero-based tree in each file.
  final int leftIndex;
  final int rightIndex;

  /// Table that linked the tips, or null for tips with the same name.
  final String? tipLinks;
  final bool untangle;

  /// How each line between tips was drawn.
  final List<FigureTipLine> lines;
}

/// A line between tips of a tanglegram, named as in their files, with its
/// color as `0xAARRGGBB` and its width times that of other lines. Null uses
/// the figure's own.
typedef FigureTipLine = ({
  String left,
  String right,
  int? color,
  double? width
});

/// A figure recipe being edited.
class FigureRecipe {
  const FigureRecipe({
    this.layout = const FigureLayout(),
    this.pages = const [FigurePage()],
    this.sources = const {},
    this.extra = const {},
  });

  factory FigureRecipe.parse(String json) =>
      FigureRecipe.fromJson(jsonDecode(json) as Map<String, dynamic>);

  factory FigureRecipe.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> sources =
        (json['sources'] as Map<String, dynamic>?) ?? const {};
    final Map<String, dynamic> layout =
        (json['layout'] as Map<String, dynamic>?) ?? const {};
    return FigureRecipe(
      layout: FigureLayout.fromJson(layout),
      pages: [
        for (final Object? page in (json['pages'] as List? ?? const []))
          FigurePage.fromJson(page as Map<String, dynamic>, layout: layout),
      ],
      sources: {
        for (final MapEntry<String, dynamic> e in sources.entries)
          e.key: FigureSource(e.value as Map<String, dynamic>),
      },
      extra: {
        for (final MapEntry<String, dynamic> e in json.entries)
          if (!const {'layout', 'pages', 'sources'}.contains(e.key))
            e.key: e.value,
      },
    );
  }

  final FigureLayout layout;
  final List<FigurePage> pages;
  final Map<String, FigureSource> sources;

  /// Fields this version keeps as they are: schema, version, generator,
  /// and export settings.
  final Map<String, dynamic> extra;

  /// The settings [page] is drawn with, with the title of the figure.
  FigureLayout layoutOf(FigurePage page) =>
      page.layout?.copyWith(title: () => layout.title) ?? layout;

  /// Whether every page has the same settings and grid.
  bool get isUniform => pages.every(
        (page) =>
            page.layout == null &&
            page.columns == pages.first.columns &&
            page.rows == pages.first.rows,
      );

  /// Whether any page is sized to its panels.
  bool get hasFitPages =>
      pages.any((page) => layoutOf(page).pageSize == FigurePageSize.fit);

  /// This recipe with fit pages as custom pages of [sizesMm], page by page.
  /// Pages without a size there keep theirs.
  FigureRecipe withFitSizes(List<(double, double)> sizesMm) {
    if (!hasFitPages) return this;
    return copyWith(pages: [
      for (final (int i, FigurePage page) in pages.indexed)
        if (i < sizesMm.length && layoutOf(page).pageSize == FigurePageSize.fit)
          page.copyWith(
            layout: () => layoutOf(page).copyWith(
              pageSize: FigurePageSize.custom,
              customWidthMm: sizesMm[i].$1,
              customHeightMm: sizesMm[i].$2,
              landscape: false,
            ),
          )
        else
          page,
    ]);
  }

  int get panelCount =>
      pages.fold(0, (count, page) => count + page.panels.length);

  bool get isEmpty => pages.every((page) => page.isEmpty);

  /// Whether every panel has the same border, or none has any.
  bool get hasUniformBorders =>
      {for (final FigurePage page in pages) ...page.panels.map((p) => p.border)}
          .length <=
      1;

  /// Whether several panels all have the same border.
  bool get hasSharedBorder =>
      hasUniformBorders &&
      panelCount > 1 &&
      pages.firstWhere((page) => page.panels.isNotEmpty).panels[0].border !=
          null;

  FigureRecipe copyWith({
    FigureLayout? layout,
    List<FigurePage>? pages,
    Map<String, FigureSource>? sources,
    Map<String, dynamic>? extra,
  }) {
    return FigureRecipe(
      layout: layout ?? this.layout,
      pages: pages ?? this.pages,
      sources: sources ?? this.sources,
      extra: extra ?? this.extra,
    );
  }

  /// The recipe with only the sources its panels and images use.
  FigureRecipe pruned() {
    final Set<String> used = {
      for (final FigurePage page in pages) ...[
        for (final FigurePanel panel in page.panels) panel.source,
        for (final FigureItem item in page.items)
          if (item is FigureImageItem) item.source,
      ],
    };
    return copyWith(sources: {
      for (final MapEntry<String, FigureSource> e in sources.entries)
        if (used.contains(e.key)) e.key: e.value,
    });
  }

  /// Silhouettes placed on the pages.
  List<FigureSilhouette> get pageSilhouettes => [
        for (final FigurePage page in pages)
          for (final FigureItem item in page.items)
            if (item is FigureSilhouetteItem) item.silhouette,
      ];

  /// Whether a page or a tree has a silhouette, which may need credit.
  bool get hasSilhouettes =>
      pages.any((page) => page.items.any((i) => i is FigureSilhouetteItem)) ||
      sources.values.any((source) => source.hasSilhouettes);

  Map<String, dynamic> toJson() => {
        'schema': 'segul-figure',
        'version': 1,
        ...extra,
        'layout': layout.toJson(),
        'pages': [for (final FigurePage page in pages) page.toJson()],
        'sources': {
          for (final MapEntry<String, FigureSource> e in sources.entries)
            e.key: e.value.json,
        },
      };

  String encode() => jsonEncode(toJson());
}

/// An id for a new source of [kind] that [taken] does not use, such as
/// `tree-3`.
String newFigureSourceId(String kind, Iterable<String> taken) {
  final String prefix = kind.isEmpty ? 'source' : kind;
  final Set<String> used = taken.toSet();
  int index = 1;
  while (used.contains('$prefix-$index')) {
    index++;
  }
  return '$prefix-$index';
}

double _number(Object? value, double fallback) =>
    value is num ? value.toDouble() : fallback;

int _count(Object? value) => value is num && value >= 1 ? value.toInt() : 1;

String? _textOrNull(String? text) {
  final String? trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
