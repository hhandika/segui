import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/services/tasks/sequences.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.sequenceAddition;

class SequenceAdditionView extends StatelessWidget {
  const SequenceAdditionView({super.key});

  @override
  Widget build(BuildContext context) {
    return const SequenceAdditionPage();
  }
}

class SequenceAdditionPage extends ConsumerStatefulWidget {
  const SequenceAdditionPage({super.key});

  @override
  SequenceAdditionPageState createState() => SequenceAdditionPageState();
}

class SequenceAdditionPageState extends ConsumerState<SequenceAdditionPage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  String? _destinationFormat = inputFormat[0];
  bool _isSingleDestination = false;
  bool _isAddedOnly = false;
  bool _isFilenameIncluded = false;
  bool _isInterleave = false;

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
  void dispose() {
    _ctr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<PendingRerun?>(pendingRerunProvider, (_, next) {
      if (next != null && next.taskKind == 'sequence.add') {
        _applyPendingRerun();
      }
    });
    return ToolFormLayout(
      form: [
        const CardTitle(step: 1, title: 'Sequences to add'),
        SharedSequenceInputForm(
          ctr: _ctr,
          xTypeGroup: sequenceTypeGroup,
          task: task,
        ),
        const CardTitle(step: 2, title: 'Destination'),
        FormCard(children: [
          SwitchForm(
            label: 'Add all to a single file',
            helper: _isSingleDestination
                ? 'All sequences go to one file.'
                : 'Adds to files with the same name.',
            value: _isSingleDestination,
            onPressed: (value) {
              setState(() {
                _isSingleDestination = value;
              });
            },
          ),
          SharedFilePicker(
            label: 'Select destination files',
            allowMultiple: !_isSingleDestination,
            hasSecondaryPicker: true,
            xTypeGroup: destinationSequenceTypeGroup,
            task: task,
            allowDirectorySelection: !_isSingleDestination,
            onDownloaded: (download) {
              setState(() {
                _destinationFormat = 'FASTA';
                _ctr.dataTypeController =
                    download.dataType ?? _ctr.dataTypeController;
              });
            },
          ),
          SharedDropdownField(
            value: _destinationFormat,
            label: 'Destination format',
            items: inputFormat,
            onChanged: (String? value) {
              setState(() {
                _destinationFormat = value;
              });
            },
          ),
          if (_isSingleDestination)
            SwitchForm(
              label: 'Add source file name to IDs',
              value: _isFilenameIncluded,
              onPressed: (value) {
                setState(() {
                  _isFilenameIncluded = value;
                });
              },
            ),
        ]),
        const CardTitle(step: 3, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
            helper: 'Output is unaligned FASTA.',
          ),
          SwitchForm(
            label: 'Set interleaved format',
            value: _isInterleave,
            onPressed: (value) {
              setState(() {
                _isInterleave = value;
              });
            },
          ),
          SwitchForm(
            label: 'Only write files with added sequences',
            value: _isAddedOnly,
            onPressed: (value) {
              setState(() {
                _isAddedOnly = value;
              });
            },
          ),
        ]),
      ],
      action: ref.watch(fileInputProvider).when(
            data: (value) {
              return ExecutionButton(
                label: 'Add',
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
          'Add all to a single file',
          _isSingleDestination ? 'Yes' : 'No',
        ),
        RunParameter('Destination format', _destinationFormat ?? ''),
        if (_isSingleDestination)
          RunParameter(
            'Add source file name to IDs',
            _isFilenameIncluded ? 'Yes' : 'No',
          ),
        RunParameter('Interleaved format', _isInterleave ? 'Yes' : 'No'),
        RunParameter(
          'Only write files with added sequences',
          _isAddedOnly ? 'Yes' : 'No',
        ),
      ];

  bool _isValid(List<SegulInputFile> value) {
    final hasSource = value.any((e) => e.type == SegulType.standardSequence);
    final destinations =
        value.where((e) => e.type == SegulType.destinationSequence).length;
    final hasDestination =
        _isSingleDestination ? destinations == 1 : destinations > 0;
    return _ctr.isValid &&
        hasSource &&
        hasDestination &&
        _destinationFormat != null;
  }

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('sequence.add');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr);
      final String? rawOut = rerun.stringParam('output_format');
      if (rawOut != null) {
        _isInterleave = rawOut.toLowerCase().endsWith('-int');
      }
      final String? destFormat = rerun.matchOption('dest_format', inputFormat);
      if (destFormat != null) {
        _destinationFormat = destFormat;
      }
      final bool? singleFile = rerun.boolParam('single_file');
      if (singleFile != null) {
        _isSingleDestination = singleFile;
      }
      final bool? addedOnly = rerun.boolParam('added_only');
      if (addedOnly != null) {
        _isAddedOnly = addedOnly;
      }
      final bool? includeFilename = rerun.boolParam('include_filename');
      if (includeFilename != null) {
        _isFilenameIncluded = includeFilename;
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
              await _run(inputFiles, value.directory!);
            }
          },
          loading: () => null,
          error: (e, s) => _showError(runErrorMessage(e)),
        );
  }

  Future<void> _run(
      List<SegulInputFile> inputFiles, Directory outputDir) async {
    try {
      _setRunning();
      final String report = await SequenceAdditionRunner(
        inputFiles: inputFiles,
        inputFmt: _ctr.inputFormatController!,
        datatype: _ctr.dataTypeController,
        destinationFmt: _destinationFormat!,
        outputDir: outputDir,
        isInterleave: _isInterleave,
        isAddedOnly: _isAddedOnly,
        isSingleDestination: _isSingleDestination,
        isFilenameIncluded: _isFilenameIncluded,
      ).run();
      _setSuccess(outputDir, report);
    } catch (e) {
      _showError(runErrorMessage(e));
    }
  }

  void _setNewRun() {
    setState(() {
      _ctr.reset();
      _destinationFormat = inputFormat[0];
      _ctr.isSuccess = false;
      ref.invalidate(fileInputProvider);
      ref.invalidate(fileOutputProvider);
    });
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

  void _setRunning() {
    setState(() {
      _ctr.isRunning = true;
    });
  }

  void _setSuccess(Directory outputDir, String? report) {
    ref.read(lastRunProvider.notifier).record(
          _parameters,
          report: report == null ? null : File(report),
        );
    ref.read(fileOutputProvider.notifier).refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        showSharedSnackBar(context, 'Sequence addition successful! 🎉'),
      );
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}
