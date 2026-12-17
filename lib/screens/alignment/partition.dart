import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/tasks/alignment.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.partitionConversion;

class PartitionConversionView extends StatelessWidget {
  const PartitionConversionView({super.key});

  @override
  Widget build(BuildContext context) {
    return const PartitionConversionPage();
  }
}

class PartitionConversionPage extends ConsumerStatefulWidget {
  const PartitionConversionPage({super.key});

  @override
  PartitionConversionPageState createState() => PartitionConversionPageState();
}

class PartitionConversionPageState
    extends ConsumerState<PartitionConversionPage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  String? _partitionFormatController;
  bool _checkPartition = true;
  bool _isCodonModel = false;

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
      if (next != null && next.taskKind == 'partition.convert') {
        _applyPendingRerun();
      }
    });
    return ToolFormLayout(
      form: [
        const CardTitle(step: 1, title: 'Input'),
        FormCard(children: [
          const SharedFilePicker(
            label: 'Select partition file',
            allowMultiple: true,
            hasSecondaryPicker: false,
            xTypeGroup: partitionTypeGroup,
            task: task,
            allowDirectorySelection: true,
          ),
          SharedDropdownField(
            value: _partitionFormatController,
            label: 'Format',
            items: partitionFormat,
            onChanged: (String? value) {
              setState(() {
                if (value != null) {
                  _partitionFormatController = value;
                }
              });
            },
          ),
          SharedDropdownField(
            value: _ctr.dataTypeController,
            label: 'Data Type',
            items: dataType,
            enabled: true,
            onChanged: (String? value) {
              setState(() {
                if (value != null) {
                  _ctr.dataTypeController = value;
                }
              });
            },
          ),
        ]),
        const CardTitle(step: 2, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          SharedDropdownField(
            value: _ctr.outputFormatController,
            label: 'Format',
            items: partitionFormat,
            onChanged: (String? value) {
              setState(() {
                if (value != null) {
                  _ctr.outputFormatController = value;
                }
              });
            },
          ),
          SwitchForm(
            label: 'Convert to codon model',
            value: _isCodonModel,
            onPressed: (value) {
              setState(() {
                _isCodonModel = value;
              });
            },
          ),
          SwitchForm(
            label: 'Check partition for errors',
            value: _checkPartition,
            onPressed: (value) {
              setState(() {
                _checkPartition = value;
              });
            },
          ),
        ]),
      ],
      action: ref.watch(fileInputProvider).when(
            data: (value) {
              return ExecutionButton(
                label: 'Convert',
                isRunning: _ctr.isRunning,
                isSuccess: _ctr.isSuccess,
                controller: _ctr,
                onNewRun: _setNewRun,
                onExecuted: value.isEmpty || !_isValid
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

  bool get _isValid {
    bool hasPartitionFormat = _partitionFormatController != null;
    bool hasOutputFormat = _ctr.outputFormatController != null;
    bool isInputValid = hasPartitionFormat && hasOutputFormat;
    return isInputValid && _ctr.isValid;
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> get _parameters => [
        RunParameter('Input format', _partitionFormatController ?? ''),
        RunParameter('Data type', _ctr.dataTypeController),
        RunParameter('Output format', _ctr.outputFormatController ?? ''),
        RunParameter(
          'Convert to codon model',
          _isCodonModel ? 'Yes' : 'No',
        ),
        RunParameter(
          'Check partition for errors',
          _checkPartition ? 'Yes' : 'No',
        ),
      ];

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('partition.convert');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr);
      final String? inputPart = rerun.stringParam('input_partition_format');
      if (inputPart != null) {
        final String base = inputPart.toLowerCase().replaceAll('-codon', '');
        for (final option in partitionFormat) {
          if (option.toLowerCase() == base) {
            _partitionFormatController = option;
            break;
          }
        }
      }
      final String? outputPart = rerun.stringParam('output_partition_format');
      if (outputPart != null) {
        final String lower = outputPart.toLowerCase();
        _isCodonModel = lower.endsWith('-codon');
        final String base = lower.replaceAll('-codon', '');
        for (final option in partitionFormat) {
          if (option.toLowerCase() == base) {
            _ctr.outputFormatController = option;
            break;
          }
        }
      }
      final bool? skipChecking = rerun.boolParam('skip_checking');
      if (skipChecking != null) {
        _checkPartition = !skipChecking;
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
              await _convert(inputFiles, value.directory!);
            }
          },
          loading: () => null,
          error: (e, s) => null,
        );
  }

  Future<void> _convert(
    List<SegulInputFile> inputFiles,
    Directory directory,
  ) async {
    try {
      _setRunning();
      final String? report = await PartConversionRunnerServices(
        inputFiles: inputFiles,
        inputFormat: _partitionFormatController!,
        outputDir: directory,
        outputFormat: _ctr.outputFormatController!,
        datatype: _ctr.dataTypeController,
        isUnchecked: !_checkPartition,
        isCodonModel: _isCodonModel,
      ).run();
      _setSuccess(directory, report);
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

  void _setNewRun() {
    setState(() {
      _ctr.reset();
      _ctr.isSuccess = false;
      _partitionFormatController = null;
      _checkPartition = true;
      _isCodonModel = false;
      ref.invalidate(fileInputProvider);
      ref.invalidate(fileOutputProvider);
    });
  }

  void _setRunning() {
    setState(() {
      _ctr.isRunning = true;
    });
  }

  void _showError(String message) {
    if (mounted) {
      setState(() {
        _ctr.isRunning = false;
        _ctr.isSuccess = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        showSharedSnackBar(
          context,
          message,
        ),
      );
    }
  }

  void _setSuccess(Directory directory, String? report) {
    ref.read(lastRunProvider.notifier).record(
          _parameters,
          report: report == null ? null : File(report),
        );
    ref.read(fileOutputProvider.notifier).refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        showSharedSnackBar(context, 'Partition conversion successful! 🎉'),
      );
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}
