import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:url_launcher/url_launcher.dart';

/// Geologic timescale bands under a dated tree, one row per division,
/// following the canvas's horizontal scroll. Tapping a band names it.
class TreeTimescaleBand extends ConsumerWidget {
  const TreeTimescaleBand({
    super.key,
    required this.controller,
    required this.horizontal,
    required this.nameWidth,
    this.markColumns = const [],
  });

  final TreeViewController controller;
  final ScrollController horizontal;
  final double nameWidth;

  /// Clade bar columns after the names, as [treeMarkColumns] gives them.
  final List<double> markColumns;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only dated trees read the timescale.
    final double? ageTop = treeAgeTop(controller);
    if (ageTop == null) return const SizedBox.shrink();
    final TimescaleSettings settings = ref.watch(timescaleSettingsProvider);
    final TimescaleChart? chart = ref.watch(timescaleChartProvider).value;
    if (chart == null || !settings.show) return const SizedBox.shrink();
    final ThemeData theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final TreeGeometry geometry = TreeGeometry(
          controller: controller,
          viewportWidth: constraints.maxWidth,
          nameWidth: nameWidth,
          markColumns: markColumns,
        );
        return ListenableBuilder(
          listenable: horizontal,
          builder: (context, _) {
            final double left = horizontal.hasClients ? horizontal.offset : 0;
            final List<List<TimescaleBand>> rows = timescaleRows(
              chart.bands(
                theme: settings.theme,
                ranks: settings.ranks,
                ages: settings.ages(ageTop),
                xMin: geometry.scale.toValue(left),
                xMax: geometry.scale.toValue(left + constraints.maxWidth),
                width: geometry.treeWidth,
                minWidth: timescaleMinBandWidth,
              ),
            );
            if (rows.isEmpty) return const SizedBox.shrink();
            final double height = rows.length * SeguiTreeLayout.timescaleRow;
            final _TimescalePainter painter = _TimescalePainter(
              rows: rows,
              scale: geometry.scale,
              left: left,
              textStyle: theme.textTheme.labelSmall!,
              textScaler: MediaQuery.textScalerOf(context),
            );
            return SizedBox(
              height: height,
              child: Stack(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) => showTimescaleBand(
                        context, painter.bandAt(details.localPosition)),
                    child: CustomPaint(
                      size: Size(constraints.maxWidth, height),
                      painter: painter,
                    ),
                  ),
                  Positioned(
                    right: SeguiSpacing.xxs,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: TimescaleCitationButton(chart: chart),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Names the tapped [band] and its ages in a snack bar.
void showTimescaleBand(BuildContext context, TimescaleBand? band) {
  if (band == null) return;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        '${band.name}, ${timescaleRankLabel(rank: band.rank)}: '
        '${formatMa(band.startMa)} to ${formatMa(band.endMa)} Ma',
      ),
    ),
  );
}

class _TimescalePainter extends CustomPainter {
  _TimescalePainter({
    required this.rows,
    required this.scale,
    required this.left,
    required this.textStyle,
    required this.textScaler,
  });

  final List<List<TimescaleBand>> rows;
  final TreeScaleMap scale;

  /// Horizontal scroll offset of the canvas.
  final double left;
  final TextStyle textStyle;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    const double rowHeight = SeguiTreeLayout.timescaleRow;
    for (int r = 0; r < rows.length; r++) {
      final double top = r * rowHeight;
      for (final TimescaleBand band in rows[r]) {
        final Rect rect = _rect(band, top);
        canvas.drawRect(rect, Paint()..color = Color(band.fill));
        final double room = rect.width - SeguiSpacing.xs;
        if (room < SeguiSpacing.md) continue;
        final TextPainter label = TextPainter(
          text: TextSpan(
            text: band.name,
            style: textStyle.copyWith(color: Color(band.text)),
          ),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: room);
        label.paint(
          canvas,
          Offset(
            rect.center.dx - label.width / 2,
            top + (rowHeight - label.height) / 2,
          ),
        );
        label.dispose();
      }
    }
  }

