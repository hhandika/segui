import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/tasks/progress.dart';
import 'package:segui/services/tasks/tree.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/src/rust/api/progress.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.treeSummary;

const String _defaultBurnin = '0';
const String _defaultHpd = '0.95';

class TreeSummaryView extends StatelessWidget {
  const TreeSummaryView({super.key});

  @override
  Widget build(BuildContext context) {
    return const TreeSummaryPage();
  }
}

class TreeSummaryPage extends ConsumerStatefulWidget {
  const TreeSummaryPage({super.key});

  @override
  TreeSummaryPageState createState() => TreeSummaryPageState();
}

class TreeSummaryPageState extends ConsumerState<TreeSummaryPage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  String _inputFormat = treeInputFormat.keys.first;
  String _method = treeSummaryMethods.keys.first;
  String _rootedMode = treeRootedModes.keys.first;
  String _mccScoring = treeMccScorings.keys.first;
  String _branchLengths = treeSummaryBranchLengths.keys.first;
  String _supportFormat = treeSupportFormats.keys.first;
  String _supportPlacement = treeSupportPlacements.keys.first;
  String _rooting = treeRootings.keys.first;
  String _outputFormat = treeOutputFormat.keys.first;
  String? _targetTree;
  bool _isAnnotationSummarized = true;
  bool _isPartialTaxaAllowed = false;
  bool _isAnnotationStripped = false;
  bool _isTranslateSkipped = false;
  bool _isGzipped = false;
  final TextEditingController _burnin =
      TextEditingController(text: _defaultBurnin);
  final TextEditingController _threshold = TextEditingController();
  final TextEditingController _hpd = TextEditingController(text: _defaultHpd);
  final TextEditingController _outgroup = TextEditingController();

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
    _burnin.dispose();
    _threshold.dispose();
    _hpd.dispose();
    _outgroup.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<PendingRerun?>(pendingRerunProvider, (_, next) {
      if (next != null && next.taskKind == 'tree.summary') {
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
            key: ValueKey('tree-summary-input-$_inputFormat'),
            value: _inputFormat,
            label: 'Format',
            items: treeInputFormat,
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _inputFormat = value);
              }
            },
          ),
          SharedTextField(
            controller: _burnin,
            label: 'Burn-in',
            hint: _defaultBurnin,
            helper: 'Trees to drop from each file: a count, or a share '
                'like 10%.',
            onChanged: (_) => setState(() {}),
          ),
          SharedMapDropdownField(
            key: ValueKey('tree-summary-rooted-$_rootedMode'),
            value: _rootedMode,
            label: 'Read trees as',
            items: treeRootedModes,
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _rootedMode = value);
              }
            },
          ),
        ]),
        const CardTitle(step: 2, title: 'Method'),
        FormCard(children: [
          SharedMapDropdownField(
            key: ValueKey('tree-summary-method-$_method'),
            value: _method,
            label: 'Method',
            items: treeSummaryMethods,
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _method = value);
              }
            },
          ),
          if (_method == 'target')
            TargetTreeField(
              path: _targetTree,
              onPicked: (path) => setState(() => _targetTree = path),
              onError: _showError,
            ),
          if (isConsensusSummary(_method))
            SharedTextField(
              controller: _threshold,
              label: 'Minimum clade frequency',
              hint: _thresholdHint,
              helper: 'From 0 to 1. Majority rule needs at least 0.5.',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
            ),
          if (isSelectedTreeSummary(_method))
            SharedMapDropdownField(
              key: ValueKey('tree-summary-scoring-$_mccScoring'),
              value: _mccScoring,
              label: 'Clade credibility',
              items: treeMccScorings,
              onChanged: (String? value) {
                if (value != null) {
                  setState(() => _mccScoring = value);
                }
              },
            ),
          SwitchForm(
            label: 'Allow different taxa',
            helper: 'Summarize trees that do not share every taxon.',
            value: _isPartialTaxaAllowed,
            onPressed: (value) {
              setState(() => _isPartialTaxaAllowed = value);
            },
          ),
        ]),
        const CardTitle(step: 3, title: 'Support and branch lengths'),
        FormCard(children: [
          SharedMapDropdownField(
            key: ValueKey('tree-summary-lengths-$_branchLengths'),
            value: _branchLengths,
            label: 'Branch lengths',
            items: treeSummaryBranchLengths,
            helper: 'Common ancestor heights need rooted trees.',
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _branchLengths = value);
              }
            },
          ),
          SharedMapDropdownField(
            key: ValueKey('tree-summary-support-$_supportFormat'),
            value: _supportFormat,
            label: 'Support values',
            items: treeSupportFormats,
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _supportFormat = value);
              }
            },
          ),
          SharedMapDropdownField(
            key: ValueKey('tree-summary-placement-$_supportPlacement'),
            value: _supportPlacement,
            label: 'Write support as',
            items: treeSupportPlacements,
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _supportPlacement = value);
              }
            },
          ),
          SharedTextField(
            controller: _hpd,
            label: 'HPD interval',
            hint: _defaultHpd,
            helper: 'From 0 to below 1. 0 skips HPD intervals.',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
          SwitchForm(
            label: 'Summarize annotations',
            helper: 'BEAST, FigTree, and NHX values.',
            value: _isAnnotationSummarized,
            onPressed: (value) {
              setState(() => _isAnnotationSummarized = value);
            },
          ),
        ]),
        const CardTitle(step: 4, title: 'Rooting'),
        FormCard(children: [
          SharedMapDropdownField(
            key: ValueKey('tree-summary-rooting-$_rooting'),
            value: _rooting,
            label: 'Root the summary tree',
            items: treeRootings,
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _rooting = value);
              }
            },
          ),
          if (_rooting == 'outgroup')
            SharedTextField(
              controller: _outgroup,
              label: 'Outgroup taxa',
              hint: 'Taxon_A, Taxon_B',
              helper: 'Separate taxa with commas.',
              onChanged: (_) => setState(() {}),
            ),
        ]),
        const CardTitle(step: 5, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          SharedTextField(
            controller: _ctr.prefixController,
            label: 'Prefix',
            hint: 'Optional, e.g., tree_summary',
          ),
          SharedMapDropdownField(
            key: ValueKey('tree-summary-output-$_outputFormat'),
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

  bool get _isNexusOutput => _outputFormat == 'nexus';

  // The default each consensus method uses when the field is empty.
  String get _thresholdHint => switch (_method) {
        'strict' => '1',
        'mrc' => '0.5',
        _ => '0',
      };

  /// The minimum clade frequency typed in, or null for the default. Only
  /// consensus methods use it.
  double? get _minCladeProb {
    if (!isConsensusSummary(_method)) {
      return null;
    }
    return double.tryParse(_threshold.text.trim());
  }

  double? get _hpdLevel {
    final String text = _hpd.text.trim();
    return text.isEmpty ? double.parse(_defaultHpd) : double.tryParse(text);
  }

  bool get _isThresholdValid {
    if (!isConsensusSummary(_method) || _threshold.text.trim().isEmpty) {
      return true;
    }
    final double? value = _minCladeProb;
    if (value == null || value < 0 || value > 1) {
      return false;
    }
    return _method != 'mrc' || value >= 0.5;
  }

  bool _isValid(List<SegulInputFile> value) {
    final double? hpd = _hpdLevel;
    return _ctr.isValid &&
        value.any((e) => e.type == SegulType.phylogeneticTree) &&
        isValidBurnin(_burnin.text) &&
        _isThresholdValid &&
        hpd != null &&
        hpd >= 0 &&
        hpd < 1 &&
        (_method != 'target' || _targetTree != null) &&
        (_rooting != 'outgroup' || outgroupTaxa(_outgroup.text).isNotEmpty);
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> get _parameters => [
        RunParameter('Input format', treeInputFormat[_inputFormat] ?? ''),
        RunParameter('Burn-in', _burnin.text),
        RunParameter('Read trees as', treeRootedModes[_rootedMode] ?? ''),
        RunParameter('Method', treeSummaryMethods[_method] ?? ''),
        if (_method == 'target' && _targetTree != null)
          RunParameter('Target tree', p.basename(_targetTree!)),
        if (isConsensusSummary(_method))
          RunParameter(
            'Minimum clade frequency',
            _threshold.text.trim().isEmpty ? _thresholdHint : _threshold.text,
          ),
        if (isSelectedTreeSummary(_method))
          RunParameter('Clade credibility', treeMccScorings[_mccScoring] ?? ''),
        RunParameter(
            'Allow different taxa', _isPartialTaxaAllowed ? 'Yes' : 'No'),
        RunParameter(
          'Branch lengths',
          treeSummaryBranchLengths[_branchLengths] ?? '',
        ),
        RunParameter(
            'Support values', treeSupportFormats[_supportFormat] ?? ''),
        RunParameter(
          'Write support as',
          treeSupportPlacements[_supportPlacement] ?? '',
        ),
        RunParameter('HPD interval', _hpd.text),
        RunParameter(
            'Summarize annotations', _isAnnotationSummarized ? 'Yes' : 'No'),
        RunParameter('Rooting', treeRootings[_rooting] ?? ''),
        if (_rooting == 'outgroup')
          RunParameter('Outgroup taxa', _outgroup.text),
        RunParameter('Prefix', _ctr.prefixController.text),
        RunParameter('Output format', treeOutputFormat[_outputFormat] ?? ''),
        RunParameter('Strip annotations', _isAnnotationStripped ? 'Yes' : 'No'),
        if (_isNexusOutput)
          RunParameter(
              'Skip TRANSLATE block', _isTranslateSkipped ? 'Yes' : 'No'),
        RunParameter('Compress with gzip', _isGzipped ? 'Yes' : 'No'),
      ];

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('tree.summary');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr);
      _inputFormat = _option(
          rerun.stringParam('input_format'), treeInputFormat, _inputFormat);
      _method =
          _option(rerun.stringParam('method'), treeSummaryMethods, _method);
      _rootedMode = _option(
          rerun.stringParam('rooted_mode'), treeRootedModes, _rootedMode);
      _mccScoring = _option(
          rerun.stringParam('mcc_scoring'), treeMccScorings, _mccScoring);
      _branchLengths = _option(rerun.stringParam('branch_lengths'),
          treeSummaryBranchLengths, _branchLengths);
      _supportFormat = _option(rerun.stringParam('support_format'),
          treeSupportFormats, _supportFormat);
      _supportPlacement = _option(rerun.stringParam('support_placement'),
          treeSupportPlacements, _supportPlacement);
      _rooting = _option(rerun.stringParam('rooting'), treeRootings, _rooting);
      _outputFormat = _option(
          rerun.stringParam('output_format'), treeOutputFormat, _outputFormat);
      final String? burnin = rerun.stringParam('burnin');
      if (burnin != null) {
        _burnin.text = burnin;
      }
      final double? threshold = rerun.doubleParam('min_clade_prob');
      if (threshold != null && isConsensusSummary(_method)) {
        _threshold.text = '$threshold';
      }
      final double? hpd = rerun.doubleParam('hpd_level');
      if (hpd != null) {
        _hpd.text = '$hpd';
      }
      final Object? outgroup = rerun.parameters['outgroup'];
      if (outgroup is List) {
        _outgroup.text = outgroup.join(', ');
      }
      final List<String>? target = rerun.auxiliaryInputs['target'];
      if (target != null &&
          target.isNotEmpty &&
          File(target.first).existsSync()) {
        _targetTree = target.first;
      }
      final bool? annotations = rerun.boolParam('summarize_annotations');
      if (annotations != null) {
        _isAnnotationSummarized = annotations;
      }
      final bool? partial = rerun.boolParam('allow_partial_taxa');
      if (partial != null) {
        _isPartialTaxaAllowed = partial;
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

  /// [raw] lowercased if it is a key of [options], else [current].
  String _option(String? raw, Map<String, String> options, String current) {
    final String? key = raw?.toLowerCase();
    return key != null && options.containsKey(key) ? key : current;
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
      final String? report = await TreeSummaryRunner(
        inputFiles: inputFiles,
        outputDir: outputDir,
        inputFormat: _inputFormat,
        method: _method,
        outputFormat: _outputFormat,
        prefix: _ctr.prefixController.text.trim(),
        targetTree: _targetTree,
        burnin: _burnin.text,
        minCladeProb: _minCladeProb,
        rootedMode: _rootedMode,
        mccScoring: _mccScoring,
        branchLengths: _branchLengths,
        supportFormat: _supportFormat,
        supportPlacement: _supportPlacement,
        hpdLevel: _hpdLevel ?? double.parse(_defaultHpd),
        isAnnotationSummarized: _isAnnotationSummarized,
        isPartialTaxaAllowed: _isPartialTaxaAllowed,
        rooting: _rooting,
        outgroup: _outgroup.text,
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
      _inputFormat = treeInputFormat.keys.first;
      _method = treeSummaryMethods.keys.first;
      _rootedMode = treeRootedModes.keys.first;
      _mccScoring = treeMccScorings.keys.first;
      _branchLengths = treeSummaryBranchLengths.keys.first;
      _supportFormat = treeSupportFormats.keys.first;
      _supportPlacement = treeSupportPlacements.keys.first;
      _rooting = treeRootings.keys.first;
      _outputFormat = treeOutputFormat.keys.first;
      _targetTree = null;
      _isAnnotationSummarized = true;
      _isPartialTaxaAllowed = false;
      _isAnnotationStripped = false;
      _isTranslateSkipped = false;
      _isGzipped = false;
      _burnin.text = _defaultBurnin;
      _threshold.clear();
      _hpd.text = _defaultHpd;
      _outgroup.clear();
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
        showSharedSnackBar(context, 'Tree summary successful! 🎉'),
      );
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}

/// Picks the tree to annotate with the summary, and shows its name.
class TargetTreeField extends StatelessWidget {
  const TargetTreeField({
    super.key,
    required this.path,
    required this.onPicked,
    required this.onError,
    this.helper = 'The tree to label with support.',
  });

  /// The picked tree, or null before one is picked.
  final String? path;

  /// What the tree is for, shown before one is picked.
  final String helper;
  final ValueChanged<String?> onPicked;
  final ValueChanged<String> onError;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? picked = path;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        picked == null
            ? Icons.upload_file_outlined
            : Icons.account_tree_outlined,
      ),
      title: Text(picked == null ? 'Target tree' : p.basename(picked)),
      subtitle: Text(
        picked == null ? helper : 'Target tree',
        style: theme.textTheme.bodySmall,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (picked != null)
            IconButton(
              tooltip: 'Remove target tree',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => onPicked(null),
            ),
          TextButton(
            onPressed: () => _pick(),
            child: Text(picked == null ? 'Choose' : 'Change'),
          ),
        ],
      ),
    );
  }

  Future<void> _pick() async {
    try {
      final String? tree = await pickTreeFile();
      if (tree != null) {
        onPicked(tree);
      }
    } catch (e) {
      onError(e.toString());
    }
  }
}
