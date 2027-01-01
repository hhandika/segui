import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/file_error_view.dart';
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/screens/shared/pages.dart';
import 'package:segui/screens/viewers/alignment_report.dart';
import 'package:segui/screens/viewers/alignment_report/items.dart';
import 'package:segui/screens/viewers/read_report/charts.dart';
import 'package:segui/screens/viewers/report/layout.dart';
import 'package:segui/screens/viewers/run_report.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/providers/trim_report.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/services/viewers/alignment_report.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/services/viewers/trim_report.dart';
import 'package:segui/src/rust/api/trim_report.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

final NumberFormat _countFormat = NumberFormat('#,##0');

String _count(num value) => _countFormat.format(value);

String _decimal(double value) => value.toStringAsFixed(1);

String _entropy(double value) => value.toStringAsFixed(3);

/// Interactive report of an alignment trimming run.
class TrimReportView extends StatelessWidget {
  const TrimReportView({super.key, required this.file});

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
          child: TrimReportBody(
            path: file.path,
            runReport: isRunReportFile(file) ? file : null,
          ),
        ),
      ),
    );
  }
}

class TrimReportBody extends ConsumerWidget {
  const TrimReportBody({super.key, required this.path, this.runReport});

  final String path;

  /// The report file, for the Run tab.
  final File? runReport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(trimReportProvider(path)).when(
          data: (report) => ChartExportScope(
            source: path,
            report: 'alignment-trimming',
            child: TrimReportContent(report: report, runReport: runReport),
          ),
          loading: () => FileLoadingIndicator(
            label: 'Opening report',
            file: File(path),
          ),
          error: (error, _) => FileErrorView(
            file: File(path),
            error: error,
            content: 'a report',
            onRetry: () => ref.invalidate(trimReportProvider(path)),
          ),
        );
  }
}

/// The report in tabs: an overview, every alignment, and every taxon.
class TrimReportContent extends StatefulWidget {
  const TrimReportContent({super.key, required this.report, this.runReport});

  final TrimReportData report;

  /// The report file, for the Run tab.
  final File? runReport;

  @override
  State<TrimReportContent> createState() => _TrimReportContentState();
}

class _TrimReportContentState extends State<TrimReportContent> {
  int _openLocus = 0;
  int _openTaxon = 0;

