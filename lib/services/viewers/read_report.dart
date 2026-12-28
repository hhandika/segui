import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:segui/services/viewers/natural_sort.dart';
import 'package:segui/src/rust/api/reads.dart';

// Kept here too for code that sorts samples.
export 'package:segui/services/viewers/natural_sort.dart' show compareNatural;

/// File name suffix of the read report written by a complete read summary.
const String readReportSuffix = 'read-report.json';

/// Loads a read report from its path.
typedef ReadReportLoader = Future<ReadReportData> Function(String path);

/// Reads `read-report.json` through the Rust bridge.
Future<ReadReportData> loadReadReport(String path) {
  return ReadReportServices(path: path).load();
}

/// Whether [file] is a read report, with or without an output prefix.
bool isReadReport(File file) {
  return p.basename(file.path).endsWith(readReportSuffix);
}

/// Name of a quality check status.
extension ReadQcStatusLabel on ReadQcStatus {
  String get label => switch (this) {
        ReadQcStatus.pass => 'Pass',
        ReadQcStatus.warn => 'Warn',
        ReadQcStatus.fail => 'Fail',
      };
}

/// Status of the check named [name] for [sample], or null when the
/// report has no such check.
ReadQcStatus? checkStatus(ReadSampleData sample, String name) {
  for (final ReadQcCheckData check in sample.checks) {
    if (check.name == name) return check.status;
  }
  return null;
}

String formatPercent(double value) => '${value.toStringAsFixed(1)}%';

/// One series of (x, y) points for a chart.
class ChartPoints {
  const ChartPoints({required this.name, required this.x, required this.y});

  final String name;
  final List<double> x;
  final List<double> y;

  bool get isEmpty => x.isEmpty;
}

/// Points from a histogram where the index is the x value.
ChartPoints indexedPoints(String name, List<double> counts) {
  return ChartPoints(
    name: name,
    x: [for (int i = 0; i < counts.length; i++) i.toDouble()],
    y: List<double>.of(counts),
  );
}

/// How an overrepresented sequence matches its source, such as
/// `Reverse · 32 bp · 1 mismatch`, or empty when not known.
String sequenceMatchText(SequenceMatchData? matched) {
  if (matched == null) {
    return '';
  }
  return [
    matched.strand == 'reverse' ? 'Reverse' : 'Forward',
    '${matched.overlap} bp',
    if (matched.mismatches == 1)
      '1 mismatch'
    else if (matched.mismatches > 1)
      '${matched.mismatches} mismatches',
  ].join(' · ');
}

/// Adapters found in [sample]'s reads, with their index in the report so
/// each keeps its color across samples.
List<(int, AdapterContentData)> detectedAdapters(ReadSampleData sample) {
  return [
    for (int i = 0; i < sample.adapters.length; i++)
      if (sample.adapters[i].cumulativePct.any((v) => v > 0))
        (i, sample.adapters[i]),
  ];
}

/// Samples with at least one read, which are the only ones with charts.
List<ReadSampleData> samplesWithReads(ReadReportData report) {
  return report.samples.where((s) => s.metrics.readCount > 0).toList();
}

/// A per-sample statistic plotted on the summary bars.
enum ReadMetric {
  reads('Reads'),
  bases('Bases'),
  meanLength('Mean length (bp)'),
  n50('N50 (bp)'),
  aun('auN (bp)'),
  q30('Q30 bases (%)'),
  meanQuality('Mean quality'),
  effectiveQuality('Effective quality'),
  errorFreeReads('Error-free reads (%)'),
  gc('GC (%)'),
  gcDivergence('GC divergence (%)'),
  lowComplexity('Low complexity (%)'),
  duplication('Duplication (%)'),
  adapters('Adapters (%)');

  const ReadMetric(this.label);

  final String label;

  /// The metric for [metrics], or null when the run did not compute it.
  double? valueOf(ReadMetricsData metrics) {
    return switch (this) {
      ReadMetric.reads => metrics.readCount,
      ReadMetric.bases => metrics.baseCount,
      ReadMetric.meanLength => metrics.meanReadLength,
      ReadMetric.n50 => metrics.n50ReadLength,
      ReadMetric.aun => metrics.aunReadLength,
      ReadMetric.q30 => metrics.q30Pct,
      ReadMetric.meanQuality => metrics.meanQscore,
      ReadMetric.effectiveQuality => metrics.effectiveMeanQscore,
      ReadMetric.errorFreeReads => metrics.expectedErrorFreeReadsPct,
      ReadMetric.gc => 100 * metrics.gcContent,
      ReadMetric.gcDivergence => metrics.gcNormalDivergencePct,
      ReadMetric.lowComplexity => metrics.lowComplexityReadsPct,
      ReadMetric.duplication => metrics.duplicatePct,
      ReadMetric.adapters => metrics.adapterReadsPct,
    };
  }

