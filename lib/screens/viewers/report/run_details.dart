import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/screens/workflow/workflow_page.dart';
import 'package:segui/services/io/directory.dart';
import 'package:segui/services/providers/history.dart';
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/providers/run_report.dart';
import 'package:segui/services/tasks/rerun.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/src/rust/api/report.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Rows shown in a manifest card before "Show all".
const int _previewRows = 20;

final NumberFormat _countFormat = NumberFormat('#,##0');

final DateFormat _timeFormat = DateFormat('yyyy-MM-dd HH:mm');

/// How a run report was made and whether its files still match: a status
/// banner with checks and actions, then the run, parameters, files, and
/// parent reports. Laid out as a column for a scrolling parent.
class RunDetailsPanel extends ConsumerStatefulWidget {
  const RunDetailsPanel({super.key, required this.file});

  final File file;

  @override
  ConsumerState<RunDetailsPanel> createState() => _RunDetailsPanelState();
}

class _RunDetailsPanelState extends ConsumerState<RunDetailsPanel> {
  bool _isRerunning = false;
  bool _isLoadingTool = false;

  @override
  void initState() {
    super.initState();
    // Remember opened reports for the Run page. Providers cannot change
    // while the tree builds, so record after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(openedReportsProvider.notifier).record(widget.file.path);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final String path = widget.file.path;
    return ref.watch(runDetailsProvider(path)).when(
          loading: () => const Padding(
            padding: EdgeInsets.all(SeguiSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => _RunError(
            message: error.toString(),
            onRetry: () => ref.invalidate(runDetailsProvider(path)),
          ),
          data: (details) => _RunDetailsContent(
            details: details,
            verification: ref.watch(runVerificationProvider(path)),
            isRerunning: _isRerunning,
            onVerify: () =>
                ref.read(runVerificationProvider(path).notifier).verify(),
            onRerun: _rerun,
            isLoadingTool: _isLoadingTool,
            onLoadIntoTool: _loadIntoTool,
            onExportMethods: _openMethodsDialog,
            onExportWorkflow: _exportWorkflow,
          ),
        );
  }

  Future<void> _rerun() async {
    final Directory? outDir = await pickDirectory();
    if (outDir == null || !mounted) {
      return;
    }
    setState(() => _isRerunning = true);
    try {
      final String newReportPath = await ReportRunner(
        file: widget.file,
        outputDir: outDir,
      ).run();
      if (!mounted) {
        return;
      }
      ref.invalidate(pastRunsProvider);
      setState(() => _isRerunning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Rerun saved to ${p.basename(newReportPath)}'),
          action: SnackBarAction(
            label: 'Open',
            onPressed: () => openFileView(context, File(newReportPath)),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _isRerunning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rerun failed: $e')),
      );
    }
  }

  Future<void> _loadIntoTool() async {
    setState(() => _isLoadingTool = true);
    try {
      final String? warning = await loadReportIntoTool(ref, widget.file.path);
      if (!mounted) {
        return;
      }
      if (warning != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(warning)),
        );
      }
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load tool: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoadingTool = false);
      }
    }
  }

  Future<void> _openMethodsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _MethodsExportDialog(reportPath: widget.file.path),
    );
  }

  Future<void> _exportWorkflow() async {
    try {
      final Directory tempDir =
          await Directory.systemTemp.createTemp('segui-wf-');
      try {
        final String tempOut = p.join(tempDir.path, 'segul-workflow.json');
        await RunReportServices.exportWorkflow(
          reportPath: widget.file.path,
          outputPath: tempOut,
        );
        final String jsonText = await File(tempOut).readAsString();
        final String? saved = await saveGeneratedTextFile(
          suggestedName: 'segul-workflow.json',
          contents: jsonText,
          extensions: const <String>['json'],
          label: 'SEGUL workflow JSON',
        );
        if (!mounted || saved == null) {
          return;
        }
        if (File(saved).existsSync()) {
          ref.read(savedWorkflowPathsProvider.notifier).record(saved);
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved ${p.basename(saved)}'),
            action: File(saved).existsSync()
                ? SnackBarAction(
                    label: 'Open',
                    onPressed: () => openWorkflowPage(context, saved),
                  )
                : null,
          ),
        );
      } finally {
        await tempDir.delete(recursive: true);
      }
    } catch (e) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Workflow export failed: $e')),
      );
    }
  }
}

