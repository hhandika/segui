import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/io/database/download_status.dart';
import 'package:segui/screens/shared/io/database/footer.dart';
import 'package:segui/screens/shared/io/database/options.dart';
import 'package:segui/screens/shared/io/database/search_fields.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/databases.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/styles/design_tokens.dart';

/// What the Download page does with the selection.
class DownloadActions {
  const DownloadActions({
    required this.onDownload,
    required this.onRetry,
    required this.onKeepRest,
  });

  final VoidCallback onDownload;
  final VoidCallback onRetry;
  final VoidCallback onKeepRest;
}

/// Pinned bar that downloads the selection and shows the progress.
class DownloadFooter extends StatelessWidget {
  const DownloadFooter({super.key, required this.actions, this.onReview});

  final DownloadActions actions;

  /// Shows the selection on pages without the side panel.
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) {
    return DatabasePanelFooter(
      target: standaloneTarget,
      onDownload: actions.onDownload,
      onRetry: actions.onRetry,
      onAddRest: actions.onKeepRest,
      downloadLabel: 'Download',
      restLabel: 'Keep the rest',
      onReview: onReview,
      hasClear: false,
    );
  }
}

/// Side panel with where and how to save the selected records, then the
/// records being downloaded. The folder stays in place above the rest.
class DownloadSelectionPanel extends ConsumerWidget {
  const DownloadSelectionPanel({
    super.key,
    required this.input,
    required this.actions,
  });

  final DatabaseSearchInput input;
  final DownloadActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DatabaseState state =
        ref.watch(databaseSessionProvider(standaloneTarget));
    final ColorScheme colors = Theme.of(context).colorScheme;
    // Material, so the ink of the list tiles shows over the panel.
    return Material(
      color: colors.surfaceContainerLow,
      shape: Border(left: BorderSide(color: colors.outlineVariant)),
      child: SizedBox(
        width: SeguiContentWidth.panel,
        child: Column(
          children: [
            Expanded(
              child: switch (state) {
                DatabaseState(:final progress?) => DownloadingList(
                    records: state.downloading,
                    statuses: progress.statuses,
                  ),
                DatabaseState(:final report?) =>
                  DownloadFailureList(report: report),
                _ => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (runningPlatform == PlatformType.isDesktop) ...[
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: SeguiSpacing.lg,
                            vertical: SeguiSpacing.xs,
                          ),
                          child: DownloadFolderTile(),
                        ),
                        const CommonDivider(),
                      ],
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(SeguiSpacing.xl),
                          child: DownloadSelection(input: input),
                        ),
                      ),
                    ],
                  ),
              },
            ),
            DownloadFooter(actions: actions),
          ],
        ),
      ),
    );
  }
}

/// The options to save the selected records, then the records.
class DownloadSelection extends ConsumerWidget {
  const DownloadSelection({
    super.key,
    required this.input,
    this.hasFolder = false,
  });

  final DatabaseSearchInput input;

  /// Starts with the folder, for sheets that do not show it elsewhere.
  final bool hasFolder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DatabaseState state =
        ref.watch(databaseSessionProvider(standaloneTarget));
    final DatabaseSession session =
        ref.read(databaseSessionProvider(standaloneTarget).notifier);
    final List<DatabaseRecord> records = state.selection;
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasFolder && runningPlatform == PlatformType.isDesktop)
          const DownloadFolderTile(),
        if (records.isNotEmpty && state.content.isSequence) ...[
          DatabaseDownloadOptions(
            target: standaloneTarget,
            input: input,
            allowMultiple: true,
            initiallyExpanded: true,
          ),
          const SizedBox(height: SeguiSpacing.md),
        ],
        SectionHeader(
          title: records.isEmpty
              ? 'Selected'
              : 'Selected · ${formatCount(records.length)}',
          action: records.isEmpty
              ? null
              : TextButton(
                  onPressed: session.clearSelection,
                  child: const Text('Clear'),
                ),
        ),
        const SizedBox(height: SeguiSpacing.md),
        if (records.isEmpty)
          Text(
            'Select records to download.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          OutlinedPanel(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxHeight: SeguiControlSize.formListMax,
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: records.length,
                itemBuilder: (context, index) => SelectedRecordTile(
                  record: records[index],
                  onRemove: () => session.toggle(records[index]),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class SelectedRecordTile extends StatelessWidget {
  const SelectedRecordTile({
    super.key,
    required this.record,
    required this.onRemove,
  });

  final DatabaseRecord record;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: SeguiSpacing.lg),
      title: Text(record.accession),
      subtitle: record.organism.isEmpty
          ? null
          : Text(
              record.organism,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontStyle: FontStyle.italic),
            ),
      trailing: IconButton(
        tooltip: 'Remove ${record.accession}',
        onPressed: onRemove,
        icon: const Icon(
          Icons.close_rounded,
          size: SeguiControlSize.iconMedium,
        ),
      ),
    );
  }
}
