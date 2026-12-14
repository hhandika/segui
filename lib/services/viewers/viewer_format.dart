/// Formats a file can be opened as when its extension does not say, read
/// from its content or picked by the user, and the checks that a file
/// holds the chosen format before a viewer opens it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:segui/services/io/file.dart';
import 'package:segui/services/viewers/file_error.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/src/rust/api/maf_view.dart';
import 'package:segui/src/rust/api/csv.dart';
import 'package:segui/src/rust/api/tree_view.dart';

/// Bytes read from the start of a file to tell its format.
const int sniffBytes = 8 * 1024;

/// How a viewer reads a file whose extension does not say.
enum ViewerFormat {
  fasta('FASTA', FileContentKind.alignment),
  nexus('NEXUS', FileContentKind.alignment),
  phylip('PHYLIP', FileContentKind.alignment),
  maf('MAF', FileContentKind.maf),
  tree('Tree', FileContentKind.tree),
  csv('Comma-separated table', FileContentKind.table),
  tsv('Tab-separated table', FileContentKind.table),
  text('Text', FileContentKind.text);

  const ViewerFormat(this.label, this.kind);

  /// Format name shown to the user.
  final String label;

  /// The viewer that opens the format.
  final FileContentKind kind;

  /// Format the alignment viewer reads, or null for other viewers.
  AlignmentFileFormat? get alignmentFormat => switch (this) {
        ViewerFormat.fasta => AlignmentFileFormat.fasta,
        ViewerFormat.nexus => AlignmentFileFormat.nexus,
        ViewerFormat.phylip => AlignmentFileFormat.phylip,
        _ => null,
      };

  /// Field separator of a table, or null for other formats.
  TableDelimiter? get tableDelimiter => switch (this) {
        ViewerFormat.csv => TableDelimiter.comma,
        ViewerFormat.tsv => TableDelimiter.tab,
        _ => null,
      };
}

/// Up to [limit] bytes from the start of [file], decompressed when it is
/// gzipped.
Future<List<int>> readFileStart(File file, {int limit = sniffBytes}) async {
  final Stream<List<int>> stream = isGzipPath(file.path)
      ? file.openRead().transform(gzip.decoder)
      : file.openRead(0, limit);
  final List<int> bytes = [];
  await for (final List<int> chunk in stream) {
    bytes.addAll(chunk);
    if (bytes.length >= limit) break;
  }
  return bytes.length > limit ? bytes.sublist(0, limit) : bytes;
}

/// The format [bytes] from the start of a file hold, when they show one
/// of the structured formats SEGUI reads. Null for binary content and for
/// text without a telling start, which the user picks a format for.
ViewerFormat? sniffViewerFormat(List<int> bytes) {
  if (bytes.contains(0)) return null;
  String text = utf8.decode(bytes, allowMalformed: true);
  if (text.startsWith('﻿')) text = text.substring(1);
  text = text.trimLeft();
  if (text.isEmpty) return null;
  final String lower = text.toLowerCase();
  if (text.startsWith('>')) return ViewerFormat.fasta;
  if (lower.startsWith('#nexus')) {
    if (isNexusTreeHeader(text)) return ViewerFormat.tree;
    // Partitions show as text, as they do with a known extension.
    if (isNexusPartitionHeader(text)) return ViewerFormat.text;
    return ViewerFormat.nexus;
  }
  if (lower.startsWith('##maf')) return ViewerFormat.maf;
  final List<String> lines = const LineSplitter().convert(text);
  if (text.startsWith('@') && lines.length >= 3 && lines[2].startsWith('+')) {
    return ViewerFormat.text;
  }
  if (text.startsWith('(') && text.contains(';')) return ViewerFormat.tree;
  if (text.startsWith('<') &&
      (lower.contains('<phyloxml') || lower.contains('<nexml'))) {
    return ViewerFormat.tree;
  }
  if (RegExp(r'^\d+\s+\d+\s*$').hasMatch(lines.first.trim())) {
    return ViewerFormat.phylip;
  }
  return null;
}

/// The format [file]'s content shows, or null when it shows none or the
/// file cannot be read.
Future<ViewerFormat?> sniffFileFormat(File file) async {
  try {
    return sniffViewerFormat(await readFileStart(file));
  } on FileSystemException {
    return null;
  } on FormatException {
    // Not valid gzip.
    return null;
  }
}

/// Whether a file holds the format it is opened as, and if not, why.
class ViewerFormatCheck {
  const ViewerFormatCheck.valid()
      : isValid = true,
        title = '',
        reason = '',
        detail = null;

  const ViewerFormatCheck.invalid({
    required this.title,
    required this.reason,
    this.detail,
  }) : isValid = false;

  final bool isValid;

  /// What went wrong, such as `Not a FASTA file`.
  final String title;

  /// What to try next.
  final String reason;

  /// The original error message, for reports.
  final String? detail;
}

/// Opens [path] as an alignment in [format] and returns how many
/// sequences it holds.
typedef AlignmentCounter = Future<int> Function(
  String path,
  AlignmentFileFormat format,
);

/// Counts the alignment blocks in the MAF file at [path].
typedef MafBlockCounter = Future<int> Function(String path);

/// Counts the trees in the file at [path].
typedef TreeCounter = Future<int> Function(String path);

