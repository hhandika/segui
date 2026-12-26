import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/folder_access.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';

const Map<SupportedTask, String> defaultOutputDir = {
  SupportedTask.alignmentConcatenation: 'segui-alignment-concatenation',
  SupportedTask.alignmentConversion: 'segui-alignment-conversion',
  SupportedTask.alignmentFiltering: 'segui-alignment-filtering',
  SupportedTask.alignmentSplitting: 'segui-alignment-split',
  SupportedTask.alignmentSummary: 'segui-alignment-summary',
  SupportedTask.genomicRawReadSummary: 'segui-genomic-raw-read-summary',
  SupportedTask.genomicContigSummary: 'segui-genomic-contig-summary',
  SupportedTask.partitionConversion: 'segui-partition-conversion',
  SupportedTask.sequenceExtraction: 'segui-sequence-extraction',
  SupportedTask.sequenceRemoval: 'segui-sequence-removal',
  SupportedTask.sequenceRenaming: 'segui-sequence-renaming',
  SupportedTask.sequenceUniqueId: 'segui-sequence-unique-id',
  SupportedTask.sequenceTranslation: 'segui-sequence-translation',
  SupportedTask.alignmentDistance: 'segui-alignment-distance',
  SupportedTask.alignmentTrimming: 'segui-alignment-trimming',
  SupportedTask.alignmentUnalignment: 'segui-alignment-unalignment',
  SupportedTask.genomicMafConversion: 'segui-genomic-maf-conversion',
  SupportedTask.genomicMafSummary: 'segui-genomic-maf-summary',
  SupportedTask.sequenceAddition: 'segui-sequence-addition',
  SupportedTask.sequenceFiltering: 'segui-sequence-filtering',
  SupportedTask.sequenceTransposition: 'segui-sequence-transposition',
  SupportedTask.treeConversion: 'segui-tree-conversion',
  SupportedTask.treeRenaming: 'segui-tree-renaming',
  SupportedTask.treeInference: 'segui-tree-inference',
  SupportedTask.treeSummary: 'segui-tree-summary',
  SupportedTask.treeDistance: 'segui-tree-distance',
};

class DirectorySelectionServices {
  const DirectorySelectionServices(this.ref);

  final WidgetRef ref;

  Future<void> addOutputDir() async {
    final result = await pickDirectory(
      initialDirectory: outputStartFolder(
        ref.read(fileOutputProvider).value?.directory,
        ref.read(fileInputProvider).value ?? const [],
      ),
    );
    if (result != null) {
      ref.read(fileOutputProvider.notifier).add(result);
    }
  }

  /// Use the first directory in [paths] as the output directory.
  /// Returns false when no path is a directory.
  bool addDroppedOutputDir(List<String> paths) {
    for (final String path in paths) {
      if (FileSystemEntity.isDirectorySync(path)) {
        ref.read(fileOutputProvider.notifier).add(Directory(path));
        return true;
      }
    }
    return false;
  }

  /// Lets the user pick a folder. On macOS, the folder is remembered so
  /// it opens without asking after a restart.
  Future<Directory?> selectDirectoryAdaptive() => pickDirectory();
}

/// Folder the output picker opens in: the chosen output folder, or the one
/// with the input files. Without it, Linux may open the folder SEGUI was
/// started from.
String? outputStartFolder(Directory? output, List<SegulInputFile> inputs) {
  if (output != null && output.existsSync()) return output.path;
  return inputs.isEmpty ? null : p.dirname(inputs.first.file.path);
}

/// Lets the user pick a folder, starting in [initialDirectory]. On macOS,
/// the folder is remembered so it opens without asking after a restart.
Future<Directory?> pickDirectory({String? initialDirectory}) async {
  final String? path = await _pickDirectoryPath(initialDirectory);
  if (path == null) return null;
  await FolderAccessChannel.instance.remember([path]);
  return Directory(path);
}

Future<String?> _pickDirectoryPath(String? initialDirectory) async {
  if (Platform.isMacOS) {
    final Uri? uri =
        await FilePicker.pickDirectory(initialDirectory: initialDirectory);
    return uri?.toFilePath();
  }
  if (Platform.isAndroid) {
    // pickDirectory() returns a content:// URI on Android, but the app reads
    // folders through dart:io paths.
    // ignore: deprecated_member_use
    return FilePicker.getDirectoryPath();
  }
  return getDirectoryPath(initialDirectory: initialDirectory);
}

class DirectoryCrawler extends FileUtils {
  DirectoryCrawler(this.dir);

  final Directory dir;

  List<({File file, bool isNew})> crawl({required bool recursive}) {
    const bool isNew = false;
    return _findAllFilesInDir(dir, recursive, isNew);
  }

  List<File> crawlByType(XTypeGroup type) {
    List<File> inputFiles = [];
    List<File> foundFiles =
        dir.listSync(recursive: true).whereType<File>().toList();
    // Filter files by matching type.
    for (var file in foundFiles) {
      if (matchesTypeGroup(file, type)) {
        inputFiles.add(file);
      }
    }
    return inputFiles;
  }

  /// Files in [dir] and in its subfolders one level down, such as the
  /// `per_locus` folder SEGUL writes. Hidden folders are skipped.
  List<File> crawlOutput() {
    final List<File> files = [];
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is File) {
        files.add(entity);
      } else if (entity is Directory &&
          !p.basename(entity.path).startsWith('.')) {
        files.addAll(entity.listSync(followLinks: false).whereType<File>());
      }
    }
    return files;
  }

  /// Output files from [crawlOutput]. A file is new when it was new in
  /// [oldFiles], or when it appeared or changed after [since], so files a
  /// run overwrites count as new too.
  List<({File file, bool isNew})> findNewFiles(
    List<({File file, bool isNew})> oldFiles, {
    required DateTime since,
  }) {
    final Map<String, bool> wasNew = {
      for (final file in oldFiles) file.file.path: file.isNew,
    };
    return [
      for (final File file in crawlOutput())
        (
          file: file,
          isNew: (wasNew[file.path] ?? true) || _isModifiedAfter(file, since),
        ),
    ];
  }

  bool _isModifiedAfter(File file, DateTime time) {
    try {
      return file.lastModifiedSync().isAfter(time);
    } on FileSystemException {
      return false;
    }
  }

  List<({File file, bool isNew})> _findAllFilesInDir(
      Directory dir, bool isRecursive, bool isNew) {
    List<FileSystemEntity> founds = dir.listSync(recursive: isRecursive);
    List<({File file, bool isNew})> files = [];
    for (var file in founds) {
      if (file is File) {
        if (kDebugMode) {
          print('Found file: ${file.path}');
        }
        files.add((file: file, isNew: isNew));
      }
    }
    return files;
  }
}
