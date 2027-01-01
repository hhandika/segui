import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/viewers/alignment/alignment_grid.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/alignment_edit.dart';
import 'package:segui/services/viewers/alignment_overview_figure.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:segui/styles/segui_icons.dart';

// Overview image size. One pixel samples one site and one taxon at most.
const int _maxImageWidth = 2048;
const int _maxImageHeight = 96;

/// Color of the sites to trim, apart from the stop codon bars.
Color _trimColorOf(BuildContext context, AlignmentOverviewMode mode) =>
    mode == AlignmentOverviewMode.stops
        ? SeguiColors.of(context).seriesAt(1)
        : Theme.of(context).colorScheme.error;

/// Minimap of the whole alignment: residues, a graph of the sites, missing
/// data, or stop codons, by [mode]. The outlined box is the part in
/// view; tap or drag to move it.
class AlignmentOverview extends StatefulWidget {
  const AlignmentOverview({
    super.key,
    required this.data,
    required this.rowOrder,
    required this.selectedRows,
    required this.siteRange,
    required this.cellSize,
    required this.rowHeight,
    required this.horizontalController,
    required this.verticalController,
    required this.onJump,
    this.mode = AlignmentOverviewMode.residues,
    this.codonSettings,
    this.trimSites = const SiteSelection(),
    this.height = SeguiAlignmentLayout.overview,
  });

  final AlignmentViewData data;

  /// Loaded sequence shown on each grid row, top to bottom.
  final List<int> rowOrder;

  /// Selected sequences keep their colors; the rest are dimmed.
  final Set<int> selectedRows;
  final AlignmentSiteRange siteRange;
  final double cellSize;
  final double rowHeight;
  final ScrollController horizontalController;
  final ScrollController verticalController;

  /// Called with the zero-based site and grid row under the pointer.
  final void Function(int site, int row) onJump;

  final AlignmentOverviewMode mode;

  /// Codon layout behind the stop codon graph.
  final AlignmentCodonSettings? codonSettings;

  /// Sites the trim panel would remove, highlighted over the overview.
  final SiteSelection trimSites;
  final double height;

  @override
  State<AlignmentOverview> createState() => _AlignmentOverviewState();
}

