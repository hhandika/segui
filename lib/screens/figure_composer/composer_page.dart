/// Full-screen composer for figures with several trees and charts over one
/// or more pages.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/export_sheet.dart';
import 'package:segui/screens/figure_composer/figure_tray.dart';
import 'package:segui/screens/figure_composer/inspector.dart';
import 'package:segui/screens/figure_composer/page_canvas.dart';
import 'package:segui/screens/figure_composer/saved_figures_page.dart';
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Menu actions of the composer.
enum _ComposerMenu { newFigure, openFile, saveAsFile }

class FigureComposerPage extends ConsumerStatefulWidget {
  const FigureComposerPage({super.key});

  @override
  ConsumerState<FigureComposerPage> createState() => _FigureComposerPageState();
}

class _FigureComposerPageState extends ConsumerState<FigureComposerPage> {
  @override
  Widget build(BuildContext context) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final bool isWide = MediaQuery.sizeOf(context).width >= expandedScreenSize;
    final bool isPhone = isPhoneScreen(context);
    // The figure stays open after leaving, so closing needs no prompt.
    return Scaffold(
      appBar: AppBar(
        title: Text(state.isDirty ? '${state.name} •' : state.name),
        actions: [
          IconButton(
            tooltip: 'Undo',
            icon: const Icon(Icons.undo),
            onPressed: state.history.isEmpty ? null : composer.undo,
          ),
          IconButton(
            tooltip: 'Saved figures',
            icon: const Icon(Icons.collections_bookmark_outlined),
            onPressed: _openLibrary,
          ),
          IconButton(
            tooltip: 'Save',
            icon: const Icon(Icons.save_outlined),
            onPressed: state.recipe.isEmpty ? null : _save,
          ),
          PopupMenuButton<_ComposerMenu>(
            onSelected: _onMenu,
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _ComposerMenu.newFigure,
                child: Text('New figure'),
              ),
              PopupMenuItem(
                value: _ComposerMenu.openFile,
                child: Text('Open file…'),
              ),
              PopupMenuItem(
                value: _ComposerMenu.saveAsFile,
                child: Text('Save as file…'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SeguiSpacing.md),
            child: isPhone
                ? IconButton.filled(
                    tooltip: 'Export',
                    icon: const Icon(Icons.ios_share_outlined),
                    onPressed: state.recipe.isEmpty ? null : _export,
                  )
                : FilledButton.icon(
                    icon: const Icon(Icons.ios_share_outlined),
                    label: const Text('Export'),
                    onPressed: state.recipe.isEmpty ? null : _export,
                  ),
          ),
        ],
      ),
      body: SafeArea(
        child: isWide
            ? const Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: SeguiContentWidth.figureTray,
                    child: FigureTrayList(),
                  ),
                  VerticalDivider(width: SeguiStroke.thin),
                  Expanded(child: FigureWorkspace()),
                  VerticalDivider(width: SeguiStroke.thin),
                  SizedBox(
                    width: SeguiContentWidth.panel,
                    child: FigureInspector(),
                  ),
                ],
              )
            : const FigureWorkspace(),
      ),
      bottomNavigationBar: isWide ? null : const ComposerBottomBar(),
    );
  }

  Future<void> _onMenu(_ComposerMenu item) async {
    switch (item) {
      case _ComposerMenu.newFigure:
        if (await _canDiscard()) {
          ref.read(figureComposerProvider.notifier).newFigure();
        }
      case _ComposerMenu.openFile:
        await _openFile();
      case _ComposerMenu.saveAsFile:
        await _saveAsFile();
    }
  }

  // Saves into the library, asking for a name the first time.
  Future<void> _save() async {
    final FigureComposerState state = ref.read(figureComposerProvider);
    String? path = state.path;
    if (path == null) {
      final String? name = await showDialog<String>(
        context: context,
        builder: (context) => FigureNameDialog(initialName: state.name),
      );
      if (name == null) return;
      path = await const FigureLibrary().pathFor(name);
    }
    await _write(path);
  }

  Future<void> _saveAsFile() async {
    final String name = ref.read(figureComposerProvider).name;
    final String? path = await pickFigureRecipeSaveLocation(name);
    if (path != null) await _write(path);
  }

  Future<void> _write(String path) async {
    final FigureRecipe recipe = ref.read(figureComposerProvider).recipe;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String? error = await const FigureLibrary().write(path, recipe);
    if (!mounted) return;
    if (error == null) {
      ref.read(figureComposerProvider.notifier).markSaved(path);
      ref.invalidate(savedFiguresProvider);
    }
    messenger.showSnackBar(SnackBar(
      content: Text(error == null
          ? 'Saved ${figureRecipeName(path)}'
          : 'Failed saving: $error'),
    ));
  }

  Future<void> _openFile() async {
    if (!await _canDiscard()) return;
    final String? path = await pickFigureRecipeToOpen();
    if (path == null || !mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final FigureRecipe recipe = await const FigureLibrary().read(path);
      ref.read(figureComposerProvider.notifier).open(recipe, path: path);
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Failed opening the figure: $e')),
      );
    }
  }

  Future<void> _openLibrary() async {
    if (!await _canDiscard() || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => const SavedFiguresPage(),
    ));
  }

  Future<void> _export() async {
    final FigureExportOptions? options = await showComposerExportSheet(
      context,
    );
    if (options == null || !mounted) return;
    final FigureComposerState state = ref.read(figureComposerProvider);
    final String? path = await pickFigureSaveLocation(
      suggestedName:
          '${safeFigureName(state.name)}.${figureFormatExtensions[options.format]!}',
      format: options.format,
    );
    if (path == null || !mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String recipe = state.recipe.encode();
    await runFigureExport(messenger, path, (exportId) async {
      final ({List<String> paths, String? error}) result =
          await exportComposedFigure(recipe, path, options, exportId: exportId);
      return (
        path: result.paths.isEmpty ? path : result.paths.first,
        error: result.error,
      );
    });
  }

  // Asks before dropping unsaved edits.
  Future<bool> _canDiscard() async {
    if (!ref.read(figureComposerProvider).isDirty) return true;
    final bool? discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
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
      ),
    );
    return discard ?? false;
  }
}

