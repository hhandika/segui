import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/alignment_report.dart';
import 'package:segui/services/viewers/contig_report.dart';
import 'package:segui/services/viewers/csv.dart';
import 'package:segui/services/viewers/distance_report.dart';
import 'package:segui/services/viewers/read_report.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/src/rust/api/maf_view.dart';
import 'package:segui/src/rust/api/tree_view.dart';

/// Bytes read from the start of a NEXUS file to tell its blocks apart.
const int _nexusHeaderBytes = 16 * 1024;

/// Bytes read first when checking many NEXUS files, enough to reach the
/// data block of most alignments.
const int _nexusStartBytes = 1024;

/// Largest file the inspector reads in full for its counts. FASTA
/// alignments are indexed rather than read, so any size is counted.
const int inspectorContentLimitBytes = 64 * 1024 * 1024;

/// Counts shown with thousands separators, such as 12,345.
final NumberFormat _countFormat = NumberFormat('#,##0');

/// NEXUS blocks that hold sequences.
const Set<String> _nexusSequenceBlocks = {'data', 'characters', 'unaligned'};

/// What a file holds, which decides the viewer that opens it.
enum FileContentKind {
  alignment('Sequences'),
  partition('Partition'),
  table('Table'),
  readReport('Read report'),
  alignmentReport('Alignment report'),
  distanceReport('Distance report'),
  contigReport('Contig report'),
  trimReport('Trimming report'),
  treeReport('Tree report'),
  runReport('Run report'),
  tree('Tree'),
  maf('Multiple alignment'),
  text('Text'),
  other('Other');

  const FileContentKind(this.label);

  final String label;
}

/// Lowercase NEXUS [header] without comments.
String _nexusText(String header) {
  return header.replaceAll(RegExp(r'\[[^\]]*\]'), ' ').toLowerCase();
}

/// Whether the start of a NEXUS file, [start], opens a sequence block
/// outside any comment. A comment still open at the end of [start] could
/// hide the block, so it counts as unclear.
bool hasNexusSequenceBlock(String start) {
  final String text = _nexusText(start);
  return !text.contains('[') &&
      _nexusBlocks(text).any(_nexusSequenceBlocks.contains);
}

/// Names of the NEXUS blocks that start in [text].
Iterable<String> _nexusBlocks(String text) {
  return RegExp(r'\bbegin\s+(\w+)\s*;')
      .allMatches(text)
      .map((match) => match.group(1)!);
}

/// Whether the start of a NEXUS file, [header], has a sets block and no
/// sequence block, as in a partition written by SEGUL.
bool isNexusPartitionHeader(String header) {
  final String text = _nexusText(header);
  final Iterable<String> blocks = _nexusBlocks(text);
  if (blocks.any(_nexusSequenceBlocks.contains) ||
      RegExp(r'\bmatrix\b').hasMatch(text)) {
    return false;
  }
  return blocks.contains('sets') || RegExp(r'\bcharset\b').hasMatch(text);
}

/// Whether the start of a NEXUS file, [header], has a trees block and no
/// sequence block.
bool isNexusTreeHeader(String header) {
  final Iterable<String> blocks = _nexusBlocks(_nexusText(header));
  return blocks.contains('trees') && !blocks.any(_nexusSequenceBlocks.contains);
}

/// Whether [file] is a NEXUS partition rather than a NEXUS alignment.
Future<bool> isNexusPartition(File file) async {
  final String? header = await _readNexusHeader(file);
  return header != null && isNexusPartitionHeader(header);
}

/// Whether [file] is a NEXUS tree file rather than a NEXUS alignment.
Future<bool> isNexusTree(File file) async {
  final String? header = await _readNexusHeader(file);
  return header != null && isNexusTreeHeader(header);
}

// The start of a NEXUS [file], or null for other files.
Future<String?> _readNexusHeader(File file) async {
  if (!nexusExtensions.contains(file.fileExtension.toLowerCase())) {
    return null;
  }
  try {
    final List<int> bytes = await file
        .openRead(0, _nexusHeaderBytes)
        .fold<List<int>>([], (all, chunk) => all..addAll(chunk));
    return utf8.decode(bytes, allowMalformed: true);
  } on FileSystemException {
    return null;
  }
}