class _AlignmentOverviewState extends State<AlignmentOverview> {
  ui.Image? _image;
  // Site statistics behind the site graphs.
  List<AlignmentWindowStat> _profile = const [];
  // Stop codons per run of sites, for the stop codon graph.
  Uint32List _stops = Uint32List(0);
  SeguiColors? _colors;
  // Share of sites to trim per run of sites, kept while scrolling repaints.
  List<double> _trimShares = const [];
  // Bumped per build, so a slower earlier sample is dropped.
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final SeguiColors colors = SeguiColors.of(context);
    if (!identical(colors, _colors)) {
      _colors = colors;
      _build();
    }
  }

  @override
  void didUpdateWidget(AlignmentOverview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.data, widget.data) ||
        !identical(oldWidget.rowOrder, widget.rowOrder) ||
        !identical(oldWidget.selectedRows, widget.selectedRows) ||
        oldWidget.mode != widget.mode ||
        oldWidget.codonSettings != widget.codonSettings) {
      _build();
    }
    if (!identical(oldWidget.data, widget.data) ||
        !identical(oldWidget.trimSites, widget.trimSites)) {
      _trimShares = const [];
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final List<Color> series = SeguiColors.of(context).series;
    final bool isProfile = widget.mode.isSiteGraph;
    final bool isGraph =
        isProfile || widget.mode == AlignmentOverviewMode.stops;
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) => GestureDetector(
          onTapDown: (d) => _jump(d.localPosition, constraints.biggest),
          onPanUpdate: (d) => _jump(d.localPosition, constraints.biggest),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(SeguiRadius.xs),
            child: CustomPaint(
              size: constraints.biggest,
              painter: _OverviewPainter(
                image: isGraph ? null : _image,
                mode: widget.mode,
                profile: isProfile ? _profile : const [],
                stops:
                    widget.mode == AlignmentOverviewMode.stops ? _stops : null,
                stopColor: colors.error,
                trimShares: _trimSharesFor(constraints.maxWidth),
                trimColor: _trimColorOf(context, widget.mode),
                barColor: series[0],
                accentBarColor: series[1],
                data: widget.data,
                rowCount: widget.rowOrder.length,
                siteRange: widget.siteRange,
                cellSize: widget.cellSize,
                rowHeight: widget.rowHeight,
                horizontalController: widget.horizontalController,
                verticalController: widget.verticalController,
                background: colors.surfaceContainerLow,
                frame: colors.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // One run per pixel at most, so the highlight has no seams.
  List<double> _trimSharesFor(double width) {
    if (widget.trimSites.isEmpty) return const [];
    final int length = widget.data.length;
    final int bins = math.min(length, width.floor());
    if (_trimShares.length != bins) {
      _trimShares = widget.trimSites.sharesOf(length, bins);
    }
    return _trimShares;
  }

  void _jump(Offset position, Size size) {
    final AlignmentViewData data = widget.data;
    final int rows = widget.rowOrder.length;
    if (data.length == 0 || rows == 0) return;
    final int site = (position.dx / size.width * data.length)
        .floor()
        .clamp(0, data.length - 1);
    final int row =
        (position.dy / size.height * rows).floor().clamp(0, rows - 1);
    widget.onJump(site, row);
  }

  // Fetches what the mode draws, dropping results of earlier builds.
  Future<void> _build() async {
    final int generation = ++_generation;
    switch (widget.mode) {
      case AlignmentOverviewMode.residues:
        await _buildResidueImage(generation);
      case AlignmentOverviewMode.missing:
        await _buildMissingImage(generation);
      case AlignmentOverviewMode.occupancy:
      case AlignmentOverviewMode.variable:
      case AlignmentOverviewMode.entropy:
      case AlignmentOverviewMode.gc:
      case AlignmentOverviewMode.ambiguous:
        await _buildProfile(generation);
      case AlignmentOverviewMode.stops:
        await _buildStops(generation);
    }
  }

  Future<void> _buildStops(int generation) async {
    final AlignmentViewData data = widget.data;
    final AlignmentCodonSettings? settings = widget.codonSettings;
    if (data.length == 0 || settings == null || !data.isDna) {
      // Called before a build, which draws the empty graph.
      _stops = Uint32List(0);
      return;
    }
    final int bins =
        data.length < _maxImageWidth ? data.length : _maxImageWidth;
    final Uint32List stops = await data.residues.stopProfile(settings, bins);
    if (!mounted || generation != _generation) return;
    setState(() => _stops = stops);
  }

  Future<void> _buildProfile(int generation) async {
    final AlignmentViewData data = widget.data;
    if (data.length == 0) return;
    final int bins =
        data.length < _maxImageWidth ? data.length : _maxImageWidth;
    final List<AlignmentWindowStat> profile =
        await data.residues.siteProfile(bins);
    if (!mounted || generation != _generation) return;
    setState(() => _profile = profile);
  }

  // Share of cells with data, one pixel row per taxon when they fit, else
  // per run of taxa in file order.
  Future<void> _buildMissingImage(int generation) async {
    final AlignmentViewData data = widget.data;
    final List<int> order = widget.rowOrder;
    final int rows = order.length;
    if (data.length == 0 || rows == 0) return;
    final int width =
        data.length < _maxImageWidth ? data.length : _maxImageWidth;
    final bool isPerTaxon = rows <= _maxImageHeight;
    final int height = isPerTaxon ? rows : _maxImageHeight;
    final Float32List grid = await data.residues.occupancyGrid(height, width);
    if (!mounted || generation != _generation) return;
    final int siteBins = height == 0 ? 0 : grid.length ~/ height;
    if (siteBins == 0) return;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final SeguiColors colors = _colors!;
    final Uint8List pixels = Uint8List(width * height * 4);
    for (int y = 0; y < height; y++) {
      final int bin = isPerTaxon ? order[y] : y;
      for (int x = 0; x < width; x++) {
        final double share = grid[bin * siteBins + x * siteBins ~/ width];
        final Color color = colors.heatmapAt(share) ??
            Color.lerp(scheme.surfaceContainerLow, scheme.primary, share)!;
        final int argb = color.toARGB32();
        final int i = (y * width + x) * 4;
        pixels[i] = (argb >> 16) & 0xFF;
        pixels[i + 1] = (argb >> 8) & 0xFF;
        pixels[i + 2] = argb & 0xFF;
        pixels[i + 3] = 0xFF;
      }
    }
    _decode(pixels, width, height, generation);
  }

  Future<void> _buildResidueImage(int generation) async {
    final AlignmentViewData data = widget.data;
    final List<int> order = widget.rowOrder;
    final Set<int> selected = widget.selectedRows;
    final int rows = order.length;
    if (data.length == 0 || rows == 0) return;
    final int width =
        data.length < _maxImageWidth ? data.length : _maxImageWidth;
    final int height = rows < _maxImageHeight ? rows : _maxImageHeight;
    final ResiduePalette palette = _colors!.residues(isDna: data.isDna);
    final List<int> sampled = [
      for (int y = 0; y < height; y++) order[y * rows ~/ height],
    ];
    final Uint8List codes = await data.residues.sample(sampled, width);
    if (!mounted || generation != _generation) return;
    final Map<int, int> rgba = {};
    final Uint8List pixels = Uint8List(width * height * 4);
    for (int y = 0; y < height; y++) {
      final int row = sampled[y];
      final bool isDimmed = selected.isNotEmpty && !selected.contains(row);
      for (int x = 0; x < width; x++) {
        final int code = codes[y * width + x];
        // Zero is past the row's end.
        if (code == 0) continue;
        final int i = (y * width + x) * 4;
        final int color = isDimmed
            ? palette.gap.toARGB32()
            : rgba.putIfAbsent(code, () => palette.colorOf(code).toARGB32());
        pixels[i] = (color >> 16) & 0xFF;
        pixels[i + 1] = (color >> 8) & 0xFF;
        pixels[i + 2] = color & 0xFF;
        pixels[i + 3] = 0xFF;
      }
    }
    _decode(pixels, width, height, generation);
  }

  void _decode(Uint8List pixels, int width, int height, int generation) {
    ui.decodeImageFromPixels(pixels, width, height, ui.PixelFormat.rgba8888,
        (image) {
      if (!mounted || generation != _generation) {
        image.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = image;
      });
    });
  }
}

class _OverviewPainter extends CustomPainter {
  _OverviewPainter({
    required this.image,
    required this.mode,
    required this.profile,
    required this.stops,
    required this.stopColor,
    required this.trimShares,
    required this.trimColor,
    required this.barColor,
    required this.accentBarColor,
    required this.data,
    required this.rowCount,
    required this.siteRange,
    required this.cellSize,
    required this.rowHeight,
    required this.horizontalController,
    required this.verticalController,
    required this.background,
    required this.frame,
  }) : super(
          repaint: Listenable.merge([horizontalController, verticalController]),
        );

  final ui.Image? image;
  final AlignmentOverviewMode mode;
  final List<AlignmentWindowStat> profile;

  /// Stop codons per run of sites, when the overview shows them.
  final Uint32List? stops;
  final Color stopColor;

  /// Share of sites to trim per run of sites, empty when not trimming.
  final List<double> trimShares;
  final Color trimColor;
  final Color barColor;

  /// Informative sites, drawn over the variable sites.
  final Color accentBarColor;
  final AlignmentViewData data;
  final int rowCount;
  final AlignmentSiteRange siteRange;
  final double cellSize;
  final double rowHeight;
  final ScrollController horizontalController;
  final ScrollController verticalController;
  final Color background;
  final Color frame;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..color = background);
    final ui.Image? image = this.image;
    if (image != null) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        bounds,
        Paint()..filterQuality = FilterQuality.none,
      );
    }
    _paintProfile(canvas, size);
    _paintStops(canvas, size);
    _paintTrimmed(canvas, size);
    if (data.length == 0 || rowCount == 0) return;
    final Rect view = Rect.fromLTRB(
      _fraction(_firstSite(), data.length) * size.width,
      _fraction(_offsetOf(verticalController) / rowHeight, rowCount) *
          size.height,
      _fraction(_firstSite() + _extentOf(horizontalController) / cellSize,
              data.length) *
          size.width,
      _fraction(
              (_offsetOf(verticalController) + _extentOf(verticalController)) /
                  rowHeight,
              rowCount) *
          size.height,
    );
    final Paint outline = Paint()
      ..color = frame
      ..style = PaintingStyle.stroke
      ..strokeWidth = SeguiStroke.regular;
    // Keep a sliver visible when the view is a tiny part of the alignment.
    final Rect visible = view.width < SeguiStroke.thick
        ? Rect.fromLTWH(view.left, view.top, SeguiStroke.thick, view.height)
        : view;
    canvas.drawRect(visible.deflate(SeguiStroke.thin), outline);
  }

  // Bars of the graphed statistic, with informative sites over variable
  // ones. Occupancy and GC content fill the height at 100%; the others are
  // scaled to the highest run.
  void _paintProfile(Canvas canvas, Size size) {
    if (profile.isEmpty) return;
    double scale = 1;
    if (mode != AlignmentOverviewMode.occupancy &&
        mode != AlignmentOverviewMode.gc) {
      scale = profile.fold(0.0, (m, s) => math.max(m, mode.valueOf(s) ?? 0));
      if (scale == 0) return;
    }
    final double barWidth = size.width / profile.length;
    final Paint bar = Paint()..color = barColor;
    final Paint accent = Paint()..color = accentBarColor;
    for (int i = 0; i < profile.length; i++) {
      final AlignmentWindowStat stat = profile[i];
      final double left = i * barWidth;
      void draw(double value, Paint paint) {
        final double height = (value / scale).clamp(0.0, 1.0) * size.height;
        canvas.drawRect(
          Rect.fromLTWH(left, size.height - height, barWidth, height),
          paint,
        );
      }

      draw(mode.valueOf(stat) ?? 0, bar);
      if (mode == AlignmentOverviewMode.variable) {
        draw(stat.informativeFraction, accent);
      }
    }
  }

  // Stop codon bars scaled to the run with the most.
  void _paintStops(Canvas canvas, Size size) {
    final Uint32List? stops = this.stops;
    if (stops == null || stops.isEmpty) return;
    final int most = stops.fold(0, (m, v) => v > m ? v : m);
    if (most == 0) return;
    final double barWidth = size.width / stops.length;
    final Paint bar = Paint()..color = stopColor;
    for (int i = 0; i < stops.length; i++) {
      if (stops[i] == 0) continue;
      // Any stop shows at least a sliver.
      final double height =
          (stops[i] / most * size.height).clamp(SeguiStroke.thick, size.height);
      canvas.drawRect(
        Rect.fromLTWH(i * barWidth, size.height - height,
            barWidth < 1 ? 1 : barWidth, height),
        bar,
      );
    }
  }

  // Fades the sites to trim behind a tint, with a solid band on top. Runs
  // that lose fewer sites are lighter.
  void _paintTrimmed(Canvas canvas, Size size) {
    if (trimShares.isEmpty) return;
    final double width = size.width / trimShares.length;
    final Color tint = Color.lerp(background, trimColor, 0.4)!;
    final Paint paint = Paint()..isAntiAlias = false;
    for (int i = 0; i < trimShares.length; i++) {
      final double share = trimShares[i];
      if (share == 0) continue;
      // Keeps a single site in a long run visible.
      final double strength = 0.35 + 0.65 * share;
      final double left = i * width;
      final double right = (i + 1) * width;
      canvas.drawRect(
        Rect.fromLTRB(left, 0, right, size.height),
        paint..color = tint.withValues(alpha: 0.75 * strength),
      );
      canvas.drawRect(
        Rect.fromLTRB(left, 0, right, SeguiAlignmentLayout.trimBand),
        paint..color = trimColor.withValues(alpha: strength),
      );
    }
  }

  double _firstSite() =>
      siteRange.start + _offsetOf(horizontalController) / cellSize;

  double _offsetOf(ScrollController c) => c.hasClients ? c.offset : 0;

  double _extentOf(ScrollController c) {
    if (!c.hasClients || !c.position.hasViewportDimension) return 0;
    return c.position.viewportDimension;
  }

  double _fraction(double value, int total) => (value / total).clamp(0, 1);

  @override
  bool shouldRepaint(_OverviewPainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.mode != mode ||
        !identical(oldDelegate.profile, profile) ||
        !identical(oldDelegate.stops, stops) ||
        oldDelegate.stopColor != stopColor ||
        !identical(oldDelegate.trimShares, trimShares) ||
        oldDelegate.trimColor != trimColor ||
        oldDelegate.barColor != barColor ||
        oldDelegate.accentBarColor != accentBarColor ||
        oldDelegate.data != data ||
        oldDelegate.rowCount != rowCount ||
        oldDelegate.siteRange != siteRange ||
        oldDelegate.cellSize != cellSize ||
        oldDelegate.rowHeight != rowHeight ||
        oldDelegate.background != background ||
        oldDelegate.frame != frame;
  }
}

