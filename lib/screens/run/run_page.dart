import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/settings/run_history.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/file_list.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/screens/shared/side_panel.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/screens/workflow/workflow_page.dart';
import 'package:segui/services/io/directory.dart';
import 'package:segui/services/io/drop.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/history.dart';
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/tasks/history.dart';
import 'package:segui/services/tasks/rerun.dart';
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
  const RunPage({super.key, this.reportPath});

  /// Report or workflow to select at first.
  final String? reportPath;

  @override
  Widget build(BuildContext context) {
    return PanelPage(
      title: 'Run',
      sidePanel: const RecentReportsPanel(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHeader(
            title: 'Rerun Analysis',
            description: 'Rerun a past analysis from its report or workflow',
            guideUrl: rerunGuideUrl,
          ),
          Expanded(
            child: PanelPageContent(
              child: RunReportForm(reportPath: reportPath),
            ),
          ),
        ],
      ),
    );
  }
}

/// Report, output, and input choices for a rerun, then recent reports on
/// compact pages.
class RunReportForm extends ConsumerStatefulWidget {
  const RunReportForm({super.key, this.reportPath});

  /// Report or workflow to select at first.
  final String? reportPath;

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
  bool _isLoadingTool = false;

  @override
  void initState() {
    super.initState();
    if (widget.reportPath case final String path) {
      // Providers cannot change while the tree builds.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(runReportProvider.notifier).select(path);
      });
    }
  }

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
    final bool isValid = info != null && info.exists && info.isValid;
    final bool isReport = isValid && !info.isWorkflow;
    final bool canRun =
        isValid && (isMobile || _outputDir != null) && !_isRunning;
    return ListView(
      children: [
        if (reportPath == null)
          ReportDropZone(onPick: _pickReport, onDropped: _selectNew)
        else
          ReportSummaryCard(
            info: info,
            fileName: p.basename(reportPath),
            onDetails: isReport ? () => openFileView(context, report!) : null,
            onChange: _pickReport,
            onClear: ref.read(runReportProvider.notifier).clear,
          ),
        // The rest appears once there is something to run.
        if (isValid) ...[
          const SizedBox(height: SeguiSpacing.lg),
          FormCard(
            children: [
              if (isMobile)
                SharedTextField(
                  label: 'Output folder name',
                  hint: defaultRerunDirName,
                  controller: _outputName,
                )
              else
                RunFolderRow(
                  label: 'Output folder',
                  icon: SeguiIcons.outputFolderOutlined,
                  directory: _outputDir,
                  onPick: () => _pickFolder(isOutput: true),
                  onClear: () => setState(() => _outputDir = null),
                ),
              RunFolderRow(
                label: 'Input folder',
                note: 'Optional, if inputs moved',
                icon: Icons.folder_open_outlined,
                directory: _inputDir,
                onPick: () => _pickFolder(isOutput: false),
                onClear: () => setState(() => _inputDir = null),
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
              if (info.isWorkflow)
                OutlinedButton.icon(
                  onPressed: () => openWorkflowPage(context, reportPath!),
                  icon: const Icon(Icons.account_tree_outlined),
                  label: const Text('Open workflow'),
                ),
              if (isReport)
                LoadIntoToolButton(
                  onPressed: _isRunning ? null : _editInTool,
                  isLoading: _isLoadingTool,
                  icon: Icons.edit_outlined,
                ),
              FilledButton.icon(
                onPressed: canRun && !_isLoadingTool ? _run : null,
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
        ],
        // Wide pages list recent reports in the side panel.
        if (PanelPageScope.isCompactOf(context)) ...[
          const SizedBox(height: SeguiSpacing.lg),
          const RecentReportsSection(),
        ],
      ],
    );
  }

  Future<void> _pickReport() async {
    final File? file = await pickReportFile();
    if (file == null || !mounted) {
      return;
    }
    _selectNew(file.path);
  }

  /// Selects a report picked or dropped by the user and records it as
  /// recent.
  void _selectNew(String path) {
    ref.read(openedReportsProvider.notifier).record(path);
    ref.read(runReportProvider.notifier).select(path);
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
      ref.invalidate(pastRunsProvider);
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
    setState(() => _isLoadingTool = true);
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
    } finally {
      if (mounted) {
        setState(() => _isLoadingTool = false);
      }
    }
  }
}

/// Asks for the report or workflow to rerun. Dropping one on it also
/// selects it.
class ReportDropZone extends StatelessWidget {
  const ReportDropZone({
    super.key,
    required this.onPick,
    required this.onDropped,
  });

  final VoidCallback onPick;
  final ValueChanged<String> onDropped;

  @override
  Widget build(BuildContext context) {
    return FileDropTarget(
      onDropped: (items) => _drop(context, items),
      builder: (context, isDragging, _) => PickerDropZone(
        icon: Icons.description_outlined,
        title: 'Open a report or workflow',
        isDragging: isDragging,
        actions: [
          PickerAction(
            label: 'Choose file',
            icon: Icons.file_open_outlined,
            onSelected: onPick,
          ),
        ],
      ),
    );
  }

  Future<void> _drop(BuildContext context, List<DropItem> items) async {
    final List<String> paths = await openDroppedItems(items);
    final String? json = paths
        .where((path) => p.extension(path).toLowerCase() == '.json')
        .firstOrNull;
    if (json != null) {
      onDropped(json);
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Drop a report or workflow file')),
      );
    }
  }
}

