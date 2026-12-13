/// Figure recipes: the SEGUL `segul-figure` JSON that records how a composed
/// figure is laid out and what each panel draws.
///
/// The layout and pages are edited here. Sources stay as the JSON Rust
/// wrote, since only Rust reads their settings.
library;

import 'dart:convert';

/// File name ending of figure recipes, without the leading dot.
const String figureRecipeExtension = 'segul-figure.json';

/// Paper sizes of composed figures.
enum FigurePageSize {
  a4('A4'),
  usLetter('US Letter'),
  custom('Custom');

  const FigurePageSize(this.label);

  final String label;
}

/// How panels are labeled.
enum FigurePanelLabels {
  none('None', 'none'),
  lowerParen('(a)', 'lower-paren'),
  lower('a', 'lower'),
  upper('A', 'upper');

  const FigurePanelLabels(this.label, this.key);

  final String label;

  /// Name in the recipe.
  final String key;

  static FigurePanelLabels fromKey(Object? key) =>
      values.firstWhere((v) => v.key == key, orElse: () => lowerParen);
}

/// Page settings of a composed figure. Lengths are millimeters, and text
/// sizes points.
class FigureLayout {
  const FigureLayout({
    this.pageSize = FigurePageSize.a4,
    this.customWidthMm = 180,
    this.customHeightMm = 240,
    this.landscape = false,
    this.marginMm = 12,
    this.columnGutterMm = 4,
    this.rowGutterMm = 6,
    this.title,
    this.panelLabels = FigurePanelLabels.lowerParen,
    this.labelSizePt = 10,
    this.captionSizePt = 8,
    this.isDark = false,
    this.extra = const {},
  });