/// Residue colors used by the grid and overview, and the key to the
/// overview graph for [overviewMode]: swatches for the bar graphs, a color
/// scale for the missing-data heatmap.
class AlignmentLegend extends StatelessWidget {
  const AlignmentLegend({
    super.key,
    required this.isDna,
    this.overviewMode = AlignmentOverviewMode.residues,
    this.isTranslated = false,
    this.isTrimming = false,
  });

  final bool isDna;
  final AlignmentOverviewMode overviewMode;

  /// Shows amino acid groups and stop codons for translated DNA.
  final bool isTranslated;

  /// Adds the highlight of sites to trim.
  final bool isTrimming;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SeguiColors seguiColors = SeguiColors.fromTheme(theme);
    final ResiduePalette palette =
        seguiColors.residues(isDna: isDna && !isTranslated);
    final AlignmentOverviewMode overview = overviewMode.supported(isDna: isDna);
    final Color stop = theme.colorScheme.error;
    final List<(String, Color)> overviewEntries = switch (overview) {
      AlignmentOverviewMode.residues ||
      AlignmentOverviewMode.missing =>
        const [],
      AlignmentOverviewMode.occupancy => [
          ('Taxa with data', seguiColors.series[0]),
        ],
      AlignmentOverviewMode.variable => [
          ('Variable', seguiColors.series[0]),
          ('Informative', seguiColors.series[1]),
        ],
      AlignmentOverviewMode.entropy => [
          ('Entropy (bits)', seguiColors.series[0]),
        ],
      AlignmentOverviewMode.gc => [('GC content', seguiColors.series[0])],
      AlignmentOverviewMode.ambiguous => [
          ('Ambiguous residues', seguiColors.series[0]),
        ],
      AlignmentOverviewMode.stops => [('Stop codons', stop)],
    };
    final bool isHeatmap = overview == AlignmentOverviewMode.missing;
    final bool hasOverviewKey =
        overviewEntries.isNotEmpty || isHeatmap || isTrimming;
    // Group names come from SEGUL with the colors.
    final List<(String, int)> entries = palette.groups;
    return Wrap(
      spacing: SeguiSpacing.lg,
      runSpacing: SeguiSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (String label, int code) in entries)
          _LegendItem(label: label, color: palette.colorOf(code)),
        if (isTranslated) _LegendItem(label: 'Stop', color: stop),
        _LegendItem(label: 'Gap', color: palette.gap),
        _LegendItem(label: 'Other', color: palette.fallback),
        if (hasOverviewKey)
          const SizedBox(
            height: SeguiAlignmentLayout.legendRow,
            child: VerticalDivider(width: SeguiStroke.thin),
          ),
        for (final (String label, Color color) in overviewEntries)
          _LegendItem(label: label, color: color),
        if (isHeatmap) const _HeatmapScale(),
        if (isTrimming)
          _LegendItem(
            label: 'To trim',
            color: _trimColorOf(context, overview),
          ),
      ],
    );
  }
}

