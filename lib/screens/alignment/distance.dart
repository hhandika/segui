import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/services/controllers.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/group_preview.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/tasks/alignment.dart';
import 'package:segui/src/rust/api/sequence/distance.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/services/utils.dart';

const SupportedTask task = SupportedTask.alignmentDistance;

class AlignmentDistanceView extends StatelessWidget {
  const AlignmentDistanceView({super.key});

  @override
  Widget build(BuildContext context) {
    return const AlignmentDistancePage();
  }
}

class AlignmentDistancePage extends ConsumerStatefulWidget {
  const AlignmentDistancePage({super.key});

  @override
  AlignmentDistancePageState createState() => AlignmentDistancePageState();
}

class AlignmentDistancePageState extends ConsumerState<AlignmentDistancePage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  String _model = distanceModels.keys.first;
  String _triangle = distanceMatrixTriangles.keys.first;
  String _diagonal = distanceMatrixDiagonals.keys.first;
  bool _isDiagonalChosen = false;
  String _grouping = distanceGroupingMethods.keys.first;
  final TextEditingController _groupDelimiter = TextEditingController();
  final TextEditingController _groupFields = TextEditingController();
  final TextEditingController _groupPattern = TextEditingController();
  bool _isLongFormat = false;
  bool _isPreviewing = false;
  DistanceGroupPreview? _groupPreview;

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
    _groupDelimiter.dispose();
    _groupFields.dispose();
    _groupPattern.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<PendingRerun?>(pendingRerunProvider, (_, next) {
      if (next != null && next.taskKind == 'align.distance') {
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
        const CardTitle(step: 2, title: 'Parameters'),
        FormCard(children: [
          SharedMapDropdownField(
            value: _model,
            label: 'Distance model',
            items: distanceModels,
            helper: 'K2P and TN93: DNA. Poisson: amino acids.',
            onChanged: (String? value) {
              setState(() {
                if (value != null) {
                  _model = value;
                }
              });
            },
          ),
          SharedMapDropdownField(
            value: _triangle,
            label: 'Matrix',
            items: distanceMatrixTriangles,
            onChanged: (String? value) {
              setState(() {
                if (value != null) {
                  _triangle = value;
                }
              });
            },
          ),
          SharedMapDropdownField(
            // Rebuild when grouping changes the options or the default.
            key: ValueKey('diagonal-$_isGrouped-$_diagonal'),
            value: _diagonal,
            label: 'Diagonal',
            items: _diagonals,
            helper: _isGrouped ? 'Sample matrices then hold zero.' : null,
            onChanged: (String? value) {
              setState(() {
                if (value != null) {
                  _diagonal = value;
                  _isDiagonalChosen = true;
                }
              });
            },
          ),
        ]),
        const CardTitle(step: 3, title: 'Groups (optional)'),
        FormCard(children: [
          SharedMapDropdownField(
            // Rebuild when detection switches the method to delimiter.
            key: ValueKey(_grouping),
            value: _grouping,
            label: 'Group samples',
            items: distanceGroupingMethods,
            helper: _groupingHelper,
            onChanged: (String? value) {
              if (value != null) {
                _updateGrouping(() => _setGrouping(value));
              }
            },
          ),
          if (_grouping == 'delimiter') ...[
            SharedTextField(
              controller: _groupDelimiter,
              label: 'Delimiter',
              hint: '_',
              helper: 'One character between name parts.',
              onChanged: (_) => _updateGrouping(() {}),
            ),
            SharedTextField(
              controller: _groupFields,
              label: 'Fields to keep',
              hint: '2',
              helper: 'With 2, Rattus_rattus_FMNH1 → Rattus_rattus.',
              keyboardType: TextInputType.number,
              onChanged: (_) => _updateGrouping(() {}),
            ),
          ],
          if (_grouping == 'regex')
            SharedTextField(
              controller: _groupPattern,
              label: 'Regex pattern',
              hint: r'^([A-Za-z]+_[a-z]+)_',
              helper: 'The first capture group names the group.',
              onChanged: (_) => _updateGrouping(() {}),
            ),
          if (_grouping == 'file')
            const FieldWithHelper(
              helper: 'CSV or TSV with a sample and group per row.',
              child: SharedFilePicker(
                label: 'Select group file',
                allowMultiple: false,
                hasSecondaryPicker: true,
                xTypeGroup: sampleGroupTypeGroup,
                task: task,
                allowDirectorySelection: false,
              ),
            ),
          if (_grouping != 'none')
            SecondaryButton(
              text: _isPreviewing
                  ? 'Reading sample names...'
                  : _grouping == 'auto'
                      ? 'Detect groups'
                      : 'Preview groups',
              onPressed: _previewGroups,
            ),
          if (_groupPreview != null)
            SampleGroupPreview(preview: _groupPreview!),
        ]),
        const CardTitle(step: 4, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          SharedTextField(
            controller: _ctr.prefixController,
            label: 'Summary prefix',
            hint: 'Optional, e.g., distance',
          ),
          SwitchForm(
            label: 'Long-format tables',
            helper: 'Also write all loci as one table.',
            value: _isLongFormat,
            onPressed: (value) {
              setState(() {
                _isLongFormat = value;
              });
            },
          ),
        ]),
      ],
      action: ref.watch(fileInputProvider).when(
            data: (value) {
              return ExecutionButton(
                label: 'Compute',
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

  String get _groupingHelper {
    switch (_grouping) {
      case 'none':
        return 'Adds within- and between-group means.';
      case 'auto':
        return 'Finds groups like Genus_species_ID.';
      default:
        return 'Means per locus and across loci.';
    }
  }

  DistanceGrouping get _groupingParams {
    return DistanceGrouping(
      method: _grouping,
      delimiter: _groupDelimiter.text,
      fields: _groupFields.text,
      pattern: _groupPattern.text,
    );
  }

  /// Apply a grouping change and drop the preview, which no longer applies.
  bool get _isGrouped => _grouping != 'none';

  Map<String, String> get _diagonals =>
      _isGrouped ? distanceGroupMatrixDiagonals : distanceMatrixDiagonals;

  /// Sets the grouping method and keeps the diagonal valid for it.
  /// Until users choose a diagonal, it follows the default:
  /// zero without groups and the within-group mean with groups.
  void _setGrouping(String value) {
    _grouping = value;
    if (!_isDiagonalChosen) {
      _diagonal = _diagonals.keys.first;
    } else if (!_diagonals.containsKey(_diagonal)) {
      _diagonal = distanceMatrixDiagonals.keys.first;
      _isDiagonalChosen = false;
    }
  }

  void _updateGrouping(VoidCallback update) {
    setState(() {
      update();
      _groupPreview = null;
    });
  }

  Future<void> _previewGroups() async {
    if (_isPreviewing) {
      return;
    }
    final List<SegulInputFile> inputFiles =
        ref.read(fileInputProvider).value ?? const [];
    final DistanceGrouping grouping = _groupingParams;
    if (_ctr.inputFormatController == null) {
      return _showError('Select the input files and format first.');
    }
    if (!grouping.isValid(inputFiles)) {
      return _showError('Complete the grouping options first.');
    }
    setState(() {
      _isPreviewing = true;
    });
    try {
      final DistanceGroupPreview preview = await DistanceGroupPreviewRunner(
        inputFiles: inputFiles,
        inputFmt: _ctr.inputFormatController!,
        datatype: _ctr.dataTypeController,
        grouping: grouping,
      ).run();
      if (!mounted) {
        return;
      }
      setState(() {
        _isPreviewing = false;
        _groupPreview = preview;
        if (preview.delimiter != null && preview.fields != null) {
          _grouping = 'delimiter';
          _groupDelimiter.text = preview.delimiter!;
          _groupFields.text = preview.fields.toString();
        }
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isPreviewing = false;
      });
      _showError(runErrorMessage(e));
    }
  }

  /// Settings of this run, listed in the workbench.
  List<RunParameter> get _parameters => [
        RunParameter('Input format', _ctr.inputFormatController ?? ''),
        RunParameter('Data type', _ctr.dataTypeController),
        RunParameter('Distance model', distanceModels[_model] ?? ''),
        RunParameter('Matrix', distanceMatrixTriangles[_triangle] ?? ''),
        RunParameter('Diagonal', _diagonals[_diagonal] ?? ''),
        RunParameter(
          'Group samples',
          distanceGroupingMethods[_grouping] ?? '',
        ),
        if (_grouping == 'delimiter') ...[
          RunParameter('Delimiter', _groupDelimiter.text),
          RunParameter('Fields to keep', _groupFields.text),
        ],
        if (_grouping == 'regex')
          RunParameter('Regex pattern', _groupPattern.text),
        RunParameter('Summary prefix', _ctr.prefixController.text),
        RunParameter('Long-format tables', _isLongFormat ? 'Yes' : 'No'),
      ];

  bool _isValid(List<SegulInputFile> value) {
    return _ctr.isValid && _groupingParams.isValid(value);
  }

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('align.distance');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr);
      final String? model = rerun.stringParam('model')?.toLowerCase();
      if (model != null && distanceModels.containsKey(model)) {
        _model = model;
      }
      final String? triangle = rerun.stringParam('triangle')?.toLowerCase();
      if (triangle != null && distanceMatrixTriangles.containsKey(triangle)) {
        _triangle = triangle;
      }
      final bool? longFmt = rerun.boolParam('long_format');
      if (longFmt != null) {
        _isLongFormat = longFmt;
      }
      final Object? rawGroup =
          rerun.parameters['grouping'] ?? rerun.parameters['resolved_grouping'];
      if (rawGroup is Map) {
        final String? method = rawGroup['method']?.toString();
        if (method == 'delimiter') {
          _grouping = 'delimiter';
          _groupDelimiter.text = '${rawGroup['delimiter'] ?? ''}';
          _groupFields.text = '${rawGroup['fields'] ?? ''}';
        } else if (method == 'regex') {
          _grouping = 'regex';
          _groupPattern.text = '${rawGroup['pattern'] ?? ''}';
        } else if (method == 'map_file') {
          _grouping = 'file';
        } else if (method == 'auto') {
          _grouping = 'auto';
        }
      } else {
        _grouping = 'none';
      }
      final Map<String, String> allowedDiagonals =
          _isGrouped ? distanceGroupMatrixDiagonals : distanceMatrixDiagonals;
      final String? diagonal = rerun.stringParam('diagonal')?.toLowerCase();
      if (diagonal != null && allowedDiagonals.containsKey(diagonal)) {
        _diagonal = diagonal;
        _isDiagonalChosen = true;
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
    final datatype = _ctr.dataTypeController;
    if (!distanceModelsFor(datatype).contains(_model)) {
      return _showError(
          'The ${distanceModels[_model]} model does not support $datatype '
          'data. Select DNA or AA and a matching model.');
    }
    try {
      _setRunning();
      final String report = await AlignmentDistanceRunner(
        inputFiles: inputFiles,
        inputFmt: _ctr.inputFormatController!,
        datatype: datatype,
        outputDir: outputDir,
        prefix: _ctr.prefixController.text,
        model: _model,
        triangle: _triangle,
        diagonal: _diagonal,
        grouping: _groupingParams,
        isLongFormat: _isLongFormat,
      ).run();
      _setSuccess(report);
    } catch (e) {
      _showError(runErrorMessage(e));
    }
  }

  void _setNewRun() {
    setState(() {
      _ctr.reset();
      _setGrouping(distanceGroupingMethods.keys.first);
      _groupDelimiter.clear();
      _groupFields.clear();
      _groupPattern.clear();
      _groupPreview = null;
      _isLongFormat = false;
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

  /// [reportPath] is the distance report, which the workbench offers to
  /// open.
  void _setSuccess(String reportPath) {
    ref.read(lastRunProvider.notifier).record(
          _parameters,
          report: File(reportPath),
        );
    ref.read(fileOutputProvider.notifier).refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        showSharedSnackBar(context, 'Distance computation successful! 🎉'),
      );
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}
