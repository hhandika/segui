/// Figures saved in SEGUI, to open, rename, copy, or delete.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/dialogs.dart';
import 'package:segui/screens/figure_composer/figure_list.dart';
import 'package:segui/screens/figure_composer/info_sheet.dart';
import 'package:segui/screens/shared/io/file_browser.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

enum _SavedFigureMenu { info, rename, duplicate, delete }

/// Saved figures in the composer's side panel and tray sheet. Select mode
/// deletes several at once; long lists get a search field.
class SavedFiguresSection extends ConsumerStatefulWidget {
  const SavedFiguresSection({super.key, this.onOpened});

  /// Called after a figure opens, such as to close a sheet.
  final VoidCallback? onOpened;

  @override
  ConsumerState<SavedFiguresSection> createState() =>
      _SavedFiguresSectionState();
}

class _SavedFiguresSectionState extends ConsumerState<SavedFiguresSection> {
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
    final AsyncValue<List<SavedFigure>> figures =
        ref.watch(savedFiguresProvider);
    final List<SavedFigure> saved = figures.value ?? const [];
    final bool hasSearch = saved.length > figureListSearchMin;
    final List<SavedFigure> shown = [
      for (final SavedFigure figure in saved)
        if (!hasSearch || matchesFigureQuery(_query, figure.name)) figure,
    ];
    final Set<String> shownPaths = {for (final f in shown) f.path};
    final Set<String> selected =
        _selected.intersection({for (final f in saved) f.path});
    final bool isAllShown = selected.containsAll(shownPaths);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasSearch) ...[
          FileSearchField(
            key: const ValueKey('saved-figures-search'),
            controller: _search,
            hintText: 'Search saved',
            onChanged: (query) => setState(() => _query = query),
          ),
          const SizedBox(height: SeguiSpacing.md),
        ],
        if (saved.isNotEmpty)
          FigureListHeader(
            title: figureListTitle(saved.length, 'figures'),
            isSelecting: _isSelecting,
            selected: selected.length,
            onSelect: () => setState(() => _isSelecting = true),
            onDone: _endSelection,
            actions: [
              TextButton(
                onPressed: () => setState(() {
                  _selected = isAllShown
                      ? selected.difference(shownPaths)
                      : {...selected, ...shownPaths};
                }),
                child: Text(isAllShown ? 'None' : 'All'),
              ),
              TextButton(
                key: const ValueKey('saved-figures-delete-selected'),
                onPressed:
                    selected.isEmpty ? null : () => _delete(context, selected),
                child: const Text('Delete'),
              ),
            ],
          ),
        if (figures.isLoading && saved.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: SeguiSpacing.md),
            child: LinearProgressIndicator(),
          )
        else if (saved.isEmpty)
          const FigurePanelNote(text: 'No saved figures')
        else if (shown.isEmpty)
          const FigurePanelNote(text: 'No matches')
        else
          for (final SavedFigure figure in shown)
            // Material keeps ink splashes above the panel background.
            Material(
              type: MaterialType.transparency,
              child: SavedFigureTile(
                figure: figure,
                onOpened: widget.onOpened,
                isSelecting: _isSelecting,
                isSelected: selected.contains(figure.path),
                onSelected: (isSelected) => setState(() {
                  _selected = isSelected
                      ? {...selected, figure.path}
                      : selected.difference({figure.path});
                }),
              ),
            ),
      ],
    );
  }

  Future<void> _delete(BuildContext context, Set<String> paths) async {
    final bool? delete = await showDialog<bool>(
      context: context,
      builder: (context) => SavedFigureDeleteDialog(
        name: paths.length == 1 ? '1 figure' : '${paths.length} figures',
      ),
    );
    if (delete != true) return;
    const FigureLibrary library = FigureLibrary();
    for (final String path in paths) {
      await library.delete(path);
    }
    ref.invalidate(savedFiguresProvider);
    if (mounted) _endSelection();
  }

  void _endSelection() => setState(() {
        _isSelecting = false;
        _selected = {};
      });
}