class _RunError extends StatelessWidget {
  const _RunError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(SeguiSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: SeguiControlSize.iconLarge),
          const SizedBox(height: SeguiSpacing.md),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: SeguiSpacing.lg),
          FilledButton.tonal(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _RunDetailsContent extends StatelessWidget {
  const _RunDetailsContent({
    required this.details,
    required this.verification,
    required this.isRerunning,
    required this.isLoadingTool,
    required this.onVerify,
    required this.onRerun,
    required this.onLoadIntoTool,
    required this.onExportMethods,
    required this.onExportWorkflow,
  });

  final RunDetails details;
  final RunVerification verification;
  final bool isRerunning;
  final bool isLoadingTool;
  final VoidCallback onVerify;
  final VoidCallback onRerun;
  final VoidCallback onLoadIntoTool;
  final VoidCallback onExportMethods;
  final VoidCallback onExportWorkflow;

  @override
  Widget build(BuildContext context) {
    final RunReportSummary summary = details.summary;
    final VerifyReportDto? result = verification.result;
    final Map<String, VerifyFileDto> checked = {
      if (result != null)
        for (final VerifyFileDto f in [
          ...result.inputs,
          ...result.auxiliary,
          ...result.outputs,
          ...result.parents,
        ])
          f.path: f,
    };
    final Map<String, dynamic> params = parseReportParameters(
      summary.parametersJson,
    );
    final TaskCountsDto? counts = summary.counts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatusBanner(
          checksumMode: summary.checksumMode,
          verification: verification,
          onVerify: onVerify,
        ),
        const SizedBox(height: SeguiSpacing.md),
        Wrap(
          spacing: SeguiSpacing.sm,
          runSpacing: SeguiSpacing.sm,
          children: [
            OutlinedButton.icon(
              onPressed: isRerunning ? null : onRerun,
              icon: const Icon(Icons.replay_outlined),
              label: Text(isRerunning ? 'Rerunning...' : 'Rerun'),
            ),
            LoadIntoToolButton(
              onPressed: onLoadIntoTool,
              isLoading: isLoadingTool,
            ),
            OutlinedButton.icon(
              onPressed: onExportMethods,
              icon: const Icon(Icons.article_outlined),
              label: const Text('Export methods'),
            ),
            OutlinedButton.icon(
              onPressed: onExportWorkflow,
              icon: const Icon(Icons.account_tree_outlined),
              label: const Text('Export workflow'),
            ),
          ],
        ),
        const SizedBox(height: SeguiSpacing.lg),
        _RunCard(
          title: 'Run',
          icon: Icons.fingerprint_outlined,
          children: [
            _KvRow(label: 'Task', value: summary.kindLabel),
            _KvRow(
              label: 'Frontend',
              value: summary.frontendVersion.isEmpty
                  ? summary.frontendName
                  : '${summary.frontendName} ${summary.frontendVersion}',
            ),
            _KvRow(label: 'SEGUL core', value: summary.segulCoreVersion),
            _KvRow(
              label: 'Started',
              value: _localTime(summary.timestampUtc),
              tooltip: '${summary.timestampUtc} UTC',
            ),
            _KvRow(label: 'Run time', value: formatRuntime(summary.elapsedMs)),
            _KvRow(label: 'Platform', value: summary.platformLabel),
            if (summary.cpuLabel case final String cpu)
              _KvRow(label: 'CPU', value: cpu),
            if (summary.memoryLabel case final String memory)
              _KvRow(label: 'Memory', value: memory),
            if (summary.gpuLabel case final String gpu)
              _KvRow(label: 'GPU', value: gpu),
            if (summary.buildLabel case final String build)
              _KvRow(label: 'Build', value: build),
            _KvRow(label: 'Checksums', value: summary.checksumMode),
            _KvRow(label: 'Report schema', value: 'v${summary.schemaVersion}'),
          ],
        ),
        if (counts != null) ...[
          const SizedBox(height: SeguiSpacing.lg),
          _RunCard(
            title: 'Result',
            icon: Icons.task_alt_outlined,
            children: [
              _KvRow(
                label: 'Files read',
                value: _countFormat.format(counts.filesRead.toInt()),
              ),
              _KvRow(
                label: 'Files written',
                value: _countFormat.format(counts.filesWritten.toInt()),
              ),
              if (counts.itemsProcessed != null)
                _KvRow(
                  label: 'Items processed',
                  value: _countFormat.format(counts.itemsProcessed!.toInt()),
                ),
              if (counts.itemsSkipped != null)
                _KvRow(
                  label: 'Items skipped',
                  value: _countFormat.format(counts.itemsSkipped!.toInt()),
                ),
            ],
          ),
        ],
        if (params.isNotEmpty) ...[
          const SizedBox(height: SeguiSpacing.lg),
          _RunCard(
            title: 'Parameters',
            icon: Icons.tune_outlined,
            trailing: IconButton(
              tooltip: 'Copy parameters',
              icon: const Icon(Icons.copy_outlined),
              onPressed: () => _copy(context, summary.parametersJson),
            ),
            children: [
              for (final String key in params.keys.toList()..sort())
                _KvRow(
                  label: _parameterLabel(key),
                  value: formatParameter(params[key]),
                ),
            ],
          ),
        ],
        const SizedBox(height: SeguiSpacing.lg),
        _ManifestCard(
          title: 'Inputs',
          icon: Icons.input_outlined,
          folder: summary.baseDir,
          folderLabel: 'Base folder',
          items: [
            for (final ReportFileDto f in summary.primaryInputs)
              _ManifestItem(
                path: f.path,
                sizeBytes: f.sizeBytes,
                sha256: f.sha256,
                check: checked[f.path],
              ),
          ],
        ),
        if (summary.auxiliaryInputs.isNotEmpty) ...[
          const SizedBox(height: SeguiSpacing.lg),
          _ManifestCard(
            title: 'Auxiliary inputs',
            icon: Icons.attachment_outlined,
            items: [
              for (final ReportAuxFileDto f in summary.auxiliaryInputs)
                _ManifestItem(
                  path: f.path,
                  role: f.role,
                  sizeBytes: f.sizeBytes,
                  sha256: f.sha256,
                  check: checked[f.path],
                ),
            ],
          ),
        ],
        const SizedBox(height: SeguiSpacing.lg),
        _ManifestCard(
          title: 'Outputs',
          icon: Icons.output_outlined,
          folder: summary.outputDir,
          folderLabel: 'Output folder',
          items: [
            for (final ReportOutputFileDto f in summary.outputs)
              _ManifestItem(
                path: f.path,
                role: f.role,
                sizeBytes: f.sizeBytes,
                sha256: f.sha256,
                check: checked[f.path],
              ),
          ],
        ),
        if (summary.parentReports.isNotEmpty) ...[
          const SizedBox(height: SeguiSpacing.lg),
          _RunCard(
            title: 'Lineage',
            icon: Icons.account_tree_outlined,
            children: [
              for (final (int i, ParentReportDto parent)
                  in summary.parentReports.indexed)
                _ParentTile(
                  parent: parent,
                  resolvedPath: details.parentFiles[i],
                  check: checked[parent.path],
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// A recorded parameter key, such as `min_taxa`, as words.
  String _parameterLabel(String key) {
    final String words = key.replaceAll('_', ' ');
    return words.isEmpty ? key : words[0].toUpperCase() + words.substring(1);
  }

  String _localTime(String utc) {
    final DateTime? time = DateTime.tryParse(utc);
    return time == null ? utc : _timeFormat.format(time.toLocal());
  }

  Future<void> _copy(BuildContext context, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Parameters copied')),
      );
    }
  }
}

/// Whether the report's files match, with the button that checks them.
class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.checksumMode,
    required this.verification,
    required this.onVerify,
  });

  final String checksumMode;
  final RunVerification verification;
  final VoidCallback onVerify;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final VerifyReportDto? result = verification.result;
    final String? error = verification.error;
    final DateTime? checkedAt = verification.checkedAt;
    final String when =
        checkedAt == null ? '' : ' at ${DateFormat.Hm().format(checkedAt)}';
    final BigInt problems =
        result == null ? BigInt.zero : result.mismatched + result.missing;
    final (
      Color background,
      Color foreground,
      IconData icon,
      String title,
      String detail
    ) = switch ((result, error)) {
      (_, final String message) => (
          colors.errorContainer,
          colors.onErrorContainer,
          Icons.error_outline,
          'Check failed',
          message,
        ),
      (null, _) => (
          colors.surfaceContainerHigh,
          colors.onSurface,
          Icons.shield_outlined,
          'Not checked',
          checksumMode == 'none'
              ? 'No checksums recorded. Checks file sizes only.'
              : 'Check files against this report.',
        ),
      (final VerifyReportDto r, _) when r.passed => (
          colors.primaryContainer,
          colors.onPrimaryContainer,
          Icons.verified_outlined,
          'Files match',
          '${r.ok} match, ${r.unchecked} without checksums$when',
        ),
      (final VerifyReportDto r, _) => (
          colors.errorContainer,
          colors.onErrorContainer,
          Icons.gpp_bad_outlined,
          '$problems ${problems == BigInt.one ? 'problem' : 'problems'}',
          '${r.mismatched} changed, ${r.missing} missing$when',
        ),
    };
    final Widget button = verification.isRunning
        ? const SizedBox.square(
            dimension: SeguiControlSize.iconMedium,
            child: CircularProgressIndicator(strokeWidth: SeguiStroke.regular),
          )
        : result == null && error == null
            ? FilledButton.icon(
                onPressed: onVerify,
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Check files'),
              )
            : TextButton(
                onPressed: onVerify,
                style: TextButton.styleFrom(foregroundColor: foreground),
                child: const Text('Check again'),
              );
    return Container(
      padding: const EdgeInsets.all(SeguiSpacing.lg),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(SeguiRadius.lg),
      ),
      child: Row(
        children: [
          Icon(icon, color: foreground, size: SeguiControlSize.iconLarge),
          const SizedBox(width: SeguiSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: foreground,
                  ),
                ),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: SeguiSpacing.md),
          button,
        ],
      ),
    );
  }
}

