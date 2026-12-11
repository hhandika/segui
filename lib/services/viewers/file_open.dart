import 'dart:io';

import 'package:segui/services/viewers/alignment_files.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/src/rust/api/file_sort.dart';

/// A file ready to show in a viewer, and the files the viewer can step
/// through beside it. [siblings] is null while they are still being
/// checked.
class FileOpening {
  const FileOpening({
    required this.file,
    required this.kind,
    this.siblings,
  });

  final File file;
  final FileContentKind kind;
  final List<File>? siblings;
}

/// Finds which viewer shows [file]. Siblings are checked separately with
/// [siblingsFor], so the viewer can open before they are ready.
Future<FileOpening> fileOpeningOf(File file) async {
  return FileOpening(file: file, kind: await contentKindOf(file));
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
