import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/tasks/genomics.dart';
import 'package:segui/services/tasks/progress.dart';
import 'package:segui/src/rust/api/progress.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/sequence_list_field.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/src/rust/api/reads.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.genomicRawReadSummary;

class ReadSummaryView extends StatelessWidget {
  const ReadSummaryView({super.key});

  @override
  Widget build(BuildContext context) {
    return const ReadSummaryPage();
  }
}

class ReadSummaryPage extends ConsumerStatefulWidget {
  const ReadSummaryPage({super.key});

  @override
  ReadSummaryPageState createState() => ReadSummaryPageState();
}

class ReadSummaryPageState extends ConsumerState<ReadSummaryPage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  // Complete gives the read report, so it is selected first.
  String mode = sequenceReadSummaryMode.first;
  String phred = sequenceReadPhredOffset[0];
  String qcProfile = sequenceReadQcProfiles.keys.first;

  /// FASTA files with more adapters and contaminants.
  String? _adapters;
  String? _contaminants;

  /// Distinct sequences kept to estimate duplication: a preset from
  /// [sequenceReadDupSketchSizes] or [customDupSketchSize].
  String dupSketchSize = sequenceReadDupSketchSizes.keys.first;

  /// Size entered when [dupSketchSize] is [customDupSketchSize].
  final TextEditingController _customDupSketchSize = TextEditingController();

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
    _customDupSketchSize.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<PendingRerun?>(pendingRerunProvider, (_, next) {
      if (next != null && next.taskKind == 'read.summary') {
        _applyPendingRerun();
      }
    });
    return ToolFormLayout(
      form: [
        const CardTitle(step: 1, title: 'Input'),
        FormCard(children: [
          InputSelectorForm(
            xTypeGroup: genomicRawReadTypeGroup,
            allowMultiple: true,
            ctr: _ctr,
            hasSecondaryPicker: false,
            allowDirectorySelection: true,
            task: task,
            onDownloaded: (_) {
              setState(() => _ctr.inputFormatController = 'Auto');
            },
          ),
          SharedDropdownField(
            value: _ctr.inputFormatController,
            label: 'Format',
            items: sequenceReadFormat,
            onChanged: (String? value) {
              setState(() {
                _ctr.inputFormatController = value;
              });
            },
          ),
        ]),
        const CardTitle(step: 2, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          SharedTextField(
            controller: _ctr.prefixController,
            label: 'Prefix',
            hint: 'raw_reads_summary, species_summary, etc.',
          ),
          SharedDropdownField(
            value: mode,
            label: 'Summary Mode',
            items: sequenceReadSummaryMode,
            onChanged: (String? value) {
              setState(() {
                if (value != null) {
                  mode = value;
                }
              });
            },
          ),
          if (mode == 'Complete')
            SharedDropdownField(
              value: sequenceReadQcProfiles[qcProfile],
              label: 'Quality check profile',
              items: sequenceReadQcProfiles.values.toList(),
              helper: 'Thresholds for pass, warn, and fail checks.',
              onChanged: (String? label) {
                setState(() {
                  if (label != null) {
                    qcProfile = sequenceReadQcProfiles.entries
                        .firstWhere((e) => e.value == label)
                        .key;
                  }
                });
              },
            ),
          if (mode == 'Complete')
            SequenceListField(
              label: 'Custom adapters',
              helper: 'FASTA file. Adds to the built-in adapters.',
              session: 'adapters',
              path: _adapters,
              onChanged: (path) => setState(() => _adapters = path),
              onError: _showError,
            ),
          if (mode == 'Complete')
            SequenceListField(
              label: 'Known contaminants',
              helper: 'FASTA file. Names overrepresented sequences.',
              session: 'contaminants',
              path: _contaminants,
              onChanged: (path) => setState(() => _contaminants = path),
              onError: _showError,
            ),
          if (mode == 'Complete')
            SharedDropdownField(
              value: dupSketchSize,
              label: 'Duplication sketch size',
              items: [
                ...sequenceReadDupSketchSizes.keys,
                customDupSketchSize,
              ],
              helper: 'Larger gives more accurate levels but uses more memory.',
              onChanged: (String? value) {
                setState(() {
                  if (value != null) {
                    dupSketchSize = value;
                  }
                });
              },
            ),
          if (mode == 'Complete' && dupSketchSize == customDupSketchSize)
            SharedTextField(
              controller: _customDupSketchSize,
              label: 'Custom sketch size',
              hint: '2000000',
              helper: '0 counts every sequence exactly.',
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
            ),
          // Minimal mode only counts reads, so it reads no quality scores.
          if (mode != 'Minimal')
            SharedDropdownField(
              value: phred,
              label: 'Quality score offset',
              items: sequenceReadPhredOffset,
              onChanged: (String? value) {
                setState(() {
                  if (value != null) {
                    phred = value;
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
                    error: (e, _) => () {
                      _showError(runErrorMessage(e));
                    },
                  ),
            );
          },
          loading: () => null,
          error: (e, s) => null),
    );
  }

  bool get _isValid {
    return _ctr.isValid && (mode != 'Complete' || _dupSketchSizeValue != null);
  }

  /// The chosen duplication sketch size, or null if the custom size is empty
  /// or not a whole number.
  int? get _dupSketchSizeValue {
    if (dupSketchSize != customDupSketchSize) {
      return sequenceReadDupSketchSizes[dupSketchSize];
    }
    final int? size = int.tryParse(_customDupSketchSize.text.trim());
    return size != null && size >= 0 ? size : null;
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> get _parameters => [
        RunParameter('Input format', _ctr.inputFormatController ?? ''),
        RunParameter('Output prefix', _ctr.prefixController.text),
        RunParameter('Summary mode', mode),
        if (mode != 'Minimal') RunParameter('Quality score offset', phred),
        if (mode == 'Complete')
          RunParameter(
            'Quality check profile',
            sequenceReadQcProfiles[qcProfile] ?? qcProfile,
          ),
        if (mode == 'Complete')
          RunParameter(
              'Duplication sketch size', '${_dupSketchSizeValue ?? ''}'),
        if (mode == 'Complete' && _adapters != null)
          RunParameter('Custom adapters', p.basename(_adapters!)),
        if (mode == 'Complete' && _contaminants != null)
          RunParameter('Known contaminants', p.basename(_contaminants!)),
      ];

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('read.summary');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr, inputFormats: sequenceReadFormat);
      final String? matchedMode =
          rerun.matchOption('mode', sequenceReadSummaryMode);
      if (matchedMode != null) {
        mode = matchedMode;
      }
      final String? matchedPhred =
          rerun.matchOption('phred', sequenceReadPhredOffset);
      if (matchedPhred != null) {
        phred = matchedPhred;
      }
      final String? rawProfile = rerun.stringParam('qc_profile');
      if (rawProfile != null) {
        for (final key in sequenceReadQcProfiles.keys) {
          if (key.toLowerCase() == rawProfile.toLowerCase()) {
            qcProfile = key;
            break;
          }
        }
      }
      _adapters = rerun.auxiliaryInputs['adapters']?.firstOrNull;
      _contaminants = rerun.auxiliaryInputs['contaminants']?.firstOrNull;
      final int? sketchSize = rerun.intParam('dup_sketch_size');
      if (sketchSize != null) {
        String? presetKey;
        for (final entry in sequenceReadDupSketchSizes.entries) {
          if (entry.value == sketchSize) {
            presetKey = entry.key;
            break;
          }
        }
        if (presetKey != null) {
          dupSketchSize = presetKey;
        } else {
          dupSketchSize = customDupSketchSize;
          _customDupSketchSize.text = sketchSize.toString();
        }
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
    final RunProgressNotifier progress = ref.read(runProgressProvider.notifier);
    final RunMonitor monitor = progress.start();
    try {
      _setRunning();
      final ReadSummaryOutput output = await ReadSummaryRunner(
        inputFiles: inputFiles,
        inputFmt: _ctr.inputFormatController!,
        outputDir: outputDir,
        prefix: _ctr.prefixController.text,
        mode: mode,
        phred: phred,
        dupSketchSize: mode == 'Complete' ? _dupSketchSizeValue : null,
        qcProfile: qcProfile,
        adapters: mode == 'Complete' ? _adapters : null,
        contaminants: mode == 'Complete' ? _contaminants : null,
        monitor: monitor,
      ).run();
      _setSuccess(output.reportPath);
    } catch (e) {
      _showError(monitor.isCancelled() ? runCancelledMessage : e.toString());
    } finally {
      progress.finish();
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
      _ctr.reset();
      _ctr.isSuccess = false;
      _adapters = null;
      _contaminants = null;
      ref.invalidate(fileInputProvider);
      ref.invalidate(fileOutputProvider);
    });
  }

  /// [reportPath] is the read report, written in Complete mode, which the
  /// workbench offers to open.
  void _setSuccess(String? reportPath) {
    ref.read(lastRunProvider.notifier).record(
          _parameters,
          report: reportPath == null ? null : File(reportPath),
        );
    // We recurse to include read summary files when user running
    // complete read summary task.
    ref.read(fileOutputProvider.notifier).refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        showSharedSnackBar(context, 'Read summarization successful! 🎉'),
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
