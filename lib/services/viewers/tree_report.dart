import 'package:path/path.dart' as p;
import 'package:segui/src/rust/api/tree_report.dart';

/// Loads a tree report from its path.
typedef TreeReportLoader = Future<TreeReportData> Function(String path);

/// Reads a tree `report.json` through the Rust bridge.
Future<TreeReportData> loadTreeReport(String path) {
  return TreeReportServices(path: path).load();
}

/// Labels and counts of [histogram], each bar labeled by its range.
class HistogramBars {
  const HistogramBars({required this.labels, required this.counts});

  final List<String> labels;
  final List<double> counts;

  /// Bars of [histogram], with edges written by [format].
  factory HistogramBars.of(
    HistogramData histogram,
    String Function(double edge) format,
  ) {
    final List<String> labels = [
      for (int i = 0; i < histogram.counts.length; i++)
        '${format(histogram.start + i * histogram.binWidth)}-'
            '${format(histogram.start + (i + 1) * histogram.binWidth)}',
    ];
    return HistogramBars(labels: labels, counts: histogram.counts);
  }
}

/// A bin edge with at most four decimals and no trailing zeros.
String shortNumber(double value) {
  String text = value.toStringAsFixed(4);
  if (text.contains('.')) {
    text =
        text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return text == '-0' ? '0' : text;
}

/// A statistic with [decimals] places, or a dash when there is none.
String formatStat(double? value, {int decimals = 3}) {
  return value != null && value.isFinite
      ? value.toStringAsFixed(decimals)
      : '–';
}

/// Taxa per tree, with the union across trees when it differs.
String taxaLabel(double ntax, double unionNtax, String Function(double) count) {
  return unionNtax > ntax
      ? '${count(ntax)} (${count(unionNtax)} across trees)'
      : count(ntax);
}

/// The tree in [treePaths] written for [locus], matched by file name.
String? locusTreePath(List<String> treePaths, String locus) {
  for (final String path in treePaths) {
    if (p.basenameWithoutExtension(path) == locus) {
      return path;
    }
  }
  return null;
}
