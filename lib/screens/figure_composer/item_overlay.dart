/// Text, lines, shapes, and images on the page being composed: select,
/// move, and resize them, and edit text in place.
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/figures/item_geometry.dart';
import 'package:segui/services/figures/items.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// The items of the current page above its panels. Only items take
/// pointers, so the panels between them stay in reach.
class FigureItemLayer extends ConsumerStatefulWidget {
  const FigureItemLayer({
    super.key,
    required this.scale,
    required this.showAll,
  });

  /// Logical pixels per point.
  final double scale;

  /// Outlines every item while the page has no drawing yet.
  final bool showAll;

  @override
  ConsumerState<FigureItemLayer> createState() => _FigureItemLayerState();
}

class _FigureItemLayerState extends ConsumerState<FigureItemLayer> {
  // The item being dragged, where it started, and as it would be dropped.
  ({int index, FigureItem item, FigureItemHandle? handle, Offset from})? _drag;
  FigureItem? _dragged;

  // The last tap on a text, to tell a double tap.
  ({int index, DateTime time})? _lastTap;
  int? _editing;
  MouseCursor _cursor = SystemMouseCursors.move;

  @override
  Widget build(BuildContext context) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final List<FigureItem> items = state.currentPage.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final Map<String, FigureSourceStatus> statuses =
        ref.watch(figureSourceStatusProvider).value ?? const {};
    final ColorScheme colors = Theme.of(context).colorScheme;
    final int? selected = state.currentItem == null ? null : state.selectedItem;
    final int? editing = _editing;
    final FigureItem? edited =
        editing != null && editing == selected ? items[editing] : null;
    return Stack(
      children: [
        Positioned.fill(
          child: RawGestureDetector(
            key: const ValueKey('figure-item-layer'),
            gestures: {
              TapGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (tap) => tap.onTapUp = _onTap,
              ),
              FigureItemPanRecognizer:
                  GestureRecognizerFactoryWithHandlers<FigureItemPanRecognizer>(
                FigureItemPanRecognizer.new,
                (pan) => pan
                  ..canDrag = _canDrag
                  ..dragStartBehavior = DragStartBehavior.down
                  ..onStart = _onDragStart
                  ..onUpdate = _onDragUpdate
                  ..onEnd = _onDragEnd
                  ..onCancel = _endDrag,
              ),
            },
            child: MouseRegion(
              hitTestBehavior: HitTestBehavior.deferToChild,
              cursor: _cursor,
              onHover: _onHover,
              child: CustomPaint(
                painter: FigureItemPainter(
                  items: items,
                  selected: selected,
                  dragged: _dragged,
                  showAll: widget.showAll,
                  pixelsPerMm: _pixelsPerMm,
                  tolerance: _tolerance,
                  handleTolerance: _handleTolerance,
                  color: colors.primary,
                  handleColor: colors.surface,
                  idleColor: colors.outline,
                ),
              ),
            ),
          ),
        ),
        for (final FigureItem item in items)
          if (item is FigureImageItem &&
              (statuses[item.source] == FigureSourceStatus.missing ||
                  statuses[item.source] == FigureSourceStatus.changed))
            Positioned(
              left: item.box.left * _pixelsPerMm + SeguiSpacing.xs,
              top: item.box.top * _pixelsPerMm + SeguiSpacing.xs,
              child: IgnorePointer(
                child: Icon(
                  Icons.warning_amber_rounded,
                  semanticLabel: 'Source file changed or missing',
                  size: SeguiControlSize.iconSmall,
                  color: colors.error,
                ),
              ),
            ),
        if (edited is FigureTextItem)
          Positioned(
            left: edited.box.left * _pixelsPerMm,
            top: edited.box.top * _pixelsPerMm,
            width: math.max(
              edited.box.width * _pixelsPerMm,
              SeguiContentWidth.figureThumbnail,
            ),
            child: FigureInlineText(
              key: ValueKey('figure-inline-text-$editing'),
              item: edited,
              fontSize: edited.sizePt * widget.scale,
              onDone: (text) {
                setState(() => _editing = null);
                if (text != null && text != edited.text) {
                  ref
                      .read(figureComposerProvider.notifier)
                      .updateItem(editing!, edited.copyWith(text: text));
                }
              },
            ),
          ),
      ],
    );
  }

  double get _pixelsPerMm => widget.scale / figureMmPerPt;

  // Fingers need more room than a pointer.
  double get _tolerance =>
      (isPhoneScreen(context) ? SeguiSpacing.lg : SeguiSpacing.sm) /
      _pixelsPerMm;

  double get _handleTolerance =>
      (isPhoneScreen(context) ? SeguiSpacing.xxl : SeguiSpacing.md) /
      _pixelsPerMm;

  List<FigureItem> get _items =>
      ref.read(figureComposerProvider).currentPage.items;

  // The selected item, or its handle, comes before the items above it.
  ({int index, FigureItemHandle? handle})? _grabbed(Offset point) {
    final FigureComposerState state = ref.read(figureComposerProvider);
    if (state.currentItem case final FigureItem item) {
      final int index = state.selectedItem!;
      final FigureItemHandle? handle =
          figureItemHandleAt(item, point, _handleTolerance);
      if (handle != null || hitsFigureItem(item, point, _tolerance)) {
        return (index: index, handle: handle);
      }
    }
    final int? index = figureItemAt(_items, point, _tolerance);
    return index == null ? null : (index: index, handle: null);
  }

  // One finger pans the page on phones, so only a selected item drags.
  bool _canDrag(Offset position) {
    final int? index = _grabbed(position / _pixelsPerMm)?.index;
    return index != null &&
        (!isPhoneScreen(context) ||
            index == ref.read(figureComposerProvider).selectedItem);
  }

  void _onTap(TapUpDetails details) {
    final int? index =
        figureItemAt(_items, details.localPosition / _pixelsPerMm, _tolerance);
    if (index == null) return;
    ref.read(figureComposerProvider.notifier).selectItem(index);
    final DateTime now = DateTime.now();
    final bool isDouble = _lastTap != null &&
        _lastTap!.index == index &&
        now.difference(_lastTap!.time) < kDoubleTapTimeout;
    _lastTap = isDouble ? null : (index: index, time: now);
    if (isDouble && _items[index] is FigureTextItem) {
      setState(() => _editing = index);
    }
  }

  void _onHover(PointerHoverEvent event) {
    final FigureItemHandle? handle =
        _grabbed(event.localPosition / _pixelsPerMm)?.handle;
    final MouseCursor cursor = switch (handle) {
      null => SystemMouseCursors.move,
      FigureItemHandle.topLeft ||
      FigureItemHandle.bottomRight =>
        SystemMouseCursors.resizeUpLeftDownRight,
      FigureItemHandle.topRight ||
      FigureItemHandle.bottomLeft =>
        SystemMouseCursors.resizeUpRightDownLeft,
      FigureItemHandle.top ||
      FigureItemHandle.bottom =>
        SystemMouseCursors.resizeUpDown,
      FigureItemHandle.left ||
      FigureItemHandle.right =>
        SystemMouseCursors.resizeLeftRight,
      FigureItemHandle.lineStart ||
      FigureItemHandle.lineEnd =>
        SystemMouseCursors.precise,
    };
    if (cursor != _cursor) setState(() => _cursor = cursor);
  }

  void _onDragStart(DragStartDetails details) {
    final Offset point = details.localPosition / _pixelsPerMm;
    final ({int index, FigureItemHandle? handle})? grabbed = _grabbed(point);
    if (grabbed == null) return;
    final FigureItem item = _items[grabbed.index];
    ref.read(figureComposerProvider.notifier).selectItem(grabbed.index);
    setState(() {
      _drag = (
        index: grabbed.index,
        item: item,
        handle: grabbed.handle,
        from: point,
      );
      _dragged = item;
    });
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final drag = _drag;
    if (drag == null) return;
    final Offset moved = details.localPosition / _pixelsPerMm - drag.from;
    final (double width, double height) =
        ref.read(figureComposerProvider).currentLayout.pageSizeMm;
    final Size page = Size(width, height);
    final FigureItemHandle? handle = drag.handle;
    setState(() {
      _dragged = handle == null
          ? drag.item.moveBy(moved).keptOn(page)
          : resizeFigureItem(
              drag.item,
              handle,
              handle.on(drag.item) + moved,
              page: page,
              isSnapped: HardwareKeyboard.instance.isShiftPressed,
            );
    });
  }

  // The recipe changes once, where the item is dropped.
  void _onDragEnd(DragEndDetails details) {
    final drag = _drag;
    final FigureItem? dropped = _dragged;
    _endDrag();
    if (drag == null || dropped == null) return;
    final List<FigureItem> items = _items;
    // Undo during the drag may have taken the item away.
    if (drag.index >= items.length || items[drag.index] != drag.item) return;
    ref.read(figureComposerProvider.notifier).updateItem(drag.index, dropped);
  }

  void _endDrag() => setState(() {
        _drag = null;
        _dragged = null;
      });
}