  /// The band under [position], if any.
  TimescaleBand? bandAt(Offset position) {
    final int r = position.dy ~/ SeguiTreeLayout.timescaleRow;
    if (r < 0 || r >= rows.length) return null;
    final double top = r * SeguiTreeLayout.timescaleRow;
    for (final TimescaleBand band in rows[r]) {
      if (_rect(band, top).contains(position)) return band;
    }
    return null;
  }

  Rect _rect(TimescaleBand band, double top) => Rect.fromLTRB(
        scale.toPixel(band.fromX) - left,
        top,
        scale.toPixel(band.toX) - left,
        top + SeguiTreeLayout.timescaleRow,
      );

  @override
  bool shouldRepaint(_TimescalePainter oldDelegate) => true;
}

/// Opens the chart version, license, and citation.
class TimescaleCitationButton extends StatelessWidget {
  const TimescaleCitationButton({super.key, required this.chart});

  final TimescaleChart chart;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Timescale citation',
      visualDensity: VisualDensity.compact,
      iconSize: SeguiControlSize.iconSmall,
      icon: const Icon(Icons.info_outline_rounded),
      onPressed: () => showResponsiveSheet(
        context: context,
        builder: (context) => TimescaleCitationContent(info: chart.info()),
      ),
    );
  }
}

/// Chart version, source, license, and citation, with copy and links.
class TimescaleCitationContent extends StatelessWidget {
  const TimescaleCitationContent({super.key, required this.info});

  final TimescaleInfo info;

  @override
  Widget build(BuildContext context) {
    return SheetContent(
      title: 'Geologic timescale',
      actions: [
        CopyTimescaleCitationButton(citation: info.citation),
        TextButton.icon(
          icon: const Icon(Icons.open_in_new_rounded),
          label: const Text('View chart'),
          onPressed: () => launchUrl(Uri.parse(info.url)),
        ),
      ],
      child: TimescaleCitationCard(info: info),
    );
  }
}

/// Version details and the citation in a card.
class TimescaleCitationCard extends StatelessWidget {
  const TimescaleCitationCard({super.key, required this.info});

  final TimescaleInfo info;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle? muted = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final String origin = switch (info.origin) {
      TimescaleOrigin.bundled => 'bundled',
      TimescaleOrigin.downloaded => 'downloaded',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${info.name} v${info.chartVersion}',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: SeguiSpacing.xs),
        Text(
          '${info.publisher} · ${info.license}\n'
          'Data release ${info.release} ($origin) · '
          'retrieved ${info.retrieved}',
          style: muted,
        ),
        const SizedBox(height: SeguiSpacing.lg),
        Text('Please cite:', style: muted),
        const SizedBox(height: SeguiSpacing.xs),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(SeguiSpacing.xl),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(SeguiRadius.md),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: SelectableText(
            info.citation,
            style: theme.textTheme.bodyLarge,
          ),
        ),
      ],
    );
  }
}

/// Copies the timescale citation, then confirms in its own label.
class CopyTimescaleCitationButton extends StatefulWidget {
  const CopyTimescaleCitationButton({super.key, required this.citation});

  final String citation;

  @override
  State<CopyTimescaleCitationButton> createState() =>
      _CopyTimescaleCitationButtonState();
}

class _CopyTimescaleCitationButtonState
    extends State<CopyTimescaleCitationButton> {
  bool _isCopied = false;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      icon: Icon(_isCopied ? Icons.check_rounded : Icons.copy_rounded),
      label: Text(_isCopied ? 'Copied' : 'Copy citation'),
      onPressed: _copy,
    );
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.citation));
    if (mounted) setState(() => _isCopied = true);
  }
}

