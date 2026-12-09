import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/settings/settings.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/screens/shared/side_panel.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/screens/workflow/workflow_page.dart';
import 'package:segui/services/io/directory.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/providers/replay.dart';
import 'package:segui/services/tasks/replay.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';

/// Reruns a past analysis from its report or workflow, like `segul run`.
///
/// Laid out like the Viewer: wide windows list recent reports in a side
/// panel beside the form; narrower ones list them below it.
class RunPage extends StatelessWidget {
  const RunPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const PanelPage(
      title: 'Run',
      sidePanel: RecentReportsPanel(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'Rerun Analysis',
            description: 'Rerun a past analysis from its report or workflow',
            guideUrl: rerunGuideUrl,
          ),
          Expanded(child: PanelPageContent(child: RunReportForm())),
        ],
      ),
    );
  }
}

/// Report, output, and input choices for a rerun, then recent reports on
/// compact pages.
class RunReportForm extends ConsumerStatefulWidget {
  const RunReportForm({super.key});

  @override
  ConsumerState<RunReportForm> createState() => _RunReportFormState();
}

class _RunReportFormState extends ConsumerState<RunReportForm> {
  final TextEditingController _outputName =
      TextEditingController(text: defaultRerunDirName);
  Directory? _outputDir;
  Directory? _inputDir;
  bool _verifyInputs = true;
  bool _isRunning = false;

  @override
  void dispose() {
    _outputName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isMobile = runningPlatform == PlatformType.isMobile;
    final String? reportPath = ref.watch(runReportProvider);
    final File? report = reportPath == null ? null : File(reportPath);
    final ReportFileInfo? info = reportPath == null
        ? null
        : ref.watch(reportFileInfoProvider(reportPath)).value;
    final bool isReport = info != null && info.isValid && !info.isWorkflow;
    final bool canRun = info != null &&
        info.isValid &&
        (isMobile || _outputDir != null) &&
        !_isRunning;
    return ListView(
      children: [
        FormCard(
          children: [
            FieldWithHelper(
              helper: 'Report or workflow to rerun',
              child: ReportFileField(
                info: info,
                onPick: _pickReport,
                onClear: ref.read(runReportProvider.notifier).clear,
              ),
            ),
            if (isMobile)
              SharedTextField(
                label: 'Directory name',
                hint: 'Enter output directory name',
                helper: 'Where to save the results',
                controller: _outputName,
              )
            else
              FieldWithHelper(
                helper: 'Where to save the results',
                child: RunFolderField(
                  title: 'Select output directory',
                  hint: 'Choose where to save the results.',
                  label: 'Output directory',
                  directory: _outputDir,
                  isOutput: true,
                  onPick: () => _pickFolder(isOutput: true),
                  onClear: () => setState(() => _outputDir = null),
                ),
              ),
            FieldWithHelper(
              helper: 'Optional. Folder with the original inputs, if moved',
              child: RunFolderField(
                title: 'Select input directory',
                hint: 'Leave empty to use the recorded paths.',
                label: 'Input directory',
                directory: _inputDir,
                isOutput: false,
                onPick: () => _pickFolder(isOutput: false),
                onClear: () => setState(() => _inputDir = null),
              ),
            ),
            SwitchForm(
              label: 'Verify inputs',
              helper: 'Stop if inputs changed since the run',
              value: _verifyInputs,
              onPressed: (value) => setState(() => _verifyInputs = value),
            ),
          ],
        ),
        const SizedBox(height: SeguiSpacing.lg),
        Wrap(
          spacing: SeguiSpacing.md,
          runSpacing: SeguiSpacing.md,
          alignment: WrapAlignment.end,
          children: [
            if (info != null && info.isValid && info.isWorkflow)
              OutlinedButton.icon(
                onPressed: () => openWorkflowPage(context, report!.path),
                icon: const Icon(Icons.account_tree_outlined),
                label: const Text('Open workflow'),
              ),
            if (isReport)
              TextButton.icon(
                onPressed: () => openFileView(context, report!),
                icon: const Icon(Icons.info_outline),
                label: const Text('Details'),
              ),
            if (isReport)
              OutlinedButton.icon(
                onPressed: _isRunning ? null : _editInTool,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Load into tool'),
              ),
            FilledButton.icon(
              onPressed: canRun ? _run : null,
              icon: _isRunning
                  ? const SizedBox.square(
                      dimension: SeguiControlSize.iconSmall,
                      child: CircularProgressIndicator(
                        strokeWidth: SeguiStroke.regular,
                      ),
                    )
                  : const Icon(Icons.play_arrow_rounded),
              label: Text(_isRunning ? 'Running...' : 'Run'),
            ),
          ],
        ),
        // Wide pages list recent reports in the side panel.
        if (PanelPageScope.isCompactOf(context))
          RecentReportsSection(
            selectedPath: reportPath,
            onSelected: _select,
          ),
      ],
    );
  }

