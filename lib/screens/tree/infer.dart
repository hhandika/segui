import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

const SupportedTask task = SupportedTask.treeInference;

const String _defaultBootstrap = '0';
const String _defaultReplicates = '10';
const String _defaultSeed = '42';

class TreeInferenceView extends StatelessWidget {
  const TreeInferenceView({super.key});

  @override
  Widget build(BuildContext context) {
    return const TreeInferencePage();
  }
}

class TreeInferencePage extends ConsumerStatefulWidget {
  const TreeInferencePage({super.key});

  @override
  TreeInferencePageState createState() => TreeInferencePageState();
}

class TreeInferencePageState extends ConsumerState<TreeInferencePage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  String _method = treeMethods.keys.first;
  String _model = 'jc69';
  String _search = parsimonySearches.keys.first;
  String _swap = parsimonySwaps.keys.first;
  String _gapMode = parsimonyGapModes.keys.first;
  String _branchLengths = parsimonyBranchLengths.keys.first;
  String _rooting = treeRootings.keys.first;
  String _outputFormat = treeOutputFormat.keys.first;
  bool _isSingleFile = false;
  bool _isTranslateSkipped = false;
  bool _isGzipped = false;
  final TextEditingController _bootstrap =
      TextEditingController(text: _defaultBootstrap);
  final TextEditingController _replicates =
      TextEditingController(text: _defaultReplicates);
  final TextEditingController _seed = TextEditingController(text: _defaultSeed);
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
    _bootstrap.dispose();
    _replicates.dispose();
    _seed.dispose();
    _outgroup.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<PendingRerun?>(pendingRerunProvider, (_, next) {
      if (next != null && next.taskKind == 'tree.infer') {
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
        const CardTitle(step: 2, title: 'Method'),
        FormCard(children: [
          SharedMapDropdownField(
            key: ValueKey('tree-method-$_method'),
            value: _method,
            label: 'Method',
            items: treeMethods,
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _method = value);
              }
            },
          ),
          if (_isDistance)
            SharedMapDropdownField(
              key: ValueKey('tree-model-$_model'),
              value: _model,
              label: 'Distance model',
              items: distanceModels,
              helper: 'K2P and TN93: DNA. Poisson: amino acids.',
              onChanged: (String? value) {
                if (value != null) {
                  setState(() => _model = value);
                }
              },
            ),
          if (!_isDistance) ...[
            SharedMapDropdownField(
              key: ValueKey('tree-search-$_search'),
              value: _search,
              label: 'Search',
              items: parsimonySearches,
              helper: 'Auto: exact up to 10 taxa.',
              onChanged: (String? value) {
                if (value != null) {
                  setState(() => _search = value);
                }
              },
            ),
            if (_search != 'exact') ...[
              SharedMapDropdownField(
                key: ValueKey('tree-swap-$_swap'),
                value: _swap,
                label: 'Branch swapping',
                items: parsimonySwaps,
                onChanged: (String? value) {
                  if (value != null) {
                    setState(() => _swap = value);
                  }
                },
              ),
              SharedTextField(
                controller: _replicates,
                label: 'Addition replicates',
                hint: _defaultReplicates,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
            ],
            SharedMapDropdownField(
              key: ValueKey('tree-gaps-$_gapMode'),
              value: _gapMode,
              label: 'Gaps',
              items: parsimonyGapModes,
              onChanged: (String? value) {
                if (value != null) {
                  setState(() => _gapMode = value);
                }
              },
            ),
            SharedMapDropdownField(
              key: ValueKey('tree-lengths-$_branchLengths'),
              value: _branchLengths,
              label: 'Branch lengths',
              items: parsimonyBranchLengths,
              onChanged: (String? value) {
                if (value != null) {
                  setState(() => _branchLengths = value);
                }
              },
            ),
          ],
        ]),
        const CardTitle(step: 3, title: 'Support and rooting'),
        FormCard(children: [
          SharedTextField(
            controller: _bootstrap,
            label: 'Bootstrap replicates',
            hint: _defaultBootstrap,
            helper: '0 skips bootstrapping.',
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
          ),
          SharedTextField(
            controller: _seed,
            label: 'Random seed',
            hint: _defaultSeed,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
          ),
          SharedMapDropdownField(
            key: ValueKey('tree-rooting-$_rooting'),
            value: _rooting,
            label: 'Rooting',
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
        const CardTitle(step: 4, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          SharedTextField(
            controller: _ctr.prefixController,
            label: 'Prefix',
            hint: 'Optional, e.g., tree_infer',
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
          if (_hasManyInputs(ref.watch(fileInputProvider).value))
            SwitchForm(
              label: 'Write all trees in a single file',
              value: _isSingleFile,
              onPressed: (value) {
                setState(() => _isSingleFile = value);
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
                label: 'Infer',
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

  bool get _isDistance => isDistanceTreeMethod(_method);

  bool get _isNexusOutput => _outputFormat == 'nexus';

  /// Whether there is more than one tree to write.
  bool _hasManyInputs(List<SegulInputFile>? files) => (files?.length ?? 0) > 1;

  bool get _isHeuristic => !_isDistance && _search != 'exact';

  int? _count(TextEditingController controller, {int min = 0}) {
    final int? value = int.tryParse(controller.text.trim());
    return value != null && value >= min ? value : null;
  }

  bool _isValid(List<SegulInputFile> value) {
    return _ctr.isValid &&
        _count(_bootstrap) != null &&
        _count(_seed) != null &&
        (!_isHeuristic || _count(_replicates, min: 1) != null) &&
        (_rooting != 'outgroup' || outgroupTaxa(_outgroup.text).isNotEmpty);
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> _parameters(List<SegulInputFile> inputFiles) => [
        RunParameter('Input format', _ctr.inputFormatController ?? ''),
        RunParameter('Data type', _ctr.dataTypeController),
        RunParameter('Method', treeMethods[_method] ?? ''),
        if (_isDistance)
          RunParameter('Distance model', distanceModels[_model] ?? ''),
        if (!_isDistance) ...[
          RunParameter('Search', parsimonySearches[_search] ?? ''),
          if (_isHeuristic) ...[
            RunParameter('Branch swapping', parsimonySwaps[_swap] ?? ''),
            RunParameter('Addition replicates', _replicates.text),
          ],
          RunParameter('Gaps', parsimonyGapModes[_gapMode] ?? ''),
          RunParameter(
            'Branch lengths',
            parsimonyBranchLengths[_branchLengths] ?? '',
          ),
        ],
        RunParameter('Bootstrap replicates', _bootstrap.text),
        RunParameter('Random seed', _seed.text),
        RunParameter('Rooting', treeRootings[_rooting] ?? ''),
        if (_rooting == 'outgroup')
          RunParameter('Outgroup taxa', _outgroup.text),
        RunParameter('Prefix', _ctr.prefixController.text),
        RunParameter('Output format', treeOutputFormat[_outputFormat] ?? ''),
        if (_hasManyInputs(inputFiles))
          RunParameter(
              'Write all trees in a single file', _isSingleFile ? 'Yes' : 'No'),
        if (_isNexusOutput)
          RunParameter(
              'Skip TRANSLATE block', _isTranslateSkipped ? 'Yes' : 'No'),
        RunParameter('Compress with gzip', _isGzipped ? 'Yes' : 'No'),
      ];

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('tree.infer');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr);
      _method = _option(rerun.stringParam('method'), treeMethods, _method);
      _model = _option(rerun.stringParam('model'), distanceModels, _model);
      _search = _option(
          rerun.stringParam('parsimony_search'), parsimonySearches, _search);
      _swap = _option(rerun.stringParam('swap'), parsimonySwaps, _swap);
      _gapMode =
          _option(rerun.stringParam('gap_mode'), parsimonyGapModes, _gapMode);
      _branchLengths = _option(rerun.stringParam('mp_branch_lengths'),
          parsimonyBranchLengths, _branchLengths);
      _rooting = _option(rerun.stringParam('rooting'), treeRootings, _rooting);
      _outputFormat = _option(
          rerun.stringParam('output_format'), treeOutputFormat, _outputFormat);
      final int? replicates = rerun.intParam('replicates');
      if (replicates != null) {
        _replicates.text = '$replicates';
      }
      final int? bootstrap = rerun.intParam('bootstrap');
      if (bootstrap != null) {
        _bootstrap.text = '$bootstrap';
      }
      final int? seed = rerun.intParam('seed');
      if (seed != null) {
        _seed.text = '$seed';
      }
      final Object? outgroup = rerun.parameters['outgroup'];
      if (outgroup is List) {
        _outgroup.text = outgroup.join(', ');
      }
      final bool? singleFile = rerun.boolParam('single_file');
      if (singleFile != null) {
        _isSingleFile = singleFile;
      }
      final bool? translate = rerun.boolParam('translate');
      if (translate != null) {
        _isTranslateSkipped = !translate;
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
    final String datatype = _ctr.dataTypeController;
    if (datatype != 'DNA' && datatype != 'AA') {
      return _showError('Select DNA or AA data to infer trees.');
    }
    if (_isDistance && !distanceModelsFor(datatype).contains(_model)) {
      return _showError(
          'The ${distanceModels[_model]} model does not support $datatype '
          'data.');
    }
    final RunProgressNotifier progress = ref.read(runProgressProvider.notifier);
    final RunMonitor monitor = progress.start();
    try {
      _setRunning();
      final String? report = await TreeInferenceRunner(
        inputFiles: inputFiles,
        inputFmt: _ctr.inputFormatController!,
        datatype: datatype,
        outputDir: outputDir,
        prefix: _ctr.prefixController.text,
        method: _method,
        model: _model,
        search: _search,
        swap: _swap,
        replicates: _count(_replicates, min: 1) ?? 10,
        gapMode: _gapMode,
        branchLengths: _branchLengths,
        bootstrap: _count(_bootstrap) ?? 0,
        seed: _count(_seed) ?? 42,
        rooting: _rooting,
        outgroup: _outgroup.text,
        outputFormat: _outputFormat,
        isSingleFile: _hasManyInputs(inputFiles) && _isSingleFile,
        isTranslateSkipped: _isNexusOutput && _isTranslateSkipped,
        isGzipped: _isGzipped,
        monitor: monitor,
      ).run();
      _setSuccess(inputFiles, report);
    } catch (e) {
      _showError(monitor.isCancelled() ? runCancelledMessage : e.toString());
    } finally {
      progress.finish();
    }
  }

  void _setNewRun() {
    setState(() {
      _ctr.reset();
      _method = treeMethods.keys.first;
      _model = 'jc69';
      _search = parsimonySearches.keys.first;
      _swap = parsimonySwaps.keys.first;
      _gapMode = parsimonyGapModes.keys.first;
      _branchLengths = parsimonyBranchLengths.keys.first;
      _rooting = treeRootings.keys.first;
      _outputFormat = treeOutputFormat.keys.first;
      _isSingleFile = false;
      _isTranslateSkipped = false;
      _isGzipped = false;
      _bootstrap.text = _defaultBootstrap;
      _replicates.text = _defaultReplicates;
      _seed.text = _defaultSeed;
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

  void _setSuccess(List<SegulInputFile> inputFiles, String? report) {
    ref.read(lastRunProvider.notifier).record(
          _parameters(inputFiles),
          report: report == null ? null : File(report),
        );
    ref.read(fileOutputProvider.notifier).refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        showSharedSnackBar(context, 'Tree inference successful! 🎉'),
      );
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}