/// Reads the rows of the table at [path], split by [delimiter].
typedef DelimitedTableReader = Future<List<List<String>>> Function(
  String path,
  TableDelimiter delimiter,
);

Future<int> _countAlignment(String path, AlignmentFileFormat format) async {
  final AlignmentHandle handle =
      await AlignmentHandle.openAs(path: path, format: format);
  try {
    return handle.summary().names.length;
  } finally {
    handle.dispose();
  }
}

Future<int> _countTrees(String path) => countTreeFile(path: path);

Future<int> _countMafBlocks(String path) async {
  final MafHandle handle = await MafHandle.open(path: path);
  try {
    return handle.summary().blockCount;
  } finally {
    handle.dispose();
  }
}

Future<List<List<String>>> _readTable(
  String path,
  TableDelimiter delimiter,
) {
  return readDelimitedTableAs(inputPath: path, delimiter: delimiter);
}

/// Checks that a file holds a format before a viewer opens it as that
/// format. The readers can be replaced in tests.
class ViewerFormatValidator {
  const ViewerFormatValidator({
    this.countAlignment = _countAlignment,
    this.countTrees = _countTrees,
    this.readTable = _readTable,
    this.countMafBlocks = _countMafBlocks,
  });

  final AlignmentCounter countAlignment;
  final TreeCounter countTrees;
  final DelimitedTableReader readTable;
  final MafBlockCounter countMafBlocks;

  Future<ViewerFormatCheck> validate(File file, ViewerFormat format) async {
    final ViewerFormatCheck? access = await _checkAccess(file);
    if (access != null) return access;
    try {
      return await _validate(file, format);
    } catch (error) {
      return _invalid(format, detail: fileErrorMessage(error));
    }
  }

  Future<ViewerFormatCheck> _validate(File file, ViewerFormat format) async {
    final AlignmentFileFormat? alignment = format.alignmentFormat;
    final TableDelimiter? delimiter = format.tableDelimiter;
    if (alignment != null) {
      if (isGzipPath(file.path)) return _gzipAlignment(format);
      final int count = await countAlignment(file.path, alignment);
      return count > 0
          ? const ViewerFormatCheck.valid()
          : _invalid(format, reason: 'No sequences found.');
    }
    if (delimiter != null) {
      if (isGzipPath(file.path)) {
        return const ViewerFormatCheck.invalid(
          title: 'Compressed tables cannot be opened',
          reason: 'Decompress the file, then open it again.',
        );
      }
      final List<List<String>> rows = await readTable(file.path, delimiter);
      if (rows.isEmpty) {
        return _invalid(format, reason: 'The table has no rows.');
      }
      if (rows.every((row) => row.length < 2)) {
        return _invalid(
          format,
          reason: delimiter == TableDelimiter.comma
              ? 'No commas found between fields. Try a tab-separated table.'
              : 'No tabs found between fields. Try a comma-separated table.',
        );
      }
      return const ViewerFormatCheck.valid();
    }
    if (format == ViewerFormat.maf) {
      final int count = await countMafBlocks(file.path);
      return count > 0
          ? const ViewerFormatCheck.valid()
          : _invalid(format, reason: 'No alignment blocks found.');
    }
    if (format == ViewerFormat.tree) {
      final int count = await countTrees(file.path);
      return count > 0
          ? const ViewerFormatCheck.valid()
          : _invalid(format, reason: 'No trees found.');
    }
    final List<int> start = await readFileStart(file);
    if (start.contains(0)) {
      return const ViewerFormatCheck.invalid(
        title: 'Not a text file',
        reason: 'It looks like a binary file. Open it in another app.',
      );
    }
    return const ViewerFormatCheck.valid();
  }

  // Missing, unreadable, or empty files fail before any format is tried.
  Future<ViewerFormatCheck?> _checkAccess(File file) async {
    try {
      if (!await file.exists()) {
        return const ViewerFormatCheck.invalid(
          title: 'File not found',
          reason: 'It may have been moved, renamed, or deleted.',
        );
      }
      if (await file.length() == 0) {
        return const ViewerFormatCheck.invalid(
          title: 'File is empty',
          reason: 'There is nothing to show.',
        );
      }
      return null;
    } on FileSystemException catch (error) {
      final FileErrorText text = await explainFileError(error, file: file);
      return ViewerFormatCheck.invalid(
        title: text.title,
        reason: text.reason,
        detail: text.detail,
      );
    }
  }

  ViewerFormatCheck _gzipAlignment(ViewerFormat format) {
    return ViewerFormatCheck.invalid(
      title: 'Compressed ${format.label} files cannot be opened',
      reason: 'Decompress the file, then open it again.',
    );
  }

  ViewerFormatCheck _invalid(
    ViewerFormat format, {
    String reason = 'Try another format.',
    String? detail,
  }) {
    final String name = switch (format) {
      ViewerFormat.tree => 'a tree file',
      ViewerFormat.text => 'a text file',
      ViewerFormat.csv || ViewerFormat.tsv => 'a ${format.label.toLowerCase()}',
      _ => 'a ${format.label} file',
    };
    return ViewerFormatCheck.invalid(
      title: 'Not $name',
      reason: reason,
      detail: detail,
    );
  }
}
