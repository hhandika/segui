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
import 'package:segui/services/tasks/genomics.dart';
import 'package:segui/services/tasks/progress.dart';
import 'package:segui/src/rust/api/progress.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.genomicMafSummary;

class MafSummaryView extends StatelessWidget {
  const MafSummaryView({super.key});

  @override
  Widget build(BuildContext context) {
    return const MafSummaryPage();
  }
}

class MafSummaryPage extends ConsumerStatefulWidget {
  const MafSummaryPage({super.key});

  @override
  MafSummaryPageState createState() => MafSummaryPageState();
}

class MafSummaryPageState extends ConsumerState<MafSummaryPage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  final TextEditingController _refSpecies = TextEditingController();
  final TextEditingController _species = TextEditingController();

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
    _refSpecies.dispose();
    _species.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<PendingRerun?>(pendingRerunProvider, (_, next) {
      if (next != null && next.taskKind == 'maf.summary') {
        _applyPendingRerun();
      }
    });
    return ToolFormLayout(
      form: [
        const CardTitle(step: 1, title: 'Input'),
        FormCard(children: [
          InputSelectorForm(
            xTypeGroup: mafTypeGroup,
            allowMultiple: true,
            ctr: _ctr,
            hasSecondaryPicker: false,
            allowDirectorySelection: true,
            task: task,
          ),
        ]),
        const CardTitle(step: 2, title: 'Species (optional)'),
        FormCard(children: [
          SharedTextField(
            controller: _refSpecies,
            label: 'Reference species',
            hint: 'Default: first species in the first block',
          ),
          SharedTextField(
            controller: _species,
            label: 'Species to report',
            hint: 'Comma-separated, e.g., hg38, panTro6',
          ),
        ]),
        const CardTitle(step: 3, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          SharedTextField(
            controller: _ctr.prefixController,
            label: 'Prefix',
            hint: 'Default: maf_summary',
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
        RunParameter('Reference species', _refSpecies.text),
        RunParameter('Species to report', _species.text),
        RunParameter('Output prefix', _ctr.prefixController.text),
      ];

  bool _isValid(List<SegulInputFile> value) {
    final hasMaf = value.any((e) => e.type == SegulType.multipleAlignment);
    return _ctr.isValid && hasMaf;
  }

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('maf.summary');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr);
      final String? refSp = rerun.stringParam('ref_species') ??
          rerun.stringParam('resolved_ref_species');
      if (refSp != null) {
        _refSpecies.text = refSp;
      }
      final Object? speciesList = rerun.parameters['species'];
      if (speciesList is List && speciesList.isNotEmpty) {
        _species.text = speciesList.join(', ');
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
    final RunProgressNotifier progress = ref.read(runProgressProvider.notifier);
    final RunMonitor monitor = progress.start();
    try {
      _setRunning();
      final String report = await MafSummaryRunner(
        inputFiles: inputFiles,
        outputDir: outputDir,
        prefix: _ctr.prefixController.text,
        refSpecies: _refSpecies.text,
        species: _species.text,
        monitor: monitor,
      ).run();
      _setSuccess(outputDir, report);
    } catch (e) {
      _showError(monitor.isCancelled() ? runCancelledMessage : e.toString());
    } finally {
      progress.finish();
    }
  }

  void _setNewRun() {
    setState(() {
      _ctr.reset();
      _refSpecies.clear();
      _species.clear();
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
        showSharedSnackBar(context, 'MAF summary successful! 🎉'),
      );
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}
