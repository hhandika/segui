import 'package:path/path.dart' as p;
import 'package:segui/services/viewers/alignment_report.dart';
import 'package:segui/src/rust/api/trim_report.dart';

/// Loads a trimming report from its path.
typedef TrimReportLoader = Future<TrimReportData> Function(String path);

/// Share of sites removed above which trimming is heavy, from 0 to 1. Light
/// trimming has little effect on trees (Tan et al. 2015).
const double heavyTrimming = 0.2;

/// Reads a trimming `report.json` through the Rust bridge.
Future<TrimReportData> loadTrimReport(String path) {
  return TrimReportServices(path: path).load();
}

/// Label of a reason that sites were removed.
String trimReasonLabel(String reason) => switch (reason) {
      'missing_data' => 'Missing data',
      'pars_inf' => 'Not informative',
      'auto_gap' => 'Gap cutoff',
      'singleton' => 'Singletons',
      'entropy' => 'Entropy',
      'codon' => 'Rest of codon',
      'short_block' => 'Short blocks',
      _ => reason,
    };

/// Share of [before] that is gone in [after], in percent.
double percentLost(double before, double after) =>
    before > 0 ? 100 * (before - after) / before : 0;

/// What trimming did, over every alignment.
class TrimOverview {
  TrimOverview.of(TrimReportData report)
      : alignments = report.loci.paths.length,
        sitesBefore = _sum(report.loci.sitesBefore),
        sitesAfter = _sum(report.loci.sitesAfter),
        unchanged = report.loci.sitesRemoved.where((v) => v == 0).length,
        emptied = report.loci.sitesAfter.where((v) => v == 0).length,
        percentRemoved = [
          for (int i = 0; i < report.loci.paths.length; i++)
            percentLost(report.loci.sitesBefore[i], report.loci.sitesAfter[i]),
        ];

  final int alignments;
  final double sitesBefore;
  final double sitesAfter;

  /// Alignments that kept every site, and those that kept none.
  final int unchanged;
  final int emptied;

  /// Sites removed from each alignment, in percent.
  final List<double> percentRemoved;

  double get sitesRemoved => sitesBefore - sitesAfter;

  /// Alignments that lost more sites than [heavyTrimming].
  int get heavy => percentRemoved.where((v) => v > 100 * heavyTrimming).length;

  /// Alignments in each tenth of sites removed.
  Histogram get histogram {
    final List<double> counts = List<double>.filled(10, 0);
    for (final double value in percentRemoved) {
      counts[(value / 10).floor().clamp(0, 9)]++;
    }
    return Histogram(
      labels: [for (int i = 0; i < 10; i++) '${10 * i}-${10 * (i + 1)}'],
      counts: counts,
    );
  }

  static double _sum(List<double> values) => values.fold(0, (a, b) => a + b);
}

/// File names of the alignments.
List<String> trimLocusNames(TrimLociData loci) =>
    [for (final String path in loci.paths) p.basename(path)];