  /// Name of the quality check on this metric, or null when no check
  /// covers it.
  String? get checkName {
    return switch (this) {
      ReadMetric.q30 => 'Q30 bases',
      ReadMetric.meanQuality => 'Mean quality',
      ReadMetric.lowComplexity => 'Low complexity',
      ReadMetric.duplication => 'Duplication',
      ReadMetric.adapters => 'Adapters',
      _ => null,
    };
  }

  /// [value] as shown beside a bar.
  String format(double value) {
    return switch (this) {
      ReadMetric.reads || ReadMetric.bases => formatCompact(value),
      ReadMetric.n50 || ReadMetric.aun => value.round().toString(),
      _ => value.toStringAsFixed(1),
    };
  }

  /// Metrics computed for every sample of [samples].
  static List<ReadMetric> availableFor(List<ReadSampleData> samples) {
    return [
      for (final ReadMetric metric in values)
        if (samples.every((s) => metric.valueOf(s.metrics) != null)) metric,
    ];
  }
}

/// A count with a K, M, or G suffix, such as 4.1M.
String formatCompact(double value) {
  const List<(double, String)> units = [(1e9, 'G'), (1e6, 'M'), (1e3, 'K')];
  for (final (double size, String suffix) in units) {
    if (value.abs() >= size) {
      return '${(value / size).toStringAsFixed(1)}$suffix';
    }
  }
  return value.round().toString();
}

/// Orders for the sample list.
enum ReadSampleSort {
  name('Name', 'A to Z', 'Z to A'),
  status('Status', 'Failing last', 'Failing first'),
  reads('Reads', 'Fewest first', 'Most first'),
  q30('Q30 bases', 'Lowest first', 'Highest first');

  const ReadSampleSort(this.label, this.ascending, this.descending);

  final String label;

  /// Names of the two directions in the sort menu.
  final String ascending;
  final String descending;
}

/// Positions in [samples] of those whose name contains [query], ignoring
/// case, ordered by [sort]. Names sort naturally, so `s2` comes before
/// `s10`, and break ties in the other orders.
List<int> readSampleView(
  List<ReadSampleData> samples, {
  String query = '',
  ReadSampleSort sort = ReadSampleSort.name,
  bool ascending = true,
}) {
  final String needle = query.trim().toLowerCase();
  final List<int> view = [
    for (int i = 0; i < samples.length; i++)
      if (samples[i].sample.toLowerCase().contains(needle)) i,
  ];
  int byName(int a, int b) =>
      compareNatural(samples[a].sample, samples[b].sample);
  int status(int i) => samples[i].status.index;
  int byValue(int a, int b) => switch (sort) {
        ReadSampleSort.name => 0,
        ReadSampleSort.status => status(a).compareTo(status(b)),
        ReadSampleSort.reads =>
          samples[a].metrics.readCount.compareTo(samples[b].metrics.readCount),
        ReadSampleSort.q30 =>
          samples[a].metrics.q30Pct.compareTo(samples[b].metrics.q30Pct),
      };

  view.sort((a, b) {
    final int primary = byValue(a, b);
    final int ordered = primary != 0 ? primary : byName(a, b);
    return ascending ? ordered : -ordered;
  });
  return view;
}

/// Position [delta] steps from [index] through [view], wrapping at both
/// ends. Starts at either end when [index] is filtered out.
int stepThrough(List<int> view, int index, int delta) {
  if (view.isEmpty) return index;
  final int position = view.indexOf(index);
  if (position < 0) return delta > 0 ? view.first : view.last;
  return view[(position + delta) % view.length];
}

/// Reports with more samples than this summarize them on comparison charts
/// instead of drawing one line per sample.
const int maxOverlaidSamples = 10;

/// Most outlier samples drawn on a band chart, before it gets crowded.
const int maxSpreadOutliers = 8;

/// Points as a share of their total, in percent, so samples of different
/// depths compare.
ChartPoints sharePoints(ChartPoints counts) {
  final double total = counts.y.fold(0, (a, b) => a + b);
  return ChartPoints(
    name: counts.name,
    x: counts.x,
    y: [for (final double y in counts.y) total > 0 ? 100 * y / total : 0],
  );
}

