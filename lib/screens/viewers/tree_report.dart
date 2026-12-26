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
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/screens/viewers/read_report/charts.dart';
import 'package:segui/screens/viewers/run_report.dart';
import 'package:segui/screens/viewers/report/layout.dart';
import 'package:segui/screens/viewers/tree_report/range_strip.dart';
import 'package:segui/services/providers/tree_report.dart';
import 'package:segui/services/viewers/alignment_report.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/services/viewers/tree_report.dart';
import 'package:segui/src/rust/api/tree_report.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:segui/styles/segui_icons.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/utils.dart';

final NumberFormat _countFormat = NumberFormat('#,##0');

String _count(double value) =>
    value.isFinite ? _countFormat.format(value) : '–';

String _percent(double? value) => value != null && value.isFinite
    ? '${(100 * value).toStringAsFixed(1)}%'
    : '–';

String _decimal(double value) => formatStat(value);

/// Names of tree distance metrics, by their report code.
const Map<String, String> _metricNames = {
  'rf': 'Robinson-Foulds',
  'nrf': 'Normalized Robinson-Foulds',
  'wrf': 'Weighted Robinson-Foulds',
  'kf': 'Branch score',
};

/// Interactive report for `tree summary`, `tree infer`, and
/// `tree distance` runs.
class TreeReportView extends StatelessWidget {
  const TreeReportView({super.key, required this.file});

  final File file;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(file.path)),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [ViewerActions(file: file, guideUrl: reportViewerGuideUrl)],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: ColorVisionFilter(
          child: SafeArea(
              child: TreeReportBody(
        path: file.path,
        runReport: isRunReportFile(file) ? file : null,
      ))),
    );
  }
}

class TreeReportBody extends ConsumerWidget {
  const TreeReportBody({super.key, required this.path, this.runReport});

  final String path;

  /// The v2 report, for the Run tab.
  final File? runReport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(treeReportProvider(path)).when(
          data: (report) => ChartExportScope(
            source: path,
            report: 'tree-report',
            child: TreeReportContent(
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
            onRetry: () => ref.invalidate(treeReportProvider(path)),
          ),
        );
  }
}

/// The report in tabs, laid out for the task that wrote it.
class TreeReportContent extends StatefulWidget {
  const TreeReportContent({super.key, required this.report, this.runReport});

  final TreeReportData report;

  /// The v2 report, for the Run tab.
  final File? runReport;

  @override
  State<TreeReportContent> createState() => _TreeReportContentState();
}

class _TreeReportContentState extends State<TreeReportContent> {
  int _openItem = 0;

  @override
  void didUpdateWidget(covariant TreeReportContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report != widget.report) {
      _openItem = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final TreeReportData report = widget.report;
    final TreeSummaryReportData? summary = report.summary;
    final TreeInferReportData? infer = report.infer;
    final TreeDistanceReportData? distance = report.distance;
    final List<ReportTab> tabs = [
      if (summary != null) ..._summaryTabs(summary),
      if (infer != null) ..._inferTabs(infer),
      if (distance != null) ..._distanceTabs(distance),
    ];
    if (tabs.isNotEmpty && widget.runReport != null) {
      tabs.add(RunReportTab(file: widget.runReport!));
    }
    if (tabs.isEmpty) {
      return const EmptyScreen(
        title: 'No tree statistics in this report.',
        description: 'Open the run details to check its files.',
      );
    }
    return Padding(
      padding: reportPadding(context),
      child: DefaultTabController(
        length: tabs.length,
        child: OutlinedPanel(child: ReportTabView(tabs: tabs)),
      ),
    );
  }

