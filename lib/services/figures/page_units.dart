/// Units that page sizes of composed figures are shown and entered in.
/// Recipes always store millimeters.
library;

/// Millimeters or pixels.
enum FigureSizeUnit {
  mm('mm'),
  px('px');

  const FigureSizeUnit(this.label);

  final String label;
}

/// Fewest and most pixels per inch a page size is converted with.
const int figureMinDpi = 72;
const int figureMaxDpi = 1200;

/// Pixels per inch until another is chosen: the actual size on screens.
const int figureDefaultDpi = 96;

const double _mmPerInch = 25.4;

/// The [unit] page sizes are entered in, and the [dpi] of pixels.
class FigurePageUnits {
  const FigurePageUnits({
    this.unit = FigureSizeUnit.mm,
    this.dpi = figureDefaultDpi,
  });

  final FigureSizeUnit unit;
  final int dpi;

  double toPixels(double mm) => mm / _mmPerInch * dpi;

  /// [mm] in [unit], with whole pixels.
  double fromMm(double mm) => switch (unit) {
        FigureSizeUnit.mm => mm,
        FigureSizeUnit.px => toPixels(mm).roundToDouble(),
      };

  /// Millimeters of [value], given in [unit].
  double toMm(double value) => switch (unit) {
        FigureSizeUnit.mm => value,
        FigureSizeUnit.px => value * _mmPerInch / dpi,
      };

  /// A page size in both units, such as `210 × 297 mm · 794 × 1123 px`.
  String sizeLabel((double, double) sizeMm) {
    final (double width, double height) = sizeMm;
    return '${_mm(width)} × ${_mm(height)} mm · '
        '${toPixels(width).round()} × ${toPixels(height).round()} px';
  }

  static String _mm(double value) {
    final double shown = (value * 10).roundToDouble() / 10;
    return shown == shown.roundToDouble() ? '${shown.round()}' : '$shown';
  }

  @override
  bool operator ==(Object other) =>
      other is FigurePageUnits && other.unit == unit && other.dpi == dpi;

  @override
  int get hashCode => Object.hash(unit, dpi);
}
