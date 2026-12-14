/// Figure recipes: the SEGUL `segul-figure` JSON that records how a composed
/// figure is laid out and what each panel draws.
///
/// The layout and pages are edited here. Sources stay as the JSON Rust
/// wrote, since only Rust reads their settings.
library;

import 'dart:convert';
import 'dart:ui' show Color;

/// File name ending of figure recipes, without the leading dot.
const String figureRecipeExtension = 'segul-figure.json';

/// Paper sizes of composed figures.
enum FigurePageSize {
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
    if (page == 'us-letter') {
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
      marginMm: _number(json['margin_mm'], 12),
      columnGutterMm: _number(json['column_gutter_mm'], 4),
      rowGutterMm: _number(json['row_gutter_mm'], 6),
      title: json['title'] as String?,
      panelLabels: FigurePanelLabels.fromKey(json['panel_labels']),
      labelSuffix: json['label_suffix'] as String?,
      panelTitle: FigurePanelTitle.fromKey(json['panel_title']),
      labelSizePt: _number(json['label_size_pt'], 10),
      captionSizePt: _number(json['caption_size_pt'], 8),
      isDark: json['theme'] == 'dark',
      background: _rgbOrNull(json['background']),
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

  /// Page width and height in millimeters, as the page is drawn.
  (double, double) get pageSizeMm {
    if (pageSize == FigurePageSize.custom) {
      return (customWidthMm, customHeightMm);
    }
    final double w = pageSize.widthMm;
    final double h = pageSize.heightMm;
    return landscape ? (h, w) : (w, h);
  }

  /// Whether the page is wider than tall. Custom pages follow their width
  /// and height.
  bool get isLandscape {
    final (double w, double h) = pageSizeMm;
    return w > h;
  }

  /// This layout on paper of [size]. A custom page starts as the page
  /// drawn now; a preset keeps the orientation of the page drawn now.
  FigureLayout withPageSize(FigurePageSize size) {
    if (size == pageSize) return this;
    if (size == FigurePageSize.custom) {
      final (double w, double h) = pageSizeMm;
      return copyWith(
        pageSize: size,
        customWidthMm: w,
        customHeightMm: h,
        landscape: false,
      );
    }
    return copyWith(pageSize: size, landscape: isLandscape);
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
    double? marginMm,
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
      marginMm: marginMm ?? this.marginMm,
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
        // Spaces count in a suffix, so only an empty one is left out.
        'label_suffix':
            labelSuffix == null || labelSuffix!.isEmpty ? null : labelSuffix,
        'panel_title': panelTitle.key,
        'label_size_pt': labelSizePt,
        'caption_size_pt': captionSizePt,
        'theme': isDark ? 'dark' : 'light',
        'background': _rgbJson(background),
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
  });

  factory FigurePanel.fromJson(Map<String, dynamic> json) => FigurePanel(
        source: json['source'] as String,
        colSpan: _count(json['col_span']),
        rowSpan: _count(json['row_span']),
        title: json['title'] as String?,
        caption: json['caption'] as String?,
        label: json['label'] as String?,
        hideLabel: json['hide_label'] == true,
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

  FigurePanel copyWith({
    String? source,
    int? colSpan,
    int? rowSpan,
    String? Function()? title,
    String? Function()? caption,
    String? Function()? label,
    bool? hideLabel,
  }) {
    return FigurePanel(
      source: source ?? this.source,
      colSpan: colSpan ?? this.colSpan,
      rowSpan: rowSpan ?? this.rowSpan,
      title: title == null ? this.title : title(),
      caption: caption == null ? this.caption : caption(),
      label: label == null ? this.label : label(),
      hideLabel: hideLabel ?? this.hideLabel,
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
      };
}

/// A page: its grid, its own margin and background, and panels in
/// reading order.
class FigurePage {
  const FigurePage({
    this.columns = 2,
    this.rows = 2,
    this.marginMm,
    this.background,
    this.panels = const [],
  });

  factory FigurePage.fromJson(Map<String, dynamic> json) => FigurePage(
        columns: _count(json['columns']),
        rows: _count(json['rows']),
        marginMm: (json['margin_mm'] as num?)?.toDouble(),
        background: _rgbOrNull(json['background']),
        panels: [
          for (final Object? panel in (json['panels'] as List? ?? const []))
            FigurePanel.fromJson(panel as Map<String, dynamic>),
        ],
      );

  final int columns;
  final int rows;

  /// Margin of this page; null uses the figure's.
  final double? marginMm;

  /// Background of this page as `0xAARRGGBB`; null uses the figure's.
  final int? background;
  final List<FigurePanel> panels;

  /// The color this page is drawn on in [layout].
  Color pageColor(FigureLayout layout) => switch (background) {
        final int color => Color(color),
        null => layout.pageColor,
      };

  FigurePage copyWith({
    int? columns,
    int? rows,
    double? Function()? marginMm,
    int? Function()? background,
    List<FigurePanel>? panels,
  }) {
    return FigurePage(
      columns: columns ?? this.columns,
      rows: rows ?? this.rows,
      marginMm: marginMm == null ? this.marginMm : marginMm(),
      background: background == null ? this.background : background(),
      panels: panels ?? this.panels,
    );
  }

  Map<String, dynamic> toJson() => {
        'columns': columns,
        'rows': rows,
        if (marginMm case final double margin) 'margin_mm': margin,
        if (_rgbJson(background) case final Map color) 'background': color,
        'panels': [for (final FigurePanel panel in panels) panel.toJson()],
      };
}

/// A tree or chart a panel draws, as Rust recorded it.
class FigureSource {
  const FigureSource(this.json);

  factory FigureSource.parse(String json) =>
      FigureSource(jsonDecode(json) as Map<String, dynamic>);

  final Map<String, dynamic> json;

  /// `tree`, `tanglegram`, or `chart`.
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
      _ => 'Chart',
    };
  }

  /// Whether the source draws one tree or two facing trees.
  bool get isTree => kind == 'tree' || kind == 'tanglegram';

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

// `0xAARRGGBB` as a SEGUL color, `{"r": 0, "g": 0, "b": 0}`, or null.
Map<String, int>? _rgbJson(int? color) => switch (color) {
      final int color => {
          'r': (color >> 16) & 0xFF,
          'g': (color >> 8) & 0xFF,
          'b': color & 0xFF,
        },
      null => null,
    };

// A SEGUL color, `{"r": 0, "g": 0, "b": 0}`, as `0xAARRGGBB`.
int? _rgbOrNull(Object? value) {
  if (value is! Map) return null;
  int part(String key) => (value[key] as num? ?? 0).toInt().clamp(0, 255);
  return 0xFF000000 | part('r') << 16 | part('g') << 8 | part('b');
}

double _number(Object? value, double fallback) =>
    value is num ? value.toDouble() : fallback;

int _count(Object? value) => value is num && value >= 1 ? value.toInt() : 1;

String? _textOrNull(String? text) {
  final String? trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
