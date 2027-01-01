import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:segui/src/rust/api/report.dart';

/// Summary categories inside a unified `report.json` that have
/// dedicated interactive chart/table viewers in SEGUI.
enum RunReportSummaryKind {
  alignSummary,
  alignDistance,
  contigSummary,
  alignTrim,
  readSummary,
  treeSummary,
  treeInfer,
  treeDistance,
  other,
}

/// Lightweight header parsed directly in Dart from a unified `report.json`
/// without calling across the Rust bridge.
class RunReportHeader {
  const RunReportHeader({
    required this.schemaVersion,
    required this.kind,
    required this.summaryKind,
    required this.frontendName,
    required this.frontendVersion,
    required this.checksumMode,
    required this.inputCount,
    required this.outputCount,
    required this.hasStatistics,
    this.timestampUtc,
  });

  final int schemaVersion;
  final String kind;
  final RunReportSummaryKind summaryKind;
  final String frontendName;
  final String frontendVersion;
  final String checksumMode;
  final int inputCount;
  final int outputCount;
  final bool hasStatistics;

  /// When the run finished, if recorded.
  final DateTime? timestampUtc;
}

/// Most headers kept by [readRunReportHeader].
const int _headerCacheSize = 16;

/// Parsed headers by path, with the file size and modified time they match.
final Map<String, ({int size, DateTime modified, RunReportHeader? header})>
    _headerCache = {};

/// Inspect [file] synchronously and return its [RunReportHeader] if it is a
/// valid unified `report.json` (schema v2 or later), or null otherwise.
///
/// Reads no further than the start of the statistics, since large runs write
/// multi-megabyte reports. Results are cached until the file changes, as
/// widgets call this on every build.
RunReportHeader? readRunReportHeader(File file) {
  if (!file.path.toLowerCase().endsWith('.json')) {
    return null;
  }
  final FileStat stat = file.statSync();
  if (stat.type == FileSystemEntityType.notFound) {
    _headerCache.remove(file.path);
    return null;
  }
  final cached = _headerCache[file.path];
  if (cached != null &&
      cached.size == stat.size &&
      cached.modified == stat.modified) {
    return cached.header;
  }
  final RunReportHeader? header = _parseRunReportHeader(file);
  _headerCache.remove(file.path);
  if (_headerCache.length >= _headerCacheSize) {
    _headerCache.remove(_headerCache.keys.first);
  }
  _headerCache[file.path] =
      (size: stat.size, modified: stat.modified, header: header);
  return header;
}

/// How SEGUL starts the statistics, the last section of a report. Line
/// breaks and indentation make this match only the section itself.
final List<int> _statisticsMarker = ascii.encode(',\n  "statistics": {');

/// The report in [file] with empty statistics, or null when [file] is laid
/// out differently and has to be read whole.
String? _readBeforeStatistics(File file) {
  const int chunkSize = 64 * 1024;
  final RandomAccessFile reader = file.openSync();
  try {
    final BytesBuilder read = BytesBuilder(copy: false);
    // End of the last chunk, where a marker may be cut in two.
    Uint8List tail = Uint8List(0);
    while (true) {
      final Uint8List chunk = reader.readSync(chunkSize);
      if (chunk.isEmpty) return null;
      final Uint8List window = Uint8List.fromList([...tail, ...chunk]);
      final int start = read.length - tail.length;
      read.add(chunk);
      final int found = _indexOf(window, _statisticsMarker);
      if (found >= 0) {
        final Uint8List head =
            Uint8List.sublistView(read.takeBytes(), 0, start + found);
        return '${utf8.decode(head)},"statistics":{}}';
      }
      final int keep = _statisticsMarker.length - 1;
      tail = window.length <= keep
          ? window
          : Uint8List.sublistView(window, window.length - keep);
    }
  } finally {
    reader.closeSync();
  }
}

int _indexOf(Uint8List bytes, List<int> pattern) {
  for (int i = 0; i <= bytes.length - pattern.length; i++) {
    int j = 0;
    while (j < pattern.length && bytes[i + j] == pattern[j]) {
      j++;
    }
    if (j == pattern.length) return i;
  }
  return -1;
}

