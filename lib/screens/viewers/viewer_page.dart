import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/screens/shared/io/file_list.dart';
import 'package:segui/screens/shared/io/inspector_view.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/screens/shared/side_panel.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/services/figures/source_files.dart';
import 'package:segui/services/io/directory.dart';
import 'package:segui/services/io/drop.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/providers/viewer.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/services/viewers/viewer_files.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Fewest files that show the filter field.
const int _filterMin = 9;

/// Opens files and folders just to view them, like `segul view`.
///
/// Laid out like a tool page: wide windows show the open buttons and recent
/// files in a side panel beside the file list; narrower ones show the file
/// list alone, with the open buttons in its header. When no files are open,
/// the main panel's drop zone holds the open buttons instead.
class ViewerPage extends StatelessWidget {
  const ViewerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const PanelPage(
      title: 'Viewer',
      sidePanel: ViewerSidePanel(),
      body: ViewerWorkspace(),
    );
  }
}

/// Side panel with the open buttons and recent files and folders.
class ViewerSidePanel extends ConsumerWidget {
  const ViewerSidePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<ViewerRecent> recents = ref.watch(viewerRecentsProvider);
    // The empty state in the main panel has its own open buttons.
    final bool showOpenButtons = ref.watch(viewerFilesProvider).isNotEmpty;
    final ThemeData theme = Theme.of(context);
    return SidePanel(
      width: toolListWidth,
      children: [
        if (showOpenButtons) ...[
          const ViewerOpenButtons(isVertical: true),
          const SizedBox(height: SeguiSpacing.xl),
        ],
        SectionHeader(
          title: 'Recent',
          action: recents.isEmpty
              ? null
              : TextButton(
                  onPressed: ref.read(viewerRecentsProvider.notifier).clear,
                  child: const Text('Clear'),
                ),
        ),
        if (recents.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: SeguiSpacing.md),
            child: Text(
              'No recent files',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final ViewerRecent recent in recents)
          // Material keeps ink splashes above the panel background.
          Material(
            type: MaterialType.transparency,
            child: ViewerRecentTile(recent: recent),
          ),
      ],
    );
  }
}

/// Labeled buttons that open files or a folder.
class ViewerOpenButtons extends ConsumerWidget {
  const ViewerOpenButtons({super.key, this.isVertical = false});

  /// Stacks the buttons at full width, as in the side panel.
  final bool isVertical;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isBusy = ref.watch(viewerBusyProvider) != null;
    final Widget openFile = FilledButton.icon(
      onPressed: isBusy ? null : () => openViewerFiles(context, ref),
      icon: const Icon(Icons.file_open_outlined),
      label: const Text('Open file'),
    );
    final Widget openFolder = OutlinedButton.icon(
      onPressed: isBusy ? null : () => openViewerFolder(context, ref),
      icon: const Icon(Icons.folder_open_outlined),
      label: const Text('Open folder'),
    );
    if (isVertical) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          openFile,
          const SizedBox(height: SeguiSpacing.sm),
          openFolder,
        ],
      );
    }
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.sm,
      children: [openFile, openFolder],
    );
  }
}