/// Timescale band settings in the tree style panel.
class TreeTimescaleSettings extends ConsumerWidget {
  const TreeTimescaleSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TimescaleSettings settings = ref.watch(timescaleSettingsProvider);
    final TimescaleSettingsNotifier notifier =
        ref.read(timescaleSettingsProvider.notifier);
    final TimescaleChart? chart = ref.watch(timescaleChartProvider).value;
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ViewerSectionHeading('Geologic timescale'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('Show bands', style: text.bodyMedium),
          value: settings.show,
          onChanged: (v) => notifier.update(settings.copyWith(show: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('Shade behind the tree', style: text.bodyMedium),
          value: settings.shading,
          onChanged: settings.show
              ? (v) => notifier.update(settings.copyWith(shading: v))
              : null,
        ),
        Text('Divisions', style: text.bodyMedium),
        const SizedBox(height: SeguiSpacing.xs),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            ChoiceChip(
              label: const Text('Auto'),
              visualDensity: VisualDensity.compact,
              selected: settings.isAuto,
              onSelected: (_) =>
                  notifier.update(settings.copyWith(ranks: const [])),
            ),
            for (final TimescaleRank rank in TimescaleRank.values)
              FilterChip(
                label: Text(timescaleRankLabel(rank: rank)),
                visualDensity: VisualDensity.compact,
                selected: settings.ranks.contains(rank),
                onSelected: (_) => notifier.update(settings.toggleRank(rank)),
              ),
          ],
        ),
        const SizedBox(height: SeguiSpacing.sm),
        Text('Colors', style: text.bodyMedium),
        const SizedBox(height: SeguiSpacing.xs),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            for (final TimescaleThemeKind theme in TimescaleThemeKind.values)
              ChoiceChip(
                label: Text(timescaleThemeLabel(theme: theme)),
                visualDensity: VisualDensity.compact,
                selected: settings.theme == theme,
                onSelected: (_) =>
                    notifier.update(settings.copyWith(theme: theme)),
              ),
          ],
        ),
        const SizedBox(height: SeguiSpacing.sm),
        Text('Node ages in', style: text.bodyMedium),
        const SizedBox(height: SeguiSpacing.xs),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            for (final TimescaleAgeUnit unit in TimescaleAgeUnit.values)
              ChoiceChip(
                label: Text(timescaleUnitLabel(unit: unit)),
                visualDensity: VisualDensity.compact,
                selected: settings.unit == unit,
                onSelected: (_) =>
                    notifier.update(settings.copyWith(unit: unit)),
              ),
          ],
        ),
        const SizedBox(height: SeguiSpacing.sm),
        TimescaleTipAgeField(
          value: settings.tipAgeMa,
          onChanged: (v) => notifier.update(settings.copyWith(tipAgeMa: v)),
        ),
        if (chart != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.format_quote_outlined),
              label: Text('ICS ${chart.info().release} citation'),
              onPressed: () => showResponsiveSheet(
                context: context,
                builder: (context) =>
                    TimescaleCitationContent(info: chart.info()),
              ),
            ),
          ),
      ],
    );
  }
}

/// Age of the youngest tip in Ma, for trees whose tips are all extinct.
class TimescaleTipAgeField extends StatefulWidget {
  const TimescaleTipAgeField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<TimescaleTipAgeField> createState() => _TimescaleTipAgeFieldState();
}

class _TimescaleTipAgeFieldState extends State<TimescaleTipAgeField> {
  late final TextEditingController _controller =
      TextEditingController(text: _format(widget.value));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(
        isDense: true,
        labelText: 'Youngest tip age (Ma)',
        helperText: 'For trees of extinct taxa.',
      ),
      onChanged: (text) {
        final double? value = double.tryParse(text.trim());
        if (value != null && value >= 0) widget.onChanged(value);
        if (text.trim().isEmpty) widget.onChanged(0);
      },
    );
  }

  String _format(double value) => value == 0 ? '' : value.toString();
}