class _RunCard extends StatelessWidget {
  const _RunCard({
    required this.title,
    required this.icon,
    required this.children,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      elevation: SeguiElevation.none,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SeguiRadius.lg),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(SeguiSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: SeguiControlSize.iconMedium,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: SeguiSpacing.sm),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: SeguiSpacing.md),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _KvRow extends StatelessWidget {
  const _KvRow({required this.label, required this.value, this.tooltip});

  final String label;
  final String value;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Widget text = SelectableText(value, style: theme.textTheme.bodySmall);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SeguiSpacing.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: SeguiSpacing.md),
          Expanded(
            flex: 3,
            child: tooltip == null
                ? text
                : Tooltip(message: tooltip!, child: text),
          ),
        ],
      ),
    );
  }
}

/// One file listed in a report manifest, with its check when there is one.
class _ManifestItem {
  const _ManifestItem({
    required this.path,
    required this.sizeBytes,
    this.role,
    this.sha256,
    this.check,
  });

  final String path;
  final String? role;
  final BigInt sizeBytes;
  final String? sha256;
  final VerifyFileDto? check;

  String? get status => check?.status;
}

/// Files of one manifest section: count, total size, check results, and
/// the first rows, with problems first.
class _ManifestCard extends StatelessWidget {
  const _ManifestCard({
    required this.title,
    required this.icon,
    required this.items,
    this.folder = '',
    this.folderLabel = '',
  });

