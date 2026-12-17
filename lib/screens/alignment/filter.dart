import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/tasks/alignment.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.alignmentFiltering;

const Map<FilteringOptions, InputDecoration> filteringOptionsInput = {
  FilteringOptions.minimalTaxa: InputDecoration(
    labelText: 'Minimum taxon proportion',
    hintText: 'E.g., 0.75',
    helperText: 'Keeps alignments that include at least this proportion of '
        'all taxa, from 0 to 1.',
  ),
  FilteringOptions.minimalLength: InputDecoration(
    labelText: 'Minimum length',
    hintText: 'E.g., 800',
    helperText: 'Keeps alignments with at least this many sites.',
  ),
  FilteringOptions.maximalLength: InputDecoration(
    labelText: 'Maximum length',
    hintText: 'E.g., 5000',
    helperText: 'Keeps alignments with at most this many sites.',
  ),
  FilteringOptions.parsimonyInf: InputDecoration(
    labelText: 'Minimum informative sites',
    hintText: 'E.g., 20',
    helperText: 'Keeps alignments with at least this many parsimony '
        'informative sites.',
  ),
  FilteringOptions.maximalParsimonyInf: InputDecoration(
    labelText: 'Maximum informative sites',
    hintText: 'E.g., 500',
    helperText: 'Keeps alignments with at most this many parsimony '
        'informative sites.',
  ),
  FilteringOptions.percentParsimonyInf: InputDecoration(
    labelText: 'Informative site proportion',
    hintText: 'E.g., 0.2',
    helperText: 'Keeps alignments whose proportion of parsimony informative '
        'sites is at least this value, from 0 to 1.',
  ),
  FilteringOptions.missingData: InputDecoration(
    labelText: 'Maximum missing data',
    hintText: 'E.g., 0.3',
    helperText: 'Keeps alignments with at most this proportion of missing '
        'data, from 0 to 1.',
  ),
};

class AlignmentFilteringView extends StatelessWidget {
  const AlignmentFilteringView({super.key});

  @override
  Widget build(BuildContext context) {
    return const AlignmentFilteringPage();
  }
}

class AlignmentFilteringPage extends ConsumerStatefulWidget {
  const AlignmentFilteringPage({super.key});

  @override
  AlignmentFilteringPageState createState() => AlignmentFilteringPageState();
}