/// Drags an item by mouse, touch, or pen. A trackpad scrolls the page as
/// elsewhere.
class FigureItemPanRecognizer extends PanGestureRecognizer {
  FigureItemPanRecognizer()
      : super(supportedDevices: {
          PointerDeviceKind.mouse,
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
          PointerDeviceKind.unknown,
        });

  /// Whether a drag can start at a position on the page.
  bool Function(Offset position) canDrag = (_) => true;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      canDrag(event.localPosition) && super.isPointerAllowed(event);
}

/// Outlines the selected item with its handles, and the item dragged where
/// it would be dropped. The page drawing shows the items themselves.
class FigureItemPainter extends CustomPainter {
  const FigureItemPainter({
    required this.items,
    required this.selected,
    required this.dragged,
    required this.showAll,
    required this.pixelsPerMm,
    required this.tolerance,
    required this.handleTolerance,
    required this.color,
    required this.handleColor,
    required this.idleColor,
  });

  final List<FigureItem> items;
  final int? selected;
  final FigureItem? dragged;
  final bool showAll;
  final double pixelsPerMm;

  /// Reach around items and handles, in millimeters.
  final double tolerance;
  final double handleTolerance;
  final Color color;
  final Color handleColor;
  final Color idleColor;

  @override
  void paint(Canvas canvas, Size size) {
    final int? selected = this.selected;
    if (showAll) {
      for (final (int i, FigureItem item) in items.indexed) {
        if (i != selected) _outline(canvas, item, idleColor, SeguiStroke.thin);
      }
    }
    if (selected == null) return;
    final FigureItem item = dragged ?? items[selected];
    _outline(canvas, item, color, SeguiStroke.thin);
    final Paint fill = Paint()..color = handleColor;
    final Paint border = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = SeguiStroke.regular;
    for (final FigureItemHandle handle in FigureItemHandle.of(item)) {
      final Offset center = handle.on(item) * pixelsPerMm;
      canvas
        ..drawCircle(center, SeguiSpacing.xs, fill)
        ..drawCircle(center, SeguiSpacing.xs, border);
    }
  }