  List<ReportTab> _summaryTabs(TreeSummaryReportData s) {
    final SeguiColors palette = SeguiColors.of(context);
    final HistogramData? support = s.support;
    return [
      ReportTab(label: 'Overview', sections: [
        ReportSection(
          title: 'Summary tree',
          header: _OpenTreeButton(
            label: 'Open summary tree',
            path: widget.report.treePaths.firstOrNull,
          ),
          child: StatTileGrid(
            children: [
              StatTile(
                label: 'Trees summarized',
                value: _count(s.treesSummarized),
                detail: 'of ${_count(s.treesRead)} read, '
                    '${_count(s.treesBurnedIn)} burn-in',
              ),
              StatTile(label: 'Method', value: s.method.toUpperCase()),
              StatTile(
                label: 'Taxa',
                value: _count(s.ntax),
                detail: s.unionNtax > s.ntax
                    ? '${_count(s.unionNtax)} across trees'
                    : (s.rooted ? 'Rooted' : 'Unrooted'),
              ),
              StatTile(
                label: 'Unique topologies',
                value: _count(s.uniqueTopologies),
                detail: s.credibleSet95 == null
                    ? null
                    : '${_count(s.credibleSet95!)} in the 95% set',
              ),
              StatTile(
                label: 'Top topology',
                value: _percent(s.mapFrequency),
                detail: 'of trees',
              ),
              StatTile(
                label: 'Clade support',
                value: _percent(s.meanSupport),
                detail: 'mean, median ${_percent(s.medianSupport)}\n'
                    '${_count(s.internalNodes)} internal nodes',
              ),
              StatTile(
                label: 'Tree length',
                value: formatStat(s.treeLength, decimals: 4),
                detail: 'height ${formatStat(s.treeHeight, decimals: 4)}',
              ),
              if (s.mccLogScore != null)
                StatTile(
                  label: 'MCC log score',
                  value: formatStat(s.mccLogScore, decimals: 3),
                ),
            ],
          ),
        ),
        if (support != null)
          ReportSection(
            title: 'Clade support',
            description: 'Support of the clades in the summary tree.',
            child: _HistogramChart(
              bars: HistogramBars.of(
                support,
                (v) => (100 * v).toStringAsFixed(0),
              ),
              xLabel: 'Support (%)',
              yLabel: 'Clades',
              color: palette.seriesAt(0),
            ),
          ),
        if (s.topologyFrequency.isNotEmpty)
          ReportSection(
            title: 'Top topologies',
            description: 'Share of trees with each topology, most frequent '
                'first.',
            child: ReadBarChart(
              xLabel: 'Topology rank',
              yLabel: 'Trees (%)',
              categories: [
                for (int i = 0; i < s.topologyFrequency.length; i++)
                  '#${i + 1}',
              ],
              series: [
                BarSeries(
                  name: 'Trees (%)',
                  values: [for (final double f in s.topologyFrequency) 100 * f],
                  color: palette.seriesAt(0),
                ),
                BarSeries(
                  name: 'Cumulative (%)',
                  values: [
                    for (final double f in s.topologyCumulative) 100 * f,
                  ],
                  color: palette.seriesAt(1),
                ),
              ],
            ),
          ),
        if (s.fileNames.isNotEmpty)
          ReportSection(
            title: 'Trees per file',
            description: 'Trees dropped as burn-in and kept for the summary.',
            child: ReadBarChart(
              xLabel: 'File',
              yLabel: 'Trees',
              categories: s.fileNames,
              series: [
                BarSeries(
                  name: 'Burn-in',
                  values: s.fileBurnedIn,
                  color: palette.seriesAt(1),
                ),
                BarSeries(
                  name: 'Retained',
                  values: s.fileRetained,
                  color: palette.seriesAt(0),
                ),
              ],
            ),
          ),
      ]),
      if (s.fileNames.isNotEmpty)
        ReportTab(label: 'Files', sections: [
          ReportSection(
            title: 'Files',
            description: 'Trees read from each file.',
            fill: true,
            child: ReportItemPanel(
              names: s.fileNames,
              metrics: [
                ReportMetric(label: 'Read', values: s.fileRead, format: _count),
                ReportMetric(
                  label: 'Burn-in',
                  values: s.fileBurnedIn,
                  format: _count,
                ),
                ReportMetric(
                  label: 'Retained',
                  values: s.fileRetained,
                  format: _count,
                ),
              ],
              nameLabel: 'File',
              open: _openItem.clamp(0, s.fileNames.length - 1),
              onSelected: (i) => setState(() => _openItem = i),
            ),
          ),
        ]),
    ];
  }