/// What [file] holds, read from its extension and, for NEXUS and text
/// files, the start of its content. Gzipped trees open in the tree viewer
/// and MAF in their viewers, and other gzipped text, such as reads and
/// BED, as text. Files with other extensions
/// are [FileContentKind.other]; [fileOpeningOf] then reads their content.
Future<FileContentKind> contentKindOf(File file) async {
  final String ext = file.fileExtension.toLowerCase();
  if (partitionExtensions.contains(ext)) {
    return FileContentKind.partition;
  }
  if (isAlignmentViewable(file)) {
    final String? header = await _readNexusHeader(file);
    if (header != null && isNexusTreeHeader(header)) {
      return FileContentKind.tree;
    }
    if (header != null && isNexusPartitionHeader(header)) {
      return FileContentKind.partition;
    }
    return FileContentKind.alignment;
  }
  if (isGzipPath(file.path)) {
    if (isTreePath(file.path)) return FileContentKind.tree;
    if (mafExtensions.contains(gzipInnerExtension(file.path))) {
      return FileContentKind.maf;
    }
    return gzipTextExtensions.contains(gzipInnerExtension(file.path))
        ? FileContentKind.text
        : FileContentKind.other;
  }
  if (tabularExtensions.contains(ext)) {
    return FileContentKind.table;
  }
  if (mafExtensions.contains(ext)) {
    return FileContentKind.maf;
  }
  // Reads have no viewer of their own, so they show as text.
  if (fastqExtensions.contains(ext)) {
    return FileContentKind.text;
  }
  if (isReadReport(file)) {
    return FileContentKind.readReport;
  }
  if (isAlignmentReport(file)) {
    return FileContentKind.alignmentReport;
  }
  if (isDistanceReport(file)) {
    return FileContentKind.distanceReport;
  }
  if (isContigReport(file)) {
    return FileContentKind.contigReport;
  }
  final RunReportHeader? v2 = readRunReportHeader(file);
  if (v2 != null) {
    return switch (v2.summaryKind) {
      RunReportSummaryKind.alignSummary => FileContentKind.alignmentReport,
      RunReportSummaryKind.alignDistance => FileContentKind.distanceReport,
      RunReportSummaryKind.contigSummary => FileContentKind.contigReport,
      RunReportSummaryKind.alignTrim => v2.hasStatistics
          ? FileContentKind.trimReport
          : FileContentKind.runReport,
      RunReportSummaryKind.readSummary => v2.hasStatistics
          ? FileContentKind.readReport
          : FileContentKind.runReport,
      RunReportSummaryKind.treeSummary ||
      RunReportSummaryKind.treeInfer ||
      RunReportSummaryKind.treeDistance =>
        v2.hasStatistics
            ? FileContentKind.treeReport
            : FileContentKind.runReport,
      RunReportSummaryKind.other => FileContentKind.runReport,
    };
  }
  if (treeViewerExtensions.contains(ext)) {
    return FileContentKind.tree;
  }
  if (plainTextExtensions.contains(ext)) {
    if (p.basenameWithoutExtension(file.path).endsWith('_partition')) {
      return FileContentKind.partition;
    }
    return FileContentKind.text;
  }
  return FileContentKind.other;
}

/// Fewest candidate files checked on background isolates. Smaller lists
/// are checked in place, which avoids the cost of starting isolates.
const int _isolateMinFiles = 200;

/// Files in [files] the alignment viewer can open, leaving out NEXUS
/// partitions and trees.
///
/// Checking a NEXUS file reads and scans its start, so large lists, such as
/// a folder of 13,000 loci, are split across background isolates to keep
/// the app responsive.
Future<List<File>> alignmentFilesOf(Iterable<File> files) {
  final List<File> candidates = files.where(isAlignmentViewable).toList();
  return _filesWhere(candidates, _isAlignmentSync);
}

/// Files in [files] the tree viewer opens, by extension and, for NEXUS, the
/// start of their content. Large lists are checked in the background, as in
/// [alignmentFilesOf].
Future<List<File>> treeFilesOf(Iterable<File> files) {
  final List<File> candidates =
      files.where((file) => isTreePath(file.path)).toList();
  return _filesWhere(candidates, _isTreeSync);
}