  @override
  void didUpdateWidget(covariant TrimReportContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report != widget.report) {
      _openLocus = 0;
      _openTaxon = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final TrimReportData report = widget.report;
    if (report.loci.paths.isEmpty) {
      return const EmptyScreen(
        title: 'No alignments in this report.',
        description: 'The run found no alignments to trim.',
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

  List<ReportTab> _tabs(TrimReportData report) {
    final List<String> loci = trimLocusNames(report.loci);
    final List<String> taxa = report.taxa.names;
    return [
      ReportTab(label: 'Overview', sections: _overview(report)),
      ReportTab(label: 'Alignments', sections: [
        ReportSection(
          title: 'Alignments',
          description: 'Select one to see all its values.',
          fill: true,
          child: ReportItemPanel(
            names: loci,
            metrics: trimLocusMetrics(report.loci),
            nameLabel: 'Alignment',
            open: _openLocus.clamp(0, loci.length - 1),
            onSelected: (i) => setState(() => _openLocus = i),
          ),
        ),
      ]),
      if (taxa.isNotEmpty)
        ReportTab(label: 'Taxa', sections: [
          ReportSection(
            title: 'Taxa',
            description: 'Select one to see all its values.',
            fill: true,
            child: ReportItemPanel(
              names: taxa,
              metrics: trimTaxonMetrics(report.taxa),
              nameLabel: 'Taxon',
              open: _openTaxon.clamp(0, taxa.length - 1),
              onSelected: (i) => setState(() => _openTaxon = i),
            ),
          ),
        ]),
      if (widget.runReport != null) RunReportTab(file: widget.runReport!),
    ];
  }

  List<ReportSection> _overview(TrimReportData report) {
    final TrimOverview overview = TrimOverview.of(report);
    final TrimTotalsData? before = report.before;
    final TrimTotalsData? after = report.after;
    final Histogram histogram = overview.histogram;
    final Color color = SeguiColors.of(context).seriesAt(0);
    final double percent =
        percentLost(overview.sitesBefore, overview.sitesAfter);
    return [
      ReportSection(
        title: 'Trimming',
        child: StatTileGrid(
          children: [
            StatTile(label: 'Alignments', value: _count(overview.alignments)),
            StatTile(
              label: 'Sites kept',
              value: _count(overview.sitesAfter),
              detail: 'of ${_count(overview.sitesBefore)}',
            ),
            StatTile(
              label: 'Sites removed',
              value: '${_decimal(percent)}%',
              detail: '${_count(overview.sitesRemoved)} sites',
            ),
            StatTile(label: 'Unchanged', value: _count(overview.unchanged)),
            StatTile(
              label: 'Over ${_count(100 * heavyTrimming)}% removed',
              value: _count(overview.heavy),
              detail: 'alignments',
            ),
            if (overview.emptied > 0)
              StatTile(
                label: 'No sites left',
                value: _count(overview.emptied),
                detail: 'not written',
              ),
            if (before != null && after != null) ...[
              StatTile(
                label: 'Informative sites',
                value: _count(after.informative),
                detail: 'from ${_count(before.informative)}',
              ),
              StatTile(
                label: 'Missing data',
                value: '${_decimal(100 * after.missing)}%',
                detail: 'from ${_decimal(100 * before.missing)}%',
              ),
              StatTile(
                label: 'Mean entropy',
                value: _entropy(after.entropy),
                detail: 'from ${_entropy(before.entropy)}',
              ),
              if (before.gc != null && after.gc != null)
                StatTile(
                  label: 'GC content',
                  value: '${_decimal(100 * after.gc!)}%',
                  detail: 'from ${_decimal(100 * before.gc!)}%',
                ),
            ],
          ],
        ),
      ),
      ReportSection(
        title: 'Sites removed per alignment',
        child: ReadBarChart(
          xLabel: 'Sites removed (%)',
          yLabel: 'Alignments',
          barWidth: SeguiChartLayout.wideBarWidth,
          categories: histogram.labels,
          series: [
            BarSeries(
              name: 'Alignments',
              values: histogram.counts,
              color: color,
            ),
          ],
        ),
      ),
      if (report.reasons.isNotEmpty)
        ReportSection(
          title: 'Sites removed by reason',
          description: 'Sites that fail several count under the first.',
          child: ReadBarChart(
            xLabel: 'Reason',
            yLabel: 'Sites',
            barWidth: SeguiChartLayout.wideBarWidth,
            categories: [
              for (final TrimReasonData reason in report.reasons)
                trimReasonLabel(reason.name),
            ],
            series: [
              BarSeries(
                name: 'Sites',
                values: [
                  for (final TrimReasonData reason in report.reasons)
                    reason.sites,
                ],
                color: color,
              ),
            ],
          ),
        ),
    ];
  }
}

/// Columns of the alignments table, and the metrics their bars can show.
/// Reports of older versions only have sites.
List<ReportMetric> trimLocusMetrics(TrimLociData loci) {
  List<double> percent(List<double> values) =>
      [for (final double v in values) 100 * v];
  return [
    ReportMetric(
      label: 'Removed (%)',
      values: [
        for (int i = 0; i < loci.paths.length; i++)
          percentLost(loci.sitesBefore[i], loci.sitesAfter[i]),
      ],
      format: _decimal,
    ),
    ReportMetric(
      label: 'Sites before',
      values: loci.sitesBefore,
      format: _count,
    ),
    ReportMetric(label: 'Sites after', values: loci.sitesAfter, format: _count),
    ReportMetric(
      label: 'Sites removed',
      values: loci.sitesRemoved,
      format: _count,
    ),
    if (loci.informativeBefore.isNotEmpty) ...[
      ReportMetric(
        label: 'Informative before',
        values: loci.informativeBefore,
        format: _count,
        width: 160,
      ),
      ReportMetric(
        label: 'Informative after',
        values: loci.informativeAfter,
        format: _count,
        width: 160,
      ),
      ReportMetric(
        label: 'Missing before (%)',
        values: percent(loci.missingBefore),
        format: _decimal,
        width: 160,
      ),
      ReportMetric(
        label: 'Missing after (%)',
        values: percent(loci.missingAfter),
        format: _decimal,
        width: 160,
      ),
      ReportMetric(
        label: 'Entropy before',
        values: loci.entropyBefore,
        format: _entropy,
      ),
      ReportMetric(
        label: 'Entropy after',
        values: loci.entropyAfter,
        format: _entropy,
      ),
      ReportMetric(
        label: 'Taxa emptied',
        values: loci.emptiedTaxa,
        format: _count,
      ),
    ],
  ];
}

/// Columns of the taxa table, and the metrics their bars can show.
List<ReportMetric> trimTaxonMetrics(TrimTaxaData taxa) {
  return [
    ReportMetric(
      label: 'Residues removed (%)',
      values: [
        for (int i = 0; i < taxa.names.length; i++)
          percentLost(taxa.residuesBefore[i], taxa.residuesAfter[i]),
      ],
      format: _decimal,
      width: 170,
    ),
    ReportMetric(
      label: 'Residues before',
      values: taxa.residuesBefore,
      format: _count,
    ),
    ReportMetric(
      label: 'Residues after',
      values: taxa.residuesAfter,
      format: _count,
    ),
    ReportMetric(
      label: 'Alignments before',
      values: taxa.lociBefore,
      format: _count,
      width: 150,
    ),
    ReportMetric(
      label: 'Alignments after',
      values: taxa.lociAfter,
      format: _count,
      width: 150,
    ),
  ];
}
