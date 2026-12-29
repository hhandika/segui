import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:segui/services/viewers/run_report.dart' show formatBytes;
import 'package:segui/src/rust/api/history.dart';

/// Longest and shortest times further apart than this are not worth showing.
const int _maxRangeRatio = 10;

/// Runs shorter than this need no estimate.
const Duration _minShown = Duration(seconds: 2);

/// Time a run is likely to take, from past runs.
class RunEstimate {
  const RunEstimate({required this.low, required this.high});

  /// Returns null when the times are too short or too far apart to help.
  static RunEstimate? fromTimes(
      {required Duration low, required Duration high}) {
    final bool isWide =
        high.inMilliseconds > low.inMilliseconds * _maxRangeRatio;
    if (high < _minShown || isWide) {
      return null;
    }
    return RunEstimate(low: low, high: high);
  }

  final Duration low;
  final Duration high;

  /// The range in one unit when possible, such as `1–3 min`.
  String get label {
    final (int lowValue, String lowUnit) = _round(low);
    final (int highValue, String highUnit) = _round(high);
    if (lowUnit != highUnit) {
      return '$lowValue $lowUnit–$highValue $highUnit';
    }
    return lowValue == highValue
        ? '$highValue $highUnit'
        : '$lowValue–$highValue $highUnit';
  }

  static (int, String) _round(Duration time) {
    final double seconds = time.inMilliseconds / 1000;
    if (seconds.round() < 60) {
      return (seconds.round().clamp(1, 59), 's');
    }
    if ((seconds / 60).round() < 60) {
      return ((seconds / 60).round(), 'min');
    }
    return ((seconds / 3600).round(), 'h');
  }
}

/// A completed run in the run history.
class PastRun {
  const PastRun({
    required this.title,
    required this.kind,
    required this.source,
    required this.finishedAt,
    required this.time,
    required this.inputFiles,
    required this.inputBytes,
    required this.reportPath,
    required this.hasReport,
    this.isReplaced = false,
  });

  factory PastRun.fromEntry(
    RunHistoryEntry entry, {
    required String? Function(String kind) toolTitle,
    bool isReplaced = false,
  }) {
    return PastRun(
      title: toolTitle(entry.kind) ??
          toBeginningOfSentenceCase(entry.kind.replaceAll('.', ' ')),
      kind: entry.kind,
      source: switch (entry.frontend) {
        'segui' => 'SEGUI',
        'segul-cli' => 'Command line',
        final String other => other,
      },
      finishedAt: DateTime.parse(entry.timestampUtc).toLocal(),
      time: Duration(milliseconds: entry.totalMs.toInt()),
      inputFiles: entry.inputFiles.toInt(),
      inputBytes: entry.inputBytes,
      reportPath: entry.reportPath,
      hasReport: entry.hasReport,
      isReplaced: isReplaced,
    );
  }

  /// Runs from [entries], newest first. A report holds only the last run
  /// that wrote it, so earlier ones are marked as replaced.
  static List<PastRun> fromEntries(
    List<RunHistoryEntry> entries, {
    required String? Function(String kind) toolTitle,
  }) {
    final Set<String> seen = {};
    return [
      for (final RunHistoryEntry entry in entries)
        PastRun.fromEntry(
          entry,
          toolTitle: toolTitle,
          isReplaced: !seen.add(p.normalize(entry.reportPath)),
        ),
    ];
  }

  /// Tool name, or the task kind without a matching tool.
  final String title;
  final String kind;

  /// App that ran the task.
  final String source;
  final DateTime finishedAt;
  final Duration time;
  final int inputFiles;
  final BigInt inputBytes;
  final String reportPath;

  /// False when the report was moved or deleted.
  final bool hasReport;

  /// Whether a later run wrote its report over this one.
  final bool isReplaced;

  bool get canOpen => hasReport && !isReplaced;

  /// Last two folders of the report, enough to tell runs apart.
  String get folder {
    final List<String> parts = p.split(p.dirname(reportPath));
    return p
        .joinAll(parts.length > 2 ? parts.sublist(parts.length - 2) : parts);
  }

  String get inputLabel {
    final String files = NumberFormat.decimalPattern().format(inputFiles);
    return '$files ${inputFiles == 1 ? 'file' : 'files'}'
        ' · ${formatBytes(inputBytes)}';
  }

  /// Time of day the run finished.
  String get clockLabel => DateFormat('HH:mm').format(finishedAt);

  String get timeLabel {
    if (time.inSeconds < 1) {
      return '< 1 s';
    }
    if (time.inMinutes < 1) {
      return '${time.inSeconds} s';
    }
    return time.inHours < 1
        ? '${time.inMinutes} min ${time.inSeconds.remainder(60)} s'
        : '${time.inHours} h ${time.inMinutes.remainder(60)} min';
  }

  /// Whether every word of [query] is in the tool, folder, or source.
  bool matches(String query) {
    final String text = '$title $kind $reportPath $source'.toLowerCase();
    return query
        .toLowerCase()
        .trim()
        .split(RegExp(r'\s+'))
        .every(text.contains);
  }
}

/// Runs that finished on the same day.
class PastRunDay {
  const PastRunDay({required this.date, required this.runs});

  /// Groups [runs] by day, keeping their order.
  static List<PastRunDay> group(List<PastRun> runs) {
    final List<PastRunDay> days = [];
    for (final PastRun run in runs) {
      final DateTime date = _dateOnly(run.finishedAt);
      if (days.isEmpty || days.last.date != date) {
        days.add(PastRunDay(date: date, runs: []));
      }
      days.last.runs.add(run);
    }
    return days;
  }

  final DateTime date;
  final List<PastRun> runs;

  String label(DateTime now) => formatRunDay(date, now);
}

/// Today, Yesterday, or the date of [time], with the year when it is not
/// this year.
String formatRunDay(DateTime time, DateTime now) {
  final DateTime date = _dateOnly(time);
  final DateTime today = _dateOnly(now);
  if (date == today) {
    return 'Today';
  }
  if (date == DateTime(today.year, today.month, today.day - 1)) {
    return 'Yesterday';
  }
  return DateFormat(date.year == today.year ? 'd MMMM' : 'd MMMM y')
      .format(date);
}

DateTime _dateOnly(DateTime time) => DateTime(time.year, time.month, time.day);

/// Run history shared with the SEGUL command line on computers.
class RunHistoryServices {
  const RunHistoryServices();

  /// Turns recording on or off for the runs that follow.
  Future<void> configure({required bool isEnabled}) async {
    try {
      final dir = await getApplicationSupportDirectory();
      await setHistoryConfig(isEnabled: isEnabled, appDir: dir.path);
    } catch (_) {
      // Tasks run without a history, as in tests without the Rust library.
    }
  }

  /// Lists past runs, newest first.
  Future<List<PastRun>> list({
    required String? Function(String kind) toolTitle,
  }) async {
    return PastRun.fromEntries(await listHistory(), toolTitle: toolTitle);
  }

  /// Clears past runs and returns how many there were.
  Future<int> clear() async => (await clearHistory()).toInt();

  /// Estimates a run of [taskKind] on [files], or null without enough
  /// similar runs.
  Future<RunEstimate?> estimate({
    required String taskKind,
    required List<String> files,
  }) async {
    final RunTimeEstimate? times =
        await estimateRunTime(kind: taskKind, files: files);
    if (times == null) {
      return null;
    }
    return RunEstimate.fromTimes(
      low: Duration(milliseconds: times.lowMs.toInt()),
      high: Duration(milliseconds: times.highMs.toInt()),
    );
  }
}
