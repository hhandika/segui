import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/tasks/sequences.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.sequenceExtraction;

class ExtractSequenceView extends StatelessWidget {
  const ExtractSequenceView({super.key});

  @override
  Widget build(BuildContext context) {
    return const ExtractSequencePage();
  }
}

class ExtractSequencePage extends ConsumerStatefulWidget {
  const ExtractSequencePage({super.key});

  @override
  ExtractSequencePageState createState() => ExtractSequencePageState();
}

class ExtractSequencePageState extends ConsumerState<ExtractSequencePage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  ExtractionOptions _extractionOptionsController = ExtractionOptions.id;
  final TextEditingController _idRegexController = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _applyPendingRerun();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<PendingRerun?>(pendingRerunProvider, (_, next) {
      if (next != null && next.taskKind == 'sequence.extract') {
        _applyPendingRerun();
      }
    });
    return ToolFormLayout(
      form: [
        const CardTitle(step: 1, title: 'Input'),
        SharedSequenceInputForm(
          ctr: _ctr,
          xTypeGroup: sequenceTypeGroup,
          task: task,
        ),
        const CardTitle(step: 2, title: 'Parameters'),
        FormCard(children: [
          DropdownButtonFormField(
            decoration: const InputDecoration(
              labelText: 'Extract by',
            ),
            isExpanded: true,
            initialValue: _extractionOptionsController,
            items: extractionOptionsMap.entries
                .map((MapEntry<ExtractionOptions, String> e) =>
                    DropdownMenuItem<ExtractionOptions>(
                      value: e.key,
                      child: Text(e.value),
                    ))
                .toList(),
            onChanged: (ExtractionOptions? newValue) {
              setState(() {
                _extractionOptionsController = newValue!;
              });
            },
          ),
          _extractionOptionsController == ExtractionOptions.file
              ? const SharedFilePicker(
                  label: 'Input file',
                  xTypeGroup: plainTextTypeGroup,
                  allowMultiple: false,
                  task: task,
                  hasSecondaryPicker: true,
                  allowDirectorySelection: false,
                )
              : SharedTextField(
                  controller: _idRegexController,
                  onChanged: (_) => setState(() {}),
                  label: _extractionOptionsController == ExtractionOptions.regex
                      ? 'Regular expression'
                      : 'Sequence ID',
                  hint: _extractionOptionsController == ExtractionOptions.regex
                      ? '^Rattus'
                      : 'seq1;seq2;seq3',
                  helper:
                      _extractionOptionsController == ExtractionOptions.regex
                          ? 'Extracts sequences whose IDs match the pattern.'
                          : 'Separate IDs with semicolons.',
                ),
        ]),
        const CardTitle(step: 3, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          // Default to NEXUS if user does not select
          SharedDropdownField(
            value: _ctr.outputFormatController,
            label: 'Format',
            items: outputFormat,
            onChanged: (String? value) {
              setState(() {
                if (value != null) {
                  _ctr.outputFormatController = value;
                }
              });
            },
          ),
        ]),
      ],
      action: ref.watch(fileInputProvider).when(
            data: (value) {
              return ExecutionButton(
                label: 'Extract',
                isRunning: _ctr.isRunning,
                isSuccess: _ctr.isSuccess,
                controller: _ctr,
                onNewRun: _setNewRun,
                onExecuted: value.isEmpty || !_isValid(value)
                    ? null
                    : () async {
                        await _execute(value);
                      },
                onShared: ref.read(fileOutputProvider).when(
                      data: (value) {
                        if (value.directory == null) {
                          return null;
                        } else {
                          return _ctr.isRunning
                              ? null
                              : () async {
                                  final newFiles = getNewFilesFromOutput(value);
                                  await _shareOutput(
                                    value.directory!,
                                    newFiles,
                                  );
                                };
                        }
                      },
                      loading: () => null,
                      error: (e, _) => null,
                    ),
              );
            },
            loading: () => null,
            error: (e, s) {
              return null;
            },
          ),
    );
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> get _parameters => [
        RunParameter('Input format', _ctr.inputFormatController ?? ''),
        RunParameter('Data type', _ctr.dataTypeController),
        RunParameter(
          'Extract by',
          extractionOptionsMap[_extractionOptionsController] ?? '',
        ),
        if (_extractionOptionsController == ExtractionOptions.regex)
          RunParameter('Regular expression', _idRegexController.text),
        if (_extractionOptionsController == ExtractionOptions.id)
          RunParameter('Sequence ID', _idRegexController.text),
        RunParameter('Output format', _ctr.outputFormatController ?? ''),
      ];

  bool _isValid(List<SegulInputFile> inputFiles) {
    final hasOutputFormat = _ctr.outputFormatController != null;
    final isValidInput = _ctr.isValid && hasOutputFormat;
    if (_extractionOptionsController == ExtractionOptions.file) {
      final hasInputSequences = inputFiles
          .any((element) => element.type == SegulType.standardSequence);
      final hasInputText =
          inputFiles.any((element) => element.type == SegulType.plainText);
      return isValidInput && hasInputSequences && hasInputText;
    }
    return isValidInput && _idRegexController.text.isNotEmpty;
  }

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('sequence.extract');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr, outputFormats: outputFormat);
      final String? regex = rerun.stringParam('regex');
      final Object? ids = rerun.parameters['ids'];
      if (rerun.stringParam('mode') == 'regex' && regex != null) {
        _extractionOptionsController = ExtractionOptions.regex;
        _idRegexController.text = regex;
      } else if (rerun.auxiliaryInputs.containsKey('ids')) {
        _extractionOptionsController = ExtractionOptions.file;
      } else if (ids is List && ids.isNotEmpty) {
        _extractionOptionsController = ExtractionOptions.id;
        _idRegexController.text = ids.join(';');
      }
    });
  }

  Future<void> _execute(List<SegulInputFile> inputFiles) async {
    if (runningPlatform == PlatformType.isMobile) {
      await ref
          .read(fileOutputProvider.notifier)
          .addMobile(_ctr.outputDir.text, task);
    }

    return await ref.read(fileOutputProvider).when(
        data: (value) async {
          if (value.directory == null) {
            return _showError('Output directory is not selected.');
          } else {
            await _extract(inputFiles, value.directory!);
          }
        },
        loading: () => null,
        error: (e, _) => _showError(runErrorMessage(e)));
  }

  Future<void> _extract(
      List<SegulInputFile> inputFiles, Directory outputDir) async {
    try {
      _setRunning();
      final String report = await SequenceExtractionRunner(
        ref,
        inputFiles: inputFiles,
        inputFmt: _ctr.inputFormatController!,
        datatype: _ctr.dataTypeController,
        outputDir: outputDir,
        outputFmt: _ctr.outputFormatController!,
        params: _extractionOptionsController,
        paramsText: _idRegexController.text,
      ).run();
      _setSuccess(outputDir, report);
    } catch (e) {
      _showError(runErrorMessage(e));
    }
  }

  Future<void> _shareOutput(
      Directory outputDir, List<File> newOutputFiles) async {
    try {
      IOServices io = IOServices();
      ArchiveRunner archive = ArchiveRunner(
        outputDir: outputDir,
        outputFiles: newOutputFiles,
      );
      File outputPath = await archive.write();

      if (mounted) {
        await io.shareFile(context, outputPath);
      }
    } catch (e) {
      _showError(runErrorMessage(e));
    }
  }

  void _showError(String error) {
    setState(() {
      _ctr.isRunning = false;
      ScaffoldMessenger.of(context).showSnackBar(
        showSharedSnackBar(context, error),
      );
    });
  }

  void _setNewRun() {
    setState(() {
      _ctr.reset();
      _ctr.isSuccess = false;
      ref.invalidate(fileInputProvider);
      ref.invalidate(fileOutputProvider);
    });
  }

  void _setRunning() {
    setState(() {
      _ctr.isRunning = true;
    });
  }

  Future<void> _setSuccess(Directory directory, String? report) async {
    ref.read(lastRunProvider.notifier).record(
          _parameters,
          report: report == null ? null : File(report),
        );
    ref.read(fileOutputProvider.notifier).refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          showSharedSnackBar(context, 'Sequence extraction successful! 🎉'));
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}