class AlignmentFilteringPageState extends ConsumerState<AlignmentFilteringPage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  final TextEditingController _valueController = TextEditingController();
  final TextEditingController _prefixController = TextEditingController();
  String? _outputPartitionFmtController;
  FilteringOptions _filteringOptionsController = FilteringOptions.minimalTaxa;
  bool _isConcatenated = false;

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
    _valueController.dispose();
    _prefixController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<PendingRerun?>(pendingRerunProvider, (_, next) {
      if (next != null && next.taskKind == 'align.filter') {
        _applyPendingRerun();
      }
    });
    return ToolFormLayout(
      form: [
        const CardTitle(step: 1, title: 'Input'),
        SharedSequenceInputForm(
          ctr: _ctr,
          xTypeGroup: sequenceTypeGroup,
          allowMultiple: true,
          task: task,
        ),
        const CardTitle(step: 2, title: 'Parameters'),
        FormCard(
          children: [
            DropdownButtonFormField<FilteringOptions>(
              initialValue: _filteringOptionsController,
              decoration: const InputDecoration(
                labelText: 'Filter by',
              ),
              isExpanded: true,
              items: filteringOptions.entries
                  .map((e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value),
                      ))
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _filteringOptionsController = value;
                  });
                }
              },
            ),
            TextField(
              controller: _valueController,
              decoration: filteringOptionsInput[_filteringOptionsController],
              keyboardType: TextInputType.number,
              onChanged: (value) {
                const FormEditedNotification().dispatch(context);
                setState(() {
                  _isValid;
                });
              },
            ),
          ],
        ),
        const CardTitle(step: 3, title: 'Output'),
        FormCard(
          children: [
            SharedOutputDirField(
              ctr: _ctr.outputDir,
            ),
            SharedDropdownField(
              value: _ctr.outputFormatController,
              label: 'Output format',
              items: outputFormat,
              onChanged: (String? value) {
                setState(() {
                  if (value != null) {
                    _ctr.outputFormatController = value;
                  }
                });
              },
            ),
            SwitchForm(
              label: 'Concatenate output',
              value: _isConcatenated,
              onPressed: (value) {
                setState(() {
                  _isConcatenated = value;
                });
              },
            ),
            if (_isConcatenated) ...[
              SharedTextField(
                controller: _prefixController,
                label: 'Output prefix',
                hint: 'E.g., concatenated',
                onChanged: (_) => setState(() {}),
              ),
              SharedDropdownField(
                value: _outputPartitionFmtController,
                label: 'Partition format',
                items: partitionFormat,
                onChanged: (String? value) {
                  setState(() {
                    if (value != null) {
                      _outputPartitionFmtController = value;
                    }
                  });
                },
              ),
            ],
          ],
        ),
      ],
      action: ref.watch(fileInputProvider).when(
          data: (value) {
            return ExecutionButton(
              label: 'Filter',
              isRunning: _ctr.isRunning,
              isSuccess: _ctr.isSuccess,
              controller: _ctr,
              onNewRun: _setNewRun,
              onExecuted: value.isEmpty || !_isValid
                  ? null
                  : () async {
                      _setRunning();
                      await _execute(value);
                    },
              onShared: ref.read(fileOutputProvider).when(
                    data: (value) {
                      return () async {
                        _setRunning();
                        final newFiles = getNewFilesFromOutput(value);
                        await _shareOutput(
                          value.directory!,
                          newFiles,
                        );
                      };
                    },
                    loading: () => null,
                    error: (e, _) => null,
                  ),
            );
          },
          loading: () => null,
          error: (e, _) => null),
    );
  }

  bool get _isValid {
    bool filteringOptionsValid = isValidFilteringValue(
        _filteringOptionsController, _valueController.text);
    bool isFormatVld = _ctr.outputFormatController != null;
    if (_isConcatenated) {
      filteringOptionsValid =
          filteringOptionsValid && _prefixController.text.isNotEmpty;
    }
    return _ctr.isValid && filteringOptionsValid && isFormatVld;
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> get _parameters => [
        RunParameter('Input format', _ctr.inputFormatController ?? ''),
        RunParameter('Data type', _ctr.dataTypeController),
        RunParameter(
          'Filter by',
          filteringOptions[_filteringOptionsController] ?? '',
        ),
        RunParameter(
          filteringOptionsInput[_filteringOptionsController]?.labelText ??
              'Value',
          _valueController.text,
        ),
        RunParameter('Output format', _ctr.outputFormatController ?? ''),
        RunParameter('Concatenate output', _isConcatenated ? 'Yes' : 'No'),
        if (_isConcatenated) ...[
          RunParameter('Output prefix', _prefixController.text),
          RunParameter('Partition format', _outputPartitionFmtController ?? ''),
        ],
      ];

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('align.filter');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr, outputFormats: outputFormat);
      final bool? concatVal = rerun.boolParam('concat');
      if (concatVal != null) {
        _isConcatenated = concatVal;
      }
      final String? prefixVal = rerun.stringParam('prefix');
      if (prefixVal != null) {
        _prefixController.text = prefixVal;
      }
      final String? matchedPart =
          rerun.matchOption('partition_format', partitionFormat);
      if (matchedPart != null) {
        _outputPartitionFmtController = matchedPart;
      }
      final Object? rawCriterion = rerun.parameters['criterion'];
      if (rawCriterion is Map) {
        if (rawCriterion['MinTaxPercent'] case final Map m) {
          _filteringOptionsController = FilteringOptions.minimalTaxa;
          _valueController.text = '${m['percent'] ?? ''}';
        } else if (rawCriterion['MinLen'] case final Map m) {
          _filteringOptionsController = FilteringOptions.minimalLength;
          _valueController.text = '${m['min_len'] ?? ''}';
        } else if (rawCriterion['MaxLen'] case final Map m) {
          _filteringOptionsController = FilteringOptions.maximalLength;
          _valueController.text = '${m['max_len'] ?? ''}';
        } else if (rawCriterion['MinParsInf'] case final Map m) {
          _filteringOptionsController = FilteringOptions.parsimonyInf;
          _valueController.text = '${m['min_pars_inf'] ?? ''}';
        } else if (rawCriterion['MaxParsInf'] case final Map m) {
          _filteringOptionsController = FilteringOptions.maximalParsimonyInf;
          _valueController.text = '${m['max_pars_inf'] ?? ''}';
        } else if (rawCriterion['PercentInf'] case final Map m) {
          _filteringOptionsController = FilteringOptions.percentParsimonyInf;
          _valueController.text = '${m['percent_inf'] ?? ''}';
        } else if (rawCriterion['MissingData'] case final Map m) {
          _filteringOptionsController = FilteringOptions.missingData;
          _valueController.text = '${m['max_missing'] ?? ''}';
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
            await _filter(inputFiles, value.directory!);
          }
        },
        loading: () => null,
        error: (e, _) => _showError(runErrorMessage(e)));
  }

  Future<void> _filter(
      List<SegulInputFile> inputFiles, Directory outputDir) async {
    try {
      _setRunning();
      final String report = await FilteringRunner(
        inputFiles: inputFiles,
        inputFormat: _ctr.inputFormatController!,
        datatype: _ctr.dataTypeController,
        outputDir: outputDir,
        isConcatenated: _isConcatenated,
        filteringOptions: _filteringOptionsController,
        paramValue: _valueController.text,
        outputPrefix: _prefixController.text,
        outputFormat: _ctr.outputFormatController!,
        partitionFormat: _outputPartitionFmtController,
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

  void _showError(String error) {
    setState(() {
      _ctr.isRunning = false;
      ScaffoldMessenger.of(context).showSnackBar(
        showSharedSnackBar(context, error),
      );
    });
  }

  void _setNewRun() {
    setState(() {
      _ctr.reset();
      _ctr.isSuccess = false;
      ref.invalidate(fileInputProvider);
      ref.invalidate(fileOutputProvider);
    });
  }

  void _setRunning() {
    setState(() {
      _ctr.isRunning = true;
    });
  }

  Future<void> _setSuccess(Directory directory, String? report) async {
    ref.read(lastRunProvider.notifier).record(
          _parameters,
          report: report == null ? null : File(report),
        );
    ref.read(fileOutputProvider.notifier).refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          showSharedSnackBar(context, 'Filtering successful! 🎉'));
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}
