/// Text, lines, shapes, images, and silhouettes placed freely on a figure page, and the
/// borders of its panels, as the SEGUL recipe stores them.
///
/// Positions and sizes are millimeters from the page's top-left corner.
/// Strokes and text sizes are points.
library;

import 'dart:math' as math;
import 'dart:ui' show Color, Offset, Rect, Size;

import 'package:segui/services/colors.dart' show colorHex;
import 'package:segui/src/rust/api/silhouette.dart' show FigureSilhouette;

/// Smallest side of a text, shape, or image, in millimeters.
const double figureMinItemMm = 2;

/// Longer side of a new silhouette, in millimeters.
const double figureSilhouetteMm = 30;

/// Credits added to a page: their margin and height in millimeters, and
/// text size in points.
const double figureCreditMarginMm = 10;
const double figureCreditHeightMm = 6;
const double figureCreditSizePt = 6;

/// Thinnest line, in points.
const double figureMinStrokePt = 0.25;

/// Pattern of a line or border.
enum FigureDash {
  solid('Solid'),
  dashed('Dashed'),
  dotted('Dotted');

  const FigureDash(this.label);

  final String label;

  static FigureDash fromKey(Object? key) =>
      values.firstWhere((v) => v.name == key, orElse: () => solid);
}

/// Alignment of the lines of a text.
enum FigureTextAlign {
  left,
  center,
  right;

  static FigureTextAlign fromKey(Object? key) =>
      values.firstWhere((v) => v.name == key, orElse: () => left);
}

/// How a line or border is drawn.
class FigureStroke {
  const FigureStroke({
    this.widthPt = 1,
    this.color,
    this.dash = FigureDash.solid,
  });

  factory FigureStroke.fromJson(Object? json) {
    if (json is! Map) return const FigureStroke();
    return FigureStroke(
      widthPt: _number(json['width_pt'], 1),
      color: figureColorFromJson(json['color']),
      dash: FigureDash.fromKey(json['dash']),
    );
  }

  final double widthPt;

  /// `0xAARRGGBB`, or null for the text color of the page.
  final int? color;
  final FigureDash dash;

  FigureStroke copyWith({
    double? widthPt,
    int? Function()? color,
    FigureDash? dash,
  }) =>
      FigureStroke(
        widthPt: widthPt ?? this.widthPt,
        color: color == null ? this.color : color(),
        dash: dash ?? this.dash,
      );

  Map<String, dynamic> toJson() => {
        'width_pt': widthPt,
        if (figureColorToJson(color) case final Object color) 'color': color,
        'dash': dash.name,
      };

  @override
  bool operator ==(Object other) =>
      other is FigureStroke &&
      other.widthPt == widthPt &&
      other.color == color &&
      other.dash == dash;

  @override
  int get hashCode => Object.hash(widthPt, color, dash);
}

/// A frame around a panel with its title and caption.
class FigurePanelBorder {
  const FigurePanelBorder({
    this.stroke = const FigureStroke(),
    this.radiusPt = 0,
    this.paddingPt = 4,
  });

  static FigurePanelBorder? fromJson(Object? json) => json is! Map
      ? null
      : FigurePanelBorder(
          stroke: FigureStroke.fromJson(json['stroke']),
          radiusPt: _number(json['radius_pt'], 0),
          paddingPt: _number(json['padding_pt'], 4),
        );

  final FigureStroke stroke;
  final double radiusPt;

  /// Space between the frame and the panel.
  final double paddingPt;

  FigurePanelBorder copyWith({
    FigureStroke? stroke,
    double? radiusPt,
    double? paddingPt,
  }) =>
      FigurePanelBorder(
        stroke: stroke ?? this.stroke,
        radiusPt: radiusPt ?? this.radiusPt,
        paddingPt: paddingPt ?? this.paddingPt,
      );

  Map<String, dynamic> toJson() => {
        'stroke': stroke.toJson(),
        'radius_pt': radiusPt,
        'padding_pt': paddingPt,
      };

