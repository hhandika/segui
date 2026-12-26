import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:segui/services/io/export.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/logging.dart';
import 'package:segui/services/io/output.dart';
import 'package:segui/services/types.dart';
import 'package:segui/src/rust/api/archive.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

enum SupportedTask {
  alignmentConcatenation,
  alignmentConversion,
  alignmentFiltering,
  alignmentSplitting,
  alignmentSummary,
  genomicRawReadSummary,
  genomicContigSummary,
  partitionConversion,
  sequenceExtraction,
  sequenceRemoval,
  sequenceRenaming,
  sequenceUniqueId,
  sequenceTranslation,
  alignmentDistance,
  alignmentTrimming,
  alignmentUnalignment,
  genomicMafConversion,
  genomicMafSummary,
  sequenceAddition,
  sequenceFiltering,
  sequenceTransposition,
  treeConversion,
  treeRenaming,
  treeInference,
  treeSummary,
  treeDistance,
}

/// Bundles the output files of a run into one archive to share. Files keep
/// their subfolders, so files with the same name do not clash.
class ArchiveRunner {
  const ArchiveRunner({
    required this.outputDir,
    required this.outputFiles,
  });

  final Directory outputDir;
  final List<File> outputFiles;

  /// Writes the archive to a temporary folder, named after the output
  /// folder, so sharing adds no files to the user's folders.
  Future<File> write() async {
    final Directory dir =
        await Directory.systemTemp.createTemp('segui-export-');
    return FileExportServices(
      files: outputFiles,
      format: ExportFormat.zip,
    ).writeTo(p.join(dir.path, '${p.basename(outputDir.path)}.zip'));
  }
}

class IOServices {
  IOServices();

  Future<void> shareFile(BuildContext context, File file) async {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path)],
      sharePositionOrigin: box!.localToGlobal(Offset.zero) & box.size,
    ));
  }

  Future<void> shareFiles(BuildContext context, List<File> files) async {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(
      files: files.map((e) => XFile(e.path)).toList(),
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  }

  int countFiles(List<SegulInputFile> files, SegulType type) {
    return files.where((e) => e.type == type).length;
  }

  List<String> convertPathsToString(
      List<SegulInputFile> files, SegulType type) {
    return files.where((e) => e.type == type).map((e) => e.file.path).toList();
  }
}

/// Platform to lay out for instead of the one running, such as for phone
/// captures on a computer.
@visibleForTesting
PlatformType? debugRunningPlatform;

PlatformType get runningPlatform {
  if (debugRunningPlatform case final PlatformType platform) return platform;
  if (Platform.isAndroid || Platform.isIOS) {
    return PlatformType.isMobile;
  } else {
    return PlatformType.isDesktop;
  }
}

class FileUtils {
  FileUtils();

  Future<void> deleteFile(File file) async {
    await file.delete();
  }

  String formatSize(int size) {
    double kb = size / 1024;
    double mb = kb / 1024;
    double gb = mb / 1024;
    if (gb >= 1) {
      return '${gb.toStringAsFixed(2)} Gb';
    } else if (mb >= 1) {
      return '${mb.toStringAsFixed(2)} Mb';
    } else {
      return '${kb.toStringAsFixed(2)} Kb';
    }
  }

  String formatTimestamp(DateTime date) {
    final format = DateFormat.yMd().add_jm().format(date);
    return format.toString();
  }

  String getBaseName(File file) {
    return p.basename(file.path);
  }

  Future<int> calculateTotalSize(List<File> files) async {
    int totalSize = 0;
    for (var file in files) {
      totalSize += await file.length();
    }
    return totalSize;
  }

  int calculateTotalSizeSync(List<File> files) {
    int totalSize = 0;
    for (var file in files) {
      totalSize += file.lengthSync();
    }
    return totalSize;
  }

  Future<void> deleteFiles(List<File> files) async {
    for (var file in files) {
      await file.delete();
    }
  }
}

class TempDataServices extends FileUtils {
  TempDataServices();

  Future<String> calculateAppTempDirUsage() async {
    final files = await _listTempFiles();
    final totalSize = await calculateTotalSize(files);
    return formatSize(totalSize);
  }

  Future<void> clearTempData() async {
    final files = await _listTempFiles();
    await deleteFiles(files);
  }

  /// Files in the temporary directory and its subfolders, such as the
  /// copies mobile pickers make.
  Future<List<File>> _listTempFiles() async {
    final dir = await getTemporaryDirectory();
    return dir
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .toList();
  }
}

List<File> getNewFilesFromOutput(SegulOutputFile outputFiles) {
  return outputFiles.files
      .where((element) => element.isNew)
      .map((e) => e.file)
      .toList();
}

String getOutputFmt(String outputFormat, bool isInterleave) {
  if (isInterleave) {
    return '$outputFormat-int';
  } else {
    return outputFormat;
  }
}

String getPartitionFmt(String partitionFormat, bool isCodon) {
  if (isCodon) {
    return '$partitionFormat-codon';
  } else {
    return partitionFormat;
  }
}

class FileCleaningService {
  FileCleaningService();

  Future<File?> removeAllFiles(List<File> files) async {
    final latestLogFile = _getTheLastLogFile(files);
    if (latestLogFile != null) {
      // remove latest log file from the list
      files.remove(latestLogFile);
    }
    _removeAll(files);

    return latestLogFile;
  }

  void _removeAll(List<File> files) {
    for (var file in files) {
      file.delete();
    }
  }

  File? _getTheLastLogFile(List<File> files) {
    FileLoggingService service = FileLoggingService();
    return service.findLatestLog(files);
  }
}

Future<Directory> getSeguiDirectory() async {
  const appDir = 'segui-data';
  final dir = await getApplicationDocumentsDirectory();
  final seguiDir = Directory(p.join(dir.path, appDir));
  if (!await seguiDir.exists()) {
    await seguiDir.create(recursive: true);
  }
  return seguiDir;
}

/// SEGUI's `inputs` folder in the app documents directory. On iOS, users
/// can copy datasets into it through the Files app or Finder.
Future<Directory> getSeguiInputDirectory() async {
  const inputDir = 'inputs';
  final dir = await getApplicationDocumentsDirectory();
  final seguiDir = Directory(p.join(dir.path, inputDir));
  if (!await seguiDir.exists()) {
    await seguiDir.create(recursive: true);
  }
  return seguiDir;
}

class UrlLauncherServices {
  const UrlLauncherServices({required this.file});

  final File file;

  /// Returns whether the file was opened.
  Future<bool> launchExternalApp() => launchUrl(_uri);

  Future<bool> canLaunch() async {
    return await canLaunchUrl(_uri);
  }

  Uri get _uri {
    return Uri.file(file.path);
  }
}
