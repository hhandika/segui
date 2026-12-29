import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/figure_list.dart';
import 'package:segui/screens/run/run_page.dart';
import 'package:segui/screens/settings/settings.dart';
import 'package:segui/screens/settings/settings_layout.dart';
import 'package:segui/screens/shared/io/file_browser.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/services/home_features.dart';
import 'package:segui/services/providers/history.dart';
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/tasks/history.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

class RunHistoryScreen extends StatelessWidget {
  const RunHistoryScreen({super.key, this.onRerun});

  /// See [RunHistoryView.onRerun].
  final ValueChanged<String>? onRerun;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Run history'),
        backgroundColor: getSEGULBackgroundColor(context),
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: SafeArea(child: RunHistoryView(onRerun: onRerun)),
    );
  }
}

/// Past runs by day, with search. Tapping a run opens its report, and its
/// menu reruns it or loads it into its tool.
class RunHistoryView extends ConsumerStatefulWidget {
  const RunHistoryView({super.key, this.onRerun});

  /// Sets up a rerun of the report at a path. Opens the Run page when null.
  final ValueChanged<String>? onRerun;

  @override
  ConsumerState<RunHistoryView> createState() => _RunHistoryViewState();
}

class _RunHistoryViewState extends ConsumerState<RunHistoryView> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  /// App whose runs are shown, or null for all.
  String? _source;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isPhone = isPhoneScreen(context);
    final AsyncValue<List<PastRun>> history = ref.watch(pastRunsProvider);
    final List<PastRun> runs = history.value ?? const [];
    // Clearing also removes the reports listed on the Run page.
    final bool canClear =
        runs.isNotEmpty || ref.watch(openedReportsProvider).isNotEmpty;
    final Set<String> sources = {for (final run in runs) run.source};
    final String? source = sources.contains(_source) ? _source : null;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: SeguiContentWidth.reading),
        child: Padding(
          padding: EdgeInsets.all(
            isPhone ? SeguiPageMargin.compact : SeguiPageMargin.regular,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The app bar names the page on phones.
              if (isPhone)
                RunHistoryControls(canClear: canClear)
              else
                SettingsPageHeader(
                  title: 'Run history',
                  detail: history.hasValue ? _countLabel(runs.length) : null,
                  actions: [RunHistoryControls(canClear: canClear)],
                ),
              const SizedBox(height: SeguiSpacing.xl),
              if (runs.isNotEmpty) ...[
                FileSearchField(
                  controller: _search,
                  hintText: 'Search tool or folder',
                  onChanged: (query) => setState(() => _query = query),
                ),
                if (sources.length > 1) ...[
                  const SizedBox(height: SeguiSpacing.md),
                  RunSourceFilter(
                    sources: sources.toList()..sort(),
                    selected: source,
                    onSelected: (source) => setState(() => _source = source),
                  ),
                ],
                const SizedBox(height: SeguiSpacing.md),
              ],
              Expanded(
                child: history.when(
                  skipLoadingOnReload: true,
                  data: (runs) => PastRunList(
                    runs: [
                      for (final PastRun run in runs)
                        if ((source == null || run.source == source) &&
                            run.matches(_query))
                          run,
                    ],
                    onRerun: widget.onRerun ?? _openRunPage,
                    emptyText:
                        runs.isEmpty ? 'No runs yet' : 'No matching runs',
                  ),
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, _) => const Center(
                    child: Text('Could not read the run history'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openRunPage(String reportPath) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => RunPage(reportPath: reportPath),
      ),
    );
  }

  String _countLabel(int count) {
    return count == 1
        ? '1 run'
        : '${NumberFormat.decimalPattern().format(count)} runs';
  }
}

/// Turns recording on or off, and clears past runs.
class RunHistoryControls extends ConsumerWidget {
  const RunHistoryControls({super.key, required this.canClear});

  final bool canClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: SeguiSpacing.xl,
      children: [
        MergeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Record runs'),
              const SizedBox(width: SeguiSpacing.md),
              Switch(
                value: ref.watch(runHistoryProvider),
                onChanged: ref.read(runHistoryProvider.notifier).setEnabled,
              ),
            ],
          ),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.delete_outline_rounded),
          label: const Text('Clear'),
          onPressed: canClear ? () => _clear(context, ref) : null,
        ),
      ],
    );
  }

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final RunHistorySetting history = ref.read(runHistoryProvider.notifier);
    final bool? clear = await showDialog<bool>(
      context: context,
      builder: (context) => const RunHistoryClearDialog(),
    );
    if (clear != true) return;
    String message;
    try {
      final int count = await history.clear();
      message = count == 1 ? 'Cleared 1 run' : 'Cleared $count runs';
    } catch (_) {
      message = 'Could not clear the run history';
    }
    if (messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

/// Asks before clearing the run history.
class RunHistoryClearDialog extends StatelessWidget {
  const RunHistoryClearDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Clear run history?'),
      content: Text(
        Platform.isAndroid || Platform.isIOS
            ? 'This includes the list of opened reports. '
                'Reports and outputs stay. This cannot be undone.'
            : 'This includes runs of the SEGUL command line and the list of '
                'opened reports. '
                'Reports and outputs stay. This cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Clear'),
        ),
      ],
    );
  }
}