  List<ReportTab> _inferTabs(TreeInferReportData t) {
    final SeguiColors palette = SeguiColors.of(context);
    List<double> finite(List<double> values) => [
          for (final double v in values)
            if (v.isFinite) v
        ];
    final List<double> ci = finite(t.ci);
    final List<double> ri = finite(t.ri);
    final List<double> lengths = finite(t.treeLength);
    final List<double> scores = finite(t.parsimonyScore);
    final double bootstrap = t.bootstrap.fold(0, (a, b) => a > b ? a : b);
    final int rooted = t.rooted.where((r) => r).length;
    final int open = _openItem.clamp(0, t.loci.isEmpty ? 0 : t.loci.length - 1);
    ReportSection histogram(
      String title,
      String xLabel,
      List<double> values,
    ) {
      return ReportSection(
        title: title,
        description: 'Median ${formatStat(medianOf(values))} across '
            '${_count(values.length.toDouble())} trees.',
        child: _HistogramChart(
          bars: _valueBars(values),
          xLabel: xLabel,
          yLabel: 'Trees',
          color: palette.seriesAt(0),
        ),
      );
    }

    return [
      ReportTab(label: 'Overview', sections: [
        ReportSection(
          title: 'Trees',
          child: StatTileGrid(
            children: [
              StatTile(
                label: 'Trees written',
                value: _count(t.treesWritten),
                detail: 'from ${_count(t.files)} alignments',
              ),
              StatTile(label: 'Method', value: t.method.toUpperCase()),
              StatTile(
                label: 'Bootstrap',
                value: bootstrap > 0 ? _count(bootstrap) : 'None',
                detail: bootstrap > 0 ? 'replicates' : null,
              ),
              StatTile(
                label: 'Rooted',
                value: _count(rooted.toDouble()),
                detail: 'of ${_count(t.loci.length.toDouble())} trees',
              ),
              if (ci.isNotEmpty)
                StatTile(
                  label: 'Consistency index',
                  value: formatStat(_mean(ci)),
                  detail: 'mean',
                ),
              if (ri.isNotEmpty)
                StatTile(
                  label: 'Retention index',
                  value: formatStat(_mean(ri)),
                  detail: 'mean',
                ),
              if (lengths.isNotEmpty)
                StatTile(
                  label: 'Tree length',
                  value: formatStat(_mean(lengths)),
                  detail: 'mean',
                ),
            ],
          ),
        ),
        if (ci.isNotEmpty)
          histogram('Consistency index', 'Consistency index', ci),
      ]),
      if (t.loci.isNotEmpty)
        ReportTab(label: 'Loci', sections: [
          ReportSection(
            title: 'Loci',
            description: 'One tree per alignment. Select one to see all its '
                'values.',
            header: _OpenTreeButton(
              label: 'Open ${t.loci[open]} tree',
              path: locusTreePath(widget.report.treePaths, t.loci[open]),
            ),
            fill: true,
            child: ReportItemPanel(
              names: t.loci,
              metrics: [
                ReportMetric(label: 'Taxa', values: t.ntax, format: _count),
                ReportMetric(label: 'Sites', values: t.nchar, format: _count),
                if (scores.isNotEmpty)
                  ReportMetric(
                    label: 'Parsimony',
                    values: t.parsimonyScore,
                    format: _count,
                  ),
                if (ci.isNotEmpty)
                  ReportMetric(label: 'CI', values: t.ci, format: _decimal),
                if (ri.isNotEmpty)
                  ReportMetric(label: 'RI', values: t.ri, format: _decimal),
                ReportMetric(
                  label: 'Tree length',
                  values: t.treeLength,
                  format: _decimal,
                ),
                if (bootstrap > 0)
                  ReportMetric(
                    label: 'Bootstrap',
                    values: t.bootstrap,
                    format: _count,
                  ),
              ],
              nameLabel: 'Locus',
              open: open,
              onSelected: (i) => setState(() => _openItem = i),
            ),
          ),
        ]),
      if (t.loci.length > 1)
        ReportTab(label: 'Distributions', sections: [
          if (lengths.isNotEmpty)
            histogram('Tree length', 'Tree length', lengths),
          if (scores.isNotEmpty) histogram('Parsimony score', 'Steps', scores),
          if (ri.isNotEmpty)
            histogram('Retention index', 'Retention index', ri),
          histogram('Taxa per tree', 'Taxa', t.ntax),
        ]),
    ];
  }