/// The [candidates] that pass [check], a top-level function so it can run
/// on background isolates.
Future<List<File>> _filesWhere(
  List<File> candidates,
  bool Function(String path) check,
) async {
  if (candidates.length < _isolateMinFiles) {
    return candidates.where((file) => check(file.path)).toList();
  }
  final List<String> paths = [for (final File file in candidates) file.path];
  final int workers = math.max(
    1,
    math.min(Platform.numberOfProcessors, paths.length ~/ _isolateMinFiles),
  );
  final int chunk = (paths.length / workers).ceil();
  final List<List<bool>> results = await Future.wait([
    for (int start = 0; start < paths.length; start += chunk)
      _checkInIsolate(
        paths.sublist(start, math.min(start + chunk, paths.length)),
        check,
      ),
  ]);
  final List<bool> passes = results.expand((r) => r).toList();
  return [
    for (int i = 0; i < candidates.length; i++)
      if (passes[i]) candidates[i],
  ];
}

Future<List<bool>> _checkInIsolate(
  List<String> paths,
  bool Function(String path) check,
) {
  return Isolate.run(() => [for (final String path in paths) check(path)]);
}

/// Whether the tree viewer opens [path], read without awaiting so it can
/// run on a background isolate. Matches [contentKindOf].
bool _isTreeSync(String path) {
  if (isGzipPath(path)) return isTreePath(path);
  final String ext = File(path).fileExtension.toLowerCase();
  if (!nexusExtensions.contains(ext)) return treeViewerExtensions.contains(ext);
  try {
    final RandomAccessFile handle = File(path).openSync();
    try {
      // Most NEXUS alignments show their data block at once.
      final String start = utf8.decode(
        handle.readSync(_nexusStartBytes),
        allowMalformed: true,
      );
      if (hasNexusSequenceBlock(start)) return false;
      handle.setPositionSync(0);
      return isNexusTreeHeader(
        utf8.decode(handle.readSync(_nexusHeaderBytes), allowMalformed: true),
      );
    } finally {
      handle.closeSync();
    }
  } on FileSystemException {
    return false;
  }
}

/// Whether the alignment viewer can open [path], read without awaiting so
/// it can run on a background isolate. Matches [contentKindOf].
bool _isAlignmentSync(String path) {
  final File file = File(path);
  if (partitionExtensions.contains(file.fileExtension.toLowerCase())) {
    return false;
  }
  if (!nexusExtensions.contains(file.fileExtension.toLowerCase())) {
    return true;
  }
  try {
    final RandomAccessFile handle = file.openSync();
    try {
      // Most NEXUS alignments show their data block within the first few
      // lines, so the full header is read only when the start is unclear.
      final String start = utf8.decode(
        handle.readSync(_nexusStartBytes),
        allowMalformed: true,
      );
      if (hasNexusSequenceBlock(start)) {
        return true;
      }
      handle.setPositionSync(0);
      final String header = utf8.decode(
        handle.readSync(_nexusHeaderBytes),
        allowMalformed: true,
      );
      return !(isNexusTreeHeader(header) || isNexusPartitionHeader(header));
    } finally {
      handle.closeSync();
    }
  } on FileSystemException {
    return true;
  }
}

/// One partition: its name and the sites it spans.
class PartitionEntry {
  const PartitionEntry({required this.name, required this.lastSite});

  final String name;

  /// Last one-based site in the partition's ranges.
  final int lastSite;
}

/// Partitions in a NEXUS sets block (`charset name = 1-100;`) or a
/// RAxML partition file (`DNA, name = 1-100`).
List<PartitionEntry> parsePartitions(String text) {
  final String content = text.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
  final Iterable<RegExpMatch> nexus = RegExp(
    r'\bcharset\s+([^=;]+?)\s*=\s*([^;]+);',
    caseSensitive: false,
  ).allMatches(content);
  if (nexus.isNotEmpty) {
    return [
      for (final match in nexus) _entry(match.group(1)!, match.group(2)!),
    ];
  }
  final RegExp raxml =
      RegExp(r'^(?:[^,=]+,)?\s*([^,=]+?)\s*=\s*([\d\s\-\\,]+)$');
  return [
    for (final line in const LineSplitter().convert(content))
      if (raxml.firstMatch(line.trim()) case final RegExpMatch match)
        _entry(match.group(1)!, match.group(2)!),
  ];
}