  final String title;
  final IconData icon;
  final List<_ManifestItem> items;
  final String folder;
  final String folderLabel;

  @override
  Widget build(BuildContext context) {
    final BigInt total = items.fold(BigInt.zero, (a, b) => a + b.sizeBytes);
    final VerifyCounts counts = VerifyCounts.of(items.map((i) => i.status));
    final List<_ManifestItem> sorted = [
      ...items.where((i) => i.status != null && isVerifyProblem(i.status!)),
      ...items.where((i) => i.status == null || !isVerifyProblem(i.status!)),
    ];
    final int shown =
        sorted.length < _previewRows ? sorted.length : _previewRows;
    return _RunCard(
      title: '$title (${_countFormat.format(items.length)})',
      icon: icon,
      trailing: Text(
        formatBytes(total),
        style: Theme.of(context).textTheme.labelMedium,
      ),
      children: [
        if (!counts.isEmpty) ...[
          _CheckChips(counts: counts),
          const SizedBox(height: SeguiSpacing.sm),
        ],
        if (folder.isNotEmpty) _KvRow(label: folderLabel, value: folder),
        if (items.isEmpty)
          Text('None recorded.', style: Theme.of(context).textTheme.bodySmall),
        for (int i = 0; i < shown; i++) _ManifestEntryRow(item: sorted[i]),
        if (sorted.length > shown)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        _ManifestListPage(title: title, items: sorted),
                  ),
                );
              },
              icon: const Icon(Icons.list_alt_outlined),
              label: Text('Show all ${_countFormat.format(sorted.length)}'),
            ),
          ),
      ],
    );
  }
}