/// Values of many samples on a shared x grid: one row per sample, one
/// column per x value. Cells without a value are null.
class SampleMatrix {
  const SampleMatrix({required this.x, required this.values});

  /// Every x value of any sample, ascending.
  final List<double> x;
  final List<List<double?>> values;

  /// Aligns [samples] on the x values of all of them. With [missingIsZero],
  /// x values a sample lacks count as zero, as in histograms; otherwise
  /// they stay empty, as past the end of shorter reads.
  factory SampleMatrix.of(
    List<ChartPoints> samples, {
    required bool missingIsZero,
  }) {
    final List<double> x = {
      for (final ChartPoints s in samples) ...s.x,
    }.toList()
      ..sort();
    final Map<double, int> column = {
      for (int i = 0; i < x.length; i++) x[i]: i,
    };
    final List<List<double?>> values = [
      for (final ChartPoints s in samples)
        () {
          final List<double?> row =
              List<double?>.filled(x.length, missingIsZero ? 0 : null);
          for (int i = 0; i < s.x.length; i++) {
            row[column[s.x[i]]!] = s.y[i];
          }
          return row;
        }(),
    ];
    return SampleMatrix(x: x, values: values);
  }

  /// Largest value of any cell, or zero.
  double get maxValue {
    double largest = 0;
    for (final List<double?> row in values) {
      for (final double? v in row) {
        if (v != null && v > largest) largest = v;
      }
    }
    return largest;
  }
}

/// How samples spread at each x: percentiles across samples, and the
/// samples furthest from the median.
class SampleSpread {
  const SampleSpread({
    required this.x,
    required this.p10,
    required this.q1,
    required this.median,
    required this.q3,
    required this.p90,
    required this.outliers,
  });

  final List<double> x;
  final List<double> p10;
  final List<double> q1;
  final List<double> median;
  final List<double> q3;
  final List<double> p90;

  /// Rows of the matrix that sit far from the median, most distant first.
  final List<int> outliers;

  /// Percentiles of each column of [matrix]. Outliers are samples whose
  /// mean distance from the median is above the Tukey fence of all
  /// samples, at most [maxSpreadOutliers] of them.
  factory SampleSpread.of(SampleMatrix matrix) {
    final List<double> x = [];
    final List<List<double>> rows = [[], [], [], [], []];
    const List<double> levels = [0.1, 0.25, 0.5, 0.75, 0.9];
    for (int col = 0; col < matrix.x.length; col++) {
      final List<double> column = [
        for (final List<double?> row in matrix.values)
          if (row[col] != null) row[col]!,
      ]..sort();
      if (column.isEmpty) continue;
      x.add(matrix.x[col]);
      for (int i = 0; i < levels.length; i++) {
        rows[i].add(_percentile(column, levels[i]));
      }
    }
    return SampleSpread(
      x: x,
      p10: rows[0],
      q1: rows[1],
      median: rows[2],
      q3: rows[3],
      p90: rows[4],
      outliers: _outliers(matrix, rows[2]),
    );
  }

  static List<int> _outliers(SampleMatrix matrix, List<double> median) {
    // The median row skips empty columns, so map columns to its entries.
    final Map<double, double> medianAt = {};
    int next = 0;
    for (int col = 0; col < matrix.x.length; col++) {
      if (matrix.values.any((row) => row[col] != null)) {
        medianAt[matrix.x[col]] = median[next++];
      }
    }
    final List<double> distance = [
      for (final List<double?> row in matrix.values)
        () {
          double sum = 0;
          int count = 0;
          for (int col = 0; col < row.length; col++) {
            final double? v = row[col];
            if (v == null) continue;
            sum += (v - medianAt[matrix.x[col]]!).abs();
            count++;
          }
          return count == 0 ? 0.0 : sum / count;
        }(),
    ];
    if (distance.length < 4) return const [];
    final List<double> sorted = List<double>.of(distance)..sort();
    final double q1 = _percentile(sorted, 0.25);
    final double q3 = _percentile(sorted, 0.75);
    final double fence = q3 + 1.5 * (q3 - q1);
    final List<int> outliers = [
      for (int i = 0; i < distance.length; i++)
        if (distance[i] > fence) i,
    ]..sort((a, b) => distance[b].compareTo(distance[a]));
    return outliers.take(maxSpreadOutliers).toList();
  }
}

/// Linear interpolation between the closest ranks of [sorted].
double _percentile(List<double> sorted, double level) {
  final double rank = (sorted.length - 1) * level;
  final int low = rank.floor();
  final int high = rank.ceil();
  return sorted[low] + (sorted[high] - sorted[low]) * (rank - low);
}