// Codon strides such as `\3` are not sites.
PartitionEntry _entry(String name, String ranges) {
  final Iterable<int> sites = RegExp(r'\d+')
      .allMatches(ranges.replaceAll(RegExp(r'\\\d+'), ''))
      .map((match) => int.parse(match.group(0)!));
  return PartitionEntry(
    name: name.trim(),
    lastSite: sites.isEmpty ? 0 : sites.reduce((a, b) => a > b ? a : b),
  );
}

/// A fact about an inspected file, as a label and its value.
class InspectionDetail {
  const InspectionDetail(this.label, this.value);

  final String label;
  final String value;
}

/// What the workbench inspector shows about one file.
class FileInspection {
  const FileInspection({
    required this.file,
    required this.kind,
    required this.format,
    required this.details,
    this.note,
  });

  final File file;
  final FileContentKind kind;
  final FileIconType format;

  /// Size and content counts, such as sequences and sites.
  final List<InspectionDetail> details;

  /// Why counts are missing, such as a file too large to read here.
  final String? note;
}

/// Loads the sequences of an alignment file.
typedef AlignmentLoader = Future<AlignmentViewData> Function(String path);

/// Reads a file's kind, size, and content counts for the inspector.
class FileInspector {
  const FileInspector({
    required this.loadAlignment,
    this.loadTable = readTable,
  });

  final AlignmentLoader loadAlignment;
  final TableLoader loadTable;

  Future<FileInspection> inspect(File file) async {
    final FileIconType format =
        FileIconType.fromFileName(p.basename(file.path));
    if (!await file.exists()) {
      return FileInspection(
        file: file,
        kind: FileContentKind.other,
        format: format,
        details: const [],
        note: 'The file no longer exists.',
      );
    }
    final FileContentKind kind = await contentKindOf(file);
    final int bytes = await file.length();
    final List<InspectionDetail> details = [
      InspectionDetail('Format', format.label),
      InspectionDetail('Content', kind.label),
      InspectionDetail('Size', FileUtils().formatSize(bytes)),
    ];
    if (kind == FileContentKind.other) {
      return FileInspection(
        file: file,
        kind: kind,
        format: format,
        details: details,
      );
    }
    final bool isIndexed =
        kind == FileContentKind.alignment && format == FileIconType.fasta;
    if (bytes > inspectorContentLimitBytes && !isIndexed) {
      return FileInspection(
        file: file,
        kind: kind,
        format: format,
        details: details,
        note: 'Too large to count here. Open it to see its content.',
      );
    }
    try {
      details.addAll(await _contentDetails(file, kind));
    } catch (_) {
      return FileInspection(
        file: file,
        kind: kind,
        format: format,
        details: details,
        note: 'Could not read the file content.',
      );
    }
    return FileInspection(
      file: file,
      kind: kind,
      format: format,
      details: details,
    );
  }

