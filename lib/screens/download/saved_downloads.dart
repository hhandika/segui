import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/open_folder.dart';
import 'package:segui/screens/shared/pages.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/databases/history.dart';
import 'package:segui/services/io/export.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/databases.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/services/viewers/send_to_tool.dart';
import 'package:segui/styles/design_tokens.dart';

/// Accessions named on a download before the rest are counted.
const int _namedAccessions = 3;

/// Past downloads as a sliver, newest first.
class SavedDownloadList extends ConsumerWidget {
  const SavedDownloadList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(savedDownloadsProvider).when(
          skipLoadingOnReload: true,
          data: (downloads) => downloads.isEmpty
              ? const SliverToBoxAdapter(
                  child: EmptyScreen(
                    title: 'No downloads yet.',
                    description: 'Files you download appear here.',
                  ),
                )
              : SliverList.separated(
                  itemCount: downloads.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: SeguiSpacing.md),
                  itemBuilder: (context, index) =>
                      SavedDownloadCard(download: downloads[index]),
                ),
          loading: () => const SliverToBoxAdapter(
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => const SliverToBoxAdapter(
            child: Text('Could not read the downloads folder.'),
          ),
        );
  }
}

/// A download with its source, and buttons to use its files.
class SavedDownloadCard extends ConsumerWidget {
  const SavedDownloadCard({super.key, required this.download});

  final SavedDownload download;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? detailStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final List<ToolTargetGroup> targets =
        downloadToolTargetsFor(download.files);
    final int fileCount = download.files.length;
    return OutlinedPanel(
      child: Padding(
        padding: const EdgeInsets.all(SeguiSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: SeguiSpacing.xs,
          children: [
            Text(download.name, style: theme.textTheme.titleSmall),
            Text(_accessions, style: theme.textTheme.bodyMedium),
            Text(
              [
                ...download.databases,
                fileCount == 1 ? '1 file' : '$fileCount files',
                FileUtils().formatSize(download.bytes),
                DateFormat.yMMMd().format(download.downloadedAt),
              ].join(' · '),
              style: detailStyle,
            ),
            const SizedBox(height: SeguiSpacing.xs),
            Wrap(
              spacing: SeguiSpacing.md,
              runSpacing: SeguiSpacing.md,
              children: [
                if (targets.isNotEmpty)
                  FilledButton.tonalIcon(
                    onPressed: () => _openInTool(context, ref, targets),
                    icon: const Icon(Icons.input_rounded),
                    label: const Text('Open in tool'),
                  ),
                if (runningPlatform == PlatformType.isDesktop)
                  TextButton.icon(
                    onPressed: () => openFolder(context, download.folder),
                    icon: const Icon(Icons.folder_open_rounded),
                    label: const Text('Open folder'),
                  )
                else if (canShareFiles)
                  // Its own context anchors the share sheet on tablets.
                  Builder(
                    builder: (context) => TextButton.icon(
                      onPressed: () =>
                          IOServices().shareFiles(context, download.files),
                      icon: const Icon(Icons.ios_share_outlined),
                      label: const Text('Share'),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String get _accessions {
    final List<String> all = download.accessions;
    final int rest = all.length - _namedAccessions;
    return [
      all.take(_namedAccessions).join(', '),
      if (rest > 0) 'and ${formatCount(rest)} more',
    ].join(' ');
  }

  Future<void> _openInTool(
    BuildContext context,
    WidgetRef ref,
    List<ToolTargetGroup> targets,
  ) async {
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final ToolTarget? target = await showResponsiveSheet<ToolTarget>(
      context: context,
      builder: (context) => SendToToolSheet(groups: targets),
    );
    if (target == null || !context.mounted) return;
    try {
      final String? dataType = await sequenceDataType(download.files.first);
      if (!context.mounted) return;
      // Sent while the page is still open, as leaving it ends its ref.
      await sendFilesToTool(
        ref.read,
        download.files,
        target,
        dataType: dataType,
      );
    } on FileSystemException {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not read the files')),
      );
      return;
    }
    navigator.popUntil((route) => route.isFirst);
    messenger.showSnackBar(SnackBar(
      content: Text('Sent to ${target.label}'),
      showCloseIcon: true,
    ));
  }
}
