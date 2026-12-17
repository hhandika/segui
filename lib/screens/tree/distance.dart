import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/tree/summary.dart';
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

const SupportedTask task = SupportedTask.treeDistance;

const String _defaultBurnin = '0';
const String _defaultSubsampleCount = '1000';

class TreeDistanceView extends StatelessWidget {
  const TreeDistanceView({super.key});

  @override
  Widget build(BuildContext context) {
    return const TreeDistancePage();
  }
}

class TreeDistancePage extends ConsumerStatefulWidget {
  const TreeDistancePage({super.key});

  @override
  TreeDistancePageState createState() => TreeDistancePageState();
}

class TreeDistancePageState extends ConsumerState<TreeDistancePage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  String _inputFormat = treeInputFormat.keys.first;
  String _rootedMode = treeRootedModes.keys.first;
  String _subsampleMode = treeSubsampleModes.keys.first;
  String _mode = treeDistanceModes.keys.first;
  String _triangle = distanceMatrixTriangles.keys.first;
  String _diagonal = distanceMatrixDiagonals.keys.first;
  Set<String> _metrics = {treeDistanceMetrics.keys.first};
  String? _targetTree;
  List<String> _againstFiles = const [];
  bool _isPartialTaxaAllowed = false;
  bool _isLongFormat = false;
  final TextEditingController _burnin =
      TextEditingController(text: _defaultBurnin);
  final TextEditingController _subsampleCount =
      TextEditingController(text: _defaultSubsampleCount);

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
    _subsampleCount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<PendingRerun?>(pendingRerunProvider, (_, next) {
      if (next != null && next.taskKind == 'tree.distance') {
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
            key: ValueKey('tree-distance-input-$_inputFormat'),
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
            key: ValueKey('tree-distance-subsample-$_subsampleMode'),
            value: _subsampleMode,
            label: 'Keep',
            items: treeSubsampleModes,
            helper: 'Trees to keep from each file after burn-in.',
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _subsampleMode = value);
              }
            },
          ),
          if (_subsampleMode != 'none')
            SharedTextField(
              controller: _subsampleCount,
              label: _subsampleMode == 'thin' ? 'Interval' : 'Trees to keep',
              hint: _defaultSubsampleCount,
              helper: _subsampleMode == 'thin'
                  ? 'Keep every N-th tree.'
                  : 'Trees per file, spread evenly.',
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
            ),
          SharedMapDropdownField(
            key: ValueKey('tree-distance-rooted-$_rootedMode'),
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
        const CardTitle(step: 2, title: 'Comparison'),
        FormCard(children: [
          SharedMapDropdownField(
            key: ValueKey('tree-distance-mode-$_mode'),
            value: _mode,
            label: 'Compare trees with',
            items: treeDistanceModes,
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _mode = value);
              }
            },
          ),
          if (_mode == 'target')
            TargetTreeField(
              path: _targetTree,
              helper: 'The tree to compare every tree with.',
              onPicked: (path) => setState(() => _targetTree = path),
              onError: _showError,
            ),
          if (_mode == 'against')
            ComparisonTreesField(
              paths: _againstFiles,
              onPicked: (paths) => setState(() => _againstFiles = paths),
              onError: _showError,
            ),
          SwitchForm(
            label: 'Allow different taxa',
            helper: 'Compare each pair on the taxa they share.',
            value: _isPartialTaxaAllowed,
            onPressed: (value) {
              setState(() => _isPartialTaxaAllowed = value);
            },
          ),
        ]),
        const CardTitle(step: 3, title: 'Metrics'),
        FormCard(children: [
          for (final MapEntry<String, String> metric
              in treeDistanceMetrics.entries)
            SwitchForm(
              label: metric.value,
              helper: _metricHelper(metric.key),
              value: _metrics.contains(metric.key),
              onPressed: (value) => setState(() {
                _metrics = value
                    ? {..._metrics, metric.key}
                    : ({..._metrics}..remove(metric.key));
              }),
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
            hint: 'Optional, e.g., tree_distance',
          ),
          if (_isSquareMatrix) ...[
            SharedMapDropdownField(
              key: ValueKey('tree-distance-triangle-$_triangle'),
              value: _triangle,
              label: 'Matrix',
              items: distanceMatrixTriangles,
              onChanged: (String? value) {
                if (value != null) {
                  setState(() => _triangle = value);
                }
              },
            ),
            SharedMapDropdownField(
              key: ValueKey('tree-distance-diagonal-$_diagonal'),
              value: _diagonal,
              label: 'Diagonal',
              items: distanceMatrixDiagonals,
              onChanged: (String? value) {
                if (value != null) {
                  setState(() => _diagonal = value);
                }
              },
            ),
          ],
          SwitchForm(
            label: 'Write long table',
            helper: 'One row per pair of trees.',
            value: _isLongFormat,
            onPressed: (value) {
              setState(() => _isLongFormat = value);
            },
          ),
        ]),
      ],
      action: ref.watch(fileInputProvider).when(
            data: (value) {
              return ExecutionButton(
                label: 'Compare',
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

  /// Only comparisons among the input trees write square matrices.
  bool get _isSquareMatrix => _mode == 'all';

  /// Metrics in SEGUL order, so runs list them the same way.
  List<String> get _selectedMetrics => treeDistanceMetrics.keys
      .where((metric) => _metrics.contains(metric))
      .toList();

  String? _metricHelper(String metric) => switch (metric) {
        'nrf' => 'RF scaled from 0 to 1.',
        'wrf' || 'kf' => 'Needs branch lengths.',
        _ => null,
      };

  bool _isValid(List<SegulInputFile> value) {
    return _ctr.isValid &&
        value.any((e) => e.type == SegulType.phylogeneticTree) &&
        isValidBurnin(_burnin.text) &&
        (_subsampleMode == 'none' ||
            isValidSubsampleCount(_subsampleCount.text)) &&
        _metrics.isNotEmpty &&
        (_mode != 'target' || _targetTree != null) &&
        (_mode != 'against' || _againstFiles.isNotEmpty);
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> get _parameters => [
        RunParameter('Input format', treeInputFormat[_inputFormat] ?? ''),
        RunParameter('Burn-in', _burnin.text),
        RunParameter('Keep', treeSubsampleModes[_subsampleMode] ?? ''),
        if (_subsampleMode != 'none')
          RunParameter(
            _subsampleMode == 'thin' ? 'Interval' : 'Trees to keep',
            _subsampleCount.text,
          ),
        RunParameter('Read trees as', treeRootedModes[_rootedMode] ?? ''),
        RunParameter('Compare trees with', treeDistanceModes[_mode] ?? ''),
        if (_mode == 'target' && _targetTree != null)
          RunParameter('Target tree', p.basename(_targetTree!)),
        if (_mode == 'against')
          RunParameter(
            'Comparison trees',
            _againstFiles.map(p.basename).join(', '),
          ),
        RunParameter(
            'Allow different taxa', _isPartialTaxaAllowed ? 'Yes' : 'No'),
        RunParameter(
          'Metrics',
          _selectedMetrics.map((m) => treeDistanceMetrics[m]).join(', '),
        ),
        RunParameter('Prefix', _ctr.prefixController.text),
        if (_isSquareMatrix) ...[
          RunParameter('Matrix', distanceMatrixTriangles[_triangle] ?? ''),
          RunParameter('Diagonal', distanceMatrixDiagonals[_diagonal] ?? ''),
        ],
        RunParameter('Write long table', _isLongFormat ? 'Yes' : 'No'),
      ];

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('tree.distance');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr);
      _inputFormat = _option(
          rerun.stringParam('input_format'), treeInputFormat, _inputFormat);
      _rootedMode = _option(
          rerun.stringParam('rooted_mode'), treeRootedModes, _rootedMode);
      _triangle = _option(
          rerun.stringParam('triangle'), distanceMatrixTriangles, _triangle);
      _diagonal = _option(
          rerun.stringParam('diagonal'), distanceMatrixDiagonals, _diagonal);
      final String? burnin = rerun.stringParam('burnin');
      if (burnin != null) {
        _burnin.text = burnin;
      }
      final (String, String)? subsample =
          parseTreeSubsample(rerun.stringParam('subsample') ?? '');
      if (subsample != null) {
        _subsampleMode = subsample.$1;
        _subsampleCount.text =
            subsample.$1 == 'none' ? _defaultSubsampleCount : subsample.$2;
      }
      final Object? metrics = rerun.parameters['metrics'];
      if (metrics is List) {
        final Set<String> keys = metrics
            .map((m) => m.toString().toLowerCase())
            .where(treeDistanceMetrics.containsKey)
            .toSet();
        if (keys.isNotEmpty) {
          _metrics = keys;
        }
      }
      _mode = switch (rerun.stringParam('mode')) {
        'target' => 'target',
        'two-set' => 'against',
        'all-vs-all' => 'all',
        _ => _mode,
      };
      final List<String>? target = rerun.auxiliaryInputs['target'];
      if (target != null &&
          target.isNotEmpty &&
          File(target.first).existsSync()) {
        _targetTree = target.first;
      }
      final List<String>? against = rerun.auxiliaryInputs['against'];
      if (against != null) {
        _againstFiles =
            against.where((path) => File(path).existsSync()).toList();
      }
      final bool? partial = rerun.boolParam('allow_partial_taxa');
      if (partial != null) {
        _isPartialTaxaAllowed = partial;
      }
      final bool? long = rerun.boolParam('long_format');
      if (long != null) {
        _isLongFormat = long;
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
      final String? report = await TreeDistanceRunner(
        inputFiles: inputFiles,
        outputDir: outputDir,
        inputFormat: _inputFormat,
        metrics: _selectedMetrics,
        prefix: _ctr.prefixController.text.trim(),
        targetTree: _mode == 'target' ? _targetTree : null,
        againstFiles: _mode == 'against' ? _againstFiles : const [],
        burnin: _burnin.text,
        subsampleMode: _subsampleMode,
        subsampleCount: _subsampleCount.text,
        rootedMode: _rootedMode,
        isPartialTaxaAllowed: _isPartialTaxaAllowed,
        triangle: _triangle,
        diagonal: _diagonal,
        isLongFormat: _isLongFormat,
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
      _rootedMode = treeRootedModes.keys.first;
      _mode = treeDistanceModes.keys.first;
      _triangle = distanceMatrixTriangles.keys.first;
      _diagonal = distanceMatrixDiagonals.keys.first;
      _metrics = {treeDistanceMetrics.keys.first};
      _targetTree = null;
      _againstFiles = const [];
      _isPartialTaxaAllowed = false;
      _isLongFormat = false;
      _burnin.text = _defaultBurnin;
      _subsampleMode = treeSubsampleModes.keys.first;
      _subsampleCount.text = _defaultSubsampleCount;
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
        showSharedSnackBar(context, 'Tree distance successful! 🎉'),
      );
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}

/// Picks the tree files to compare the input trees with, and shows how many
/// are picked.
class ComparisonTreesField extends StatelessWidget {
  const ComparisonTreesField({
    super.key,
    required this.paths,
    required this.onPicked,
    required this.onError,
  });

  /// Picked tree files, empty before any are picked.
  final List<String> paths;
  final ValueChanged<List<String>> onPicked;
  final ValueChanged<String> onError;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool isPicked = paths.isNotEmpty;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        isPicked ? Icons.account_tree_outlined : Icons.upload_file_outlined,
      ),
      title: Text(switch (paths.length) {
        0 => 'Comparison trees',
        1 => p.basename(paths.first),
        _ => '${paths.length} tree files',
      }),
      subtitle: Text(
        isPicked ? 'Comparison trees' : 'Trees to compare the input with.',
        style: theme.textTheme.bodySmall,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isPicked)
            IconButton(
              tooltip: 'Remove comparison trees',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => onPicked(const []),
            ),
          TextButton(
            onPressed: () => _pick(),
            child: Text(isPicked ? 'Change' : 'Choose'),
          ),
        ],
      ),
    );
  }

  Future<void> _pick() async {
    try {
      final List<String> trees = await pickTreeFiles(session: 'against');
      if (trees.isNotEmpty) {
        onPicked(trees);
      }
    } catch (e) {
      onError(e.toString());
    }
  }
}