  @override
  bool hitTest(Offset position) {
    final Offset point = position / pixelsPerMm;
    final int? selected = this.selected;
    return figureItemAt(items, point, tolerance) != null ||
        (selected != null &&
            figureItemHandleAt(items[selected], point, handleTolerance) !=
                null);
  }

  @override
  bool shouldRepaint(FigureItemPainter oldDelegate) =>
      oldDelegate.items != items ||
      oldDelegate.selected != selected ||
      oldDelegate.dragged != dragged ||
      oldDelegate.showAll != showAll ||
      oldDelegate.pixelsPerMm != pixelsPerMm ||
      oldDelegate.color != color ||
      oldDelegate.handleColor != handleColor ||
      oldDelegate.idleColor != idleColor;

  void _outline(Canvas canvas, FigureItem item, Color color, double width) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    switch (item) {
      case FigureLineItem():
        canvas.drawLine(
          item.start * pixelsPerMm,
          item.end * pixelsPerMm,
          paint,
        );
      case FigureBoxItem(:final Rect box):
        canvas.drawRect(
          Rect.fromLTRB(
            box.left * pixelsPerMm,
            box.top * pixelsPerMm,
            box.right * pixelsPerMm,
            box.bottom * pixelsPerMm,
          ),
          paint,
        );
    }
  }
}

/// Text typed on the page. A tap elsewhere keeps it; Escape drops the edit.
class FigureInlineText extends StatefulWidget {
  const FigureInlineText({
    super.key,
    required this.item,
    required this.fontSize,
    required this.onDone,
  });

  final FigureTextItem item;

  /// Size of the text on screen.
  final double fontSize;

  /// Called with the text kept, or null when the edit is dropped.
  final ValueChanged<String?> onDone;

  @override
  State<FigureInlineText> createState() => _FigureInlineTextState();
}

class _FigureInlineTextState extends State<FigureInlineText> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.item.text);
  // The composer holds the focus, which autofocus would leave there.
  final FocusNode _focus = FocusNode()..requestFocus();
  bool _isDone = false;

  @override
  void initState() {
    super.initState();
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double least = theme.textTheme.bodySmall?.fontSize ?? 12;
    return Material(
      elevation: SeguiElevation.medium,
      color: theme.colorScheme.surface,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => _finish(null),
        },
        child: TextField(
          controller: _controller,
          focusNode: _focus,
          maxLines: null,
          textAlign: switch (widget.item.align) {
            FigureTextAlign.left => TextAlign.left,
            FigureTextAlign.center => TextAlign.center,
            FigureTextAlign.right => TextAlign.right,
          },
          // Small text stays readable while typing.
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: math.max(widget.fontSize, least),
            fontWeight: widget.item.bold ? FontWeight.bold : null,
            fontStyle: widget.item.italic ? FontStyle.italic : null,
          ),
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'Text',
            border: OutlineInputBorder(),
          ),
          onTapOutside: (_) => _finish(_controller.text),
        ),
      ),
    );
  }

  void _finish(String? text) {
    if (_isDone) return;
    _isDone = true;
    widget.onDone(text);
  }
}