  Future<List<InspectionDetail>> _contentDetails(
    File file,
    FileContentKind kind,
  ) async {
    switch (kind) {
      case FileContentKind.alignment:
        final AlignmentViewData data = await loadAlignment(file.path);
        data.dispose();
        return [
          InspectionDetail('Sequences', _countFormat.format(data.names.length)),
          InspectionDetail(
            data.isAligned ? 'Sites' : 'Longest sequence',
            _countFormat.format(data.length),
          ),
          InspectionDetail('Data type', data.isDna ? 'DNA' : 'Amino acid'),
          InspectionDetail('Aligned', data.isAligned ? 'Yes' : 'No'),
        ];
      case FileContentKind.partition:
        final List<PartitionEntry> partitions =
            parsePartitions(await file.readAsString());
        final int sites = partitions.fold(
          0,
          (last, entry) => entry.lastSite > last ? entry.lastSite : last,
        );
        return [
          InspectionDetail(
              'Partitions', _countFormat.format(partitions.length)),
          if (sites > 0) InspectionDetail('Sites', _countFormat.format(sites)),
        ];
      case FileContentKind.table:
        final List<List<dynamic>> rows = await loadTable(file);
        return [
          InspectionDetail(
            'Rows',
            _countFormat.format(rows.isEmpty ? 0 : rows.length - 1),
          ),
          InspectionDetail(
            'Columns',
            _countFormat.format(rows.isEmpty ? 0 : rows.first.length),
          ),
        ];
      case FileContentKind.readReport:
        final Map<String, dynamic>? report =
            await readReportStatisticsOrLegacy(file);
        final List<dynamic> samples =
            report?['samples'] as List<dynamic>? ?? const [];
        return [
          InspectionDetail('Samples', _countFormat.format(samples.length)),
        ];
      case FileContentKind.alignmentReport:
        final Map<String, dynamic>? report =
            await readReportStatisticsOrLegacy(file);
        final Object? summary = report?['summary'];
        return [
          if (summary is Map<String, dynamic>) ...[
            InspectionDetail(
              'Loci',
              _countFormat.format(summary['loci'] as num? ?? 0),
            ),
            InspectionDetail(
              'Taxa',
              _countFormat.format(summary['taxa'] as num? ?? 0),
            ),
          ],
        ];
      case FileContentKind.distanceReport:
        final Map<String, dynamic>? report =
            await readReportStatisticsOrLegacy(file);
        final Object? summary = report?['summary'];
        return [
          if (summary is Map<String, dynamic>) ...[
            InspectionDetail(
              'Loci',
              _countFormat.format(summary['loci'] as num? ?? 0),
            ),
            InspectionDetail(
              'Samples',
              _countFormat.format(summary['samples'] as num? ?? 0),
            ),
          ],
        ];
      case FileContentKind.trimReport:
        final Object? entries =
            (await readReportStatisticsOrLegacy(file))?['entries'];
        return [
          if (entries is List)
            InspectionDetail('Alignments', _countFormat.format(entries.length)),
        ];
      case FileContentKind.contigReport:
        final Map<String, dynamic>? report =
            await readReportStatisticsOrLegacy(file);
        final Object? summary = report?['summary'];
        return [
          if (summary is Map<String, dynamic>) ...[
            InspectionDetail(
              'Samples',
              _countFormat.format(summary['samples'] as num? ?? 0),
            ),
            InspectionDetail(
              'Contigs',
              _countFormat.format(summary['contigs'] as num? ?? 0),
            ),
          ],
        ];
      case FileContentKind.treeReport:
        final RunReportHeader? header = readRunReportHeader(file);
        final Map<String, dynamic>? stats =
            await readReportStatisticsOrLegacy(file);
        final num? trees = (stats?['trees_summarized'] ??
            stats?['trees_written'] ??
            stats?['trees_a']) as num?;
        return [
          if (header != null) InspectionDetail('Task', header.kind),
          if (trees != null)
            InspectionDetail('Trees', _countFormat.format(trees)),
          if (stats?['method'] is String)
            InspectionDetail('Method', stats!['method'] as String),
        ];
      case FileContentKind.runReport:
        final RunReportHeader? header = readRunReportHeader(file);
        return [
          if (header != null) ...[
            InspectionDetail('Task', header.kind),
            InspectionDetail(
              'Frontend',
              '${header.frontendName} ${header.frontendVersion}'.trim(),
            ),
            InspectionDetail('Inputs', _countFormat.format(header.inputCount)),
            InspectionDetail(
                'Outputs', _countFormat.format(header.outputCount)),
            InspectionDetail('Checksums', header.checksumMode),
          ],
        ];
      case FileContentKind.tree:
        // A file that fails to parse still opens; the viewer shows why.
        try {
          final int trees = await countTreeFile(path: file.path);
          return [InspectionDetail('Trees', _countFormat.format(trees))];
        } catch (_) {
          return const [];
        }
      case FileContentKind.maf:
        final MafHandle handle = await MafHandle.open(path: file.path);
        final MafFileSummary summary = handle.summary();
        handle.dispose();
        return [
          InspectionDetail('Blocks', _countFormat.format(summary.blockCount)),
          InspectionDetail(
              'Species', _countFormat.format(summary.species.length)),
          if (summary.reference != null)
            InspectionDetail('Reference', summary.reference!),
        ];
      case FileContentKind.text:
        final int lines = await file
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .length;
        return [InspectionDetail('Lines', _countFormat.format(lines))];
      case FileContentKind.other:
        return const [];
    }
  }
}
