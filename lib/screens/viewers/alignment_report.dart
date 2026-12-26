import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/file_error_view.dart';
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/screens/shared/pages.dart';
import 'package:segui/screens/viewers/alignment_report/items.dart';
import 'package:segui/screens/viewers/read_report/charts.dart';
import 'package:segui/screens/viewers/report/layout.dart';
import 'package:segui/screens/viewers/run_report.dart';
import 'package:segui/services/providers/alignment_report.dart';
import 'package:segui/services/viewers/alignment_report.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/src/rust/api/alignment_report.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/utils.dart';

final NumberFormat _countFormat = NumberFormat('#,##0');
final NumberFormat _lengthFormat = NumberFormat('#,##0.0');

String _count(double value) => _countFormat.format(value);

String _percent(double value) => value.toStringAsFixed(1);

/// Interactive report for `alignment-report.json`.
class AlignmentReportView extends StatelessWidget {
  const AlignmentReportView({super.key, required this.file});

  final File file;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(file.path)),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [
          ViewerActions(file: file, guideUrl: reportViewerGuideUrl),
        ],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: ColorVisionFilter(
          child: SafeArea(
              child: AlignmentReportBody(
        path: file.path,
        runReport: isRunReportFile(file) ? file : null,
      ))),
    );
  }
}

class AlignmentReportBody extends ConsumerWidget {
  const AlignmentReportBody({super.key, required this.path, this.runReport});

  final String path;

  /// The v2 report, for the Run tab.
  final File? runReport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(alignReportProvider(path)).when(
          data: (report) => ChartExportScope(
            source: path,
            report: 'align-summary',
            child: AlignmentReportContent(
              report: report,
              runReport: runReport,
            ),
          ),
          loading: () => FileLoadingIndicator(
            label: 'Opening report',
            file: File(path),
          ),
          error: (error, _) => FileErrorView(
            file: File(path),
            error: error,
            content: 'a report',
            onRetry: () => ref.invalidate(alignReportProvider(path)),
          ),
        );
  }
}

/// The report in tabs: an overview of the dataset, every locus and taxon,
/// and distributions across loci.
class AlignmentReportContent extends StatefulWidget {
  const AlignmentReportContent(
      {super.key, required this.report, this.runReport});

  final AlignReportData report;

  /// The v2 report, for the Run tab.
  final File? runReport;

  @override
  State<AlignmentReportContent> createState() => _AlignmentReportContentState();
}

class _AlignmentReportContentState extends State<AlignmentReportContent> {
  int _openLocus = 0;
  int _openTaxon = 0;

  @override
  void didUpdateWidget(covariant AlignmentReportContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report != widget.report) {
      _openLocus = 0;
      _openTaxon = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final AlignReportData report = widget.report;
    if (report.loci.names.isEmpty) {
      return const EmptyScreen(
        title: 'No loci in this report.',
        description: 'The summary found no alignments to report.',
      );
    }
    final List<ReportTab> tabs = _tabs(report);
    return Padding(
      padding: reportPadding(context),
      child: DefaultTabController(
        length: tabs.length,
        child: OutlinedPanel(child: ReportTabView(tabs: tabs)),
      ),
    );
  }

  List<ReportTab> _tabs(AlignReportData report) {
    final AlignLociData loci = report.loci;
    final AlignTaxaData taxa = report.taxa;
    return [
      ReportTab(label: 'Overview', sections: _overview(report)),
      ReportTab(label: 'Loci', sections: [
        ReportSection(
          title: 'Loci',
          description: 'Every alignment in the summary. Select one to see '
              'all its values.',
          fill: true,
          child: ReportItemPanel(
            names: loci.names,
            metrics: lociMetrics(loci),
            nameLabel: 'Locus',
            open: _openLocus.clamp(0, loci.names.length - 1),
            onSelected: (i) => setState(() => _openLocus = i),
          ),
        ),
      ]),
      ReportTab(label: 'Taxa', sections: [
        ReportSection(
          title: 'Taxa',
          description: 'Every taxon across the alignments. Select one to '
              'see all its values.',
          fill: true,
          child: taxa.names.isEmpty
              ? const ChartPlaceholder(message: 'No taxa in this report.')
              : ReportItemPanel(
                  names: taxa.names,
                  metrics: taxaMetrics(taxa),
                  nameLabel: 'Taxon',
                  open: _openTaxon.clamp(0, taxa.names.length - 1),
                  onSelected: (i) => setState(() => _openTaxon = i),
                ),
        ),
      ]),
      ReportTab(label: 'Distributions', sections: _distributions(report)),
      if (widget.runReport != null) RunReportTab(file: widget.runReport!),
    ];
  }