  void _select(String path) {
    ref.read(runReportProvider.notifier).select(path);
  }

  Future<void> _pickReport() async {
    final File? file = await pickReportFile();
    if (file == null || !mounted) {
      return;
    }
    ref.read(recentReportsProvider.notifier).record(file.path);
    _select(file.path);
  }

  Future<void> _pickFolder({required bool isOutput}) async {
    final Directory? dir = await pickDirectory();
    if (dir == null || !mounted) {
      return;
    }
    setState(() {
      if (isOutput) {
        _outputDir = dir;
      } else {
        _inputDir = dir;
      }
    });
  }

  Future<void> _run() async {
    final File report = File(ref.read(runReportProvider)!);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _isRunning = true);
    try {
      final Directory outputDir = runningPlatform == PlatformType.isMobile
          ? await rerunOutputDir(_outputName.text)
          : _outputDir!;
      final String newReport = await ReportRunner(
        file: report,
        outputDir: outputDir,
        inputDir: _inputDir,
        verifyInputs: _verifyInputs,
      ).run();
      if (!mounted) {
        return;
      }
      ref.read(recentReportsProvider.notifier).record(newReport);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Saved ${p.basename(newReport)}'),
          action: SnackBarAction(
            label: 'Open',
            onPressed: () => openFileView(context, File(newReport)),
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Run failed: $e')));
    } finally {
      if (mounted) {
        setState(() => _isRunning = false);
      }
    }
  }

  Future<void> _editInTool() async {
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final String? warning =
          await loadReportIntoTool(ref, ref.read(runReportProvider)!);
      if (warning != null) {
        messenger.showSnackBar(SnackBar(content: Text(warning)));
      }
      navigator.popUntil((route) => route.isFirst);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not load tool: $e')),
      );
    }
  }
}

/// Picks the report or workflow to rerun, showing what it holds.
class ReportFileField extends StatelessWidget {
  const ReportFileField({
    super.key,
    required this.info,
    required this.onPick,
    required this.onClear,
  });

  final ReportFileInfo? info;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final ReportFileInfo? current = info;
    if (current == null) {
      return PickerDropZone(
        compact: true,
        icon: Icons.description_outlined,
        title: 'Select report',
        hint: 'Choose a report.json or segul-workflow.json.',
        actions: [
          PickerAction(
            label: 'Choose file',
            icon: Icons.file_open_outlined,
            onSelected: onPick,
          ),
        ],
      );
    }
    return PickerSelectionCard(
      icon: current.isWorkflow ? Icons.account_tree : Icons.description,
      title: Text(
        current.isValid ? current.title : 'Not a report',
        style: Theme.of(context).textTheme.labelLarge,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: current.summary,
      sheetTitle: 'Report',
      actions: [
        PickerAction(
          label: 'Change file',
          icon: Icons.file_open_outlined,
          onSelected: onPick,
        ),
        PickerAction(
          label: 'Clear file',
          icon: Icons.clear_rounded,
          isDestructive: true,
          onSelected: onClear,
        ),
      ],
    );
  }
}

/// Picks a folder for a rerun, or shows the one picked.
class RunFolderField extends StatelessWidget {
  const RunFolderField({
    super.key,
    required this.title,
    required this.hint,
    required this.label,
    required this.directory,
    required this.isOutput,
    required this.onPick,
    required this.onClear,
  });

