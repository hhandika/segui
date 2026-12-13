/// Composer for figures with several trees and charts over one or more
/// pages.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/export_sheet.dart';
import 'package:segui/screens/figure_composer/figure_tray.dart';
import 'package:segui/screens/figure_composer/inspector.dart';
import 'package:segui/screens/figure_composer/page_canvas.dart';
import 'package:segui/screens/figure_composer/dialogs.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Menu actions of the composer.
enum _ComposerMenu { newFigure, openFile, saveAsFile }

/// Composer laid out like the Viewer: tray and saved figures in the side
/// panel, and the page with its toolbar and settings beside it.
class FigureComposerPage extends StatelessWidget {
  const FigureComposerPage({super.key});

  @override
  Widget build(BuildContext context) {
    // The figure stays open after leaving, so closing needs no prompt.
    return const PanelPage(
      title: 'Figure Composer',
      sidePanel: FigureComposerSidePanel(),
      body: FigureComposerWorkspace(),
    );
  }
}

/// Header, toolbar, page, and settings of the composer.
class FigureComposerWorkspace extends StatelessWidget {
  const FigureComposerWorkspace({super.key});

  @override
  Widget build(BuildContext context) {
    final bool isCompact = PanelPageScope.isCompactOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          title: 'Compose Figure',
          description: 'Arrange trees and charts into figures',
          guideUrl: figureGuideUrl,
          // The page spans the width, so the header starts where it does.
          maxWidth: double.infinity,
        ),
        Expanded(
          child: Padding(
            // As wide as the page allows, so the figure page gets room.
            padding: EdgeInsets.fromLTRB(
              isCompact ? SeguiSpacing.md : SeguiSpacing.xxxl,
              SeguiSpacing.md,
              isCompact ? SeguiSpacing.md : SeguiSpacing.xxxl,
              isCompact ? SeguiSpacing.md : SeguiSpacing.xxl,
            ),
            child: LayoutBuilder(builder: (context, constraints) {
              final bool hasInspector = !isCompact &&
                  constraints.maxWidth >= SeguiContentWidth.figureCanvasMin;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FigureComposerToolbar(
                    hasTray: isCompact,
                    hasSettings: !hasInspector,
                  ),
                  const SizedBox(height: SeguiSpacing.md),
                  Expanded(
                    child: OutlinedPanel(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Expanded(child: FigureWorkspace()),
                          if (hasInspector) const FigureInspectorPanel(),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ],
    );
  }
}

/// Figure, page, and export controls above the page.
class FigureComposerToolbar extends ConsumerStatefulWidget {
  const FigureComposerToolbar({
    super.key,
    required this.hasTray,
    required this.hasSettings,
  });

  /// Shows a Tray button, for pages without the side panel.
  final bool hasTray;

  /// Shows a Settings button, for pages without the settings panel.
  final bool hasSettings;

  @override
  ConsumerState<FigureComposerToolbar> createState() =>
      _FigureComposerToolbarState();
}

class _FigureComposerToolbarState extends ConsumerState<FigureComposerToolbar> {
  @override
  Widget build(BuildContext context) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final bool isPhone = isPhoneScreen(context);
    final TextTheme text = Theme.of(context).textTheme;
    final Widget name = Text(
      state.isDirty ? '${state.name} •' : state.name,
      key: const ValueKey('figure-name'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: text.titleSmall,
    );
    final List<Widget> fileButtons = [
      IconButton(
        tooltip: 'Undo',
        icon: const Icon(Icons.undo),
        onPressed: state.history.isEmpty ? null : composer.undo,
      ),
      IconButton(
        tooltip: 'Save',
        icon: const Icon(Icons.save_outlined),
        onPressed: state.recipe.isEmpty ? null : _save,
      ),
      PopupMenuButton<_ComposerMenu>(
        tooltip: 'More',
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
    ];
    final List<Widget> panelButtons = [
      if (widget.hasTray)
        OutlinedButton.icon(
          icon: const Icon(Icons.add_box_outlined),
          label: const Text('Tray'),
          onPressed: () => showResponsiveSheet<void>(
            context: context,
            builder: (context) => const FigureTraySheet(),
          ),
        ),
      if (widget.hasSettings)
        OutlinedButton.icon(
          icon: const Icon(Icons.tune),
          label: const Text('Settings'),
          onPressed: () => showResponsiveSheet<void>(
            context: context,
            builder: (context) => const FigureInspectorSheet(),
          ),
        ),
    ];
    final VoidCallback? onExport = state.recipe.isEmpty ? null : _export;
    // Phones stack the controls in two rows, so Export stays in view.
    if (isPhone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SeguiSpacing.xs,
        children: [
          Row(
            children: [
              Expanded(child: name),
              ...fileButtons,
              IconButton.filled(
                tooltip: 'Export',
                icon: const Icon(Icons.ios_share_outlined),
                onPressed: onExport,
              ),
            ],
          ),
          if (panelButtons.isNotEmpty)
            Row(spacing: SeguiSpacing.sm, children: panelButtons),
        ],
      );
    }
    return ViewerToolbar(
      children: [
        ViewerToolbarGroup(
          isFirst: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: SeguiContentWidth.figureName,
                ),
                child: name,
              ),
              ...fileButtons,
            ],
          ),
        ),
        if (panelButtons.isNotEmpty)
          ViewerToolbarGroup(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: SeguiSpacing.sm,
              children: panelButtons,
            ),
          ),
        ViewerToolbarGroup(
          child: FilledButton.icon(
            icon: const Icon(Icons.ios_share_outlined),
            label: const Text('Export'),
            onPressed: onExport,
          ),
        ),
      ],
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

  Future<bool> _canDiscard() => canDiscardFigure(context, ref);
}

/// Page tabs above the page canvas.
class FigureWorkspace extends StatelessWidget {
  const FigureWorkspace({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FigurePageTabs(),
        Divider(height: SeguiStroke.thin),
        Expanded(child: FigurePageCanvas()),
      ],
    );
  }
}
