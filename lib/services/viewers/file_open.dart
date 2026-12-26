import 'dart:io';

import 'package:segui/services/viewers/alignment_files.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/viewer_format.dart';
import 'package:segui/src/rust/api/file_sort.dart';

/// A file ready to show in a viewer, and the files the viewer can step
/// through beside it. [siblings] is null while they are still being
/// checked.
class FileOpening {
  const FileOpening({
    required this.file,
    required this.kind,
    this.siblings,
    this.format,
    this.failedCheck,
  });

  final File file;
  final FileContentKind kind;
  final List<File>? siblings;

  /// How the viewer reads [file] when its extension does not say, as read
  /// from its content or picked by the user. Null for known extensions.
  final ViewerFormat? format;

  /// Why the format [file]'s content showed did not open, shown on the
  /// page that asks for a format.
  final ViewerFormatCheck? failedCheck;
}

/// Completes once the first byte of [file] can be read. Files in cloud
/// storage hold the read until they are downloaded. Files that fail to open
/// complete at once, since the viewer explains the error.
Future<void> waitForFileContent(File file) async {
  try {
    final RandomAccessFile reader = await file.open();
    try {
      await reader.readByte();
    } finally {
      await reader.close();
    }
  } on FileSystemException {
    return;
  }
}

/// Finds which viewer shows [file]. Siblings are checked separately with
/// [siblingsFor], so the viewer can open before they are ready.
///
/// Files with an extension SEGUI does not know are read: content that
/// shows a format opens in its viewer, and sequences are checked first, as
/// the alignment viewer needs the format. Anything else opens the page that
/// asks for a format. A [chosen] format, picked for [file] earlier, is
/// used instead of reading the content.
Future<FileOpening> fileOpeningOf(
  File file, {
  ViewerFormat? chosen,
  ViewerFormatValidator validator = const ViewerFormatValidator(),
}) async {
  final FileContentKind kind = await contentKindOf(file);
  if (kind != FileContentKind.other) {
    return FileOpening(file: file, kind: kind);
  }
  if (chosen != null) {
    return FileOpening(
      file: file,
      kind: chosen.kind,
      format: chosen,
      siblings: const [],
    );
  }
  final ViewerFormat? format = await sniffFileFormat(file);
  if (format == null) return FileOpening(file: file, kind: kind);
  if (format.alignmentFormat != null) {
    final ViewerFormatCheck check = await validator.validate(file, format);
    if (!check.isValid) {
      return FileOpening(file: file, kind: kind, failedCheck: check);
    }
  }
  return FileOpening(
    file: file,
    kind: format.kind,
    format: format,
    // The viewer steps only through files of known formats.
    siblings: const [],
  );
}

/// Files among [siblings] that a viewer of [kind] can step through. Only
/// the alignment viewer steps through files, and partitions are left out.
Future<List<File>> siblingsFor(
  FileContentKind kind,
  Iterable<File> siblings,
) async {
  if (kind != FileContentKind.alignment) return const [];
  return alignmentFilesOf(siblings);
}

/// Every sequence file in [files], starting with the first in [order].
/// Null when [files] hold no sequences.
Future<FileOpening?> allSequencesOpening(
  Iterable<File> files, {
  required FileOrder order,
}) async {
  final List<File> alignments = await alignmentFilesOf(files);
  if (alignments.isEmpty) return null;
  final List<int> sorted = order(
    [for (final File file in alignments) file.path],
    FileSortKey.path,
    ascending: true,
  );
  return FileOpening(
    file: alignments[sorted.first],
    kind: FileContentKind.alignment,
    siblings: alignments,
  );
}
