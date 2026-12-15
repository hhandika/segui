/// Icon of a figure shape, drawn from its own outline.
library;

import 'package:material_ui/material_ui.dart';
import 'package:segui/services/figures/item_geometry.dart';
import 'package:segui/services/figures/items.dart';
import 'package:segui/styles/design_tokens.dart';

/// A small outline of [shape], in the color and size of the icons around it.
class FigureShapeIcon extends StatelessWidget {
  const FigureShapeIcon({super.key, required this.shape});

  final FigureShape shape;

  @override
  Widget build(BuildContext context) {
    final IconThemeData icons = IconTheme.of(context);
    return SizedBox.square(
      dimension: icons.size ?? SeguiControlSize.icon,
      child: CustomPaint(
        painter: FigureShapePainter(
          shape: shape,
          color: icons.color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Outlines a shape as it is when added to a page.
class FigureShapePainter extends CustomPainter {
  const FigureShapePainter({required this.shape, required this.color});

  final FigureShape shape;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final FigureShapeItem item =
        FigureShapeItem.start(shape, size.center(Offset.zero));
    final double scale =
        (size.shortestSide - 2 * SeguiSpacing.xs) / item.box.longestSide;
    final Rect box = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: item.box.width * scale,
      height: item.box.height * scale,
    );
    canvas.drawPath(
      Path()..addPolygon(figureShapeOutline(shape, item.direction, box), true),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = SeguiStroke.regular,
    );
  }

  @override
  bool shouldRepaint(FigureShapePainter oldDelegate) =>
      oldDelegate.shape != shape || oldDelegate.color != color;
}