  @override
  bool operator ==(Object other) =>
      other is FigurePanelBorder &&
      other.stroke == stroke &&
      other.radiusPt == radiusPt &&
      other.paddingPt == paddingPt;

  @override
  int get hashCode => Object.hash(stroke, radiusPt, paddingPt);
}

/// An item placed freely on a page.
sealed class FigureItem {
  const FigureItem();

  /// Reads an item, or null for a kind this version does not know.
  static FigureItem? fromJson(Map<String, dynamic> json) =>
      switch (json['kind']) {
        'text' => FigureTextItem.fromJson(json),
        'line' => FigureLineItem.fromJson(json),
        // Figures made before other shapes call it `rect`.
        'shape' || 'rect' => FigureShapeItem.fromJson(json),
        'image' => FigureImageItem.fromJson(json),
        'silhouette' => FigureSilhouetteItem.fromJson(json),
        _ => null,
      };

  /// Name shown in the settings.
  String get label;

  /// The area the item covers, in millimeters.
  Rect get bounds;

  FigureItem moveBy(Offset delta);

  Map<String, dynamic> toJson();

  /// This item moved just enough to lie on a page of [size], or against
  /// its top left when it is larger.
  FigureItem keptOn(Size size) {
    final Rect box = bounds;
    double shift(double start, double length, double page) =>
        start.clamp(0, math.max(0, page - length)).toDouble() - start;
    final Offset delta = Offset(
      shift(box.left, box.width, size.width),
      shift(box.top, box.height, size.height),
    );
    return delta == Offset.zero ? this : moveBy(delta);
  }
}

/// An item in a box: everything but lines.
sealed class FigureBoxItem extends FigureItem {
  const FigureBoxItem({required this.box});

  final Rect box;

  @override
  Rect get bounds => box;

  FigureBoxItem withBox(Rect box);

  @override
  FigureItem moveBy(Offset delta) => withBox(box.shift(delta));

  Map<String, dynamic> get _boxJson => {
        'x_mm': _rounded(box.left),
        'y_mm': _rounded(box.top),
        'width_mm': _rounded(box.width),
        'height_mm': _rounded(box.height),
      };
}

/// Text wrapped to the width of its box.
class FigureTextItem extends FigureBoxItem {
  const FigureTextItem({
    required super.box,
    this.text = 'Text',
    this.sizePt = 10,
    this.bold = false,
    this.italic = false,
    this.align = FigureTextAlign.left,
    this.color,
  });

  factory FigureTextItem.fromJson(Map<String, dynamic> json) => FigureTextItem(
        box: _box(json, width: 50, height: 10),
        text: json['text'] as String? ?? '',
        sizePt: _number(json['size_pt'], 10),
        bold: json['bold'] == true,
        italic: json['italic'] == true,
        align: FigureTextAlign.fromKey(json['align']),
        color: figureColorFromJson(json['color']),
      );

  final String text;
  final double sizePt;
  final bool bold;
  final bool italic;
  final FigureTextAlign align;

  /// `0xAARRGGBB`, or null for the text color of the page.
  final int? color;

  @override
  String get label => 'Text';

  @override
  FigureTextItem withBox(Rect box) => copyWith(box: box);

  FigureTextItem copyWith({
    Rect? box,
    String? text,
    double? sizePt,
    bool? bold,
    bool? italic,
    FigureTextAlign? align,
    int? Function()? color,
  }) =>
      FigureTextItem(
        box: box ?? this.box,
        text: text ?? this.text,
        sizePt: sizePt ?? this.sizePt,
        bold: bold ?? this.bold,
        italic: italic ?? this.italic,
        align: align ?? this.align,
        color: color == null ? this.color : color(),
      );

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'text',
        'text': text,
        ..._boxJson,
        'size_pt': sizePt,
        'bold': bold,
        'italic': italic,
        'align': align.name,
        if (figureColorToJson(color) case final Object color) 'color': color,
      };
}

/// A straight line, with an arrowhead on either end.
class FigureLineItem extends FigureItem {
  const FigureLineItem({
    required this.start,
    required this.end,
    this.stroke = const FigureStroke(),
    this.startArrow = false,
    this.endArrow = false,
  });