/// Statistics of the whole alignment, below the site graphs.
class AlignmentTotalsLine extends ConsumerWidget {
  const AlignmentTotalsLine({super.key, required this.data});

  final AlignmentViewData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentTotals? totals =
        ref.watch(alignmentTotalsProvider(data)).value;
    if (totals == null) return const SizedBox.shrink();
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: SeguiSpacing.sm),
      child: Text(
        _describe(totals),
        style: theme.textTheme.labelSmall!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  String _describe(AlignmentTotals totals) {
    final double? gc = totals.gcFraction;
    return [
      'Missing ${_percent(totals.gapFraction)}',
      'Variable ${_percent(totals.variableFraction)}',
      'Informative ${_percent(totals.informativeFraction)}',
      'Complete ${_percent(totals.completeFraction)}',
      if (gc != null) 'GC ${_percent(gc)}',
      'Ambiguous ${_percent(totals.ambiguousFraction)}',
      'Entropy ${totals.meanEntropy.toStringAsFixed(2)} bits',
    ].join(' · ');
  }

  String _percent(double fraction) => '${(fraction * 100).toStringAsFixed(1)}%';
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: SeguiAlignmentLayout.legendRow,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: SeguiSpacing.md,
            height: SeguiSpacing.md,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(SeguiSpacing.xxs),
            ),
          ),
          const SizedBox(width: SeguiSpacing.xs),
          _LegendText(label),
        ],
      ),
    );
  }
}

