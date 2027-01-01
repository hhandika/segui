import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/controllers.dart';
import 'package:segui/services/home_features.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/src/rust/api/report.dart';
import 'package:segui/styles/segui_icons.dart';

/// Resolved report inputs and parameters queued to pre-fill a SEGUI tool form.
class PendingRerun {
  const PendingRerun({
    required this.taskKind,
    required this.reportPath,
    required this.inputFiles,
    required this.auxiliaryInputs,
    required this.outputDir,
    required this.prefix,
    required this.parameters,
  });

  final String taskKind;
  final String reportPath;
  final List<String> inputFiles;
  final Map<String, List<String>> auxiliaryInputs;
  final String outputDir;
  final String? prefix;
  final Map<String, dynamic> parameters;

  String? stringParam(String key) {
    final Object? value = parameters[key];
    return value is String && value.isNotEmpty ? value : null;
  }

  bool? boolParam(String key) {
    final Object? value = parameters[key];
    return value is bool ? value : null;
  }

  int? intParam(String key) {
    final Object? value = parameters[key];
    return value is num ? value.toInt() : null;
  }

  double? doubleParam(String key) {
    final Object? value = parameters[key];
    return value is num ? value.toDouble() : null;
  }

  /// Matches parameter [key] case-insensitively against [options].
  String? matchOption(String key, List<String> options) {
    final String? raw = stringParam(key);
    if (raw == null) {
      return null;
    }
    final String lower = raw.toLowerCase();
    for (final option in options) {
      if (option.toLowerCase() == lower) {
        return option;
      }
    }
    return null;
  }

  /// Populates common [IOController] fields from recorded parameters.
  void applyIoDefaults(
    IOController ctr, {
    List<String> inputFormats = inputFormat,
    List<String> dataTypes = dataType,
    List<String>? outputFormats,
  }) {
    if (prefix != null) {
      ctr.prefixController.text = prefix!;
    }
    if (runningPlatform == PlatformType.isMobile && outputDir.isNotEmpty) {
      ctr.outputDir.text = outputDir;
    }
    final String? matchedInput = matchOption('input_format', inputFormats);
    if (matchedInput != null) {
      ctr.inputFormatController = matchedInput;
    }
    final String? matchedDatatype = matchOption('datatype', dataTypes);
    if (matchedDatatype != null) {
      ctr.dataTypeController = matchedDatatype;
    }
    if (outputFormats != null) {
      final String? rawOut = stringParam('output_format');
      final String baseOut =
          rawOut != null && rawOut.toLowerCase().endsWith('-int')
              ? rawOut.substring(0, rawOut.length - 4)
              : (rawOut ?? '');
      for (final option in outputFormats) {
        if (option.toLowerCase() == baseOut.toLowerCase()) {
          ctr.outputFormatController = option;
          break;
        }
      }
    }
  }
}

final pendingRerunProvider =
    NotifierProvider<PendingRerunNotifier, PendingRerun?>(
  PendingRerunNotifier.new,
);

/// Holds a single-shot rerun payload until the target tool form consumes it.
class PendingRerunNotifier extends Notifier<PendingRerun?> {
  @override
  PendingRerun? build() => null;

  void setRerun(PendingRerun rerun) {
    state = rerun;
  }

  PendingRerun? consumeFor(String taskKind) {
    final PendingRerun? current = state;
    if (current == null || current.taskKind != taskKind) {
      return null;
    }
    state = null;
    return current;
  }

  void clear() {
    state = null;
  }
}

/// Task kinds that have a tool.
const List<String> _toolTaskKinds = [
  'align.summary',
  'align.distance',
  'align.concat',
  'align.convert',
  'align.filter',
  'align.split',
  'align.trim',
  'align.unalign',
  'partition.convert',
  'contig.summary',
  'read.summary',
  'maf.summary',
  'maf.convert',
  'sequence.add',
  'sequence.extract',
  'sequence.filter',
  'sequence.id',
  'sequence.remove',
  'sequence.rename',
  'sequence.translate',
  'sequence.transpose',
  'tree.convert',
  'tree.rename',
  'tree.infer',
  'tree.summary',
  'tree.distance',
];

/// Task kind that [tool] records in its reports.
String? taskKindForTool(HomeTool tool) {
  for (final String kind in _toolTaskKinds) {
    if (toolForTaskKind(kind) == tool) {
      return kind;
    }
  }
  return null;
}

