import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/providers/maf_view.dart';
import 'package:segui/services/viewers/maf.dart';
import 'package:segui/src/rust/api/maf_view.dart';
import 'package:segui/styles/design_tokens.dart';

/// Width of one overview bar, gap included.
const double _barWidth = 3;

/// Blocks along the reference, or in file order when blocks sit on several
/// references, as bars sized by score or sequence count. The bar holding
/// [current] is marked; tapping a bar opens its first block.
class MafOverviewStrip extends StatelessWidget {
  const MafOverviewStrip({
    super.key,
    required this.file,
    required this.current,
    required this.measure,
    required this.onJump,
    this.height = SeguiAlignmentLayout.overview,
  });

  final MafViewFile file;
  final int current;
  final MafOverviewMeasure measure;
  final ValueChanged<int> onJump;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle axis = theme.textTheme.labelSmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final int bins =
            (constraints.maxWidth / _barWidth).floor().clamp(1, 600);
        final MafOverview overview = file.overview(bins);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: SeguiSpacing.xxs,
          children: [
            Semantics(
              label: 'Blocks overview',
              child: GestureDetector(
                onTapUp: (details) {
                  final int bin = (details.localPosition.dx /
                          constraints.maxWidth *
                          overview.bins.length)
                      .floor()
                      .clamp(0, overview.bins.length - 1);
                  onJump(overview.bins[bin].firstBlock);
                },
                child: SizedBox(
                  height: height,
                  child: CustomPaint(
                    painter: _OverviewPainter(
                      bins: overview.bins,
                      current: file.binOf(current, overview.bins.length),
                      measure: measure,
                      sequenceCount: file.summary.species.length,
                      bar: theme.colorScheme.primary.withValues(alpha: 0.4),
                      currentBar: theme.colorScheme.primary,
                      track: theme.colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final String label in _axisLabels(overview))
                  Text(label, style: axis),
              ],
            ),
          ],
        );
      },
    );
  }

  List<String> _axisLabels(MafOverview overview) {
    if (overview.isByPosition) {
      final NumberFormat format = NumberFormat('#,###');
      final int start = overview.start.toInt();
      final int end = overview.end.toInt();
      return [
        '${file.summary.reference ?? ''}:${format.format(start + 1)}',
        format.format(start + (end - start) ~/ 2),
        format.format(end),
      ];
    }
    return [
      'Block 1',
      'Block ${NumberFormat('#,###').format(file.blockCount)}'
    ];
  }
}

/// A length in bases, such as `812 bp`, `34.5 kb`, or `25.4 Mb`.
String formatBases(int bases) {
  if (bases >= 1000000) return '${(bases / 1000000).toStringAsFixed(1)} Mb';
  if (bases >= 1000) return '${(bases / 1000).toStringAsFixed(1)} kb';
  return '$bases bp';
}

class _OverviewPainter extends CustomPainter {
  _OverviewPainter({
    required this.bins,
    required this.current,
    required this.measure,
    required this.sequenceCount,
    required this.bar,
    required this.currentBar,
    required this.track,
  });

  final List<MafOverviewBin> bins;
  final int current;
  final MafOverviewMeasure measure;
  final int sequenceCount;
  final Color bar;
  final Color currentBar;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(SeguiRadius.xs),
      ),
      Paint()..color = track,
    );
    final double width = size.width / bins.length;
    final double top = _top();
    final Paint fill = Paint();
    for (int i = 0; i < bins.length; i++) {
      final MafOverviewBin bin = bins[i];
      if (bin.blockCount == 0) continue;
      final double share =
          top == 0 ? 1.0 : (_value(bin) / top).clamp(0.08, 1.0);
      final double height = size.height * share;
      fill.color = i == current ? currentBar : bar;
      canvas.drawRect(
        Rect.fromLTWH(
          i * width,
          size.height - height,
          (width - 1).clamp(1.0, double.infinity),
          height,
        ),
        fill,
      );
    }
    // A full-height mark, so the current block shows among tall bars.
    if (current >= 0 && current < bins.length) {
      final double markWidth = width < SeguiStroke.thick
          ? SeguiStroke.thick
          : (width - 1).clamp(1.0, double.infinity);
      fill.color = currentBar;
      canvas.drawRect(
        Rect.fromLTWH(
          current * width + (width - markWidth) / 2,
          0,
          markWidth,
          size.height,
        ),
        fill,
      );
    }
  }

  double _value(MafOverviewBin bin) => switch (measure) {
        MafOverviewMeasure.score =>
          (bin.maxScore ?? 0).clamp(0, double.infinity),
        MafOverviewMeasure.species => bin.maxSequences.toDouble(),
      };

  // Tallest bar's value, or zero when no block has a positive score, which
  // draws every block at full height.
  double _top() {
    if (measure == MafOverviewMeasure.species) {
      return sequenceCount.clamp(1, 1 << 30).toDouble();
    }
    double top = 0;
    for (final MafOverviewBin bin in bins) {
      top = top > (bin.maxScore ?? 0) ? top : (bin.maxScore ?? 0);
    }
    return top;
  }

  @override
  bool shouldRepaint(covariant _OverviewPainter old) =>
      old.bins != bins ||
      old.current != current ||
      old.measure != measure ||
      old.bar != bar ||
      old.currentBar != currentBar;
}