  factory FigureLineItem.fromJson(Map<String, dynamic> json) => FigureLineItem(
        start: Offset(_number(json['x1_mm'], 0), _number(json['y1_mm'], 0)),
        end: Offset(_number(json['x2_mm'], 0), _number(json['y2_mm'], 0)),
        stroke: FigureStroke.fromJson(json['stroke']),
        startArrow: json['start_arrow'] == true,
        endArrow: json['end_arrow'] == true,
      );

  final Offset start;
  final Offset end;
  final FigureStroke stroke;
  final bool startArrow;
  final bool endArrow;

  @override
  String get label => 'Line';

  @override
  Rect get bounds => Rect.fromPoints(start, end);

  @override
  FigureLineItem moveBy(Offset delta) =>
      copyWith(start: start + delta, end: end + delta);

  FigureLineItem copyWith({
    Offset? start,
    Offset? end,
    FigureStroke? stroke,
    bool? startArrow,
    bool? endArrow,
  }) =>
      FigureLineItem(
        start: start ?? this.start,
        end: end ?? this.end,
        stroke: stroke ?? this.stroke,
        startArrow: startArrow ?? this.startArrow,
        endArrow: endArrow ?? this.endArrow,
      );

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'line',
        'x1_mm': _rounded(start.dx),
        'y1_mm': _rounded(start.dy),
        'x2_mm': _rounded(end.dx),
        'y2_mm': _rounded(end.dy),
        'stroke': stroke.toJson(),
        'start_arrow': startArrow,
        'end_arrow': endArrow,
      };
}

/// Outline of a shape.
enum FigureShape {
  rect('Square'),
  ellipse('Circle'),
  triangle('Triangle'),
  diamond('Diamond'),
  arrow('Arrow'),
  callout('Callout');

  const FigureShape(this.label);

  final String label;

  /// Whether it points to a side.
  bool get hasDirection => this == arrow || this == callout;

  static FigureShape fromKey(Object? key) =>
      values.firstWhere((v) => v.name == key, orElse: () => rect);
}

/// Side an arrow or the pointer of a callout points to.
enum FigureDirection {
  right,
  left,
  up,
  down;

  bool get isHorizontal => this == right || this == left;

  static FigureDirection fromKey(Object? key) =>
      values.firstWhere((v) => v.name == key, orElse: () => right);
}

/// A square, circle, triangle, diamond, arrow, or callout, stretched to its
/// box.
class FigureShapeItem extends FigureBoxItem {
  const FigureShapeItem({
    required super.box,
    this.shape = FigureShape.rect,
    this.direction = FigureDirection.right,
    this.stroke = const FigureStroke(),
    this.fill,
    this.fillOpacity = 1,
    this.radiusPt = 0,
  });

  factory FigureShapeItem.fromJson(Map<String, dynamic> json) =>
      FigureShapeItem(
        box: _box(json, width: 30, height: 30),
        shape: FigureShape.fromKey(json['shape']),
        direction: FigureDirection.fromKey(json['direction']),
        stroke: FigureStroke.fromJson(json['stroke']),
        fill: figureColorFromJson(json['fill']),
        fillOpacity: _number(json['fill_opacity'], 1),
        radiusPt: _number(json['radius_pt'], 0),
      );

  /// A new [shape] centered on [center], sized and turned to suit it.
  factory FigureShapeItem.start(FigureShape shape, Offset center) {
    final Size size = switch (shape) {
      FigureShape.arrow => const Size(40, 20),
      FigureShape.callout => const Size(50, 30),
      _ => const Size(30, 30),
    };
    return FigureShapeItem(
      box: Rect.fromCenter(
        center: center,
        width: size.width,
        height: size.height,
      ),
      shape: shape,
      direction: _startDirection(shape),
      radiusPt: shape == FigureShape.callout ? 6 : 0,
    );
  }

  final FigureShape shape;