  List<ReportTab> _distanceTabs(TreeDistanceReportData d) {
    final SeguiColors palette = SeguiColors.of(context);
    final List<TreeDistanceMetricData> metrics = d.metrics;
    final double pairs = metrics.isEmpty ? 0 : metrics.first.pairs;
    final List<String> names = [
      for (final TreeDistanceMetricData m in metrics)
        _metricNames[m.metric] ?? m.metric.toUpperCase(),
    ];
    return [
      ReportTab(label: 'Overview', sections: [
        ReportSection(
          title: 'Comparison',
          child: StatTileGrid(
            children: [
              StatTile(
                label: 'Tree pairs',
                value: _count(pairs),
                detail: d.mode,
              ),
              StatTile(
                label: 'Trees',
                value: d.filesB > 0
                    ? '${_count(d.treesA)} vs ${_count(d.treesB)}'
                    : _count(d.treesA),
                detail: '${_count(d.treesBurnedIn)} burn-in, '
                    '${_count(d.treesThinned)} thinned',
              ),
              StatTile(
                label: 'Taxa',
                value: _count(d.ntax),
                detail: d.unionNtax > d.ntax
                    ? '${_count(d.unionNtax)} across trees'
                    : (d.rooted ? 'Rooted' : 'Unrooted'),
              ),
              if (d.meanSharedTaxa != null)
                StatTile(
                  label: 'Shared taxa',
                  value: d.meanSharedTaxa!.toStringAsFixed(1),
                  detail: 'mean per pair',
                ),
            ],
          ),
        ),
        for (int i = 0; i < metrics.length; i++)
          ReportSection(
            title: names[i],
            description: metrics[i].undefinedPairs > 0
                ? '${_count(metrics[i].undefinedPairs)} pairs undefined.'
                : null,
            header: MetricRangeStrip(
              min: metrics[i].min,
              max: metrics[i].max,
              mean: metrics[i].mean,
              median: metrics[i].median,
              sd: metrics[i].sd,
              format: _decimal,
            ),
            child: metrics[i].histogram == null
                ? const ChartPlaceholder(
                    message: 'Run again to see the distribution.',
                  )
                : _HistogramChart(
                    bars: HistogramBars.of(metrics[i].histogram!, shortNumber),
                    xLabel: 'Distance',
                    yLabel: 'Pairs',
                    color: palette.seriesAt(0),
                  ),
          ),
      ]),
      if (metrics.isNotEmpty)
        ReportTab(label: 'Metrics', sections: [
          ReportSection(
            title: 'Metrics',
            description: 'Distances across tree pairs for each metric.',
            fill: true,
            child: ReportItemPanel(
              names: names,
              metrics: [
                ReportMetric(
                  label: 'Pairs',
                  values: [for (final m in metrics) m.pairs],
                  format: _count,
                ),
                ReportMetric(
                  label: 'Undefined',
                  values: [for (final m in metrics) m.undefinedPairs],
                  format: _count,
                ),
                ReportMetric(
                  label: 'Min',
                  values: [for (final m in metrics) m.min],
                  format: _decimal,
                ),
                ReportMetric(
                  label: 'Median',
                  values: [for (final m in metrics) m.median],
                  format: _decimal,
                ),
                ReportMetric(
                  label: 'Mean',
                  values: [for (final m in metrics) m.mean],
                  format: _decimal,
                ),
                ReportMetric(
                  label: 'SD',
                  values: [for (final m in metrics) m.sd],
                  format: _decimal,
                ),
                ReportMetric(
                  label: 'Max',
                  values: [for (final m in metrics) m.max],
                  format: _decimal,
                ),
              ],
              nameLabel: 'Metric',
              open: _openItem.clamp(0, metrics.length - 1),
              onSelected: (i) => setState(() => _openItem = i),
            ),
          ),
        ]),
    ];
  }

  HistogramBars _valueBars(List<double> values) {
    final Histogram bins = Histogram.of(values, format: shortNumber);
    return HistogramBars(labels: bins.labels, counts: bins.counts);
  }

  double _mean(List<double> values) =>
      values.fold(0.0, (a, b) => a + b) / values.length;
}

/// One-series bar chart of a histogram.
class _HistogramChart extends StatelessWidget {
  const _HistogramChart({
    required this.bars,
    required this.xLabel,
    required this.yLabel,
    required this.color,
  });

  final HistogramBars bars;
  final String xLabel;
  final String yLabel;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ReadBarChart(
      xLabel: xLabel,
      yLabel: yLabel,
      barWidth: SeguiChartLayout.wideBarWidth,
      categories: bars.labels,
      series: [BarSeries(name: yLabel, values: bars.counts, color: color)],
    );
  }
}

/// Opens the tree at [path] in the tree viewer, when the file is there.
class _OpenTreeButton extends StatelessWidget {
  const _OpenTreeButton({required this.label, required this.path});

  final String label;
  final String? path;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.tonalIcon(
        onPressed: path == null ? null : () => _open(context, path!),
        icon: const Icon(SeguiIcons.treesOutlined),
        label: Text(label),
      ),
    );
  }

  Future<void> _open(BuildContext context, String treePath) async {
    final File file = File(treePath);
    if (!await file.exists()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Tree not found: ${p.basename(treePath)}')),
        );
      }
      return;
    }
    if (context.mounted) {
      await openFileView(context, file);
    }
  }
}