  List<ReportSection> _overview(AlignReportData report) {
    final AlignOverviewData s = report.summary;
    final List<(String, SiteTypeData)> siteTypes = [
      ('Conserved', s.conserved),
      ('Variable', s.variable),
      ('Parsimony informative', s.informative),
    ];
    return [
      ReportSection(
        title: 'Dataset',
        child: StatTileGrid(
          children: [
            StatTile(label: 'Taxa', value: _count(s.taxa)),
            StatTile(label: 'Loci', value: _count(s.loci)),
            StatTile(label: 'Sites', value: _count(s.sites)),
            StatTile(
              label: 'Missing data',
              value: '${_percent(100 * s.propMissing)}%',
              detail: '${_count(s.missing)} characters',
            ),
            if (s.gc != null)
              StatTile(label: 'GC content', value: '${_percent(100 * s.gc!)}%'),
            if (s.propAmbiguous case final double share)
              StatTile(
                label: 'Ambiguous residues',
                value: '${_percent(100 * share)}%',
                detail: '${_count(s.ambiguous ?? 0)} characters',
              ),
            if (s.propComplete case final double share)
              StatTile(
                label: 'Complete sites',
                value: '${_percent(100 * share)}%',
                detail: '${_count(s.complete ?? 0)} sites',
              ),
            if (s.meanEntropy case final double entropy)
              StatTile(
                label: 'Mean entropy',
                value: _entropy(entropy),
                detail: 'bits per site',
              ),
            StatTile(
              label: 'Locus length',
              value: _count(s.meanSites.roundToDouble()),
              detail: 'mean, ${_count(s.minSites)}-${_count(s.maxSites)}',
            ),
            StatTile(
              label: 'Taxa per locus',
              value: s.meanTaxa.toStringAsFixed(1),
              detail: 'mean, ${_count(s.minTaxa)}-${_count(s.maxTaxa)}',
            ),
          ],
        ),
      ),
      ReportSection(
        title: 'Site types',
        description: 'Share of all sites of each type, and of loci that are '
            'fully conserved or have any variable or informative site.',
        header: StatTileGrid(
          children: [
            for (final (String name, SiteTypeData sites) in siteTypes)
              StatTile(
                label: name,
                value: _count(sites.sites),
                detail:
                    '${_count(sites.loci)} loci${name == 'Conserved' ? ' fully conserved' : ''}\n'
                    '${_count(sites.min)}-${_count(sites.max)} per locus',
              ),
          ],
        ),
        child: ReadBarChart(
          xLabel: 'Site type',
          yLabel: 'Share (%)',
          categories: [for (final (String name, _) in siteTypes) name],
          series: [
            BarSeries(
              name: 'Sites (%)',
              values: [
                for (final (_, SiteTypeData sites) in siteTypes)
                  100 * sites.propSites,
              ],
              color: SeguiColors.of(context).seriesAt(0),
            ),
            BarSeries(
              name: 'Loci (%)',
              values: [
                for (final (_, SiteTypeData sites) in siteTypes)
                  100 * sites.propLoci,
              ],
              color: SeguiColors.of(context).seriesAt(1),
            ),
          ],
        ),
      ),
      ReportSection(
        title: 'Matrix completeness',
        description: 'Loci that include at least each share of the '
            '${_count(s.taxa)} taxa.',
        child: ReadBarChart(
          xLabel: 'Taxa present (at least)',
          barWidth: SeguiChartLayout.wideBarWidth,
          yLabel: 'Loci',
          categories: [
            for (final double percent in report.completenessPercent)
              '${percent.toInt()}%',
          ],
          series: [
            BarSeries(
              name: 'Loci',
              values: report.completenessLoci,
              color: SeguiColors.of(context).seriesAt(0),
            ),
          ],
        ),
      ),
      ReportSection(
        title: 'Characters',
        description: 'Count of each character across all alignments, '
            'including gaps (-) and missing data (?).',
        child: ReadBarChart(
          xLabel: 'Character',
          barWidth: SeguiChartLayout.wideBarWidth,
          yLabel: 'Count',
          categories: [
            for (final String c in report.charNames) characterLabel(c)
          ],
          series: [
            BarSeries(
              name: 'Characters',
              values: report.charCounts,
              color: SeguiColors.of(context).seriesAt(0),
            ),
          ],
        ),
      ),
    ];
  }