  final String title;
  final String hint;
  final String label;
  final Directory? directory;
  final bool isOutput;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final Directory? current = directory;
    if (current == null) {
      return PickerDropZone(
        compact: true,
        icon: isOutput
            ? SeguiIcons.outputFolderOutlined
            : Icons.folder_open_outlined,
        title: title,
        hint: hint,
        actions: [
          PickerAction(
            label: 'Choose folder',
            icon: Icons.folder_open_outlined,
            onSelected: onPick,
          ),
        ],
      );
    }
    return PickerSelectionCard(
      icon: isOutput ? SeguiIcons.outputFolderFilled : Icons.folder,
      title: PathTextWithOverflow(path: current.path),
      subtitle: label,
      sheetTitle: label,
      actions: [
        PickerAction(
          label: 'Change folder',
          icon: Icons.folder_open_outlined,
          onSelected: onPick,
        ),
        PickerAction(
          label: 'Clear folder',
          icon: Icons.clear_rounded,
          isDestructive: true,
          onSelected: onClear,
        ),
      ],
    );
  }
}

/// Recent reports and workflows, newest first. Tapping one selects it.
class RecentReportsSection extends ConsumerWidget {
  const RecentReportsSection({
    super.key,
    required this.selectedPath,
    required this.onSelected,
  });

  final String? selectedPath;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<String> recents = ref.watch(recentReportsProvider);
    if (recents.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: SettingTitle(title: 'Recent')),
            TextButton(
              onPressed: () => ref.read(recentReportsProvider.notifier).clear(),
              child: const Text('Clear'),
            ),
          ],
        ),
        OutlinedPanel(
          child: Column(
            children: [
              for (int i = 0; i < recents.length; i++) ...[
                if (i > 0) const CommonDivider(),
                RecentReportTile(
                  path: recents[i],
                  isSelected: recents[i] == selectedPath,
                  onSelected: onSelected,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Side panel that lists recent reports and workflows. Tapping one selects
/// it in the form.
class RecentReportsPanel extends ConsumerWidget {
  const RecentReportsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<String> recents = ref.watch(recentReportsProvider);
    final String? selected = ref.watch(runReportProvider);
    final ThemeData theme = Theme.of(context);
    return SidePanel(
      width: toolListWidth,
      children: [
        SectionHeader(
          title: 'Recent',
          action: recents.isEmpty
              ? null
              : TextButton(
                  onPressed: ref.read(recentReportsProvider.notifier).clear,
                  child: const Text('Clear'),
                ),
        ),
        if (recents.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: SeguiSpacing.md),
            child: Text(
              'No recent reports',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final String path in recents)
          // Material keeps ink splashes above the panel background.
          Material(
            type: MaterialType.transparency,
            child: RecentReportTile(
              path: path,
              isSelected: path == selected,
              onSelected: ref.read(runReportProvider.notifier).select,
            ),
          ),
      ],
    );
  }
}

/// A recent report: its tool, when it ran, and its file name.
class RecentReportTile extends ConsumerWidget {
  const RecentReportTile({
    super.key,
    required this.path,
    required this.isSelected,
    required this.onSelected,
  });

  final String path;
  final bool isSelected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ReportFileInfo? info = ref.watch(reportFileInfoProvider(path)).value;
    final bool isUsable = info != null && info.exists && info.isValid;
    return ListTile(
      enabled: isUsable,
      selected: isSelected,
      leading: Icon(
        info?.isWorkflow ?? false
            ? Icons.account_tree_outlined
            : Icons.description_outlined,
        color: isUsable ? getIconColor(context) : null,
      ),
      title: Text(
        info?.title ?? p.basename(path),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: info == null
          ? null
          : Text(
              info.exists ? info.summary : 'Missing · ${info.fileName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: IconButton(
        tooltip: 'Remove',
        icon: const Icon(Icons.close_rounded),
        onPressed: () => ref.read(recentReportsProvider.notifier).remove(path),
      ),
      onTap: () => onSelected(path),
    );
  }
}
