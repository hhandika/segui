/// Units that page sizes of composed figures are shown and entered in.
/// Recipes always store millimeters.
library;

import 'package:segui/services/io/figure_export.dart';

/// Millimeters or pixels.
enum FigureSizeUnit {
  mm('mm'),
  px('px');

  const FigureSizeUnit(this.label);

  final String label;
}

const double _mmPerInch = 25.4;

/// The [unit] page sizes are entered in, and the [resolution] of pixels.
class FigurePageUnits {
  const FigurePageUnits({
    this.unit = FigureSizeUnit.mm,
    this.resolution = FigureResolution.print,
  });

  final FigureSizeUnit unit;
  final FigureResolution resolution;

  int get dpi => resolution.dpi;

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
      other is FigurePageUnits &&
      other.unit == unit &&
      other.resolution == resolution;

  @override
  int get hashCode => Object.hash(unit, resolution);
}
