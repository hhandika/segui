/// Figures saved in SEGUI, to open, rename, copy, or delete.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/figure_composer/composer_page.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/styles/design_tokens.dart';

enum _SavedFigureMenu { rename, duplicate, delete }

class SavedFiguresPage extends ConsumerWidget {
  const SavedFiguresPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<SavedFigure>> figures =
        ref.watch(savedFiguresProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Saved figures')),
      body: SafeArea(
        child: figures.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('$error')),
          data: (figures) => figures.isEmpty
              ? const SavedFiguresEmpty()
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: SeguiContentWidth.reading,
                    ),
                    child: ListView(
                      padding: const EdgeInsets.symmetric(
                        vertical: SeguiSpacing.md,
                      ),
                      children: [
                        for (final SavedFigure figure in figures)
                          SavedFigureTile(figure: figure),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Shown when no figure is saved.
class SavedFiguresEmpty extends StatelessWidget {
  const SavedFiguresEmpty({super.key});

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SeguiSpacing.xxl),
        child: Text(
          'Saved figures appear here.',
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A saved figure. Tap to open it in the composer.
class SavedFigureTile extends ConsumerWidget {
  const SavedFigureTile({super.key, required this.figure});

  final SavedFigure figure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String pages = figure.pages == 1 ? '1 page' : '${figure.pages} pages';
    final String panels =
        figure.panels == 1 ? '1 panel' : '${figure.panels} panels';
    final String date = MaterialLocalizations.of(context)
        .formatMediumDate(figure.modified.toLocal());
    return ListTile(
      leading: const Icon(Icons.dashboard_outlined),
      title: Text(figure.name),
      subtitle: Text('$pages · $panels · $date'),
      onTap: () => _open(context, ref),
      trailing: PopupMenuButton<_SavedFigureMenu>(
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
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final FigureRecipe recipe = await const FigureLibrary().read(figure.path);
      ref.read(figureComposerProvider.notifier).open(recipe, path: figure.path);
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Failed opening the figure: $e')),
      );
      return;
    }
    // Opened from the composer, go back to it; otherwise open it.
    bool isFromComposer = false;
    navigator.popUntil((route) {
      if (route.settings.name == figureComposerRoute) {
        isFromComposer = true;
        return true;
      }
      return route.isFirst;
    });
    if (!isFromComposer) await openFigureComposer(navigator);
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
          builder: (context) => FigureNameDialog(initialName: figure.name),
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
          builder: (context) => AlertDialog(
            title: Text('Delete ${figure.name}?'),
            content: const Text(
              'Exported files stay. This cannot be undone.',
            ),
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
          ),
        );
        if (delete != true) return;
        await library.delete(figure.path);
    }
    ref.invalidate(savedFiguresProvider);
  }
}
