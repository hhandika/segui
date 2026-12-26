import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/report/resize_handle.dart';
import 'package:segui/styles/design_tokens.dart';

/// One horizontal bar per item for a metric, scaled to the largest value.
/// The open item is highlighted and kept in view, and a tap opens another.
/// Bars build only while visible, so long lists stay fast. A handle after
/// the names resizes their column.
class MetricBars extends StatefulWidget {
  const MetricBars({
    super.key,
    required this.nameLabel,
    required this.view,
    required this.open,
    required this.name,
    required this.value,
    required this.label,
    required this.format,
    required this.onSelected,
    this.exact,
    this.leading,
  });

  /// What the names are, such as "Taxon". Bars of the same kind of item
  /// share the width of the name column.
  final String nameLabel;

  /// Items in list order.
  final List<int> view;

  /// The open item.
  final int open;
  final String Function(int item) name;
  final double Function(int item) value;

  /// Name of the metric, for tooltips and screen readers.
  final String label;

  /// The value beside a bar.
  final String Function(double value) format;
  final ValueChanged<int> onSelected;

  /// The value in a bar's tooltip. [format] by default.
  final String Function(double value)? exact;

  /// A dot before an item's name, such as its status.
  final Widget Function(int item)? leading;

  @override
  State<MetricBars> createState() => _MetricBarsState();
}

class _MetricBarsState extends State<MetricBars> {
  static const double _rowExtent =
      SeguiChartLayout.barRow + 2 * SeguiSpacing.xxs;

  /// Row width besides the name, bar, and value columns: padding, gaps,
  /// the scrollbar lane, and a leading mark.
  static const double _rowChrome = 2 * SeguiSpacing.xs +
      SeguiSpacing.md +
      SeguiControlSize.scrollbarGutter +
      SeguiControlSize.indicator +
      SeguiSpacing.sm;

  final ScrollController _controller = ScrollController();

  /// Dragged width of the name column, kept while other views show. Null
  /// fits it to the screen.
  double? get _labelWidth =>
      PageStorage.maybeOf(context)?.readState(context, identifier: _widthKey)
          as double?;

  set _labelWidth(double? width) => setState(() {
        PageStorage.maybeOf(context)
            ?.writeState(context, width, identifier: _widthKey);
      });

  Object get _widthKey => ('metric-bars', widget.nameLabel);

  @override
  void didUpdateWidget(covariant MetricBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open != widget.open) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showOpen());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<int> view = widget.view;
    final double largest =
        view.map(widget.value).fold(0, (a, b) => b.isFinite && b > a ? b : a);
    return LayoutBuilder(builder: (context, constraints) {
      final double free =
          constraints.maxWidth - SeguiChartLayout.barValue - _rowChrome;
      final double widest = math.max(
        SeguiChartLayout.barLabelMin,
        free - SeguiChartLayout.barTrackResizedMin,
      );
      // Narrow screens shorten the name column so the bar keeps its room.
      final double labelWidth =
          _labelWidth?.clamp(SeguiChartLayout.barLabelMin, widest) ??
              (free - SeguiChartLayout.barTrackMin).clamp(
                SeguiChartLayout.barLabelMin,
                SeguiChartLayout.barLabel,
              );
      final double handleWidth = switch (Theme.of(context).platform) {
        TargetPlatform.android ||
        TargetPlatform.iOS =>
          SeguiTableLayout.touchResizeHandle,
        _ => SeguiTableLayout.resizeHandle,
      };
      final double leading = widget.leading == null
          ? 0
          : SeguiControlSize.indicator + SeguiSpacing.sm;
      final double gap =
          SeguiSpacing.xs + leading + labelWidth + SeguiSpacing.md / 2;
      return Stack(children: [
        Scrollbar(
          controller: _controller,
          child: ListView.builder(
            controller: _controller,
            padding: const EdgeInsets.only(
              right: SeguiControlSize.scrollbarGutter,
            ),
            itemExtent: _rowExtent,
            itemCount: view.length,
            itemBuilder: (context, position) {
              final int item = view[position];
              final double value = widget.value(item);
              return MetricBar(
                name: widget.name(item),
                value: value,
                largest: largest,
                label: widget.label,
                text: widget.format(value),
                exact: (widget.exact ?? widget.format)(value),
                leading: widget.leading?.call(item),
                isOpen: item == widget.open,
                labelWidth: labelWidth,
                onTap: () => widget.onSelected(item),
              );
            },
          ),
        ),
        Positioned(
          top: 0,
          left: gap - handleWidth / 2,
          width: handleWidth,
          height: math.min(constraints.maxHeight, view.length * _rowExtent),
          child: ColumnResizeHandle(
            label: 'name',
            behavior: HitTestBehavior.translucent,
            onResize: (delta) => _labelWidth = (labelWidth + delta)
                .clamp(SeguiChartLayout.barLabelMin, widest),
            onReset: () => _labelWidth = null,
          ),
        ),
      ]);
    });
  }

  /// Scrolls the open item into view.
  void _showOpen() {
    final int position = widget.view.indexOf(widget.open);
    if (position < 0 || !_controller.hasClients) return;
    final ScrollPosition scroll = _controller.position;
    final double offset = position * _rowExtent;
    if (offset < scroll.pixels ||
        offset + _rowExtent > scroll.pixels + scroll.viewportDimension) {
      _controller.jumpTo(offset.clamp(0, scroll.maxScrollExtent));
    }
  }
}

class MetricBar extends StatelessWidget {
  const MetricBar({
    super.key,
    required this.name,
    required this.value,
    required this.largest,
    required this.label,
    required this.text,
    required this.exact,
    required this.isOpen,
    required this.onTap,
    this.leading,
    this.labelWidth = SeguiChartLayout.barLabel,
  });

  final String name;
  final double value;
  final double largest;

  /// Name of the metric.
  final String label;

  /// The value beside the bar and in its tooltip.
  final String text;
  final String exact;
  final bool isOpen;
  final VoidCallback onTap;
  final Widget? leading;

  /// Width of the name column.
  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle? nameStyle = theme.textTheme.bodySmall?.copyWith(
      color: isOpen ? colors.primary : null,
      fontWeight: isOpen ? FontWeight.w600 : null,
    );
    return Semantics(
      selected: isOpen,
      button: true,
      label: '$name, $label $text',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SeguiRadius.xs),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SeguiSpacing.xs,
            vertical: SeguiSpacing.xxs,
          ),
          child: SizedBox(
            height: SeguiChartLayout.barRow,
            child: Row(
              children: [
                if (leading != null) ...[
                  SizedBox(width: SeguiControlSize.indicator, child: leading),
                  const SizedBox(width: SeguiSpacing.sm),
                ],
                SizedBox(
                  width: labelWidth,
                  child: Text(
                    name,
                    style: nameStyle,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: SeguiSpacing.md),
                Expanded(
                  child: Tooltip(
                    message: '$label: $exact',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(SeguiRadius.xs),
                      child: Container(
                        height: SeguiChartLayout.barThickness,
                        color: colors.surfaceContainerHighest,
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: largest > 0 && value.isFinite
                              ? (value / largest).clamp(0, 1)
                              : 0,
                          heightFactor: 1,
                          // Rounded at its value end too, like chart bars.
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: isOpen
                                  ? colors.primary
                                  : colors.primary.withValues(alpha: 0.4),
                              borderRadius:
                                  BorderRadius.circular(SeguiRadius.xs),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: SeguiChartLayout.barValue,
                  child: Text(
                    text,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.labelMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