/// Header and file list. Files dropped on it are added to the list.
class ViewerWorkspace extends ConsumerWidget {
  const ViewerWorkspace({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isCompact = PanelPageScope.isCompactOf(context);
    final List<File> files = ref.watch(viewerFilesProvider);
    final String? busy = ref.watch(viewerBusyProvider);
    return FileDropTarget(
      onDropped: (items) => _addDropped(context, ref, items),
      builder: (context, isDragging, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'File Viewer',
            description: 'View alignments, trees, tables, and reports',
            guideUrl: viewerGuideUrl,
            // Wide pages show the open buttons in the side panel, and the
            // empty state has its own.
            bottom: isCompact && files.isNotEmpty
                ? const ViewerOpenButtons()
                : null,
          ),
          Expanded(
            child: PanelPageContent(
              child: files.isEmpty
                  ? busy == null
                      ? ViewerEmptyState(
                          isDragging: isDragging,
                          showRecents: isCompact,
                        )
                      : FileLoadingIndicator(label: busy)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (busy != null) ViewerBusyBar(label: busy),
                        Expanded(child: ViewerFileList(files: files)),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addDropped(
    BuildContext context,
    WidgetRef ref,
    List<DropItem> items,
  ) async {
    final ViewerBusy busy = ref.read(viewerBusyProvider.notifier);
    if (busy.isBusy) return;
    final int added = await busy.run('Adding files', () async {
      final List<String> paths = await openDroppedItems(items);
      return ref.read(viewerFilesProvider.notifier).addPaths(paths);
    });
    if (added == 0 && context.mounted) {
      showViewerMessage(context, 'No files to view');
    }
  }
}

/// Lets the user pick files and lists them. A single file opens right
/// away.
Future<void> openViewerFiles(BuildContext context, WidgetRef ref) async {
  // The busy state swaps the empty state, and the button that called this,
  // for a loading indicator, so later steps use the page's navigator and
  // the provider container instead.
  final ProviderContainer container =
      ProviderScope.containerOf(context, listen: false);
  final BuildContext pageContext = Navigator.of(context).context;
  final ViewerBusy busy = container.read(viewerBusyProvider.notifier);
  if (busy.isBusy) return;
  final List<File> picked;
  try {
    // Android copies picked files into the app cache after the picker
    // closes, which takes a while for large or cloud files.
    final List<File> chosen =
        await pickViewerFiles(onCopying: () => busy.start('Copying files'));
    // Phones clear their copies of picked files, so keep our own.
    if (chosen.isNotEmpty && (Platform.isIOS || Platform.isAndroid)) {
      busy.start('Copying files');
    }
    picked = await keepPickedFiles(chosen);
  } finally {
    busy.stop();
  }
  if (picked.isEmpty || !pageContext.mounted) return;
  container.read(viewerFilesProvider.notifier).addFiles(picked);
  if (picked.length == 1) {
    await openFileView(
      pageContext,
      picked.first,
      siblings: container.read(viewerFilesProvider),
    );
  }
}

/// Lets the user pick a folder and lists its viewable files.
Future<void> openViewerFolder(BuildContext context, WidgetRef ref) async {
  final ViewerBusy busy = ref.read(viewerBusyProvider.notifier);
  if (busy.isBusy) return;
  final Directory? dir = await pickDirectory();
  if (dir == null || !context.mounted) return;
  final int added = await busy.run(
    'Opening folder',
    () => ref.read(viewerFilesProvider.notifier).addFolder(dir),
  );
  if (added == 0 && context.mounted) {
    showViewerMessage(context, 'No files to view in ${p.basename(dir.path)}');
  }
}

/// Thin progress bar with what the viewer is loading, shown above the
/// file list.
class ViewerBusyBar extends StatelessWidget {
  const ViewerBusyBar({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: SeguiSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: SeguiSpacing.xs),
          const LinearProgressIndicator(),
        ],
      ),
    );
  }
}

void showViewerMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Asks for files or a folder, and can list recent ones.
class ViewerEmptyState extends ConsumerWidget {
  const ViewerEmptyState({
    super.key,
    this.isDragging = false,
    this.showRecents = true,
  });

  final bool isDragging;

  /// Lists recent files below the drop zone, for pages without the side
  /// panel.
  final bool showRecents;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<ViewerRecent> recents = ref.watch(viewerRecentsProvider);
    return ListView(
      children: [
        PickerDropZone(
          icon: Icons.visibility_outlined,
          title: 'Open a file or folder to view',
          hint: isFileDropSupported
              ? 'Or drop them here'
              : 'Alignments, trees, tables, reports, and text',
          isDragging: isDragging,
          actions: [
            PickerAction(
              label: 'Open file',
              icon: Icons.file_open_outlined,
              onSelected: () => openViewerFiles(context, ref),
            ),
            PickerAction(
              label: 'Open folder',
              icon: Icons.folder_open_outlined,
              onSelected: () => openViewerFolder(context, ref),
            ),
          ],
        ),
        if (showRecents && recents.isNotEmpty) ...[
          const SizedBox(height: SeguiSpacing.xl),
          SectionHeader(
            title: 'Recent',
            action: TextButton(
              onPressed: ref.read(viewerRecentsProvider.notifier).clear,
              child: const Text('Clear'),
            ),
          ),
          for (final ViewerRecent recent in recents)
            ViewerRecentTile(recent: recent),
        ],
      ],
    );
  }
}

/// A recent file or folder. Tapping it opens it again.
class ViewerRecentTile extends ConsumerWidget {
  const ViewerRecentTile({super.key, required this.recent});

