/// Picking, resizing, and snapping of items on a figure page, in
/// millimeters from its top-left corner.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:segui/services/figures/items.dart';

/// Millimeters per point.
const double figureMmPerPt = 25.4 / 72;

/// Shortest line, in millimeters.
const double figureMinLineMm = 1;

/// A point of an item that resizes it: a corner or side of a box, or an
/// end of a line. [x] and [y] are -1, 0, or 1 from the middle of the box.
enum FigureItemHandle {
  topLeft(-1, -1),
  top(0, -1),
  topRight(1, -1),
  right(1, 0),
  bottomRight(1, 1),
  bottom(0, 1),
  bottomLeft(-1, 1),
  left(-1, 0),
  lineStart(0, 0),
  lineEnd(0, 0);

  const FigureItemHandle(this.x, this.y);

  final int x;
  final int y;

  bool get isCorner => x != 0 && y != 0;

  /// Handles [item] shows. Silhouettes and proportional images resize from
  /// corners only.
  static List<FigureItemHandle> of(FigureItem item) => switch (item) {
        FigureLineItem() => const [lineStart, lineEnd],
        FigureImageItem(keepRatio: true) || FigureSilhouetteItem() => [
            for (final FigureItemHandle handle in values)
              if (handle.isCorner) handle,
          ],
        FigureBoxItem() => [
            for (final FigureItemHandle handle in values)
              if (handle != lineStart && handle != lineEnd) handle,
          ],
      };

  /// Where this handle sits on [item].
  Offset on(FigureItem item) => switch (item) {
        FigureLineItem() => this == lineStart ? item.start : item.end,
        FigureBoxItem(:final Rect box) =>
          box.center + Offset(x * box.width / 2, y * box.height / 2),
      };
}

/// Corners of [shape] stretched to [box], without rounding; an ellipse is
/// a fine polygon. SEGUL draws the same corners.
List<Offset> figureShapeOutline(
  FigureShape shape,
  FigureDirection direction,
  Rect box,
) {
  // Arrows and callouts are laid out pointing right, then turned.
  final bool isLevel = direction.isHorizontal;
  final double along = isLevel ? box.width : box.height;
  final double across = isLevel ? box.height : box.width;
  Offset turned(double a, double c) =>
      box.topLeft +
      switch (direction) {
        FigureDirection.right => Offset(a, c),
        FigureDirection.left => Offset(along - a, c),
        FigureDirection.down => Offset(c, a),
        FigureDirection.up => Offset(c, along - a),
      };
  switch (shape) {
    case FigureShape.rect:
      return [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft];
    case FigureShape.ellipse:
      const int steps = 72;
      return [
        for (int i = 0; i < steps; i++)
          box.center +
              Offset(
                box.width / 2 * math.cos(2 * math.pi * i / steps),
                box.height / 2 * math.sin(2 * math.pi * i / steps),
              ),
      ];
    case FigureShape.triangle:
      return [box.topCenter, box.bottomRight, box.bottomLeft];
    case FigureShape.diamond:
      return [
        box.topCenter,
        box.centerRight,
        box.bottomCenter,
        box.centerLeft,
      ];
    case FigureShape.arrow:
      final double neck = along - math.min(across, along) / 2;
      return [
        turned(0, across * 0.25),
        turned(neck, across * 0.25),
        turned(neck, 0),
        turned(along, across / 2),
        turned(neck, across),
        turned(neck, across * 0.75),
        turned(0, across * 0.75),
      ];
    case FigureShape.callout:
      final double edge = along * 0.75;
      return [
        turned(0, 0),
        turned(edge, 0),
        turned(edge, across * 0.25),
        turned(along, across * 0.25),
        turned(edge, across * 0.5),
        turned(edge, across),
        turned(0, across),
      ];
  }
}

/// Whether [point] is on [item], within [tolerance]. Lines and shapes
/// without a fill are only hit near their stroke, so what they surround
/// stays in reach.
bool hitsFigureItem(FigureItem item, Offset point, double tolerance) {
  switch (item) {
    case FigureLineItem():
      final double reach = tolerance + item.stroke.widthPt * figureMmPerPt / 2;
      return _distanceToSegment(point, item.start, item.end) <= reach;
    case FigureShapeItem():
      final List<Offset> outline =
          figureShapeOutline(item.shape, item.direction, item.box);
      if (item.fill != null && _isInside(outline, point)) return true;
      final double reach = tolerance + item.stroke.widthPt * figureMmPerPt / 2;
      for (int i = 0; i < outline.length; i++) {
        final Offset next = outline[(i + 1) % outline.length];
        if (_distanceToSegment(point, outline[i], next) <= reach) return true;
      }
      return false;
    case FigureBoxItem():
      return item.box.contains(point);
  }
}

/// Index of the topmost of [items] at [point], or null.
int? figureItemAt(List<FigureItem> items, Offset point, double tolerance) {
  for (int i = items.length - 1; i >= 0; i--) {
    if (hitsFigureItem(items[i], point, tolerance)) return i;
  }
  return null;
}