/// The picked report or workflow: what it ran and when, with buttons to
/// see its details, pick another, or clear it.
class ReportSummaryCard extends StatelessWidget {
  const ReportSummaryCard({
    super.key,
    required this.info,
    required this.fileName,
    required this.onChange,
    required this.onClear,
    this.onDetails,
  });

  /// What the file holds, or null while it is read.
  final ReportFileInfo? info;
  final String fileName;
  final VoidCallback onChange;
  final VoidCallback onClear;
  final VoidCallback? onDetails;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ReportFileInfo? current = info;
    final bool isUsable = current != null && current.exists && current.isValid;
    final String title = current == null
        ? fileName
        : !current.exists
            ? 'File not found'
            : current.isValid
                ? current.title
                : 'Not a report';
    return Material(
      color: theme.colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SeguiFormLayout.cardRadius),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(SeguiFormLayout.cardPadding),
        child: Wrap(
          spacing: SeguiSpacing.md,
          runSpacing: SeguiSpacing.md,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FileIconTile(
                  icon: Icon(
                    current?.isWorkflow ?? false
                        ? Icons.account_tree_outlined
                        : Icons.description_outlined,
                    color: isUsable
                        ? getIconColor(context)
                        : theme.colorScheme.error,
                  ),
                ),
                const SizedBox(width: SeguiSpacing.lg),
                Flexible(
                  child: PickerText(
                    title: Text(title),
                    subtitle:
                        current?.exists ?? false ? current!.summary : fileName,
                  ),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onDetails != null)
                  TextButton.icon(
                    onPressed: onDetails,
                    icon: const Icon(Icons.info_outline),
                    label: const Text('Details'),
                  ),
                TextButton.icon(
                  onPressed: onChange,
                  icon: const Icon(Icons.file_open_outlined),
                  label: const Text('Change'),
                ),
                IconButton(
                  tooltip: 'Clear',
                  onPressed: onClear,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A folder choice for a rerun on one line: its label, the folder picked
/// or a short [note], and a button to choose, change, or clear it.
class RunFolderRow extends StatelessWidget {
  const RunFolderRow({
    super.key,
    required this.label,
    required this.icon,
    required this.directory,
    required this.onPick,
    required this.onClear,
    this.note,
  });

  final String label;
  final IconData icon;
  final Directory? directory;
  final VoidCallback onPick;
  final VoidCallback onClear;

  /// Shown below the label while no folder is picked.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Directory? current = directory;
    return Row(
      children: [
        Icon(icon, color: getIconColor(context)),
        const SizedBox(width: SeguiSpacing.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.labelLarge),
              if (current != null)
                DefaultTextStyle.merge(
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  child: PathTextWithOverflow(path: current.path),
                )
              else if (note != null)
                Text(
                  note!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: SeguiSpacing.md),
        if (current == null)
          FilledButton.tonal(
            onPressed: onPick,
            child: const Text('Choose folder'),
          )
        else ...[
          TextButton(onPressed: onPick, child: const Text('Change')),
          IconButton(
            tooltip: 'Clear folder',
            onPressed: onClear,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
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

/// Recent runs, opened reports, and workflows, below the form on narrow
/// pages.
class RecentReportsSection extends StatelessWidget {
  const RecentReportsSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const RecentReportGroups(isOutlined: true);
  }
}

/// Side panel with recent runs, opened reports, and workflows.
class RecentReportsPanel extends StatelessWidget {
  const RecentReportsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return const SidePanel(
      width: toolListWidth,
      children: [RecentReportGroups()],
    );
  }
}

/// Lists of past reports to switch between.
enum RecentReportView {
  runs('Recent runs', 'No recent runs'),
  opened('Opened reports', 'No opened reports');

  const RecentReportView(this.label, this.emptyText);

  final String label;
  final String emptyText;
}

/// Recent runs or opened reports, then workflows. Tapping one selects it in
/// the form.
class RecentReportGroups extends ConsumerStatefulWidget {
  const RecentReportGroups({super.key, this.isOutlined = false});

  /// Whether each group is in its own outlined card.
  final bool isOutlined;

  @override
  ConsumerState<RecentReportGroups> createState() => _RecentReportGroupsState();
}

class _RecentReportGroupsState extends ConsumerState<RecentReportGroups> {
  RecentReportView _view = RecentReportView.runs;

  @override
  Widget build(BuildContext context) {
    final String? selected = ref.watch(runReportProvider);
    final void Function(String) onSelected =
        ref.read(runReportProvider.notifier).select;
    final List<PastRun> runs = ref.watch(recentRunsProvider);
    final List<String> reports = ref.watch(otherReportsProvider);
    final List<String> workflows = ref.watch(savedWorkflowPathsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RecentReportGroup(
          header: SegmentedButton<RecentReportView>(
            showSelectedIcon: false,
            segments: [
              for (final RecentReportView view in RecentReportView.values)
                ButtonSegment(
                  value: view,
                  label: Text(
                    view.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            selected: {_view},
            onSelectionChanged: (views) => setState(() => _view = views.first),
          ),
          emptyText: _view.emptyText,
          isOutlined: widget.isOutlined,
          footer: _view == RecentReportView.runs
              ? TextButton(
                  onPressed: () => _openHistory(onSelected),
                  child: const Text('See all'),
                )
              : null,
          children: switch (_view) {
            RecentReportView.runs => [
                for (final PastRun run in runs)
                  RecentRunTile(
                    run: run,
                    isSelected: run.reportPath == selected,
                    onSelected: onSelected,
                  ),
              ],
            RecentReportView.opened => [
                for (final String path in reports)
                  RecentReportTile(
                    path: path,
                    isSelected: path == selected,
                    onSelected: onSelected,
                    onRemove: ref.read(openedReportsProvider.notifier).remove,
                  ),
              ],
          },
        ),
        if (workflows.isNotEmpty)
          RecentReportGroup(
            header: const SectionHeader(title: 'Workflows'),
            isOutlined: widget.isOutlined,
            children: [
              for (final String path in workflows)
                RecentReportTile(
                  path: path,
                  isSelected: path == selected,
                  onSelected: onSelected,
                  onRemove:
                      ref.read(savedWorkflowPathsProvider.notifier).remove,
                ),
            ],
          ),
      ],
    );
  }

  /// Opens the full history. Rerun there comes back to this form.
  void _openHistory(void Function(String) onSelected) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => RunHistoryScreen(
          onRerun: (path) {
            Navigator.of(context).pop();
            onSelected(path);
          },
        ),
      ),
    );
  }
}

/// A list of recent runs or files under a [header].
class RecentReportGroup extends StatelessWidget {
  const RecentReportGroup({
    super.key,
    required this.header,
    required this.children,
    this.isOutlined = false,
    this.emptyText = '',
    this.footer,
  });

  final Widget header;
  final List<Widget> children;
  final bool isOutlined;

  /// Shown when there are no [children].
  final String emptyText;

  /// Shown below the list, at its end.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: SeguiSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: SeguiSpacing.md),
          if (children.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: SeguiSpacing.md),
              child: Text(
                emptyText,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else if (isOutlined)
            OutlinedPanel(
              child: Column(
                children: [
                  for (final (int i, Widget child) in children.indexed) ...[
                    if (i > 0) const CommonDivider(),
                    child,
                  ],
                ],
              ),
            )
          else
            // Material keeps ink splashes above the panel background.
            Material(
              type: MaterialType.transparency,
              child: Column(children: children),
            ),
          if (footer != null)
            Align(alignment: AlignmentDirectional.centerEnd, child: footer),
        ],
      ),
    );
  }
}

/// A run from the run history: its tool, when it finished, and its folder.
class RecentRunTile extends StatelessWidget {
  const RecentRunTile({
    super.key,
    required this.run,
    required this.isSelected,
    required this.onSelected,
  });

  final PastRun run;
  final bool isSelected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: isSelected,
      leading: Icon(
        toolForTaskKind(run.kind)?.icon ?? Icons.description_outlined,
        color: getIconColor(context),
      ),
      title: Text(run.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${formatRunDay(run.finishedAt, DateTime.now())} ${run.clockLabel}'
        ' · ${run.folder}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => onSelected(run.reportPath),
    );
  }
}

/// A report or workflow file: its name and when it ran or its steps.
class RecentReportTile extends ConsumerWidget {
  const RecentReportTile({
    super.key,
    required this.path,
    required this.isSelected,
    required this.onSelected,
    required this.onRemove,
  });

  final String path;
  final bool isSelected;
  final ValueChanged<String> onSelected;
  final ValueChanged<String> onRemove;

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
        onPressed: () => onRemove(path),
      ),
      onTap: () => onSelected(path),
    );
  }
}
