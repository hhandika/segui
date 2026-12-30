import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/io/io.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/src/rust/api/report.dart';

/// Reruns a `report.json` or `segul-workflow.json`, like `segul run`.
class ReportRunner {
  const ReportRunner({
    required this.file,
    required this.outputDir,
    this.inputDir,
    this.verifyInputs = true,
  });

  /// Report or workflow to rerun.
  final File file;

  /// Where the rerun writes its results.
  final Directory outputDir;

  /// Overrides the folder recorded inputs are found in.
  final Directory? inputDir;

  /// Checks recorded input sizes and hashes before running.
  final bool verifyInputs;

  /// Returns why the run cannot start, or null when it can.
  String? validate() {
    if (!file.existsSync()) {
      return 'File not found';
    }
    if (!isRunReportFile(file) && !isWorkflowFile(file)) {
      return 'Not a report or workflow file';
    }
    if (inputDir != null && !inputDir!.existsSync()) {
      return 'Input folder not found';
    }
    return null;
  }

  /// Runs the report or workflow and returns the new report path.
  Future<String> run() async {
    final String? error = validate();
    if (error != null) {
      throw ArgumentError(error);
    }
    if (!outputDir.existsSync()) {
      await outputDir.create(recursive: true);
    }
    return RunReportServices.rerun(
      reportPath: file.path,
      outputDir: outputDir.path,
      inputDir: inputDir?.path,
      verifyInputs: verifyInputs,
    );
  }
}

final DateFormat _timeFormat = DateFormat('yyyy-MM-dd HH:mm');

/// Folder name a rerun writes to inside the app folder on phones.
const String defaultRerunDirName = 'SEGUL-Rerun';

const XTypeGroup _reportTypeGroup = XTypeGroup(
  label: 'Report or workflow',
  extensions: ['json'],
  uniformTypeIdentifiers: ['public.json'],
);

/// Lets the user pick a report or workflow file. Null when cancelled.
Future<File?> pickReportFile() async {
  if (Platform.isAndroid) {
    final List<PlatformFile> picked =
        await FilePicker.pickFiles(type: FileType.any);
    final String? path = picked.isEmpty ? null : picked.first.path;
    return path == null ? null : File(path);
  }
  final XFile? file =
      await openFile(acceptedTypeGroups: const [_reportTypeGroup]);
  return file == null ? null : File(file.path);
}

/// Folder [name] inside the app folder, where phones save reruns.
Future<Directory> rerunOutputDir(String name) async {
  final Directory appDir = await getSeguiDirectory();
  final String dirName = name.trim().isEmpty ? defaultRerunDirName : name;
  return Directory(p.join(appDir.path, dirName.trim()));
}

/// What a report or workflow file holds, for listing it.
class ReportFileInfo {
  const ReportFileInfo({
    required this.path,
    required this.title,
    required this.exists,
    required this.isWorkflow,
    required this.isValid,
    this.kind,
    this.time,
    this.stepCount = 0,
  });

  final String path;

  /// Tool name for a report, recipe name for a workflow, else file name.
  final String title;

  /// Task kind of a report.
  final String? kind;
  final bool exists;
  final bool isWorkflow;

  /// Whether the file is a report or workflow SEGUL can run.
  final bool isValid;

  /// When the recorded run finished.
  final DateTime? time;
  final int stepCount;

  String get fileName => p.basename(path);

  /// When a report ran, or how many steps a workflow has, then the file.
  String get summary => [
        if (isWorkflow) '$stepCount steps',
        if (!isWorkflow && time != null) _timeFormat.format(time!),
        fileName,
      ].join(' · ');
}

/// Reads what [file] holds. [toolTitle] names a report's task kind.
ReportFileInfo describeReportFile(
  File file, {
  required String? Function(String kind) toolTitle,
}) {
  if (!file.existsSync()) {
    return ReportFileInfo(
      path: file.path,
      title: p.basename(file.path),
      exists: false,
      isWorkflow: false,
      isValid: false,
    );
  }
  final RunReportHeader? header = readRunReportHeader(file);
  if (header != null) {
    return ReportFileInfo(
      path: file.path,
      title: toolTitle(header.kind) ?? header.kind,
      kind: header.kind,
      exists: true,
      isWorkflow: false,
      isValid: true,
      time: header.timestampUtc?.toLocal(),
    );
  }
  final WorkflowHeader? workflow = readWorkflowHeader(file);
  if (workflow != null) {
    return ReportFileInfo(
      path: file.path,
      title: workflow.name.isEmpty ? 'Workflow' : workflow.name,
      exists: true,
      isWorkflow: true,
      isValid: true,
      time: file.statSync().modified,
      stepCount: workflow.stepCount,
    );
  }
  return ReportFileInfo(
    path: file.path,
    title: p.basename(file.path),
    exists: true,
    isWorkflow: false,
    isValid: false,
  );
}
