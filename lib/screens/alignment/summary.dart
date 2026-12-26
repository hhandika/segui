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
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.alignmentSummary;

// Step between data matrix completeness levels, in percent.
const String _defaultInterval = '5';

class AlignmentSummaryView extends StatelessWidget {
  const AlignmentSummaryView({super.key});

  @override
  Widget build(BuildContext context) {
    return const AlignmentSummaryPage();
  }
}

class AlignmentSummaryPage extends ConsumerStatefulWidget {
  const AlignmentSummaryPage({super.key});

  @override
  AlignmentSummaryPageState createState() => AlignmentSummaryPageState();
}

// Always add with AutomaticKeepAliveClientMixin to keep state
// when switching tabs
class AlignmentSummaryPageState extends ConsumerState<AlignmentSummaryPage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  String _interval = _defaultInterval;
  bool _isPerLocus = false;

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
      if (next != null && next.taskKind == 'align.summary') {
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
        const CardTitle(step: 2, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          SharedTextField(
            controller: _ctr.prefixController,
            label: 'Output Prefix',
            hint: 'Enter output prefix',
            onChanged: (_) => setState(() {}),
          ),
          SwitchForm(
            label: 'Also summarize each locus',
            value: _isPerLocus,
            onPressed: (value) {
              setState(() {
                _isPerLocus = value;
              });
            },
          ),
          SharedDropdownField(
            value: _interval,
            label: 'Summary Interval',
            items: summaryInt,
            onChanged: (String? value) {
              setState(() {
                if (value != null) {
                  _interval = value;
                  _reset();
                }
              });
            },
          ),
        ]),
      ],
      action: ref.watch(fileInputProvider).when(
            data: (value) {
              return ExecutionButton(
                label: 'Summarize',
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
    // Per-locus files are named after each alignment.
    bool isPrefixValid = _isPerLocus || _ctr.prefixController.text.isNotEmpty;
    return _ctr.isValid && isPrefixValid;
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> get _parameters => [
        RunParameter('Input format', _ctr.inputFormatController ?? ''),
        RunParameter('Data type', _ctr.dataTypeController),
        RunParameter('Output prefix', _ctr.prefixController.text),
        RunParameter(
          'Also summarize each locus',
          _isPerLocus ? 'Yes' : 'No',
        ),
        RunParameter('Summary interval', _interval),
      ];

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('align.summary');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr);
      final int? intervalVal = rerun.intParam('interval');
      if (intervalVal != null && summaryInt.contains(intervalVal.toString())) {
        _interval = intervalVal.toString();
      }
      final bool? perLocus = rerun.boolParam('per_locus');
      if (perLocus != null) {
        _isPerLocus = perLocus;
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
              await _summarize(inputFiles, value.directory!);
            }
          },
          loading: () => null,
          error: (e, s) => _showError(runErrorMessage(e)),
        );
  }

  Future<void> _summarize(
      List<SegulInputFile> inputFiles, Directory outputDir) async {
    try {
      _setRunning();
      final String? report = await AlignmentSummaryRunner(
        inputFiles: inputFiles,
        inputFmt: _ctr.inputFormatController!,
        datatype: _ctr.dataTypeController,
        outputDir: outputDir,
        outputPrefix: _ctr.prefixController.text,
        interval: BigInt.parse(_interval),
        isPerLocus: _isPerLocus,
      ).run();
      _setSuccess(report);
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

  void _reset() {
    setState(() {
      _ctr.isSuccess = false;
      _ctr.isRunning = false;
    });
  }

  void _setRunning() {
    setState(() {
      _ctr.isRunning = true;
    });
  }

  void _setNewRun() {
    setState(() {
      _ctr.reset();
      _interval = _defaultInterval;
      _isPerLocus = false;
      _ctr.isSuccess = false;
      ref.invalidate(fileInputProvider);
      ref.invalidate(fileOutputProvider);
    });
  }

  /// [reportPath] is the alignment report, which the workbench offers to
  /// open. Per-locus summaries write none.
  void _setSuccess(String? reportPath) {
    ref.read(lastRunProvider.notifier).record(
          _parameters,
          report: reportPath == null ? null : File(reportPath),
        );
    ref.read(fileOutputProvider.notifier).refresh();
    ScaffoldMessenger.of(context).showSnackBar(
        showSharedSnackBar(context, 'Summarization successful! 🎉'));
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}
