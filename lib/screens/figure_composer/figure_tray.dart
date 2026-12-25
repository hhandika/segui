/// The figure tray: trees and charts collected for composed figures.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/composer_toolbar.dart';
import 'package:segui/screens/figure_composer/dialogs.dart';
import 'package:segui/screens/figure_composer/figure_list.dart';
import 'package:segui/screens/figure_composer/info_sheet.dart';
import 'package:segui/screens/figure_composer/saved_figures.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/io/file_browser.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Tray and saved figures beside the page on wide windows.
class FigureTrayPanel extends StatelessWidget {
  const FigureTrayPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return OutlinedPanel(
      width: toolListWidth,
      child: const FigureTrayTabs(
        isPinned: true,
        scrollKey: ValueKey('figure-tray-panel'),
      ),
    );
  }
}

/// Tray and saved figures in a sheet on narrow windows, with the items
/// phones have no toolbar for. Adding one or opening a figure closes the
/// sheet.
class FigureTraySheet extends StatelessWidget {
  const FigureTraySheet({super.key});

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.of(context).pop();
    return SheetContent(
      title: 'Tray',
      hasDone: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isPhoneScreen(context)) ...[
            FigureAddControls(isLabeled: true, onAdded: close),
            const SizedBox(height: SeguiSpacing.xl),
          ],
          FigureTrayTabs(onAdded: close, onOpened: close),
        ],
      ),
    );
  }
}

/// What the tray panel lists.
enum FigureTrayTab { tray, saved }

/// The tray or saved figures, picked with a segmented button.
class FigureTrayTabs extends StatefulWidget {
  const FigureTrayTabs({
    super.key,
    this.onAdded,
    this.onOpened,
    this.isPinned = false,
    this.scrollKey,
  });

  /// Called after a tray item is added, such as to close a sheet.
  final VoidCallback? onAdded;

  /// Called after a saved figure opens, such as to close a sheet.
  final VoidCallback? onOpened;

  /// Keeps the tabs in place and scrolls only the list, as in a panel.
  final bool isPinned;

  /// Key of the list's scroll view when pinned.
  final Key? scrollKey;

  @override
  State<FigureTrayTabs> createState() => _FigureTrayTabsState();
}

class _FigureTrayTabsState extends State<FigureTrayTabs> {
  FigureTrayTab _tab = FigureTrayTab.tray;

  @override
  Widget build(BuildContext context) {
    return PinnedTabs(
      isPinned: widget.isPinned,
      scrollKey: widget.scrollKey,
      tabs: SegmentedButton<FigureTrayTab>(
        key: const ValueKey('figure-tray-tabs'),
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: FigureTrayTab.tray,
            icon: Icon(Icons.inbox_outlined),
            label: Text('Tray'),
          ),
          ButtonSegment(
            value: FigureTrayTab.saved,
            icon: Icon(Icons.bookmark_border_rounded),
            label: Text('Saved'),
          ),
        ],
        selected: {_tab},
        onSelectionChanged: (tabs) => setState(() => _tab = tabs.first),
      ),
      child: switch (_tab) {
        FigureTrayTab.tray => FigureTraySection(onAdded: widget.onAdded),
        FigureTrayTab.saved => SavedFiguresSection(onOpened: widget.onOpened),
      },
    );
  }
}

/// Tray items to add to the page, by tap or drag. Select mode removes
/// several at once; long trays get a search field.
class FigureTraySection extends ConsumerStatefulWidget {
  const FigureTraySection({super.key, this.onAdded});

  /// Called after an item is added, such as to close a sheet.
  final VoidCallback? onAdded;

  @override
  ConsumerState<FigureTraySection> createState() => _FigureTraySectionState();
}

class _FigureTraySectionState extends ConsumerState<FigureTraySection> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  bool _isSelecting = false;
  Set<String> _selected = {};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, FigureSource> tray = ref.watch(figureTrayProvider);
    final Set<String> missing =
        ref.watch(figureTrayMissingProvider).value ?? const {};
    final bool hasSearch = tray.length > figureListSearchMin;
    final List<String> shown = [
      for (final MapEntry<String, FigureSource> e in tray.entries)
        if (!hasSearch ||
            matchesFigureQuery(_query, e.value.name, e.value.path))
          e.key,
    ];
    final Set<String> selected = _selected.intersection(tray.keys.toSet());
    final int missingCount = missing.where(tray.containsKey).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasSearch) ...[
          FileSearchField(
            key: const ValueKey('figure-tray-search'),
            controller: _search,
            hintText: 'Search tray',
            onChanged: (query) => setState(() => _query = query),
          ),
          const SizedBox(height: SeguiSpacing.md),
        ],
        if (tray.isNotEmpty)
          FigureListHeader(
            title: figureListTitle(
              tray.length,
              'items',
              missing: missingCount,
            ),
            isSelecting: _isSelecting,
            selected: selected.length,
            onSelect: () => setState(() => _isSelecting = true),
            onDone: _endSelection,
            actions: [
              TextButton(
                onPressed: () => setState(() {
                  _selected = selected.containsAll(shown)
                      ? selected.difference(shown.toSet())
                      : {...selected, ...shown};
                }),
                child: Text(selected.containsAll(shown) ? 'None' : 'All'),
              ),
              if (missingCount > 0)
                TextButton(
                  onPressed: () => setState(() {
                    _selected = {
                      ...selected,
                      ...missing.where(tray.containsKey)
                    };
                  }),
                  child: const Text('Missing'),
                ),
              TextButton(
                key: const ValueKey('figure-tray-remove-selected'),
                onPressed: selected.isEmpty ? null : () => _remove(selected),
                child: const Text('Remove'),
              ),
            ],
          ),
        if (tray.isEmpty)
          const FigurePanelNote(
              text: 'Add trees, charts, and overviews from viewers')
        else if (shown.isEmpty)
          const FigurePanelNote(text: 'No matches')
        else
          for (final String id in shown)
            // Material keeps ink splashes above the panel background.
            Material(
              type: MaterialType.transparency,
              child: FigureTrayTile(
                key: ValueKey('figure-tray-$id'),
                id: id,
                source: tray[id]!,
                isMissing: missing.contains(id),
                isSelecting: _isSelecting,
                isSelected: selected.contains(id),
                onSelected: (isSelected) => setState(() {
                  _selected = isSelected
                      ? {...selected, id}
                      : selected.difference({id});
                }),
                onAdded: widget.onAdded,
              ),
            ),
      ],
    );
  }

  void _remove(Set<String> ids) {
    ref.read(figureTrayProvider.notifier).removeAll(ids);
    _endSelection();
  }

  void _endSelection() => setState(() {
        _isSelecting = false;
        _selected = {};
      });
}