  final ViewerRecent recent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: recent.isFolder
          ? Icon(Icons.folder_outlined, color: getIconColor(context))
          : CostumFileIcon(
              file: File(recent.path),
              iconColor: getIconColor(context),
            ),
      title: Text(recent.name, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        p.dirname(recent.path),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: IconButton(
        tooltip: 'Remove from recent',
        icon: const Icon(Icons.close_rounded),
        onPressed: () =>
            ref.read(viewerRecentsProvider.notifier).remove(recent),
      ),
      onTap: () => _reopen(context, ref),
    );
  }

  Future<void> _reopen(BuildContext context, WidgetRef ref) async {
    final ViewerBusy busy = ref.read(viewerBusyProvider.notifier);
    if (busy.isBusy) return;
    final ViewerRecents recents = ref.read(viewerRecentsProvider.notifier);
    String path = recent.path;
    if (!recent.exists) {
      final String? moved = await relocateToDocuments(path);
      if (!context.mounted) return;
      recents.remove(recent);
      if (moved == null) {
        showViewerMessage(context, 'Open ${recent.name} again to view it');
        return;
      }
      path = moved;
    }
    final ViewerFiles files = ref.read(viewerFilesProvider.notifier);
    if (recent.isFolder) {
      await busy.run('Opening folder', () => files.addFolder(Directory(path)));
      return;
    }
    final File file = File(path);
    files.addFiles([file]);
    await openFileView(context, file, siblings: ref.read(viewerFilesProvider));
  }
}

/// Opened files with a filter, a button to step through every alignment,
/// and a tile per file that opens its viewer.
class ViewerFileList extends ConsumerStatefulWidget {
  const ViewerFileList({super.key, required this.files});

  final List<File> files;

  @override
  ConsumerState<ViewerFileList> createState() => _ViewerFileListState();
}

class _ViewerFileListState extends ConsumerState<ViewerFileList> {
  final TextEditingController _filter = TextEditingController();

  @override
  void initState() {
    super.initState();
    _filter.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<File> files = widget.files;
    final String query = _filter.text.trim().toLowerCase();
    final List<File> shown = query.isEmpty
        ? files
        : files
            .where((f) => p.basename(f.path).toLowerCase().contains(query))
            .toList();
    final int count = files.length;
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: SeguiSpacing.md,
          runSpacing: SeguiSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              '${formatCount(count)} ${count == 1 ? 'file' : 'files'}',
              style: theme.textTheme.titleSmall,
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (files.any(isAlignmentViewable))
                  ViewAllSequencesButton(files: files),
                const SizedBox(width: SeguiSpacing.sm),
                TextButton(
                  onPressed: () {
                    _filter.clear();
                    ref.read(viewerFilesProvider.notifier).clear();
                  },
                  child: const Text('Clear'),
                ),
              ],
            ),
          ],
        ),
        if (count >= _filterMin) ...[
          const SizedBox(height: SeguiSpacing.md),
          TextField(
            controller: _filter,
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Filter by name',
            ),
          ),
        ],
        // The filter field's underline already divides the list.
        if (count < _filterMin) ...[
          const SizedBox(height: SeguiSpacing.sm),
          const Divider(height: SeguiStroke.thin),
        ],
        Expanded(
          child: shown.isEmpty
              ? const Center(child: Text('No matching files'))
              // Pages of files with show more buttons, as in the tool file
              // lists, so folders of thousands of files scroll smoothly.
              : PagedFileList(
                  // A new filter starts again from the first page.
                  key: ValueKey(query),
                  padding: const EdgeInsets.only(bottom: SeguiSpacing.md),
                  itemCount: shown.length,
                  itemBuilder: (context, index) =>
                      ViewerFileTile(file: shown[index], siblings: files),
                ),
        ),
      ],
    );
  }
}

/// An opened file. Tapping it opens its viewer; the info button shows what
/// it holds.
class ViewerFileTile extends ConsumerWidget {
  const ViewerFileTile({
    super.key,
    required this.file,
    required this.siblings,
  });

  final File file;
  final List<File> siblings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FileIconType format = FileIconType.fromFileName(file.path);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CostumFileIcon(file: file, iconColor: getIconColor(context)),
      title: Text(p.basename(file.path), overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${format.label} · ${p.basename(p.dirname(file.path))}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Details',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () => showResponsiveSheet<void>(
              context: context,
              builder: (context) => SheetContent(
                title: p.basename(file.path),
                child: FileInspectionDetails(file: file, siblings: siblings),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.close_rounded),
            onPressed: () =>
                ref.read(viewerFilesProvider.notifier).remove(file),
          ),
        ],
      ),
      onTap: () => openFileView(context, file, siblings: siblings),
    );
  }
}