  List<ReportSection> _distributions(AlignReportData report) {
    final AlignLociData loci = report.loci;
    final List<double> lociMissing = [
      for (final double v in loci.propMissing) 100 * v,
    ];
    final List<double> taxaMissing = [
      for (final double v in report.taxa.propMissing) 100 * v,
    ];
    ReportSection histogram(
      String title,
      String xLabel,
      String unit,
      List<double> values,
      String Function(double value) format, {
      String Function(double value)? bound,
    }) {
      final Histogram bins = Histogram.of(values, format: bound);
      return ReportSection(
        title: title,
        description: 'Median ${format(medianOf(values))} across '
            '${_count(values.length.toDouble())} $unit.',
        child: ReadBarChart(
          xLabel: xLabel,
          barWidth: SeguiChartLayout.wideBarWidth,
          yLabel: unit[0].toUpperCase() + unit.substring(1),
          categories: bins.labels,
          series: [
            BarSeries(
              name: unit[0].toUpperCase() + unit.substring(1),
              values: bins.counts,
              color: SeguiColors.of(context).seriesAt(0),
            ),
          ],
        ),
      );
    }

    return [
      histogram('Locus length', 'Sites', 'loci', loci.sites, _count),
      histogram('Taxa per locus', 'Taxa', 'loci', loci.ntax, _count),
      histogram(
        'Parsimony informative sites',
        'Informative sites',
        'loci',
        loci.informative,
        _count,
      ),
      if (loci.meanEntropy case final List<double> entropy
          when entropy.isNotEmpty)
        histogram(
          'Mean entropy per locus',
          'Entropy (bits)',
          'loci',
          entropy,
          _entropy,
          bound: _entropy,
        ),
      histogram(
        'Missing data per locus',
        'Missing data (%)',
        'loci',
        lociMissing,
        (v) => '${_percent(v)}%',
      ),
      if (taxaMissing.isNotEmpty)
        histogram(
          'Missing data per taxon',
          'Missing data (%)',
          'taxa',
          taxaMissing,
          (v) => '${_percent(v)}%',
        ),
    ];
  }
}

/// Columns of the loci table, and the metrics their bars can show.
List<ReportMetric> lociMetrics(AlignLociData loci) {
  final List<double>? gc = loci.gc;
  final List<double>? ambiguous = loci.propAmbiguous;
  final List<double>? complete = loci.propComplete;
  final List<double>? entropy = loci.meanEntropy;
  return [
    ReportMetric(label: 'Taxa', values: loci.ntax, format: _count, width: 100),
    ReportMetric(label: 'Sites', values: loci.sites, format: _count),
    ReportMetric(label: 'Conserved', values: loci.conserved, format: _count),
    ReportMetric(label: 'Variable', values: loci.variable, format: _count),
    ReportMetric(
      label: 'Informative',
      values: loci.informative,
      format: _count,
    ),
    ReportMetric(
      label: 'Missing (%)',
      values: [for (final double v in loci.propMissing) 100 * v],
      format: _percent,
    ),
    if (gc != null)
      ReportMetric(
        label: 'GC (%)',
        values: [for (final double v in gc) 100 * v],
        format: _percent,
        width: 110,
      ),
    if (ambiguous != null)
      ReportMetric(
        label: 'Ambiguous (%)',
        values: [for (final double v in ambiguous) 100 * v],
        format: _percent,
      ),
    if (complete != null)
      ReportMetric(
        label: 'Complete (%)',
        values: [for (final double v in complete) 100 * v],
        format: _percent,
      ),
    if (entropy != null)
      ReportMetric(label: 'Entropy', values: entropy, format: _entropy),
  ];
}

