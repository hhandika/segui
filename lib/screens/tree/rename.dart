import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/tasks/progress.dart';
import 'package:segui/services/tasks/sequences.dart';
import 'package:segui/services/tasks/tree.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/src/rust/api/progress.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.treeRenaming;

/// Report modes for each renaming option, as `segul tree rename` writes them.
const Map<String, RenamingOptions> treeRenameModes = {
  'id_map': RenamingOptions.renameFile,
  'remove_str': RenamingOptions.removeString,
  'remove_regex': RenamingOptions.removeRegex,
  'replace_str': RenamingOptions.replaceString,
  'replace_regex': RenamingOptions.replaceRegex,
};

class TreeRenamingView extends StatelessWidget {
  const TreeRenamingView({super.key});

  @override
  Widget build(BuildContext context) {
    return const TreeRenamingPage();
  }
}

class TreeRenamingPage extends ConsumerStatefulWidget {
  const TreeRenamingPage({super.key});

  @override
  TreeRenamingPageState createState() => TreeRenamingPageState();
}

class TreeRenamingPageState extends ConsumerState<TreeRenamingPage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  final TextEditingController _find = TextEditingController();
  final TextEditingController _replaceWith = TextEditingController();
  String _inputFormat = treeInputFormat.keys.first;
  String _outputFormat = treeOutputFormat.keys.first;
  RenamingOptions? _option;
  bool _isMatchAll = false;
  bool _isAnnotationStripped = false;
  bool _isTranslateSkipped = false;
  bool _isGzipped = false;

  /// Name file from a rerun report, used until another one is picked.
  String? _rerunNameFile;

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
    _find.dispose();
    _replaceWith.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<PendingRerun?>(pendingRerunProvider, (_, next) {
      if (next != null && next.taskKind == 'tree.rename') {
        _applyPendingRerun();
      }
    });
    return ToolFormLayout(
      form: [
        const CardTitle(step: 1, title: 'Input'),
        FormCard(children: [
          InputSelectorForm(
            xTypeGroup: treeTypeGroup,
            allowMultiple: true,
            ctr: _ctr,
            hasSecondaryPicker: true,
            allowDirectorySelection: true,
            task: task,
          ),
          SharedMapDropdownField(
            key: ValueKey('tree-input-$_inputFormat'),
            value: _inputFormat,
            label: 'Format',
            items: treeInputFormat,
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _inputFormat = value);
              }
            },
          ),
        ]),
        const CardTitle(step: 2, title: 'Parameters'),
        FormCard(children: [
          DropdownButtonFormField<RenamingOptions>(
            key: ValueKey('tree-rename-$_option'),
            initialValue: _option,
            decoration: const InputDecoration(labelText: 'Rename by'),
            isExpanded: true,
            items: renamingOptionsMap.entries
                .map((MapEntry<RenamingOptions, String> e) =>
                    DropdownMenuItem<RenamingOptions>(
                      value: e.key,
                      child: Text(e.value),
                    ))
                .toList(),
            onChanged: (RenamingOptions? value) {
              setState(() => _option = value);
            },
          ),
          if (_option == RenamingOptions.renameFile) ...[
            const SharedFilePicker(
              label: 'Name file',
              xTypeGroup: plainTextTypeGroup,
              allowMultiple: false,
              task: task,
              hasSecondaryPicker: true,
              allowDirectorySelection: false,
            ),
            Text(
              _rerunNameFile != null
                  ? 'Using ${p.basename(_rerunNameFile!)} from the report.'
                  : 'A CSV or TSV file with old names, then new names.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (_option != null && _option != RenamingOptions.renameFile)
            SharedTextField(
              controller: _find,
              onChanged: (_) => setState(() {}),
              label: _findLabel,
              hint: _isRegex ? r'_[A-Z]+\d+$' : '_voucher',
            ),
          if (_isReplace)
            SharedTextField(
              controller: _replaceWith,
              onChanged: (_) => setState(() {}),
              label: 'Replace with',
              hint: _isRegex ? r'$1' : '-',
            ),
          if (_isRegex)
            SwitchForm(
              value: _isMatchAll,
              label: _isRemove ? 'Remove all matches' : 'Replace all matches',
              helper: _isMatchAll ? 'Applies to every match in a name.' : null,
              onPressed: (value) {
                setState(() => _isMatchAll = value);
              },
            ),
        ]),
        const CardTitle(step: 3, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          SharedMapDropdownField(
            key: ValueKey('tree-output-$_outputFormat'),
            value: _outputFormat,
            label: 'Format',
            items: treeOutputFormat,
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _outputFormat = value);
              }
            },
          ),
          SwitchForm(
            label: 'Strip annotations',
            value: _isAnnotationStripped,
            onPressed: (value) {
              setState(() => _isAnnotationStripped = value);
            },
          ),
          if (_isNexusOutput)
            SwitchForm(
              label: 'Skip TRANSLATE block',
              value: _isTranslateSkipped,
              onPressed: (value) {
                setState(() => _isTranslateSkipped = value);
              },
            ),
          SwitchForm(
            label: 'Compress with gzip',
            value: _isGzipped,
            onPressed: (value) {
              setState(() => _isGzipped = value);
            },
          ),
        ]),
      ],
      action: ref.watch(fileInputProvider).when(
            data: (value) {
              return ExecutionButton(
                label: 'Rename',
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

  bool _isValid(List<SegulInputFile> value) {
    final bool hasTrees =
        _ctr.isValid && value.any((e) => e.type == SegulType.phylogeneticTree);
    if (!hasTrees || _option == null) {
      return false;
    }
    if (_option == RenamingOptions.renameFile) {
      return _rerunNameFile != null ||
          value.any((e) => e.type == SegulType.plainText);
    }
    if (_isReplace) {
      return _find.text.isNotEmpty && _replaceWith.text.isNotEmpty;
    }
    return _find.text.isNotEmpty;
  }

  bool get _isRemove =>
      _option == RenamingOptions.removeString ||
      _option == RenamingOptions.removeRegex;

  bool get _isReplace =>
      _option == RenamingOptions.replaceString ||
      _option == RenamingOptions.replaceRegex;

  bool get _isRegex =>
      _option == RenamingOptions.removeRegex ||
      _option == RenamingOptions.replaceRegex;

  bool get _isNexusOutput => _outputFormat == 'nexus';

  String get _findLabel {
    if (_isRemove) {
      return _isRegex ? 'Regex pattern' : 'Input text';
    }
    return _isRegex ? 'Find matches' : 'Find';
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> get _parameters {
    return [
      RunParameter('Input format', treeInputFormat[_inputFormat] ?? ''),
      RunParameter('Rename by', renamingOptionsMap[_option] ?? ''),
      if (_option != RenamingOptions.renameFile)
        RunParameter(_findLabel, _find.text),
      if (_isReplace) RunParameter('Replace with', _replaceWith.text),
      if (_isRegex)
        RunParameter(
          _isRemove ? 'Remove all matches' : 'Replace all matches',
          _isMatchAll ? 'Yes' : 'No',
        ),
      RunParameter('Output format', treeOutputFormat[_outputFormat] ?? ''),
      RunParameter('Strip annotations', _isAnnotationStripped ? 'Yes' : 'No'),
      if (_isNexusOutput)
        RunParameter(
            'Skip TRANSLATE block', _isTranslateSkipped ? 'Yes' : 'No'),
      RunParameter('Compress with gzip', _isGzipped ? 'Yes' : 'No'),
    ];
  }

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('tree.rename');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr);
      final String? input = rerun.stringParam('input_format');
      if (input != null && treeInputFormat.containsKey(input)) {
        _inputFormat = input;
      }
      final String? output = rerun.stringParam('output_format');
      if (output != null && treeOutputFormat.containsKey(output)) {
        _outputFormat = output;
      }
      final String? mode = rerun.stringParam('mode');
      if (mode != null && treeRenameModes.containsKey(mode)) {
        _option = treeRenameModes[mode];
      }
      _find.text = rerun.stringParam('from') ?? '';
      _replaceWith.text = rerun.stringParam('to') ?? '';
      _isMatchAll = rerun.boolParam('all_matches') ?? false;
      final List<String>? names = rerun.auxiliaryInputs['rename_map'];
      if (names != null && names.isNotEmpty && File(names.first).existsSync()) {
        _rerunNameFile = names.first;
      }
      final bool? translate = rerun.boolParam('translate');
      if (translate != null) {
        _isTranslateSkipped = !translate;
      }
      final bool? strip = rerun.boolParam('strip_annotations');
      if (strip != null) {
        _isAnnotationStripped = strip;
      }
      final bool? gzip = rerun.boolParam('gzip');
      if (gzip != null) {
        _isGzipped = gzip;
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
      final String report = await TreeRenamingRunner(
        inputFiles: inputFiles,
        outputDir: outputDir,
        inputFormat: _inputFormat,
        outputFormat: _outputFormat,
        option: _option!,
        value: _find.text,
        replaceWith: _replaceWith.text,
        isMatchAll: _isMatchAll,
        nameFile: _rerunNameFile,
        isTranslateSkipped: _isNexusOutput && _isTranslateSkipped,
        isAnnotationStripped: _isAnnotationStripped,
        isGzipped: _isGzipped,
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
      _find.clear();
      _replaceWith.clear();
      _inputFormat = treeInputFormat.keys.first;
      _outputFormat = treeOutputFormat.keys.first;
      _option = null;
      _isMatchAll = false;
      _isAnnotationStripped = false;
      _isTranslateSkipped = false;
      _isGzipped = false;
      _rerunNameFile = null;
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
        showSharedSnackBar(context, 'Tree tip renaming successful! 🎉'),
      );
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}