/// Picks the app whose runs are listed.
class RunSourceFilter extends StatelessWidget {
  const RunSourceFilter({
    super.key,
    required this.sources,
    required this.selected,
    required this.onSelected,
  });

  final List<String> sources;

  /// Null shows all runs.
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: SeguiSpacing.md,
      children: [
        for (final String? source in [null, ...sources])
          ChoiceChip(
            label: Text(source ?? 'All'),
            selected: source == selected,
            onSelected: (_) => onSelected(source),
          ),
      ],
    );
  }
}

/// Runs in one card per day. Rows are built as they scroll into view.
class PastRunList extends StatelessWidget {
  const PastRunList({
    super.key,
    required this.runs,
    required this.onRerun,
    required this.emptyText,
  });

  final List<PastRun> runs;
  final ValueChanged<String> onRerun;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (runs.isEmpty) {
      return Center(child: Text(emptyText));
    }
    final ColorScheme colors = Theme.of(context).colorScheme;
    final DateTime now = DateTime.now();
    return CustomScrollView(
      slivers: [
        for (final PastRunDay day in PastRunDay.group(runs)) ...[
          SliverToBoxAdapter(child: SettingTitle(title: day.label(now))),
          DecoratedSliver(
            decoration: BoxDecoration(
              color: colors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(SeguiFormLayout.cardRadius),
              border: Border.all(color: colors.outlineVariant),
            ),
            sliver: SliverList.separated(
              itemCount: day.runs.length,
              separatorBuilder: (context, index) => Divider(
                height: SeguiStroke.thin,
                indent: SeguiSpacing.xl,
                endIndent: SeguiSpacing.xl,
                color: colors.outlineVariant,
              ),
              itemBuilder: (context, index) => PastRunTile(
                run: day.runs[index],
                onRerun: onRerun,
                borderRadius: BorderRadius.vertical(
                  top: index == 0
                      ? const Radius.circular(SeguiFormLayout.cardRadius)
                      : Radius.zero,
                  bottom: index == day.runs.length - 1
                      ? const Radius.circular(SeguiFormLayout.cardRadius)
                      : Radius.zero,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// What to do with a past run.
enum PastRunAction { open, rerun, load }

/// A past run: its tool, inputs, folder, run time, and when it finished.
class PastRunTile extends ConsumerWidget {
  const PastRunTile({
    super.key,
    required this.run,
    required this.borderRadius,
    required this.onRerun,
  });

  final PastRun run;

  /// Corners of the hover and tap highlight.
  final BorderRadius borderRadius;

  /// Sets up a rerun of the report at a path.
  final ValueChanged<String> onRerun;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final HomeTool? tool = toolForTaskKind(run.kind);
    final bool isPhone = isPhoneScreen(context);
    final String when = '${run.clockLabel} · ${run.source}';
    // Material keeps ink splashes above the card background.
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        enabled: run.canOpen,
        isThreeLine: isPhone,
        titleAlignment: ListTileTitleAlignment.center,
        contentPadding: const EdgeInsets.only(
          left: SeguiSpacing.xl,
          right: SeguiSpacing.xs,
        ),
        shape: RoundedRectangleBorder(borderRadius: borderRadius),
        leading: Icon(
          tool?.icon ?? Icons.description_outlined,
          color: run.canOpen ? getIconColor(context) : null,
        ),
        title: Text(run.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_detail, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (isPhone)
              Text(
                '${run.timeLabel} · $when',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isPhone)
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(run.timeLabel, style: theme.textTheme.bodyMedium),
                  Text(
                    when,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            SizedBox(
              width: SeguiControlSize.touchTarget,
              child: run.canOpen
                  ? FigureRowMenu<PastRunAction>(
                      title: run.title,
                      actions: [
                        const FigureMenuAction(
                          value: PastRunAction.open,
                          icon: Icons.description_outlined,
                          label: 'Open report',
                        ),
                        const FigureMenuAction(
                          value: PastRunAction.rerun,
                          icon: Icons.replay_rounded,
                          label: 'Rerun',
                        ),
                        if (tool != null)
                          const FigureMenuAction(
                            value: PastRunAction.load,
                            icon: Icons.tune_rounded,
                            label: 'Load into tool',
                          ),
                      ],
                      onSelected: (action) => _act(context, ref, action),
                    )
                  : null,
            ),
          ],
        ),
        onTap: () => _act(context, ref, PastRunAction.open),
      ),
    );
  }

  String get _detail {
    if (!run.hasReport) {
      return 'Report not found · ${run.folder}';
    }
    return run.isReplaced
        ? 'Report replaced · ${run.folder}'
        : '${run.inputLabel} · ${run.folder}';
  }

  Future<void> _act(
    BuildContext context,
    WidgetRef ref,
    PastRunAction action,
  ) async {
    switch (action) {
      case PastRunAction.open:
        await openFileView(context, File(run.reportPath));
      case PastRunAction.rerun:
        onRerun(run.reportPath);
      case PastRunAction.load:
        await _loadIntoTool(context, ref);
    }
  }

  Future<void> _loadIntoTool(BuildContext context, WidgetRef ref) async {
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final String? warning = await loadReportIntoTool(ref, run.reportPath);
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
