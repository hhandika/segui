import 'package:material_ui/material_ui.dart';
import 'package:segui/styles/design_tokens.dart';

/// A grab area with a short grip on a column's right line. Dragging it
/// resizes the column, and a double tap resets the width.
class ColumnResizeHandle extends StatefulWidget {
  const ColumnResizeHandle({
    super.key,
    required this.label,
    required this.onResize,
    required this.onReset,
    this.behavior = HitTestBehavior.opaque,
  });

  final String label;
  final ValueChanged<double> onResize;
  final VoidCallback onReset;

  /// Translucent handles let taps and scrolling reach what is below.
  final HitTestBehavior behavior;

  @override
  State<ColumnResizeHandle> createState() => _ColumnResizeHandleState();
}

class _ColumnResizeHandleState extends State<ColumnResizeHandle> {
  bool _isHovered = false;
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: 'Resize ${widget.label} column',
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        hitTestBehavior: widget.behavior,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          behavior: widget.behavior,
          onHorizontalDragStart: (_) => setState(() => _isDragging = true),
          onHorizontalDragUpdate: (details) =>
              widget.onResize(details.delta.dx),
          onHorizontalDragEnd: (_) => _finishDrag(),
          onHorizontalDragCancel: _finishDrag,
          onDoubleTap: widget.onReset,
          child: IgnorePointer(
              child: Center(
            child: Container(
              width: SeguiStroke.regular,
              height: SeguiControlSize.iconSmall,
              decoration: BoxDecoration(
                color:
                    _isHovered || _isDragging ? colors.primary : colors.outline,
                borderRadius: BorderRadius.circular(SeguiRadius.xs),
              ),
            ),
          )),
        ),
      ),
    );
  }

  void _finishDrag() => setState(() => _isDragging = false);
}
