import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/download/saved_downloads.dart';
import 'package:segui/screens/download/search_bar.dart';
import 'package:segui/screens/download/selection_panel.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/database/download_status.dart';
import 'package:segui/screens/shared/io/database/panel.dart';
import 'package:segui/screens/shared/io/database/result_list.dart';
import 'package:segui/screens/shared/io/database/search_fields.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/services/databases/download.dart';
import 'package:segui/services/providers/databases.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/styles/design_tokens.dart';

/// What was typed on the Download page, kept with its results while other
/// pages are open.
final downloadInputProvider = Provider<DatabaseSearchInput>((ref) {
  final DatabaseSearchInput input = DatabaseSearchInput();
  ref.onDispose(input.dispose);
  return input;
});

enum DownloadTab { search, saved }

/// Searches GenBank and ENA, and downloads records outside any tool.
///
/// Wide windows show the selection in a side panel; narrower ones open it
/// from the bar at the bottom.
class DownloadPage extends ConsumerStatefulWidget {
  const DownloadPage({super.key});

  @override
  ConsumerState<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends ConsumerState<DownloadPage> {
  DownloadTab _tab = DownloadTab.search;
  bool _isWorking = false;

  @override
  Widget build(BuildContext context) {
    final DatabaseSearchInput input = ref.watch(downloadInputProvider);
    final DownloadActions actions = DownloadActions(
      onDownload: _download,
      onRetry: () => _finish(_session.retry),
      onKeepRest: () => _finish(_session.addRest),
    );
    return FormFieldTheme(
      child: PanelPage(
        title: 'Download',
        isPanelAtEnd: true,
        sidePanel: DownloadSelectionPanel(input: input, actions: actions),
        body: DownloadBody(
          tab: _tab,
          onTab: (tab) => setState(() => _tab = tab),
          input: input,
          actions: actions,
          onReview: _review,
        ),
      ),
    );
  }

  DatabaseSession get _session =>
      ref.read(databaseSessionProvider(standaloneTarget).notifier);

  Future<void> _review() async {
    final bool? isDownload = await showResponsiveSheet<bool>(
      context: context,
      builder: (context) =>
          DownloadReviewSheet(input: ref.read(downloadInputProvider)),
    );
    if (isDownload == true && mounted) await _download();
  }

  Future<void> _download() async {
    final int? bytes =
        ref.read(databaseSessionProvider(standaloneTarget)).selectionBytes;
    if (bytes != null && bytes > largeDownloadBytes) {
      final bool? isConfirmed = await showResponsiveSheet<bool>(
        context: context,
        builder: (context) => LargeDownloadAlert(bytes: bytes),
      );
      if (isConfirmed != true || !mounted) return;
    }
    await _finish(_session.download);
  }

  /// Says when [work] is done, on whichever page is open by then.
  Future<void> _finish(Future<CompletedDownload?> Function() work) async {
    // A second tap must not commit the same files again.
    if (_isWorking) return;
    _isWorking = true;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    // Outlives the page, unlike its ref.
    final ProviderContainer container =
        ProviderScope.containerOf(context, listen: false);
    final CompletedDownload? completed = await work();
    _isWorking = false;
    if (!messenger.mounted) return;
    if (completed == null) {
      // The page itself shows what went wrong when it is still open.
      final DatabaseState state =
          container.read(databaseSessionProvider(standaloneTarget));
      if (!mounted && (state.report != null || state.error != null)) {
        messenger.showSnackBar(const SnackBar(
          content: Text('Download incomplete. Open Download to retry.'),
        ));
      }
      return;
    }
    final int count = completed.files.length;
    messenger.showSnackBar(SnackBar(
      content: Text(
        count == 1 ? 'Downloaded 1 file' : 'Downloaded $count files',
      ),
      action: mounted
          ? SnackBarAction(
              label: 'Show',
              onPressed: () {
                if (mounted) setState(() => _tab = DownloadTab.saved);
              },
            )
          : null,
    ));
  }
}

/// The search or the saved downloads, with the bar on narrow pages.
///
/// Only the records or the downloads scroll. Short windows scroll the whole
/// page.
class DownloadBody extends ConsumerWidget {
  const DownloadBody({
    super.key,
    required this.tab,
    required this.onTab,
    required this.input,
    required this.actions,
    required this.onReview,
  });