/// Columns of the taxa table, and the metrics their bars can show.
List<ReportMetric> taxaMetrics(AlignTaxaData taxa) {
  final List<double>? gc = taxa.gc;
  final List<double>? ambiguous = taxa.propAmbiguous;
  final LocusLengthData? length = taxa.locusLength;
  return [
    ReportMetric(label: 'Loci', values: taxa.loci, format: _count, width: 100),
    ReportMetric(label: 'Characters', values: taxa.chars, format: _count),
    ReportMetric(label: 'Missing', values: taxa.missing, format: _count),
    ReportMetric(
      label: 'Missing (%)',
      values: [for (final double v in taxa.propMissing) 100 * v],
      format: _percent,
    ),
    if (gc != null)
      ReportMetric(
        label: 'GC (%)',
        values: [for (final double v in gc) 100 * v],
        format: _percent,
        width: 110,
      ),
    if (ambiguous != null)
      ReportMetric(
        label: 'Ambiguous (%)',
        values: [for (final double v in ambiguous) 100 * v],
        format: _percent,
      ),
    if (length != null) ...[
      ReportMetric(label: 'Min length', values: length.min, format: _count),
      ReportMetric(label: 'Max length', values: length.max, format: _count),
      ReportMetric(label: 'Mean length', values: length.mean, format: _length),
      ReportMetric(
        label: 'Median length',
        values: length.median,
        format: _length,
        width: 150,
      ),
    ],
  ];
}

String _length(double value) => _lengthFormat.format(value);

String _entropy(double value) => value.toStringAsFixed(3);

/// Stat tiles in rows: a fixed width on larger screens, and as many
/// columns as fit, at least two, on phones.
class StatTileGrid extends StatelessWidget {
  const StatTileGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const double gap = SeguiSpacing.md;
        double width = SeguiContentWidth.statTile;
        if (isPhoneScreen(context) && constraints.hasBoundedWidth) {
          final int columns = math.max(
            2,
            ((constraints.maxWidth + gap) /
                    (SeguiContentWidth.statTileMin + gap))
                .floor(),
          );
          width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        }
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final Widget child in children)
              SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

/// One headline number of the report, with an optional detail below.
/// It fills the width its parent gives it, such as a [StatTileGrid].
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.detail,
  });

  final String label;
  final String value;
  final String? detail;

  /// Lines kept for [detail], so every tile has the same height.
  static const int detailLines = 2;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle labelStyle = theme.textTheme.labelMedium!.copyWith(
      color: colors.onSurfaceVariant,
    );
    final TextStyle valueStyle = theme.textTheme.headlineSmall!;
    final TextStyle detailStyle = theme.textTheme.bodySmall!.copyWith(
      color: colors.onSurfaceVariant,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(SeguiSpacing.lg),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(SeguiRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // One line each, so labels and values keep tiles the same height.
          Text(
            label,
            style: labelStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: SeguiSpacing.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: valueStyle, maxLines: 1),
          ),
          Stack(
            children: [
              // Blank lines hold the detail's room, so tiles with and
              // without a detail have the same height.
              ExcludeSemantics(
                child: Text('\n' * (detailLines - 1), style: detailStyle),
              ),
              if (detail != null)
                Text(
                  detail!,
                  style: detailStyle,
                  maxLines: detailLines,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