  /// Used by arrows and callouts.
  final FigureDirection direction;
  final FigureStroke stroke;

  /// `0xAARRGGBB`, or null to leave the inside clear.
  final int? fill;

  /// Opacity of the fill, from 0 to 1.
  final double fillOpacity;
  final double radiusPt;

  @override
  String get label => 'Shape';

  @override
  FigureShapeItem withBox(Rect box) => copyWith(box: box);

  /// This item drawn as [shape], pointing as it did when it had a
  /// direction.
  FigureShapeItem withShape(FigureShape shape) => copyWith(
        shape: shape,
        direction: this.shape.hasDirection ? null : _startDirection(shape),
      );

  /// This item pointing to [direction]. The box of an arrow turns with it,
  /// so it keeps its proportions.
  FigureShapeItem withDirection(FigureDirection direction) {
    final bool turns = shape == FigureShape.arrow &&
        direction.isHorizontal != this.direction.isHorizontal;
    return copyWith(
      direction: direction,
      box: turns
          ? Rect.fromCenter(
              center: box.center,
              width: box.height,
              height: box.width,
            )
          : null,
    );
  }

  FigureShapeItem copyWith({
    Rect? box,
    FigureShape? shape,
    FigureDirection? direction,
    FigureStroke? stroke,
    int? Function()? fill,
    double? fillOpacity,
    double? radiusPt,
  }) =>
      FigureShapeItem(
        box: box ?? this.box,
        shape: shape ?? this.shape,
        direction: direction ?? this.direction,
        stroke: stroke ?? this.stroke,
        fill: fill == null ? this.fill : fill(),
        fillOpacity: fillOpacity ?? this.fillOpacity,
        radiusPt: radiusPt ?? this.radiusPt,
      );

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'shape',
        'shape': shape.name,
        'direction': direction.name,
        ..._boxJson,
        'stroke': stroke.toJson(),
        if (figureColorToJson(fill) case final Object fill) 'fill': fill,
        'fill_opacity': fillOpacity,
        'radius_pt': radiusPt,
      };

  static FigureDirection _startDirection(FigureShape shape) =>
      shape == FigureShape.callout
          ? FigureDirection.down
          : FigureDirection.right;
}

/// An image file.
class FigureImageItem extends FigureBoxItem {
  const FigureImageItem({
    required super.box,
    required this.source,
    this.keepRatio = true,
    this.border,
    this.alt,
  });

  factory FigureImageItem.fromJson(Map<String, dynamic> json) =>
      FigureImageItem(
        box: _box(json, width: 50, height: 50),
        source: json['source'] as String? ?? '',
        keepRatio: json['keep_ratio'] != false,
        border: json['border'] == null
            ? null
            : FigureStroke.fromJson(json['border']),
        alt: json['alt'] as String?,
      );

  /// Id of the image among the sources of the recipe.
  final String source;

  /// Resizes in proportion; off stretches the image to its box.
  final bool keepRatio;
  final FigureStroke? border;

  /// Description for screen readers.
  final String? alt;

  @override
  String get label => 'Image';

  @override
  FigureImageItem withBox(Rect box) => copyWith(box: box);

  FigureImageItem copyWith({
    Rect? box,
    String? source,
    bool? keepRatio,
    FigureStroke? Function()? border,
    String? alt,
  }) =>
      FigureImageItem(
        box: box ?? this.box,
        source: source ?? this.source,
        keepRatio: keepRatio ?? this.keepRatio,
        border: border == null ? this.border : border(),
        alt: alt ?? this.alt,
      );

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'image',
        'source': source,
        ..._boxJson,
        'keep_ratio': keepRatio,
        if (border case final FigureStroke border) 'border': border.toJson(),
        if (alt?.trim() case final String alt when alt.isNotEmpty) 'alt': alt,
      };
}

/// A silhouette in one color, always in its proportions. The recipe keeps
/// the drawing with its license and credit.
class FigureSilhouetteItem extends FigureBoxItem {
  const FigureSilhouetteItem({
    required super.box,
    required this.silhouette,
    this.color,
    this.opacity = 1,
    this.flip = false,
    this.alt,
  });