  final DownloadTab tab;
  final ValueChanged<DownloadTab> onTab;
  final DatabaseSearchInput input;
  final DownloadActions actions;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isCompact = PanelPageScope.isCompactOf(context);
    final DatabaseState state =
        ref.watch(databaseSessionProvider(standaloneTarget));
    // The side panel lists failures on wide pages.
    if (state.report case final report? when isCompact) {
      return Column(
        children: [
          Expanded(child: DownloadFailureList(report: report)),
          DownloadFooter(actions: actions),
        ],
      );
    }
    final double margin = isCompact ? SeguiSpacing.xl : SeguiSpacing.xxxl;
    final bool isSearch = tab == DownloadTab.search;
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            final double width = constraints.maxWidth - margin * 2;
            final Widget header = PageHeader(
              title: 'Download Data',
              description: 'Get sequences, reads, and assemblies from '
                  'GenBank and ENA',
              guideUrl: downloadGuideUrl,
              maxWidth: double.infinity,
              bottom: DownloadTabs(tab: tab, onTab: onTab),
            );
            final Widget search = Padding(
              padding: EdgeInsets.fromLTRB(margin, SeguiSpacing.md, margin, 0),
              child: DownloadSearchBar(input: input),
            );
            // The window's height, as the page's changes with the keyboard.
            final bool isFixed = MediaQuery.sizeOf(context).height >=
                SeguiTableLayout.stickyMinHeight;
            final Widget list = CustomScrollView(
              key: PageStorageKey(tab),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (!isFixed) ...[
                  SliverToBoxAdapter(child: header),
                  if (isSearch) SliverToBoxAdapter(child: search),
                ],
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    isSearch ? 0 : SeguiSpacing.md,
                    margin,
                    SeguiPageMargin.regular,
                  ),
                  sliver: isSearch
                      ? DatabaseResults(
                          target: standaloneTarget,
                          hasTable: width >= SeguiContentWidth.recordTable,
                          hasTitles:
                              width >= SeguiContentWidth.recordTableTitles,
                          pinsCount: isFixed,
                        )
                      : const SavedDownloadList(),
                ),
              ],
            );
            if (!isFixed) return list;
            return Column(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: constraints.maxHeight),
                  // Scrolls only when the keyboard leaves too little room.
                  child: SingleChildScrollView(
                    primary: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [header, if (isSearch) search],
                    ),
                  ),
                ),
                Expanded(child: list),
              ],
            );
          }),
        ),
        if (isCompact && (isSearch || state.isDownloading))
          DownloadFooter(actions: actions, onReview: onReview),
      ],
    );
  }
}

class DownloadTabs extends ConsumerWidget {
  const DownloadTabs({super.key, required this.tab, required this.onTab});

  final DownloadTab tab;
  final ValueChanged<DownloadTab> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int saved = ref.watch(savedDownloadsProvider).value?.length ?? 0;
    return SegmentedButton<DownloadTab>(
      showSelectedIcon: false,
      segments: [
        const ButtonSegment(value: DownloadTab.search, label: Text('Search')),
        ButtonSegment(
          value: DownloadTab.saved,
          label: Text(saved == 0 ? 'Downloads' : 'Downloads · $saved'),
        ),
      ],
      selected: {tab},
      onSelectionChanged: (selection) => onTab(selection.first),
    );
  }
}

/// The selection and its options, for pages without the side panel.
/// Returns true to download.
class DownloadReviewSheet extends ConsumerWidget {
  const DownloadReviewSheet({super.key, required this.input});

  final DatabaseSearchInput input;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isEmpty = ref.watch(
      databaseSessionProvider(standaloneTarget)
          .select((state) => state.selection.isEmpty),
    );
    return Padding(
      // Keeps the file name above the keyboard on phones.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FormFieldTheme(
        child: SheetContent(
          title: 'Review',
          actions: [
            FilledButton(
              onPressed: isEmpty ? null : () => Navigator.of(context).pop(true),
              child: const Text('Download'),
            ),
          ],
          child: DownloadSelection(input: input, hasFolder: true),
        ),
      ),
    );
  }
}