  factory FigureLayout.fromJson(Map<String, dynamic> json) {
    final Object? page = json['page'];
    FigurePageSize size = FigurePageSize.a4;
    double width = 180;
    double height = 240;
    if (page == 'us-letter') {
      size = FigurePageSize.usLetter;
    } else if (page is Map && page['custom'] is Map) {
      final Map custom = page['custom'] as Map;
      size = FigurePageSize.custom;
      width = _number(custom['width_mm'], width);
      height = _number(custom['height_mm'], height);
    }
    return FigureLayout(
      pageSize: size,
      customWidthMm: width,
      customHeightMm: height,
      landscape: json['landscape'] == true,
      marginMm: _number(json['margin_mm'], 12),
      columnGutterMm: _number(json['column_gutter_mm'], 4),
      rowGutterMm: _number(json['row_gutter_mm'], 6),
      title: json['title'] as String?,
      panelLabels: FigurePanelLabels.fromKey(json['panel_labels']),
      labelSizePt: _number(json['label_size_pt'], 10),
      captionSizePt: _number(json['caption_size_pt'], 8),
      isDark: json['theme'] == 'dark',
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
  final double marginMm;
  final double columnGutterMm;
  final double rowGutterMm;
  final String? title;
  final FigurePanelLabels panelLabels;
  final double labelSizePt;
  final double captionSizePt;
  final bool isDark;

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
    'label_size_pt',
    'caption_size_pt',
    'theme',
  };

  FigureLayout copyWith({
    FigurePageSize? pageSize,
    double? customWidthMm,
    double? customHeightMm,
    bool? landscape,
    double? marginMm,
    double? columnGutterMm,
    double? rowGutterMm,
    String? Function()? title,
    FigurePanelLabels? panelLabels,
    double? labelSizePt,
    double? captionSizePt,
    bool? isDark,
  }) {
    return FigureLayout(
      pageSize: pageSize ?? this.pageSize,
      customWidthMm: customWidthMm ?? this.customWidthMm,
      customHeightMm: customHeightMm ?? this.customHeightMm,
      landscape: landscape ?? this.landscape,
      marginMm: marginMm ?? this.marginMm,
      columnGutterMm: columnGutterMm ?? this.columnGutterMm,
      rowGutterMm: rowGutterMm ?? this.rowGutterMm,
      title: title == null ? this.title : title(),
      panelLabels: panelLabels ?? this.panelLabels,
      labelSizePt: labelSizePt ?? this.labelSizePt,
      captionSizePt: captionSizePt ?? this.captionSizePt,
      isDark: isDark ?? this.isDark,
      extra: extra,
    );
  }

  Map<String, dynamic> toJson() => {
        ...extra,
        'page': switch (pageSize) {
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
        'margin_mm': marginMm,
        'column_gutter_mm': columnGutterMm,
        'row_gutter_mm': rowGutterMm,
        'title': _textOrNull(title),
        'panel_labels': panelLabels.key,
        'label_size_pt': labelSizePt,
        'caption_size_pt': captionSizePt,
        'theme': isDark ? 'dark' : 'light',
      };
}

/// A panel: the source it draws, the cells it covers, and its caption.
class FigurePanel {
  const FigurePanel({
    required this.source,
    this.colSpan = 1,
    this.rowSpan = 1,
    this.caption,
  });

  factory FigurePanel.fromJson(Map<String, dynamic> json) => FigurePanel(
        source: json['source'] as String,
        colSpan: _count(json['col_span']),
        rowSpan: _count(json['row_span']),
        caption: json['caption'] as String?,
      );

  final String source;
  final int colSpan;
  final int rowSpan;
  final String? caption;

  FigurePanel copyWith({
    int? colSpan,
    int? rowSpan,
    String? Function()? caption,
  }) {
    return FigurePanel(
      source: source,
      colSpan: colSpan ?? this.colSpan,
      rowSpan: rowSpan ?? this.rowSpan,
      caption: caption == null ? this.caption : caption(),
    );
  }

  Map<String, dynamic> toJson() => {
        'source': source,
        'col_span': colSpan,
        'row_span': rowSpan,
        'caption': _textOrNull(caption),
      };
}

/// A page: its grid and panels in reading order.
class FigurePage {
  const FigurePage({
    this.columns = 2,
    this.rows = 2,
    this.panels = const [],
  });

  factory FigurePage.fromJson(Map<String, dynamic> json) => FigurePage(
        columns: _count(json['columns']),
        rows: _count(json['rows']),
        panels: [
          for (final Object? panel in (json['panels'] as List? ?? const []))
            FigurePanel.fromJson(panel as Map<String, dynamic>),
        ],
      );

  final int columns;
  final int rows;
  final List<FigurePanel> panels;

  FigurePage copyWith({int? columns, int? rows, List<FigurePanel>? panels}) {
    return FigurePage(
      columns: columns ?? this.columns,
      rows: rows ?? this.rows,
      panels: panels ?? this.panels,
    );
  }

  Map<String, dynamic> toJson() => {
        'columns': columns,
        'rows': rows,
        'panels': [for (final FigurePanel panel in panels) panel.toJson()],
      };
}

/// A tree or chart a panel draws, as Rust recorded it.
class FigureSource {
  const FigureSource(this.json);

  factory FigureSource.parse(String json) =>
      FigureSource(jsonDecode(json) as Map<String, dynamic>);

  final Map<String, dynamic> json;

  /// `tree` or `chart`.
  String get kind => json['kind'] as String? ?? '';
  String get path => json['path'] as String? ?? '';
  String? get sha256 => json['sha256'] as String?;

  /// Display name: the chart title or tree file name.
  String get name {
    final String? name = json['name'] as String?;
    if (name != null && name.isNotEmpty) return name;
    return kind == 'tree' ? 'Tree' : 'Chart';
  }

  bool get isTree => kind == 'tree';

  /// Whether [other] draws the same thing.
  bool sameAs(FigureSource other) => jsonEncode(json) == jsonEncode(other.json);
}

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
    return FigureRecipe(
      layout: FigureLayout.fromJson(
        (json['layout'] as Map<String, dynamic>?) ?? const {},
      ),
      pages: [
        for (final Object? page in (json['pages'] as List? ?? const []))
          FigurePage.fromJson(page as Map<String, dynamic>),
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

  int get panelCount =>
      pages.fold(0, (count, page) => count + page.panels.length);

  bool get isEmpty => panelCount == 0;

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

  /// The recipe with only the sources its panels use.
  FigureRecipe pruned() {
    final Set<String> used = {
      for (final FigurePage page in pages)
        for (final FigurePanel panel in page.panels) panel.source,
    };
    return copyWith(sources: {
      for (final MapEntry<String, FigureSource> e in sources.entries)
        if (used.contains(e.key)) e.key: e.value,
    });
  }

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
