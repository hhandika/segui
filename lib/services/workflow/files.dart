import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/services/workflow/workflow.dart';
import 'package:segui/src/rust/api/report.dart';

/// The workflow saved at a path.
final loadedWorkflowProvider =
    FutureProvider.autoDispose.family<WorkflowDto, String>(
  (ref, path) => RunReportServices.loadWorkflow(workflowPath: path),
);

/// A workflow file the user ran or opened, with its name and step count.
typedef SavedWorkflow = ({String path, WorkflowHeader header});

/// Workflows among recent reports that still exist, newest first.
final savedWorkflowsProvider =
    FutureProvider.autoDispose<List<SavedWorkflow>>((ref) async {
  final List<String> recents = ref.watch(recentReportsProvider);
  return [
    for (final String path in recents)
      if (readWorkflowHeader(File(path)) case final WorkflowHeader header)
        (path: path, header: header),
  ];
});

/// Output files a step's report lists, resolved to paths on disk.
final stepOutputFilesProvider =
    FutureProvider.autoDispose.family<List<File>, String>(
  (ref, reportPath) async {
    final RunReportSummary summary =
        await RunReportServices.inspect(reportPath: reportPath);
    final Set<String> paths = {
      for (final ReportOutputFileDto output in summary.outputs)
        resolveReportFile(reportPath, output.path),
      p.normalize(reportPath),
    };
    return [for (final String path in paths) File(path)];
  },
);

/// Resolves [portable], a POSIX path recorded in a report, against the
/// folder the report is in. Absolute paths are kept.
String resolveReportFile(String reportPath, String portable) {
  final List<String> parts = p.posix.split(portable);
  final String native = p.joinAll(parts);
  if (p.posix.isAbsolute(portable) || p.windows.isAbsolute(portable)) {
    return p.normalize(native);
  }
  return p.normalize(p.join(p.dirname(reportPath), native));
}

/// Lets the user pick input files. Empty when cancelled.
Future<List<String>> pickWorkflowFiles({bool multiple = true}) async {
  if (Platform.isAndroid) {
    if (!multiple) {
      final String? path = (await FilePicker.pickFile())?.path;
      return path == null ? const [] : [path];
    }
    final List<PlatformFile> picked = await FilePicker.pickFiles();
    return [
      for (final PlatformFile file in picked)
        if (file.path != null) file.path!,
    ];
  }
  if (multiple) {
    final List<XFile> files = await openFiles();
    return [for (final XFile file in files) file.path];
  }
  final XFile? file = await openFile();
  return file == null ? const [] : [file.path];
}

/// Files in [dir] that fit step [stepId], matched by the extensions the
/// step recorded.
Future<List<String>> workflowStepFilesIn({
  required String workflowPath,
  required String stepId,
  required String dir,
}) {
  return RunReportServices.collectWorkflowStepFiles(
    workflowPath: workflowPath,
    stepId: stepId,
    path: dir,
  );
}

/// Samples in [dir] for a batch run.
Future<List<WorkflowSampleDto>> findWorkflowSamples({
  required String workflowPath,
  required String dir,
  required SampleLayout layout,
}) {
  return RunReportServices.discoverWorkflowSamples(
    workflowPath: workflowPath,
    dir: dir,
    layout: layout.wireName,
  );
}

/// Short text for a list of picked files, such as `gene_1.nex + 3 more`.
String describeFiles(List<String> files) {
  if (files.isEmpty) {
    return 'No files';
  }
  final String first = p.basename(files.first);
  return files.length == 1 ? first : '$first + ${files.length - 1} more';
}