RunReportHeader? _parseRunReportHeader(File file) {
  try {
    final Object? decoded =
        jsonDecode(_readBeforeStatistics(file) ?? file.readAsStringSync());
    if (decoded is! Map<String, dynamic>) {
      return null;
    }
    final int? schemaVersion = (decoded['schema_version'] as num?)?.toInt();
    final String? kind = decoded['kind'] as String?;
    final Object? run = decoded['run'];
    final Object? inputs = decoded['inputs'];
    final Object? outputs = decoded['outputs'];
    if (schemaVersion == null ||
        schemaVersion < 2 ||
        kind == null ||
        run is! Map<String, dynamic> ||
        inputs is! Map<String, dynamic> ||
        outputs is! Map<String, dynamic>) {
      return null;
    }
    final Map<String, dynamic>? frontend =
        run['frontend'] as Map<String, dynamic>?;
    final List<dynamic> primary =
        inputs['primary'] as List<dynamic>? ?? const [];
    final List<dynamic> outFiles =
        outputs['files'] as List<dynamic>? ?? const [];

    final RunReportSummaryKind summaryKind = switch (kind) {
      'align.summary' => RunReportSummaryKind.alignSummary,
      'align.distance' => RunReportSummaryKind.alignDistance,
      'align.trim' => RunReportSummaryKind.alignTrim,
      'contig.summary' => RunReportSummaryKind.contigSummary,
      'read.summary' => RunReportSummaryKind.readSummary,
      'tree.summary' => RunReportSummaryKind.treeSummary,
      'tree.infer' => RunReportSummaryKind.treeInfer,
      'tree.distance' => RunReportSummaryKind.treeDistance,
      _ => RunReportSummaryKind.other,
    };

    return RunReportHeader(
      schemaVersion: schemaVersion,
      kind: kind,
      summaryKind: summaryKind,
      frontendName: frontend?['name'] as String? ?? 'segul',
      frontendVersion: frontend?['version'] as String? ?? '',
      checksumMode: run['checksum_mode'] as String? ?? 'none',
      inputCount: primary.length,
      outputCount: outFiles.length,
      hasStatistics: decoded['statistics'] is Map<String, dynamic>,
      timestampUtc: DateTime.tryParse(run['timestamp_utc'] as String? ?? ''),
    );
  } catch (_) {
    return null;
  }
}

/// Whether [file] is a unified `report.json` (schema v2 or later).
bool isRunReportFile(File file) => readRunReportHeader(file) != null;

/// Name and step count of a `segul-workflow.json` recipe.
class WorkflowHeader {
  const WorkflowHeader({required this.name, required this.stepCount});

  final String name;
  final int stepCount;
}

/// Reads [file] as a `segul-workflow.json` recipe, or returns null when it
/// is not one.
WorkflowHeader? readWorkflowHeader(File file) {
  if (!file.path.toLowerCase().endsWith('.json') || !file.existsSync()) {
    return null;
  }
  try {
    final Object? decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map<String, dynamic>) {
      return null;
    }
    final Object? steps = decoded['steps'];
    if (decoded['schema_version'] is! num ||
        decoded.containsKey('kind') ||
        steps is! List) {
      return null;
    }
    return WorkflowHeader(
      name: decoded['name'] as String? ?? '',
      stepCount: steps.length,
    );
  } catch (_) {
    return null;
  }
}

/// Whether [file] is a `segul-workflow.json` recipe.
bool isWorkflowFile(File file) => readWorkflowHeader(file) != null;

/// Reads a JSON report and returns its statistics map, unwrapping unified
/// envelopes when present and falling back to the root object for legacy v1
/// `*-report.json` files. Parses on another isolate, so a large report does
/// not freeze the app.
Future<Map<String, dynamic>?> readReportStatisticsOrLegacy(File file) {
  final String path = file.path;
  return Isolate.run(() => _readStatistics(path));
}

Map<String, dynamic>? _readStatistics(String path) {
  final Object? decoded = jsonDecode(File(path).readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    return null;
  }
  if (decoded['schema_version'] is num &&
      decoded['statistics'] is Map<String, dynamic>) {
    return decoded['statistics'] as Map<String, dynamic>;
  }
  return decoded;
}

