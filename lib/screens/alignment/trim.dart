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
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/tasks/alignment.dart';
import 'package:segui/services/tasks/trimming.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/styles/design_tokens.dart';

const SupportedTask task = SupportedTask.alignmentTrimming;

class AlignmentTrimmingView extends StatelessWidget {
  const AlignmentTrimmingView({super.key});

  @override
  Widget build(BuildContext context) {
    return const AlignmentTrimmingPage();
  }
}

class AlignmentTrimmingPage extends ConsumerStatefulWidget {
  const AlignmentTrimmingPage({super.key});

  @override
  AlignmentTrimmingPageState createState() => AlignmentTrimmingPageState();
}

class AlignmentTrimmingPageState extends ConsumerState<AlignmentTrimmingPage>
    with AutomaticKeepAliveClientMixin {
  final IOController _ctr = IOController.empty();
  TrimChoices _choices = const TrimChoices();
  bool _isInterleave = false;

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
      if (next != null && next.taskKind == 'align.trim') {
        _applyPendingRerun();
      }
    });
    return ToolFormLayout(
      form: [
        const CardTitle(step: 1, title: 'Input'),
        SharedSequenceInputForm(
          ctr: _ctr,
          xTypeGroup: sequenceTypeGroup,
          hasSecondaryPicker: true,
          task: task,
        ),
        const CardTitle(step: 2, title: 'Parameters'),
        TrimParametersForm(
          choices: _choices,
          isDna: _isDna,
          onChanged: (choices) => setState(() => _choices = choices),
        ),
        const CardTitle(step: 3, title: 'Partition (optional)'),
        const FormCard(
          children: [
            FieldWithHelper(
              helper: 'For one concatenated alignment. Partitions in the '
                  'alignment or next to it are found automatically.',
              child: SharedFilePicker(
                label: 'Select partition file',
                allowMultiple: false,
                hasSecondaryPicker: true,
                xTypeGroup: partitionTypeGroup,
                task: task,
                allowDirectorySelection: false,
              ),
            ),
          ],
        ),
        const CardTitle(step: 4, title: 'Output'),
        FormCard(children: [
          SharedOutputDirField(
            ctr: _ctr.outputDir,
          ),
          SharedDropdownField(
            value: _ctr.outputFormatController,
            label: 'Format',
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
            label: 'Set interleaved format',
            value: _isInterleave,
            onPressed: (value) {
              setState(() {
                _isInterleave = value;
              });
            },
          ),
          SwitchForm(
            label: 'Save removed sites',
            helper: 'Write the removed sites as alignments.',
            value: _choices.saveRemoved,
            onPressed: (value) => setState(
              () => _choices = _choices.copyWith(saveRemoved: value),
            ),
          ),
        ]),
      ],
      action: ref.watch(fileInputProvider).when(
            data: (value) {
              return ExecutionButton(
                label: 'Trim',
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
        RunParameter('Input format', _ctr.inputFormatController ?? ''),
        RunParameter('Data type', _ctr.dataTypeController),
        for (final MapEntry(:key, :value)
            in _choices.describe(isDna: _isDna).entries)
          RunParameter(key, value),
        RunParameter('Output format', _ctr.outputFormatController ?? ''),
        RunParameter('Interleaved format', _isInterleave ? 'Yes' : 'No'),
      ];

  bool _isValid(List<SegulInputFile> value) {
    return _ctr.isValid &&
        _ctr.outputFormatController != null &&
        value.any((e) => e.type == SegulType.standardSequence) &&
        _choices.isValid;
  }

  bool get _isDna => _ctr.dataTypeController == 'DNA';

  void _applyPendingRerun() {
    final PendingRerun? rerun =
        ref.read(pendingRerunProvider.notifier).consumeFor('align.trim');
    if (rerun == null) {
      return;
    }
    setState(() {
      rerun.applyIoDefaults(_ctr, outputFormats: outputFormat);
      final String? rawOut = rerun.stringParam('output_format');
      if (rawOut != null) {
        _isInterleave = rawOut.toLowerCase().endsWith('-int');
      }
      _choices = TrimChoices.fromReport(rerun.parameters);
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
    try {
      _setRunning();
      final String report = await AlignmentTrimmingRunner(
        inputFiles: inputFiles,
        inputFmt: _ctr.inputFormatController!,
        datatype: _ctr.dataTypeController,
        outputDir: outputDir,
        outputFormat: _ctr.outputFormatController!,
        isInterleave: _isInterleave,
        settings: _choices.toSettings(isDna: _isDna),
      ).run();
      _setSuccess(outputDir, report);
    } catch (e) {
      _showError(runErrorMessage(e));
    }
  }

  void _setNewRun() {
    setState(() {
      _ctr.reset();
      _choices = const TrimChoices();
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
        showSharedSnackBar(context, 'Alignment trimming successful! 🎉'),
      );
    }
    setState(() {
      _ctr.isRunning = false;
      _ctr.isSuccess = true;
    });
  }
}

/// Which sites to trim, and how to treat the sites around them.
class TrimParametersForm extends StatelessWidget {
  const TrimParametersForm({
    super.key,
    required this.choices,
    required this.isDna,
    required this.onChanged,
  });

  final TrimChoices choices;

  /// Whether the alignments are DNA, which have codons.
  final bool isDna;
  final ValueChanged<TrimChoices> onChanged;

  @override
  Widget build(BuildContext context) {
    return FormCard(
      children: [
        for (final TrimCriterion criterion in TrimCriterion.values) ...[
          SwitchForm(
            label: criterion.label,
            helper: criterion.helper,
            value: choices.has(criterion),
            onPressed: (_) => onChanged(choices.toggle(criterion)),
          ),
          if (choices.has(criterion))
            switch (criterion) {
              TrimCriterion.missingData => _TrimValueField(
                  key: const ValueKey('trim-missing'),
                  label: 'Maximum missing data',
                  hint: 'E.g., 0.5',
                  value: choices.maxMissing,
                  isValid: isValidProportion,
                  onChanged: (v) => onChanged(choices.copyWith(maxMissing: v)),
                ),
              TrimCriterion.informative => _TrimValueField(
                  key: const ValueKey('trim-informative'),
                  label: 'Minimum states',
                  hint: 'E.g., 2',
                  value: choices.minInformative,
                  isValid: isValidCount,
                  onChanged: (v) =>
                      onChanged(choices.copyWith(minInformative: v)),
                ),
              TrimCriterion.entropy => Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: SeguiSpacing.lg,
                  children: [
                    Expanded(
                      child: _TrimValueField(
                        key: const ValueKey('trim-entropy'),
                        label: 'Maximum entropy',
                        hint: 'E.g., 0.5',
                        value: choices.maxEntropy,
                        isValid: isValidProportion,
                        onChanged: (v) =>
                            onChanged(choices.copyWith(maxEntropy: v)),
                      ),
                    ),
                    Expanded(
                      child: _TrimValueField(
                        key: const ValueKey('trim-window'),
                        label: 'Window',
                        hint: 'E.g., 3',
                        helper: 'Sites to average on each side.',
                        value: choices.entropyWindow,
                        isValid: isValidCount,
                        onChanged: (v) =>
                            onChanged(choices.copyWith(entropyWindow: v)),
                      ),
                    ),
                  ],
                ),
              TrimCriterion.autoGap ||
              TrimCriterion.singletons =>
                const SizedBox.shrink(),
            },
        ],
        const Divider(height: SeguiStroke.thin),
        if (isDna)
          SwitchForm(
            label: 'Whole codons',
            helper: 'Remove all three sites of a codon together.',
            value: choices.codon,
            onPressed: (v) => onChanged(choices.copyWith(codon: v)),
          ),
        SwitchForm(
          label: 'Ends only',
          helper: 'Keep every site between the first and last kept sites.',
          value: choices.endsOnly,
          onPressed: (v) => onChanged(choices.withEndsOnly(v)),
        ),
        SwitchForm(
          label: 'Remove short blocks',
          helper: 'Remove kept runs of sites that are too short.',
          value: choices.removeShortBlocks,
          onPressed: (v) => onChanged(choices.withShortBlocks(v)),
        ),
        if (choices.removeShortBlocks)
          _TrimValueField(
            key: const ValueKey('trim-block'),
            label: 'Shortest block (sites)',
            hint: 'E.g., 10',
            value: choices.minBlock,
            isValid: isValidCount,
            onChanged: (v) => onChanged(choices.copyWith(minBlock: v)),
          ),
      ],
    );
  }
}

/// A number field that follows [value] when it changes elsewhere, such as
/// on a rerun.
class _TrimValueField extends StatefulWidget {
  const _TrimValueField({
    super.key,
    required this.label,
    required this.hint,
    required this.value,
    required this.isValid,
    required this.onChanged,
    this.helper,
  });

  final String label;
  final String hint;
  final String value;
  final bool Function(String value) isValid;
  final ValueChanged<String> onChanged;
  final String? helper;

  @override
  State<_TrimValueField> createState() => _TrimValueFieldState();
}

class _TrimValueFieldState extends State<_TrimValueField> {
  late final TextEditingController _text =
      TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(_TrimValueField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _text.text) _text.text = widget.value;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _text,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        helperText: widget.helper,
        errorText: widget.isValid(widget.value) ? null : 'Enter a valid number',
      ),
      onChanged: (value) {
        const FormEditedNotification().dispatch(context);
        widget.onChanged(value);
      },
    );
  }
}