/// Muted note in a composer panel, such as for an empty list.
class FigurePanelNote extends StatelessWidget {
  const FigurePanelNote({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SeguiSpacing.md),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A saved figure. Tap to open it in the composer. While selecting, tap to
/// pick it.
class SavedFigureTile extends ConsumerWidget {
  const SavedFigureTile({
    super.key,
    required this.figure,
    this.onOpened,
    this.isSelecting = false,
    this.isSelected = false,
    this.onSelected,
  });

  final SavedFigure figure;
  final VoidCallback? onOpened;
  final bool isSelecting;
  final bool isSelected;
  final ValueChanged<bool>? onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String pages = figure.pages == 1 ? '1 page' : '${figure.pages} pages';
    final String panels =
        figure.panels == 1 ? '1 panel' : '${figure.panels} panels';
    final String date = MaterialLocalizations.of(context)
        .formatMediumDate(figure.modified.toLocal());
    final bool isOpen = ref.watch(figureComposerProvider).path == figure.path;
    final Widget subtitle = Text(
      '$pages · $panels · $date',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (isSelecting) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Checkbox(
          value: isSelected,
          onChanged: (value) => onSelected?.call(value ?? false),
        ),
        title: Text(figure.name, overflow: TextOverflow.ellipsis),
        subtitle: subtitle,
        onTap: () => onSelected?.call(!isSelected),
      );
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      selected: isOpen,
      leading: Icon(
        Icons.dashboard_outlined,
        color: isOpen ? null : getIconColor(context),
      ),
      title: Text(figure.name, overflow: TextOverflow.ellipsis),
      subtitle: subtitle,
      onTap: () => _open(context, ref),
      trailing: FigureRowMenu<_SavedFigureMenu>(
        title: figure.name,
        onSelected: (item) => _onMenu(context, ref, item),
        actions: const [
          FigureMenuAction(
            value: _SavedFigureMenu.info,
            label: 'Info',
            icon: Icons.info_outline_rounded,
          ),
          FigureMenuAction(
            value: _SavedFigureMenu.rename,
            label: 'Rename',
            icon: Icons.edit_outlined,
          ),
          FigureMenuAction(
            value: _SavedFigureMenu.duplicate,
            label: 'Duplicate',
            icon: Icons.copy_outlined,
          ),
          FigureMenuAction(
            value: _SavedFigureMenu.delete,
            label: 'Delete',
            icon: Icons.delete_outline_rounded,
            isDestructive: true,
          ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    if (ref.read(figureComposerProvider).path == figure.path) {
      onOpened?.call();
      return;
    }
    if (!await canDiscardFigure(context, ref) || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final FigureRecipe recipe = await const FigureLibrary().read(figure.path);
      ref.read(figureComposerProvider.notifier).open(recipe, path: figure.path);
      onOpened?.call();
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Failed opening the figure: $e')),
      );
    }
  }

  Future<void> _onMenu(
    BuildContext context,
    WidgetRef ref,
    _SavedFigureMenu item,
  ) async {
    const FigureLibrary library = FigureLibrary();
    switch (item) {
      case _SavedFigureMenu.info:
        await showSavedFigureInfo(context, figure);
        return;
      case _SavedFigureMenu.rename:
        final String? name = await showDialog<String>(
          context: context,
          builder: (context) => FigureNameDialog(
            initialName: figure.name,
            title: 'Rename figure',
            action: 'Rename',
          ),
        );
        if (name == null) return;
        final String path = await library.rename(figure.path, name);
        if (ref.read(figureComposerProvider).path == figure.path) {
          ref.read(figureComposerProvider.notifier).renamed(path);
        }
      case _SavedFigureMenu.duplicate:
        await library.duplicate(figure.path);
      case _SavedFigureMenu.delete:
        final bool? delete = await showDialog<bool>(
          context: context,
          builder: (context) => SavedFigureDeleteDialog(name: figure.name),
        );
        if (delete != true) return;
        await library.delete(figure.path);
    }
    ref.invalidate(savedFiguresProvider);
  }
}

/// Asks before deleting a saved figure.
class SavedFigureDeleteDialog extends StatelessWidget {
  const SavedFigureDeleteDialog({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Delete $name?'),
      content: const Text('Exported files stay. This cannot be undone.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Delete'),
        ),
      ],
    );
  }
}
