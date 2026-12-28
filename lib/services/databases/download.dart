//! Downloads selected records into SEGUI's data folder.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/types.dart';

/// Folder of downloads in SEGUI's data folder. The input cache is emptied
/// at startup and whenever inputs change, so downloads cannot live there.
const String downloadsDirName = 'downloads';

/// File listing the origin of each sequence, beside every download.
const String sourcesFileName = 'sources.tsv';

/// Phase of a download job.
enum DownloadStage {
  connecting,
  downloading,
  retrying,
  verifying,
  decompressing,
  preparing,
}

/// Per-record download state.
enum RecordDownloadStatus { pending, active, done, failed }

class DownloadProgress {
  const DownloadProgress({
    required this.done,
    required this.total,
    this.bytes = 0,
    this.bytesTotal = 0,
    this.bytesPerSecond,
    this.stage = DownloadStage.downloading,
    this.retryAttempt,
    this.retryMax,
    this.statuses = const {},
  });

  final int done;
  final int total;
  final int bytes;

  /// Zero when the archive does not give sizes.
  final int bytesTotal;

  /// Rolling transfer speed, or null before the first sample.
  final int? bytesPerSecond;
  final DownloadStage stage;
  final int? retryAttempt;
  final int? retryMax;
  final Map<String, RecordDownloadStatus> statuses;
}

class DownloadFailure {
  const DownloadFailure({required this.record, required this.reason});

  final DatabaseRecord record;
  final String reason;
}

class DownloadReport {
  const DownloadReport({required this.completed, required this.failures});

  final int completed;
  final List<DownloadFailure> failures;

  bool get isComplete => failures.isEmpty;
}

/// Files ready to become inputs.
class CompletedDownload {
  const CompletedDownload({required this.files, required this.dataType});

  final List<File> files;

  /// SEGUL data type of the sequences, or null for reads and assemblies.
  final String? dataType;
}

/// One download. [run] can be repeated to retry what failed, and nothing is
/// visible until [commit]. [discard] deletes everything.
abstract interface class DownloadHandle {
  Future<DownloadReport> run({
    CancelToken? cancel,
    void Function(DownloadProgress progress)? onProgress,
  });

  Future<CompletedDownload> commit();

  Future<void> discard();
}

/// Name of the file at [path] without its extensions, to compare with the
/// names of new downloads.
String inputStem(String path) {
  String name = p.basename(path);
  if (p.extension(name).toLowerCase() == '.gz') {
    name = p.withoutExtension(name);
  }
  return p.withoutExtension(name);
}