/// Maps a canonical `segul_core::report::spec::TaskKind` wire name to its [HomeTool].
HomeTool? toolForTaskKind(String taskKind) {
  switch (taskKind) {
    case 'align.summary':
      return alignmentSummaryTool;
    case 'align.distance':
      return distanceTool;
    case 'align.concat':
      return concatenationTool;
    case 'align.convert':
      return conversionTool;
    case 'align.filter':
      return filterTool;
    case 'align.split':
      return splitTool;
    case 'align.trim':
      return trimmingTool;
    case 'align.unalign':
      return unalignmentTool;
    case 'partition.convert':
      return partitionTool;
    case 'contig.summary':
      return contigSummaryTool;
    case 'read.summary':
      return readSummaryTool;
    case 'maf.summary':
      return mafSummaryTool;
    case 'maf.convert':
      return mafConversionTool;
    case 'sequence.add':
      return additionTool;
    case 'sequence.extract':
      return extractionTool;
    case 'sequence.filter':
      return sequenceFilteringTool;
    case 'sequence.id':
      return idExtractionTool;
    case 'sequence.remove':
      return removalTool;
    case 'sequence.rename':
      return renamingTool;
    case 'sequence.translate':
      return translationTool;
    case 'sequence.transpose':
      return transpositionTool;
    case 'tree.convert':
      return treeConversionTool;
    case 'tree.rename':
      return treeRenamingTool;
    case 'tree.infer':
      return treeInferenceTool;
    case 'tree.summary':
      return treeSummaryTool;
    case 'tree.distance':
      return treeDistanceTool;
    default:
      return null;
  }
}

/// Task kind of reports written with composed figures, which open in the
/// composer rather than a tool.
const String figureTaskKind = 'figure.compose';

/// Title of what wrote reports of [taskKind], or null when unknown.
String? titleForTaskKind(String taskKind) => taskKind == figureTaskKind
    ? 'Figure Composer'
    : toolForTaskKind(taskKind)?.title;

/// Icon of what wrote reports of [taskKind], or null when unknown.
IconData? iconForTaskKind(String taskKind) => taskKind == figureTaskKind
    ? SeguiIcons.composerOutlined
    : toolForTaskKind(taskKind)?.icon;

@visibleForTesting
XTypeGroup primaryTypeGroupFor(String taskKind) {
  switch (taskKind) {
    case 'read.summary':
      return genomicRawReadTypeGroup;
    case 'contig.summary':
      return genomicContigTypeGroup;
    case 'maf.summary':
    case 'maf.convert':
      return mafTypeGroup;
    case 'partition.convert':
      return partitionTypeGroup;
    case 'tree.convert':
    case 'tree.rename':
    case 'tree.summary':
    case 'tree.distance':
      return treeTypeGroup;
    default:
      return sequenceTypeGroup;
  }
}

Map<String, dynamic> _decodeParameters(String jsonText) {
  if (jsonText.trim().isEmpty) {
    return const <String, dynamic>{};
  }
  final Object? decoded = jsonDecode(jsonText);
  if (decoded is Map<String, dynamic>) {
    return decoded;
  }
  if (decoded is Map) {
    return decoded.map((k, v) => MapEntry(k.toString(), v));
  }
  return const <String, dynamic>{};
}

