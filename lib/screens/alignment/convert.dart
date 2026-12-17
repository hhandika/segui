import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/tasks/alignment.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.alignmentConversion;

class ConvertView extends StatelessWidget {
  const ConvertView({super.key});

  @override
  Widget build(BuildContext context) {
    return const ConvertPage();
  }
}

class ConvertPage extends ConsumerStatefulWidget {
  const ConvertPage({super.key});

  @override
  ConvertPageState createState() => ConvertPageState();
}

class ConvertPageState extends ConsumerState<ConvertPage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  bool _isSortSequence = false;
  bool _isInterleave = false;
  bool _isShowMore = false;
  bool _hasDownloads = false;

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
      if (next != null && next.taskKind == 'align.convert') {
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
          onDownloaded: (_) {
            setState(() {
              _hasDownloads = true;
              _ctr.outputFormatController = 'FASTA';
            });
          },
        ),
        const CardTitle(step: 2, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          SharedDropdownField(
            value: _ctr.outputFormatController,
            label: 'Format',
            items: outputFormat,
            helper: _hasDownloads
                ? 'Downloaded records are unaligned, so use FASTA.'
                : null,
            onChanged: (String? value) {
              setState(() {
                if (value != null) {
                  _ctr.outputFormatController = value;
                }
              });
            },
          ),
          if (_isShowMore)
            SwitchForm(
                label: 'Set interleaved format',
                value: _isInterleave,
                onPressed: (value) {
                  setState(() {
                    _isInterleave = value;
                  });
                }),
          if (_isShowMore)
            SwitchForm(
              label: 'Sort by sequence ID',
              value: _isSortSequence,
              onPressed: (value) {
                setState(() {
                  _isSortSequence = value;
                });
              },
            ),
          ShowMoreButton(
            onPressed: () {
              setState(() {
                _isShowMore = !_isShowMore;
              });
            },
            isShowMore: _isShowMore,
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
    bool isOutputFmtValid = _ctr.outputFormatController != null;
    bool isValid = _ctr.isValid && isOutputFmtValid;

    return isValid;
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> get _parameters => [
        RunParameter('Input format', _ctr.inputFormatController ?? ''),
        RunParameter('Data type', _ctr.dataTypeController),
        RunParameter('Output format', _ctr.outputFormatController ?? ''),
        RunParameter('Interleaved format', _isInterleave ? 'Yes' : 'No'),
        RunParameter('Sort by sequence ID', _isSortSequence ? 'Yes' : 'No'),
      ];

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('align.convert');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr, outputFormats: outputFormat);
      final String? rawOut = rerun.stringParam('output_format');
      if (rawOut != null) {
        _isInterleave = rawOut.toLowerCase().endsWith('-int');
      }
      final bool? sortVal = rerun.boolParam('sort');
      if (sortVal != null) {
        _isSortSequence = sortVal;
      }
      if (_isInterleave || _isSortSequence) {
        _isShowMore = true;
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
          error: (e, _) => null,
        );
  }

  Future<void> _convert(
    List<SegulInputFile> inputFiles,
    Directory outputDir,
  ) async {
    try {
      _setRunning();
      final String report = await ConversionRunnerServices(
        inputFiles: inputFiles,
        inputFormat: _ctr.inputFormatController!,
        datatype: _ctr.dataTypeController,
        outputDir: outputDir,
        outputFormat: _ctr.outputFormatController!,
        isInterleave: _isInterleave,
        isSorted: _isSortSequence,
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

  void _setRunning() {
    setState(() {
      _ctr.isRunning = true;
    });
  }

  void _setNewRun() {
    setState(() {
      _hasDownloads = false;
      _ctr.reset();
      _ctr.isSuccess = false;
      ref.invalidate(fileInputProvider);
      ref.invalidate(fileOutputProvider);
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
        showSharedSnackBar(context, 'Conversion successful! 🎉'),
      );
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }

  void _showError(String error) {
    setState(() {
      _ctr.isRunning = false;
      ScaffoldMessenger.of(context).showSnackBar(
        showSharedSnackBar(context, error),
      );
    });
  }
}