enum _FigureTrayMenu { info, rename, locate, remove }

/// One tray item. Drag it onto the page, or tap to add it at the end. While
/// selecting, tap to pick it.
class FigureTrayTile extends ConsumerWidget {
  const FigureTrayTile({
    super.key,
    required this.id,
    required this.source,
    this.isMissing = false,
    this.isSelecting = false,
    this.isSelected = false,
    this.onSelected,
    this.onAdded,
  });

  final String id;
  final FigureSource source;

  /// Whether its file is not found.
  final bool isMissing;
  final bool isSelecting;
  final bool isSelected;
  final ValueChanged<bool>? onSelected;
  final VoidCallback? onAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String file = source.path.isEmpty ? '' : p.basename(source.path);
    final Widget? subtitle = isMissing
        ? Text(
            file.isEmpty ? 'File not found' : 'File not found · $file',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.error),
          )
        : file.isEmpty
            ? null
            : Text(file, maxLines: 1, overflow: TextOverflow.ellipsis);
    final Widget title =
        Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (isSelecting) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Checkbox(
          value: isSelected,
          onChanged: (value) => onSelected?.call(value ?? false),
        ),
        title: title,
        subtitle: subtitle,
        onTap: () => onSelected?.call(!isSelected),
      );
    }
    final Widget tile = ListTile(
      contentPadding: EdgeInsets.zero,
      leading: isMissing
          ? Tooltip(
              message: 'File not found',
              child: Icon(Icons.warning_amber_rounded, color: colors.error),
            )
          : FigureSourceIcon(source: source),
      title: title,
      subtitle: subtitle,
      onTap: () => _add(ref),
      trailing: FigureRowMenu<_FigureTrayMenu>(
        title: source.name,
        onSelected: (item) => _onMenu(context, ref, item),
        actions: [
          const FigureMenuAction(
            value: _FigureTrayMenu.info,
            label: 'Info',
            icon: Icons.info_outline_rounded,
          ),
          const FigureMenuAction(
            value: _FigureTrayMenu.rename,
            label: 'Rename',
            icon: Icons.edit_outlined,
          ),
          if (source.path.isNotEmpty)
            const FigureMenuAction(
              value: _FigureTrayMenu.locate,
              label: 'Locate file',
              icon: Icons.link_rounded,
            ),
          const FigureMenuAction(
            value: _FigureTrayMenu.remove,
            label: 'Remove',
            icon: Icons.remove_circle_outline_rounded,
            isDestructive: true,
          ),
        ],
      ),
    );
    return Draggable<FigureTrayDrag>(
      data: FigureTrayDrag(id, source),
      feedback: FigureDragFeedback(label: source.name),
      childWhenDragging: Opacity(opacity: 0.5, child: tile),
      child: tile,
    );
  }

  void _add(WidgetRef ref) {
    ref.read(figureComposerProvider.notifier).addSource(source, id: id);
    onAdded?.call();
  }

  Future<void> _onMenu(
    BuildContext context,
    WidgetRef ref,
    _FigureTrayMenu item,
  ) async {
    final FigureTray tray = ref.read(figureTrayProvider.notifier);
    switch (item) {
      case _FigureTrayMenu.info:
        await showFigureSourceInfo(context, source, isMissing: isMissing);
      case _FigureTrayMenu.rename:
        final String? name = await showDialog<String>(
          context: context,
          builder: (context) => FigureNameDialog(
            initialName: source.name,
            title: 'Rename item',
            action: 'Rename',
          ),
        );
        if (name != null) tray.rename(id, name);
      case _FigureTrayMenu.locate:
        final FigureSource? relinked = await relinkFigureSource(source);
        if (relinked != null) tray.replace(id, relinked);
      case _FigureTrayMenu.remove:
        tray.remove(id);
    }
  }
}

/// A tray item dragged onto the page.
class FigureTrayDrag {
  const FigureTrayDrag(this.id, this.source);

  final String id;
  final FigureSource source;
}

/// Tree or chart icon of a source.
class FigureSourceIcon extends StatelessWidget {
  const FigureSourceIcon({super.key, required this.source});

  final FigureSource source;

  @override
  Widget build(BuildContext context) {
    return Icon(
      source.isTree ? Icons.account_tree_outlined : Icons.bar_chart_outlined,
      color: getIconColor(context),
    );
  }
}

/// What follows the pointer while dragging a panel or tray item.
class FigureDragFeedback extends StatelessWidget {
  const FigureDragFeedback({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      elevation: SeguiElevation.high,
      borderRadius: BorderRadius.circular(SeguiRadius.sm),
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SeguiSpacing.lg,
          vertical: SeguiSpacing.sm,
        ),
        child: Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}
