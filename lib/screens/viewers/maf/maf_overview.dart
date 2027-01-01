import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/providers/maf_view.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/viewers/maf.dart';
import 'package:segui/services/viewers/maf_overview_figure.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/maf_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:segui/styles/segui_icons.dart';

/// Width of one overview bar, gap included.
const double _barWidth = 3;
const int _maxHeatmapRows = 64;

final NumberFormat _axisFormat = NumberFormat('#,###');

/// Blocks along the reference, or in file order when blocks sit on several
/// references, as bars sized by the chosen overview measure or a species
/// presence heatmap. The bar holding [current] is marked; tapping or
/// dragging across the strip jumps to that bin's first block.
class MafOverviewStrip extends StatefulWidget {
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
  State<MafOverviewStrip> createState() => _MafOverviewStripState();
}

class _MafOverviewStripState extends State<MafOverviewStrip> {
  ui.Image? _presenceImage;
  SeguiColors? _colors;
  int _lastBins = 0;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final SeguiColors colors = SeguiColors.of(context);
    if (!identical(colors, _colors)) {
      _colors = colors;
      if (widget.measure == MafOverviewMeasure.presence && _lastBins > 0) {
        _buildPresence(_lastBins);
      }
    }
  }

  @override
  void didUpdateWidget(MafOverviewStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.file, widget.file) ||
        oldWidget.measure != widget.measure) {
      if (widget.measure == MafOverviewMeasure.presence && _lastBins > 0) {
        _buildPresence(_lastBins);
      }
    }
  }

  @override
  void dispose() {
    _presenceImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle axis = theme.textTheme.labelSmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final int sequenceCap = math.max(
      widget.file.summary.maxSequences,
      widget.file.summary.species.length,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final int bins =
            (constraints.maxWidth / _barWidth).floor().clamp(1, 600);
        if (bins != _lastBins) {
          _lastBins = bins;
          if (widget.measure == MafOverviewMeasure.presence) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _lastBins == bins) _buildPresence(bins);
            });
          }
        }
        final MafOverview overview = widget.file.overview(bins);
        void jumpAt(double dx) {
          if (constraints.maxWidth <= 0) return;
          final int bin = (dx / constraints.maxWidth * overview.bins.length)
              .floor()
              .clamp(0, overview.bins.length - 1);
          widget.onJump(overview.bins[bin].firstBlock);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: SeguiSpacing.xxs,
          children: [
            Semantics(
              label: 'Blocks overview',
              child: GestureDetector(
                onTapDown: (d) => jumpAt(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => jumpAt(d.localPosition.dx),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(SeguiRadius.xs),
                  child: SizedBox(
                    height: widget.height,
                    child: CustomPaint(
                      painter: _OverviewPainter(
                        overview: overview,
                        current: widget.file
                            .binOf(widget.current, overview.bins.length),
                        measure: widget.measure,
                        sequenceCount: sequenceCap,
                        presenceImage:
                            widget.measure == MafOverviewMeasure.presence
                                ? _presenceImage
                                : null,
                        bar: theme.colorScheme.primary.withValues(alpha: 0.4),
                        currentBar: theme.colorScheme.primary,
                        track: theme.colorScheme.surfaceContainerHighest,
                      ),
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

  Future<void> _buildPresence(int bins) async {
    final int generation = ++_generation;
    final int totalSpecies = widget.file.summary.species.length;
    if (totalSpecies == 0 || widget.file.blockCount == 0) return;
    final int rowBins = math.min(totalSpecies, _maxHeatmapRows);
    final Float32List grid = await widget.file.handle.speciesGrid(
      speciesBins: rowBins,
      siteBins: bins,
    );
    if (!mounted || generation != _generation) return;
    if (grid.length != rowBins * bins) return;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final SeguiColors colors = _colors ?? SeguiColors.of(context);
    final Uint8List pixels = Uint8List(bins * rowBins * 4);
    for (int y = 0; y < rowBins; y++) {
      for (int x = 0; x < bins; x++) {
        final double share = grid[y * bins + x];
        final Color color = colors.heatmapAt(share) ??
            Color.lerp(scheme.surfaceContainerLow, scheme.primary, share)!;
        final int argb = color.toARGB32();
        final int i = (y * bins + x) * 4;
        pixels[i] = (argb >> 16) & 0xFF;
        pixels[i + 1] = (argb >> 8) & 0xFF;
        pixels[i + 2] = argb & 0xFF;
        pixels[i + 3] = 0xFF;
      }
    }
    ui.decodeImageFromPixels(pixels, bins, rowBins, ui.PixelFormat.rgba8888,
        (image) {
      if (!mounted || generation != _generation) {
        image.dispose();
        return;
      }
      setState(() {
        _presenceImage?.dispose();
        _presenceImage = image;
      });
    });
  }

  List<String> _axisLabels(MafOverview overview) {
    if (overview.isByPosition) {
      final int start = overview.start.toInt();
      final int end = overview.end.toInt();
      return [
        '${widget.file.summary.reference ?? ''}:${_axisFormat.format(start + 1)}',
        _axisFormat.format(start + (end - start) ~/ 2),
        _axisFormat.format(end),
      ];
    }
    return ['Block 1', 'Block ${_axisFormat.format(widget.file.blockCount)}'];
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
    required this.overview,
    required this.current,
    required this.measure,
    required this.sequenceCount,
    required this.presenceImage,
    required this.bar,
    required this.currentBar,
    required this.track,
  });

  final MafOverview overview;
  final int current;
  final MafOverviewMeasure measure;
  final int sequenceCount;
  final ui.Image? presenceImage;
  final Color bar;
  final Color currentBar;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final List<MafOverviewBin> bins = overview.bins;
    canvas.drawRect(Offset.zero & size, Paint()..color = track);
    if (bins.isEmpty) return;
    final double width = size.width / bins.length;
    final Paint fill = Paint();

    if (measure == MafOverviewMeasure.presence) {
      final ui.Image? image = presenceImage;
      if (image != null) {
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          Offset.zero & size,
          Paint()..filterQuality = FilterQuality.none,
        );
      }
    } else {
      final double minScore = overview.minScore ?? 0;
      final double maxScore = overview.maxScore ?? 0;
      final bool hasNegative = minScore < 0;
      final double scoreSpan = math.max(0.0, maxScore - minScore);
      final double top = _top(bins, hasNegative, scoreSpan);
      for (int i = 0; i < bins.length; i++) {
        final MafOverviewBin bin = bins[i];
        if (bin.blockCount == 0) continue;
        final double raw = _value(bin, minScore, hasNegative, scoreSpan);
        final double share = top == 0 ? 1.0 : (raw / top).clamp(0.08, 1.0);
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
    }
    // A full-height mark, so the current block shows among tall bars or heatmap.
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

  double _value(
    MafOverviewBin bin,
    double minScore,
    bool hasNegative,
    double scoreSpan,
  ) {
    return switch (measure) {
      MafOverviewMeasure.score => () {
          final double? score = bin.maxScore;
          if (score == null) return 0.0;
          if (hasNegative) {
            return scoreSpan > 0 ? (score - minScore) / scoreSpan : 1.0;
          }
          return math.max(0.0, score);
        }(),
      MafOverviewMeasure.species => bin.maxSequences.toDouble(),
      MafOverviewMeasure.coverage => bin.alignedBases.toDouble(),
      MafOverviewMeasure.density => bin.blockCount.toDouble(),
      MafOverviewMeasure.gaps => bin.gapFraction,
      MafOverviewMeasure.inversions =>
        bin.reverseBlocks / math.max(1, bin.blockCount),
      MafOverviewMeasure.presence => 0.0,
    };
  }

  // Tallest bar's value, or zero when no block has a positive score, which
  // draws every block at full height.
  double _top(List<MafOverviewBin> bins, bool hasNegative, double scoreSpan) {
    return switch (measure) {
      MafOverviewMeasure.score => hasNegative
          ? 1.0
          : bins.fold(0.0, (top, b) => math.max(top, b.maxScore ?? 0.0)),
      MafOverviewMeasure.species => math.max(1, sequenceCount).toDouble(),
      MafOverviewMeasure.coverage =>
        bins.fold(0.0, (top, b) => math.max(top, b.alignedBases.toDouble())),
      MafOverviewMeasure.density =>
        bins.fold(0.0, (top, b) => math.max(top, b.blockCount.toDouble())),
      MafOverviewMeasure.gaps ||
      MafOverviewMeasure.inversions ||
      MafOverviewMeasure.presence =>
        1.0,
    };
  }

  @override
  bool shouldRepaint(covariant _OverviewPainter old) =>
      old.overview != overview ||
      old.current != current ||
      old.measure != measure ||
      old.sequenceCount != sequenceCount ||
      old.presenceImage != presenceImage ||
      old.bar != bar ||
      old.currentBar != currentBar ||
      old.track != track;
}

/// Adds the overview bars to the composer as a chart: an icon button in the
/// toolbar, or a list row in the phone settings sheet that closes the sheet
/// once the chart is added.
class MafOverviewFigureButton extends ConsumerWidget {
  const MafOverviewFigureButton({
    super.key,
    required this.file,
    this.isSheet = false,
  });

  final MafViewFile file;
  final bool isSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MafOverviewMeasure measure =
        ref.watch(mafViewSettingsProvider.select((s) => s.overview));
    final bool canAdd = file.blockCount > 0 && isMafOverviewGraph(measure);
    if (isSheet) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        enabled: canAdd,
        leading: const Icon(SeguiIcons.composerAddOutlined),
        title: const Text('Add overview to composer'),
        subtitle: canAdd ? null : const Text('Select a bar overview'),
        onTap: () async {
          final NavigatorState navigator = Navigator.of(context);
          await _add(context, ref, measure);
          if (context.mounted) navigator.pop();
        },
      );
    }
    return IconButton(
      key: const ValueKey('maf-overview-figure'),
      tooltip: canAdd
          ? 'Add overview to composer'
          : 'Add overview to composer · select a bar overview',
      visualDensity: controlDensity(context),
      icon: const Icon(SeguiIcons.composerAddOutlined),
      onPressed: canAdd ? () => _add(context, ref, measure) : null,
    );
  }

  Future<void> _add(
    BuildContext context,
    WidgetRef ref,
    MafOverviewMeasure measure,
  ) async {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final NavigatorState navigator = Navigator.of(context);
    final SeguiColors colors = SeguiColors.of(context);
    final FigureChart? chart = mafOverviewFigure(
      overview: file.handle.overview(bins: mafOverviewFigureBins),
      measure: measure,
      blockCount: file.blockCount,
      title: measure.label,
      color: colors.seriesAt(0).toARGB32(),
      reference: file.summary.reference,
    );
    if (chart == null) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('No overview bars to add')),
      );
      return;
    }
    final ({String? source, String? error}) result = await chartFigureSourceFor(
      reportPath: file.path,
      report: 'maf-overview',
      chart: chart,
      palette: ref.read(chartPaletteProvider),
      colors: colors,
    );
    if (!context.mounted) return;
    addToFigureTray(
      ref,
      messenger: messenger,
      navigator: navigator,
      json: result.source,
      error: result.error,
      isNew: true,
    );
  }
}
