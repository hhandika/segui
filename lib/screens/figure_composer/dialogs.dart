/// Dialogs of the figure composer: naming a figure and dropping unsaved
/// edits.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/providers/figure_composer.dart';

/// Asks before dropping unsaved edits of the open figure. Returns whether
/// the figure can be replaced.
Future<bool> canDiscardFigure(BuildContext context, WidgetRef ref) async {
  if (!ref.read(figureComposerProvider).isDirty) return true;
  final bool? discard = await showDialog<bool>(
    context: context,
    builder: (context) => const FigureDiscardDialog(),
  );
  return discard ?? false;
}

/// Removes [page] of the open figure, asking first when it has panels.
Future<void> removeFigurePage(
  BuildContext context,
  WidgetRef ref,
  int page,
) async {
  final FigureComposerState state = ref.read(figureComposerProvider);
  if (page >= state.recipe.pages.length) return;
  final int panels = state.recipe.pages[page].panels.length;
  if (panels > 0) {
    final bool? remove = await showDialog<bool>(
      context: context,
      builder: (context) => FigureRemovePageDialog(page: page, panels: panels),
    );
    if (remove != true) return;
  }
  ref.read(figureComposerProvider.notifier).removePage(page);
}

/// Asks before removing a page with panels.
class FigureRemovePageDialog extends StatelessWidget {
  const FigureRemovePageDialog({
    super.key,
    required this.page,
    required this.panels,
  });

  /// Index of the page.
  final int page;
  final int panels;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Remove page ${page + 1}?'),
      content: Text(
        'Its $panels ${panels == 1 ? 'panel goes' : 'panels go'} too. '
        'Undo brings them back.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('figure-remove-page-confirm'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Remove'),
        ),
      ],
    );
  }
}

/// Asks whether to drop the unsaved edits of the open figure.
class FigureDiscardDialog extends StatelessWidget {
  const FigureDiscardDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Discard changes?'),
      content: const Text('This figure has unsaved changes.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Keep editing'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Discard'),
        ),
      ],
    );
  }
}

/// Asks for the name of a figure, to save or rename it.
class FigureNameDialog extends StatefulWidget {
  const FigureNameDialog({
    super.key,
    required this.initialName,
    this.title = 'Save figure',
    this.action = 'Save',
  });

  final String initialName;
  final String title;

  /// Label of the button that accepts the name.
  final String action;

  @override
  State<FigureNameDialog> createState() => _FigureNameDialogState();
}

class _FigureNameDialogState extends State<FigureNameDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _name,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Name'),
        onSubmitted: (_) => _done(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _done, child: Text(widget.action)),
      ],
    );
  }

  void _done() {
    final String name = _name.text.trim();
    Navigator.of(context).pop(name.isEmpty ? null : name);
  }
}