/// Handle of [item] within [tolerance] of [point], or null. Handles of
/// small boxes reach less far inward, so the box can still be moved.
FigureItemHandle? figureItemHandleAt(
  FigureItem item,
  Offset point,
  double tolerance,
) {
  double reach = tolerance;
  if (item is FigureBoxItem && item.box.contains(point)) {
    reach = math.min(tolerance, item.box.shortestSide / 4);
  }
  FigureItemHandle? nearest;
  for (final FigureItemHandle handle in FigureItemHandle.of(item)) {
    final double distance = (handle.on(item) - point).distance;
    if (distance <= reach) {
      reach = distance;
      nearest = handle;
    }
  }
  return nearest;
}

/// [item] with [handle] dragged to [point], kept on a page of [page] size.
/// [isSnapped] turns lines to steps of 45°, keeps images, arrows, and
/// callouts in proportion, and makes other shapes as wide as tall.
FigureItem resizeFigureItem(
  FigureItem item,
  FigureItemHandle handle,
  Offset point, {
  required Size page,
  bool isSnapped = false,
}) {
  switch (item) {
    case FigureLineItem():
      final bool isStart = handle == FigureItemHandle.lineStart;
      final Offset fixed = isStart ? item.end : item.start;
      final Offset moved =
          isSnapped ? _snapped(fixed, point, page) : _onPage(point, page);
      if ((moved - fixed).distance < figureMinLineMm) return item;
      return isStart ? item.copyWith(start: moved) : item.copyWith(end: moved);
    case FigureBoxItem():
      final double? ratio = switch (item) {
        FigureImageItem() when item.keepRatio || isSnapped =>
          item.box.width / item.box.height,
        FigureSilhouetteItem() => item.box.width / item.box.height,
        FigureShapeItem() when isSnapped =>
          item.shape.hasDirection ? item.box.width / item.box.height : 1,
        _ => null,
      };
      return item.withBox(_resized(item.box, handle, point, page, ratio));
  }
}

Rect _resized(
  Rect box,
  FigureItemHandle handle,
  Offset point,
  Size page,
  double? ratio,
) {
  // Room from the side that stays to the edge of the page. Boxes already
  // past the edge keep their size.
  double room(int side, double start, double end, double length) =>
      math.max(side > 0 ? length - start : end, end - start);
  final double roomX = room(handle.x, box.left, box.right, page.width);
  final double roomY = room(handle.y, box.top, box.bottom, page.height);
  double width = switch (handle.x) {
    1 => point.dx - box.left,
    -1 => box.right - point.dx,
    _ => box.width,
  };
  double height = switch (handle.y) {
    1 => point.dy - box.top,
    -1 => box.bottom - point.dy,
    _ => box.height,
  };
  if (ratio != null) {
    width = switch ((handle.x, handle.y)) {
      (0, _) => height * ratio,
      (_, 0) => width,
      _ => math.max(width, height * ratio),
    };
    // Both sides stay on the page and at least the smallest size.
    final double least =
        math.max(figureMinItemMm, figureMinItemMm * ratio).toDouble();
    final double most = math.min(roomX, roomY * ratio);
    width = width.clamp(math.min(least, most), most);
    height = width / ratio;
  } else {
    width = width.clamp(figureMinItemMm, math.max(roomX, figureMinItemMm));
    height = height.clamp(figureMinItemMm, math.max(roomY, figureMinItemMm));
  }
  return Rect.fromLTWH(
    handle.x < 0 ? box.right - width : box.left,
    handle.y < 0 ? box.bottom - height : box.top,
    width,
    height,
  );
}

Offset _onPage(Offset point, Size page) => Offset(
      point.dx.clamp(0, page.width),
      point.dy.clamp(0, page.height),
    );

// [point] on the nearest of eight directions from [fixed], shortened to
// stay on the page.
Offset _snapped(Offset fixed, Offset point, Size page) {
  final Offset delta = point - fixed;
  const double step = math.pi / 4;
  final double angle = (delta.direction / step).round() * step;
  double length = delta.distance;
  double limit(double from, double part, double size) {
    if (part.abs() < 1e-9) return double.infinity;
    return math.max(0, (part > 0 ? size - from : -from) / part);
  }

  final double x = math.cos(angle);
  final double y = math.sin(angle);
  length = [
    length,
    limit(fixed.dx, x, page.width),
    limit(fixed.dy, y, page.height),
  ].reduce(math.min);
  return fixed + Offset(x * length, y * length);
}

// Whether a ray from [point] crosses the outline an odd number of times.
bool _isInside(List<Offset> outline, Offset point) {
  bool isInside = false;
  for (int i = 0; i < outline.length; i++) {
    final Offset a = outline[i];
    final Offset b = outline[(i + 1) % outline.length];
    if ((a.dy > point.dy) != (b.dy > point.dy) &&
        point.dx < a.dx + (point.dy - a.dy) / (b.dy - a.dy) * (b.dx - a.dx)) {
      isInside = !isInside;
    }
  }
  return isInside;
}

double _distanceToSegment(Offset point, Offset start, Offset end) {
  final Offset line = end - start;
  final double length = line.distanceSquared;
  if (length == 0) return (point - start).distance;
  final Offset toPoint = point - start;
  final double along =
      ((toPoint.dx * line.dx + toPoint.dy * line.dy) / length).clamp(0, 1);
  return (point - (start + line * along)).distance;
}