/// Continuous key to the missing-data heatmap, from no data to all data.
class _HeatmapScale extends StatelessWidget {
  const _HeatmapScale();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final List<Color> colormap = SeguiColors.fromTheme(theme).heatmap;
    return SizedBox(
      height: SeguiAlignmentLayout.legendRow,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _LegendText('Data  0%'),
          const SizedBox(width: SeguiSpacing.xs),
          Container(
            key: const ValueKey('heatmap-scale'),
            width: SeguiAlignmentLayout.legendScale,
            height: SeguiSpacing.md,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(SeguiSpacing.xxs),
              // The same fallback as the overview before the colormap loads.
              gradient: LinearGradient(
                colors: colormap.length > 1
                    ? colormap
                    : [scheme.surfaceContainerLow, scheme.primary],
              ),
            ),
          ),
          const SizedBox(width: SeguiSpacing.xs),
          const _LegendText('100%'),
        ],
      ),
    );
  }
}

class _LegendText extends StatelessWidget {
  const _LegendText(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Text(
      label,
      style: theme.textTheme.labelSmall!.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Adds the overview graph to the composer: an icon button in the toolbar,
/// or a list row in the phone settings sheet that closes the sheet once
/// the graph is added.
class AlignmentOverviewFigureButton extends ConsumerWidget {
  const AlignmentOverviewFigureButton({
    super.key,
    required this.data,
    this.path,
    this.isSheet = false,
  });

  final AlignmentViewData data;

  /// The alignment file, recorded with the panel.
  final String? path;
  final bool isSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentOverviewMode rawMode =
        ref.watch(alignmentViewSettingsProvider.select((s) => s.overviewMode));
    final AlignmentOverviewMode mode =
        !data.isDna && rawMode == AlignmentOverviewMode.stops
            ? AlignmentOverviewMode.residues
            : rawMode;
    final bool canAdd = data.length > 0 && isAlignmentOverviewGraph(mode);
    if (isSheet) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        enabled: canAdd,
        leading: const Icon(SeguiIcons.composerAddOutlined),
        title: const Text('Add overview to composer'),
        subtitle: canAdd ? null : const Text('Select a graph overview'),
        onTap: () async {
          final NavigatorState navigator = Navigator.of(context);
          await _add(context, ref, mode);
          if (context.mounted) navigator.pop();
        },
      );
    }
    return IconButton(
      key: const ValueKey('alignment-overview-figure'),
      tooltip: canAdd
          ? 'Add overview to composer'
          : 'Add overview to composer · select a graph overview',
      visualDensity: controlDensity(context),
      icon: const Icon(SeguiIcons.composerAddOutlined),
      onPressed: canAdd ? () => _add(context, ref, mode) : null,
    );
  }

  // Draws the graph as a chart and adds it to the figure tray.
  Future<void> _add(
    BuildContext context,
    WidgetRef ref,
    AlignmentOverviewMode mode,
  ) async {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final NavigatorState navigator = Navigator.of(context);
    final SeguiColors colors = SeguiColors.of(context);
    final FigureChart? chart = await alignmentOverviewFigure(
      data: data,
      mode: mode,
      title: mode.label,
      colors: mode == AlignmentOverviewMode.stops
          ? [Theme.of(context).colorScheme.error.toARGB32()]
          : [colors.seriesAt(0).toARGB32(), colors.seriesAt(1).toARGB32()],
      codonSettings: ref.read(alignmentViewSettingsProvider).codonSettings,
    );
    if (!context.mounted) return;
    if (chart == null) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('No overview graph to add')),
      );
      return;
    }
    final ({String? source, String? error}) result = await chartFigureSourceFor(
      reportPath: path,
      report: 'alignment-overview',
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