/// Counts of matching, without checksums, and changed or missing files.
class _CheckChips extends StatelessWidget {
  const _CheckChips({required this.counts});

  final VerifyCounts counts;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.xs,
      children: [
        if (counts.problems > 0)
          _CountChip(
            label: '${counts.problems} changed or missing',
            icon: Icons.cancel_outlined,
            color: colors.error,
          ),
        if (counts.ok > 0)
          _CountChip(
            label: '${counts.ok} match',
            icon: Icons.check_circle_outline,
            color: colors.primary,
          ),
        if (counts.unchecked > 0)
          _CountChip(
            label: '${counts.unchecked} without checksums',
            icon: Icons.remove_circle_outline,
            color: colors.onSurfaceVariant,
          ),
      ],
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(icon, size: SeguiControlSize.iconSmall, color: color),
      label: Text(label),
    );
  }
}

/// Searchable full list of manifest [items].
class _ManifestListPage extends StatefulWidget {
  const _ManifestListPage({required this.title, required this.items});

  final String title;
  final List<_ManifestItem> items;

  @override
  State<_ManifestListPage> createState() => _ManifestListPageState();
}

class _ManifestListPageState extends State<_ManifestListPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final bool isPhone = isPhoneScreen(context);
    final String needle = _query.trim().toLowerCase();
    final List<_ManifestItem> matches = needle.isEmpty
        ? widget.items
        : [
            for (final item in widget.items)
              if (item.path.toLowerCase().contains(needle)) item,
          ];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${widget.title} (${_countFormat.format(widget.items.length)})',
        ),
        backgroundColor: getSEGULBackgroundColor(context),
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: SeguiContentWidth.wide),
            child: Padding(
              padding: EdgeInsets.all(
                isPhone ? SeguiPageMargin.compact : SeguiPageMargin.regular,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Search files',
                      isDense: true,
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  ),
                  const SizedBox(height: SeguiSpacing.md),
                  Expanded(
                    child: matches.isEmpty
                        ? Center(
                            child: Text(
                              'No files match.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          )
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (context, index) =>
                                _ManifestEntryRow(item: matches[index]),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ManifestEntryRow extends StatelessWidget {
  const _ManifestEntryRow({required this.item});

  final _ManifestItem item;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle? small = theme.textTheme.labelSmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final String? sha256 = item.sha256;
    final String? status = item.status;
    final String? detail = item.check?.detail;
    final bool isProblem = status != null && isVerifyProblem(status);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SeguiSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (status != null) ...[
            Tooltip(
              message: verifyStatusLabel(status),
              child: Icon(
                _statusIcon(status),
                size: SeguiControlSize.iconSmall,
                color: _statusColor(colors, status),
              ),
            ),
            const SizedBox(width: SeguiSpacing.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(item.path, style: theme.textTheme.bodySmall),
                if (item.role != null) Text(item.role!, style: small),
                if (isProblem)
                  Text(
                    detail == null || detail.isEmpty
                        ? verifyStatusLabel(status)
                        : '${verifyStatusLabel(status)}: $detail',
                    style: small?.copyWith(color: colors.error),
                  ),
                if (sha256 != null && sha256.isNotEmpty)
                  InkWell(
                    onTap: () => _copyDigest(context, sha256),
                    child: Tooltip(
                      message: 'Copy $sha256',
                      child:
                          Text('sha256 ${_shortDigest(sha256)}', style: small),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: SeguiSpacing.md),
          Text(formatBytes(item.sizeBytes), style: small),
        ],
      ),
    );
  }

  String _shortDigest(String digest) {
    return digest.length > 16 ? '${digest.substring(0, 16)}…' : digest;
  }

  Future<void> _copyDigest(BuildContext context, String digest) async {
    await Clipboard.setData(ClipboardData(text: digest));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Checksum copied')),
      );
    }
  }

  IconData _statusIcon(String status) {
    return switch (status) {
      'ok' => Icons.check_circle_outline,
      'unchecked' => Icons.remove_circle_outline,
      _ => Icons.cancel_outlined,
    };
  }

  Color _statusColor(ColorScheme colors, String status) {
    return switch (status) {
      'ok' => colors.primary,
      'unchecked' => colors.onSurfaceVariant,
      _ => colors.error,
    };
  }
}

/// A report this run used as input, opened in its own viewer.
class _ParentTile extends StatelessWidget {
  const _ParentTile({
    required this.parent,
    required this.resolvedPath,
    required this.check,
  });

  final ParentReportDto parent;

  /// Path of the parent report, or null when it is missing.
  final String? resolvedPath;
  final VerifyFileDto? check;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String? path = resolvedPath;
    final String? status = check?.status;
    final bool isProblem = status != null && isVerifyProblem(status);
    final String files = parent.matchedFiles.isEmpty
        ? ''
        : '${_countFormat.format(parent.matchedFiles.length)} files used';
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        path == null || isProblem ? Icons.link_off : Icons.history_outlined,
        color: path == null || isProblem ? colors.error : null,
      ),
      title: Text(parent.kind),
      subtitle: Text(
        [
          parent.path,
          if (files.isNotEmpty) files,
          if (path == null) 'Not found',
          if (isProblem) verifyStatusLabel(status),
        ].join('\n'),
      ),
      isThreeLine: files.isNotEmpty || path == null || isProblem,
      trailing: path == null ? null : const Icon(Icons.chevron_right),
      onTap: path == null ? null : () => openFileView(context, File(path)),
    );
  }
}