/// Loads a `report.json` rerun spec into the active tool, inputs, and pending form state.
///
/// Returns an error message when the task is unsupported or none of its input files exist.
Future<String?> loadReportIntoTool(WidgetRef ref, String reportPath) async {
  final RerunSpecDto spec = await RunReportServices.loadRerunSpec(
    reportPath: reportPath,
  );
  final HomeTool? tool = toolForTaskKind(spec.kind);
  if (tool == null) {
    return 'Unsupported task kind: ${spec.kind}';
  }
  // Open the tool first: switching tabs resets the input and output
  // lists, which would drop the files filled in below.
  ref.read(homeToolNavigatorProvider).open(tool);

  final List<String> existingInputs = [
    for (final path in spec.primaryPaths)
      if (File(path).existsSync()) path,
  ];
  final Map<String, List<String>> auxByRole = <String, List<String>>{};
  final List<String> missingFiles = <String>[];
  for (int i = 0; i < spec.auxiliaryRoles.length; i++) {
    if (i >= spec.auxiliaryPaths.length) {
      break;
    }
    final String role = spec.auxiliaryRoles[i];
    final String path = spec.auxiliaryPaths[i];
    if (File(path).existsSync()) {
      auxByRole.putIfAbsent(role, () => <String>[]).add(path);
    } else {
      missingFiles.add(path);
    }
  }

  final Map<String, dynamic> parameters =
      _decodeParameters(spec.parametersJson);
  final Object? rawPrefix = parameters['prefix'];
  final String? prefix =
      rawPrefix is String && rawPrefix.isNotEmpty ? rawPrefix : null;

  await ref.read(fileInputProvider.notifier).clearAll();
  if (existingInputs.isNotEmpty) {
    await ref.read(fileInputProvider.notifier).addFiles(
      [for (final path in existingInputs) XFile(path)],
      primaryTypeGroupFor(spec.kind),
    );
  }
  if (spec.kind == 'maf.convert') {
    final List<String> bedFiles = auxByRole['bed'] ?? const <String>[];
    if (bedFiles.isNotEmpty) {
      await ref.read(fileInputProvider.notifier).addMoreFiles(
        [for (final path in bedFiles) XFile(path)],
        bedTypeGroup,
      );
    }
  }
  if (spec.kind == 'align.distance') {
    final List<String> groupFiles = auxByRole['groups'] ?? const <String>[];
    if (groupFiles.isNotEmpty) {
      await ref.read(fileInputProvider.notifier).addMoreFiles(
        [for (final path in groupFiles) XFile(path)],
        sampleGroupTypeGroup,
      );
    }
  }
  if (spec.kind == 'align.trim') {
    final List<String> partitions = auxByRole['partition'] ?? const <String>[];
    if (partitions.isNotEmpty) {
      await ref.read(fileInputProvider.notifier).addMoreFiles(
        [for (final path in partitions) XFile(path)],
        partitionTypeGroup,
      );
    }
  }
  if (spec.outputDir.isNotEmpty) {
    final Directory outDir = Directory(spec.outputDir);
    if (outDir.existsSync()) {
      await ref.read(fileOutputProvider.notifier).add(outDir);
    }
  }

  ref.read(pendingRerunProvider.notifier).setRerun(
        PendingRerun(
          taskKind: spec.kind,
          reportPath: reportPath,
          inputFiles: existingInputs,
          auxiliaryInputs: auxByRole,
          outputDir: spec.outputDir,
          prefix: prefix,
          parameters: parameters,
        ),
      );

  return rerunWarning(
    isInputMissing: existingInputs.isEmpty && spec.primaryPaths.isNotEmpty,
    missingFiles: missingFiles,
  );
}

/// Message about files of a recorded run that are no longer on disk, or null
/// when all were found. [missingFiles] are files used besides the inputs,
/// such as an adapter list, which change the results when left out.
String? rerunWarning({
  required bool isInputMissing,
  required List<String> missingFiles,
}) {
  if (isInputMissing) {
    return 'Original input files were not found on disk; re-select inputs in the tool.';
  }
  if (missingFiles.isEmpty) {
    return null;
  }
  final String names = missingFiles.map(p.basename).join(', ');
  return 'Not found on disk: $names. Select again before running.';
}

/// Prompts the user for a destination and writes [contents] as UTF-8 text.
///
/// Returns the saved path, or `null` if cancelled.
Future<String?> saveGeneratedTextFile({
  required String suggestedName,
  required String contents,
  List<String> extensions = const <String>['txt'],
  String label = 'Text file',
}) async {
  if (Platform.isAndroid || Platform.isIOS) {
    final Uri? uri = await FilePicker.saveFile(
      fileName: suggestedName,
      bytes: Uint8List.fromList(utf8.encode(contents)),
    );
    if (uri == null) {
      return null;
    }
    return uri.scheme == 'file' ? uri.toFilePath() : suggestedName;
  }
  final FileSaveLocation? location = await getSaveLocation(
    suggestedName: suggestedName,
    acceptedTypeGroups: [
      XTypeGroup(label: label, extensions: extensions),
    ],
  );
  if (location == null) {
    return null;
  }
  await File(location.path).writeAsString(contents);
  return location.path;
}