/// A byte count in B, KB, MB, or GB with one decimal above bytes.
String formatBytes(BigInt bytes) {
  const List<String> units = ['B', 'KB', 'MB', 'GB', 'TB'];
  double value = bytes.toDouble();
  int unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return unit == 0
      ? '${bytes.toInt()} B'
      : '${value.toStringAsFixed(1)} ${units[unit]}';
}

/// Labels for the machine a run report recorded. Hardware details exist in
/// schema v3 and later; the label is null when the report does not have it.
extension RunReportHardware on RunReportSummary {
  /// OS (with version when known), architecture, and threads used.
  String get platformLabel {
    final String system =
        osVersion == null || osVersion!.isEmpty ? os : osVersion!;
    return '$system $arch, $threads threads';
  }

  /// CPU model with its physical core count.
  String? get cpuLabel {
    final String? model = cpuModel;
    final BigInt? cores = cpuCores;
    if (model == null && cores == null) {
      return null;
    }
    final String coreText = cores == null ? '' : '$cores cores';
    if (model == null) {
      return coreText;
    }
    return cores == null ? model : '$model, $coreText';
  }

  /// Total memory of the machine.
  String? get memoryLabel {
    final BigInt? bytes = memoryBytes;
    return bytes == null ? null : formatBytes(bytes);
  }

  /// GPU model and backend, or Not used. Null for reports before schema v3.
  String? get gpuLabel {
    if (schemaVersion < 3) {
      return null;
    }
    if (!gpuAccelerated) {
      return 'Not used';
    }
    final String model = gpuModel ?? 'GPU';
    return gpuBackend == null ? model : '$model ($gpuBackend)';
  }

  /// Target the SEGUL build was made for.
  String? get buildLabel => target.isEmpty ? null : target;
}

/// Run time from [ms] milliseconds in ms, seconds, or minutes.
String formatRuntime(BigInt ms) {
  final int value = ms.toInt();
  if (value < 1000) {
    return '$value ms';
  }
  if (value < 60000) {
    return '${(value / 1000).toStringAsFixed(1)} s';
  }
  return '${value ~/ 60000} min ${(value % 60000) ~/ 1000} s';
}

/// A recorded parameter value as short text: Yes or No for booleans,
/// comma-separated lists, and compact JSON for maps.
String formatParameter(Object? value) {
  return switch (value) {
    null => '–',
    true => 'Yes',
    false => 'No',
    String() when value.isEmpty => '–',
    List() when value.isEmpty => '–',
    List() when value.every((v) => v is! Map && v is! List) => value.join(', '),
    Map() || List() => jsonEncode(value),
    _ => value.toString(),
  };
}

/// Whether a verification [status] means the file does not match.
bool isVerifyProblem(String status) => status != 'ok' && status != 'unchecked';

/// Short label of a verification [status].
String verifyStatusLabel(String status) {
  return switch (status) {
    'ok' => 'Match',
    'unchecked' => 'Size matches',
    'missing' => 'Missing',
    'size_mismatch' => 'Size differs',
    'mismatch' => 'Checksum differs',
    _ => status,
  };
}

/// Counts of verification results in one manifest section.
class VerifyCounts {
  const VerifyCounts({
    this.ok = 0,
    this.unchecked = 0,
    this.problems = 0,
  });

  final int ok;
  final int unchecked;
  final int problems;

  /// Counts of [statuses], ignoring nulls for files not verified.
  factory VerifyCounts.of(Iterable<String?> statuses) {
    int ok = 0;
    int unchecked = 0;
    int problems = 0;
    for (final String? status in statuses) {
      if (status == null) continue;
      if (status == 'ok') {
        ok++;
      } else if (status == 'unchecked') {
        unchecked++;
      } else {
        problems++;
      }
    }
    return VerifyCounts(ok: ok, unchecked: unchecked, problems: problems);
  }

  bool get isEmpty => ok + unchecked + problems == 0;
}

/// Recorded parameters of a run, or an empty map when [jsonText] is not a
/// JSON object.
Map<String, dynamic> parseReportParameters(String jsonText) {
  if (jsonText.trim().isEmpty) {
    return const <String, dynamic>{};
  }
  try {
    final Object? decoded = jsonDecode(jsonText);
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry(k.toString(), v));
    }
  } on FormatException {
    // Not JSON; show no parameters.
  }
  return const <String, dynamic>{};
}
