import 'package:material_ui/material_ui.dart';
import 'package:segui/styles/design_tokens.dart';

/// Spread of one metric on a line from its lowest to highest value, with
/// a band for one SD around the mean and marks at the median and mean.
class MetricRangeStrip extends StatelessWidget {
  const MetricRangeStrip({
    super.key,
    required this.min,
    required this.max,
    required this.mean,
    required this.median,
    required this.sd,
    required this.format,
  });

  final double min;
  final double max;
  final double mean;
  final double median;
  final double sd;
  final String Function(double value) format;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle labelStyle = theme.textTheme.labelSmall!.copyWith(
      color: colors.onSurfaceVariant,
    );
    if (!min.isFinite || !max.isFinite) {
      return Text('No defined pairs.', style: labelStyle);
    }
    final double span = max - min;
    double at(double value) =>
        span > 0 && value.isFinite ? ((value - min) / span).clamp(0, 1) : 0.5;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: SeguiControlSize.rangeStripHeight,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final double width = constraints.maxWidth;
              final double bandFrom = sd.isFinite ? at(mean - sd) : at(mean);
              final double bandTo = sd.isFinite ? at(mean + sd) : at(mean);
              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: SeguiStroke.regular,
                    color: colors.outlineVariant,
                  ),
                  Positioned(
                    left: bandFrom * width,
                    width: (bandTo - bandFrom) * width,
                    top: SeguiSpacing.sm,
                    bottom: SeguiSpacing.sm,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(SeguiRadius.sm),
                      ),
                    ),
                  ),
                  _Mark(
                    left: at(median) * width,
                    color: colors.tertiary,
                    tooltip: 'Median ${format(median)}',
                  ),
                  _Mark(
                    left: at(mean) * width,
                    color: colors.primary,
                    tooltip: 'Mean ${format(mean)}',
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: SeguiSpacing.xs),
        Row(
          children: [
            Text(format(min), style: labelStyle),
            Expanded(
              child: Text(
                'mean ${format(mean)} · median ${format(median)}'
                '${sd.isFinite ? ' · SD ${format(sd)}' : ''}',
                style: labelStyle,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(format(max), style: labelStyle),
          ],
        ),
      ],
    );
  }
}

/// A vertical tick at [left] pixels.
class _Mark extends StatelessWidget {
  const _Mark({required this.left, required this.color, required this.tooltip});

  final double left;
  final Color color;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left - SeguiStroke.thick / 2,
      top: 0,
      bottom: 0,
      child: Tooltip(
        message: tooltip,
        child: Container(width: SeguiStroke.thick, color: color),
      ),
    );
  }
}