  factory FigureSilhouetteItem.fromJson(Map<String, dynamic> json) =>
      FigureSilhouetteItem(
        box: _box(json, width: 30, height: 30),
        silhouette: _silhouette(json['silhouette']),
        color: figureColorFromJson(json['color']),
        opacity: _number(json['opacity'], 1),
        flip: json['flip'] == true,
        alt: json['alt'] as String?,
      );

  final FigureSilhouette silhouette;

  /// `0xAARRGGBB`, or null for the text color of the page.
  final int? color;

  /// From 0 to 1.
  final double opacity;

  /// Faces the other side.
  final bool flip;

  /// Description for screen readers; its name when not set.
  final String? alt;

  @override
  String get label => 'Silhouette';

  @override
  FigureSilhouetteItem withBox(Rect box) => copyWith(box: box);

  FigureSilhouetteItem copyWith({
    Rect? box,
    FigureSilhouette? silhouette,
    int? Function()? color,
    double? opacity,
    bool? flip,
    String? alt,
  }) =>
      FigureSilhouetteItem(
        box: box ?? this.box,
        silhouette: silhouette ?? this.silhouette,
        color: color == null ? this.color : color(),
        opacity: opacity ?? this.opacity,
        flip: flip ?? this.flip,
        alt: alt ?? this.alt,
      );

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'silhouette',
        'silhouette': {
          'name': silhouette.name,
          'svg': silhouette.svg,
          if (silhouette.sourceId case final String id) 'source_id': id,
          if (silhouette.sourceUrl case final String url) 'source_url': url,
          if (silhouette.licenseUrl case final String url) 'license_url': url,
          if (silhouette.attribution case final String text)
            'attribution': text,
          if (silhouette.contributor case final String text)
            'contributor': text,
        },
        ..._boxJson,
        if (figureColorToJson(color) case final Object color) 'color': color,
        'opacity': opacity,
        'flip': flip,
        if (alt?.trim() case final String alt when alt.isNotEmpty) 'alt': alt,
      };

  static FigureSilhouette _silhouette(Object? json) {
    final Map<Object?, Object?> map = json is Map ? json : const {};
    String? text(String key) => map[key] is String ? map[key]! as String : null;
    return FigureSilhouette(
      name: text('name') ?? '',
      svg: text('svg') ?? '',
      sourceId: text('source_id'),
      sourceUrl: text('source_url'),
      licenseUrl: text('license_url'),
      attribution: text('attribution'),
      contributor: text('contributor'),
    );
  }
}

/// `0xAARRGGBB` as a SEGUL color, `#RRGGBB`, or null.
String? figureColorToJson(int? color) => switch (color) {
      final int color => colorHex(Color(color)),
      null => null,
    };

final RegExp _hexColor = RegExp(r'^#[0-9A-Fa-f]{6}$');

/// A SEGUL color as `0xAARRGGBB`. Figures saved before kept
/// `{"r": 0, "g": 0, "b": 0}` instead of `#RRGGBB`.
int? figureColorFromJson(Object? value) => switch (value) {
      final String hex when _hexColor.hasMatch(hex) =>
        0xFF000000 | int.parse(hex.substring(1), radix: 16),
      {'r': final num r, 'g': final num g, 'b': final num b} => 0xFF000000 |
          r.toInt().clamp(0, 255) << 16 |
          g.toInt().clamp(0, 255) << 8 |
          b.toInt().clamp(0, 255),
      _ => null,
    };

Rect _box(
  Map<String, dynamic> json, {
  required double width,
  required double height,
}) =>
    Rect.fromLTWH(
      _number(json['x_mm'], 0),
      _number(json['y_mm'], 0),
      _number(json['width_mm'], width),
      _number(json['height_mm'], height),
    );

double _number(Object? value, double fallback) =>
    value is num ? value.toDouble() : fallback;

// Hundredths of a millimeter are finer than any print.
double _rounded(double mm) => (mm * 100).roundToDouble() / 100;
