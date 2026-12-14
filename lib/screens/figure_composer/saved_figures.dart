/// Figures saved in SEGUI, to open, rename, copy, or delete.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/dialogs.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

enum _SavedFigureMenu { rename, duplicate, delete }

/// Saved figures section of the composer's side panel and tray sheet.
class SavedFiguresSection extends ConsumerWidget {
  const SavedFiguresSection({super.key, this.onOpened});

  /// Called after a figure opens, such as to close a sheet.
  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<SavedFigure>> figures =
        ref.watch(savedFiguresProvider);
    final List<SavedFigure> saved = figures.value ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Saved figures'),
        if (figures.isLoading && saved.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: SeguiSpacing.md),
            child: LinearProgressIndicator(),
          )
        else if (saved.isEmpty)
          const FigurePanelNote(text: 'No saved figures')
        else
          for (final SavedFigure figure in saved)
            // Material keeps ink splashes above the panel background.
            Material(
              type: MaterialType.transparency,
              child: SavedFigureTile(figure: figure, onOpened: onOpened),
            ),
      ],
    );
  }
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

/// A saved figure. Tap to open it in the composer.
class SavedFigureTile extends ConsumerWidget {
  const SavedFigureTile({super.key, required this.figure, this.onOpened});

  final SavedFigure figure;
  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String pages = figure.pages == 1 ? '1 page' : '${figure.pages} pages';
    final String panels =
        figure.panels == 1 ? '1 panel' : '${figure.panels} panels';
    final String date = MaterialLocalizations.of(context)
        .formatMediumDate(figure.modified.toLocal());
    final bool isOpen = ref.watch(figureComposerProvider).path == figure.path;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      selected: isOpen,
      leading: Icon(
        Icons.dashboard_outlined,
        color: isOpen ? null : getIconColor(context),
      ),
      title: Text(figure.name, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '$pages · $panels · $date',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _open(context, ref),
      trailing: PopupMenuButton<_SavedFigureMenu>(
        tooltip: 'More',
        onSelected: (item) => _onMenu(context, ref, item),
        itemBuilder: (context) => const [
          PopupMenuItem(value: _SavedFigureMenu.rename, child: Text('Rename')),
          PopupMenuItem(
            value: _SavedFigureMenu.duplicate,
            child: Text('Duplicate'),
          ),
          PopupMenuItem(value: _SavedFigureMenu.delete, child: Text('Delete')),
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