/// Page tabs above the page canvas.
class FigureWorkspace extends StatelessWidget {
  const FigureWorkspace({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        FigurePageTabs(),
        Divider(height: SeguiStroke.thin),
        Expanded(child: FigurePageCanvas()),
      ],
    );
  }
}

/// Tray and settings buttons on phones and narrow windows.
class ComposerBottomBar extends StatelessWidget {
  const ComposerBottomBar({super.key});

  @override
  Widget build(BuildContext context) {
    return BottomAppBar(
      child: Row(
        children: [
          TextButton.icon(
            icon: const Icon(Icons.add_box_outlined),
            label: const Text('Add'),
            onPressed: () => _showSheet(
              context,
              (close) => FigureTrayList(onAdded: close),
            ),
          ),
          const Spacer(),
          TextButton.icon(
            icon: const Icon(Icons.tune),
            label: const Text('Layout'),
            onPressed: () =>
                _showSheet(context, (_) => const FigureInspector()),
          ),
        ],
      ),
    );
  }

  void _showSheet(
    BuildContext context,
    Widget Function(VoidCallback close) child,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: child(() => Navigator.of(context).pop()),
        ),
      ),
    );
  }
}

/// Asks for the name of a figure to save.
class FigureNameDialog extends StatefulWidget {
  const FigureNameDialog({super.key, required this.initialName});

  final String initialName;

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
      title: const Text('Save figure'),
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
        FilledButton(onPressed: _done, child: const Text('Save')),
      ],
    );
  }

  void _done() {
    final String name = _name.text.trim();
    Navigator.of(context).pop(name.isEmpty ? null : name);
  }
}