class _MethodsExportDialog extends StatefulWidget {
  const _MethodsExportDialog({required this.reportPath});

  final String reportPath;

  @override
  State<_MethodsExportDialog> createState() => _MethodsExportDialogState();
}

class _MethodsExportDialogState extends State<_MethodsExportDialog> {
  String _format = 'markdown';
  late Future<String> _textFuture;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Publication methods'),
      content: SizedBox(
        width: SeguiContentWidth.form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'markdown', label: Text('Markdown')),
                ButtonSegment(value: 'text', label: Text('Plain text')),
              ],
              selected: {_format},
              onSelectionChanged: (selected) {
                setState(() {
                  _format = selected.first;
                  _load();
                });
              },
            ),
            const SizedBox(height: SeguiSpacing.md),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: FutureBuilder<String>(
                future: _textFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Text(snapshot.error.toString());
                  }
                  return SingleChildScrollView(
                    child: SelectableText(snapshot.data ?? ''),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        FutureBuilder<String>(
          future: _textFuture,
          builder: (context, snapshot) {
            final String? text = snapshot.data;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: text == null
                      ? null
                      : () async {
                          await Clipboard.setData(ClipboardData(text: text));
                          if (!context.mounted) {
                            return;
                          }
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Copied to clipboard')),
                          );
                        },
                  child: const Text('Copy'),
                ),
                FilledButton.tonal(
                  onPressed: text == null
                      ? null
                      : () async {
                          final String ext =
                              _format == 'markdown' ? 'md' : 'txt';
                          final String? saved = await saveGeneratedTextFile(
                            suggestedName: 'methods.$ext',
                            contents: text,
                            extensions: [ext],
                            label: 'Methods document',
                          );
                          if (!context.mounted || saved == null) {
                            return;
                          }
                          Navigator.of(context).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Saved ${p.basename(saved)}'),
                            ),
                          );
                        },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  void _load() {
    _textFuture = RunReportServices.exportMethods(
      reportPath: widget.reportPath,
      format: _format,
      includeChain: true,
    );
  }
}
