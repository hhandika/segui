/// Composer for figures with several trees and charts over one or more
/// pages, laid out like the viewers: a top panel with the figure's
/// controls, the page below, and the tray and settings beside it on wide
/// windows or in sheets on phones.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/composer_toolbar.dart';
import 'package:segui/screens/figure_composer/dialogs.dart';
import 'package:segui/screens/figure_composer/export_sheet.dart';
import 'package:segui/screens/figure_composer/figure_tray.dart';
import 'package:segui/screens/figure_composer/inspector.dart';
import 'package:segui/screens/figure_composer/page_canvas.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/keyboard.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// File actions of the composer's header.
enum FigureComposerMenu { save, rename, newFigure, openFile, saveAsFile }

class FigureComposerPage extends ConsumerStatefulWidget {
  const FigureComposerPage({super.key});

  @override
  ConsumerState<FigureComposerPage> createState() => _FigureComposerPageState();
}

class _FigureComposerPageState extends ConsumerState<FigureComposerPage> {
  @override
  Widget build(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    final bool isCompact = !isTabletScreen(context);
    // Whether the tray and settings show beside the page, remembered, or
    // following the window: settings on wide windows, the tray on large.
    final FigureSidePanels sides = ref.watch(figureSidePanelsProvider);
    final FigureSidePanelsNotifier sidePanels =
        ref.read(figureSidePanelsProvider.notifier);
    final bool showTray =
        !isCompact && (sides.tray ?? width >= largeScreenSize);
    final bool showSettings = !isCompact && (sides.settings ?? true);
    final bool hasPanel = ref.watch(
      figureComposerProvider.select((s) => s.selectedPanel != null),
    );
    // Selecting a panel brings its settings back when they were hidden.
    ref.listen(figureComposerProvider.select((s) => s.selected), (_, next) {
      if (next != null &&
          ref.read(figureSidePanelsProvider).settings == false) {
        ref.read(figureSidePanelsProvider.notifier).setSettings(true);
      }
    });
    final bool isPhone = isPhoneScreen(context);
    final Color? background = getSEGULBackgroundColor(context);
    // The figure stays open after leaving, so closing needs no prompt.
    return Scaffold(
      appBar: AppBar(
        title: const Text('Figure Composer'),
        backgroundColor: background,
        actions: [
          IconButton(
            tooltip: 'Guide',
            icon: const Icon(Icons.menu_book_outlined),
            onPressed: () => launchToolGuideUrl(figureGuideUrl),
          ),
          const SizedBox(width: SeguiSpacing.md),
        ],
      ),
      backgroundColor: background,
      body: SafeArea(
        child: FigureComposerShortcuts(
          child: Padding(
            padding: EdgeInsets.all(
              isPhone ? SeguiSpacing.sm : SeguiSpacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isPhone)
                  FigureComposerPhoneHeader(
                    onUndo: ref.read(figureComposerProvider.notifier).undo,
                    onMenu: _onMenu,
                    onExport: _export,
                    onTray: _showTraySheet,
                    onSettings: _showSettingsSheet,
                  )
                else
                  FigureComposerTopPanel(
                    header: FigureComposerHeader(
                      isTrayShown: showTray,
                      isSettingsShown: showSettings,
                      onUndo: ref.read(figureComposerProvider.notifier).undo,
                      onMenu: _onMenu,
                      onExport: _export,
                      onTray: isCompact
                          ? _showTraySheet
                          : () => sidePanels.setTray(!showTray),
                      onSettings: isCompact
                          ? _showSettingsSheet
                          : () => sidePanels.setSettings(!showSettings),
                    ),
                    isPageSettingsShown: showSettings && !hasPanel,
                    onPageSettings: isCompact
                        ? _showPageSheet
                        : () => _togglePageSettings(showSettings, hasPanel),
                  ),
                SizedBox(
                  height:
                      isPhone ? SeguiPanelGap.compact : SeguiPanelGap.regular,
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: SeguiPanelGap.regular,
                    children: [
                      if (showTray) const FigureTrayPanel(),
                      const Expanded(
                        child: OutlinedPanel(child: FigurePageCanvas()),
                      ),
                      if (showSettings) const FigureInspectorPanel(),
                    ],
                  ),
                ),
                // Phones name the figure under the page, as the header has
                // room only for buttons.
                if (isPhone)
                  FigureStatusLine(
                    onRename: () => _onMenu(FigureComposerMenu.rename),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showTraySheet() => showResponsiveSheet<void>(
        context: context,
        builder: (context) => const FigureTraySheet(),
      );

  Future<void> _showSettingsSheet() => showResponsiveSheet<void>(
        context: context,
        builder: (context) => const FigureInspectorSheet(),
      );

  Future<void> _showPageSheet() => showResponsiveSheet<void>(
        context: context,
        builder: (context) => const FigurePageSetupSheet(),
      );

  // Page settings replace a selected panel's, or hide when already shown.
  void _togglePageSettings(bool isShown, bool hasPanel) {
    final FigureSidePanelsNotifier sidePanels =
        ref.read(figureSidePanelsProvider.notifier);
    if (hasPanel) {
      ref.read(figureComposerProvider.notifier).select(null);
      sidePanels.setSettings(true);
    } else {
      sidePanels.setSettings(!isShown);
    }
  }

  Future<void> _onMenu(FigureComposerMenu item) async {
    switch (item) {
      case FigureComposerMenu.save:
        await _save();
      case FigureComposerMenu.rename:
        await _rename();
      case FigureComposerMenu.newFigure:
        if (await _canDiscard()) {
          ref.read(figureComposerProvider.notifier).newFigure();
        }
      case FigureComposerMenu.openFile:
        await _openFile();
      case FigureComposerMenu.saveAsFile:
        await _saveAsFile();
    }
  }

  // Saves into the library, asking for a name when the figure has none.
  Future<void> _save() async {
    final FigureComposerState state = ref.read(figureComposerProvider);
    String? path = state.path;
    if (path == null) {
      final String? name = state.isNamed
          ? state.name
          : await showDialog<String>(
              context: context,
              builder: (context) => FigureNameDialog(initialName: state.name),
            );
      if (name == null) return;
      path = await const FigureLibrary().pathFor(name);
    }
    await _write(path);
  }

  // Renames the figure, moving its file when it is saved in the library.
  Future<void> _rename() async {
    final FigureComposerState state = ref.read(figureComposerProvider);
    final String? name = await showDialog<String>(
      context: context,
      builder: (context) => FigureNameDialog(
        initialName: state.name,
        title: 'Rename figure',
        action: 'Rename',
      ),
    );
    if (name == null || !mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final String? path = state.path;
    const FigureLibrary library = FigureLibrary();
    if (path == null || !await library.contains(path)) {
      composer.rename(name);
      return;
    }
    try {
      final String renamed = await library.rename(path, name);
      if (!mounted) return;
      composer.renamed(renamed);
      ref.invalidate(savedFiguresProvider);
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Failed renaming the figure: $e')),
      );
    }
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

/// The composer's top panel: the header, then the page controls below a
/// divider.
class FigureComposerTopPanel extends StatelessWidget {
  const FigureComposerTopPanel({
    super.key,
    required this.header,
    required this.isPageSettingsShown,
    required this.onPageSettings,
  });

  final Widget header;

  /// Whether the side panel shows the page settings.
  final bool isPageSettingsShown;
  final VoidCallback onPageSettings;

  @override
  Widget build(BuildContext context) {
    final bool isPhone = isPhoneScreen(context);
    return OutlinedPanel(
      key: const ValueKey('figure-top-panel'),
      padding: isPhone
          ? const EdgeInsets.fromLTRB(
              SeguiSpacing.md,
              SeguiSpacing.xxs,
              SeguiSpacing.xxs,
              SeguiSpacing.sm,
            )
          : const EdgeInsets.all(SeguiSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SizedBox(height: isPhone ? SeguiSpacing.xs : SeguiSpacing.md),
          const Divider(height: SeguiStroke.thin),
          SizedBox(height: isPhone ? SeguiSpacing.sm : SeguiSpacing.md),
          FigureComposerToolbar(
            isPageSettingsShown: isPageSettingsShown,
            onPageSettings: onPageSettings,
          ),
        ],
      ),
    );
  }
}

/// Name and summary of the figure, with undo, file actions, the tray and
/// settings, and export.
class FigureComposerHeader extends ConsumerWidget {
  const FigureComposerHeader({
    super.key,
    required this.isTrayShown,
    required this.isSettingsShown,
    required this.onUndo,
    required this.onMenu,
    required this.onExport,
    required this.onTray,
    required this.onSettings,
  });

  /// Whether the tray and settings show beside the page.
  final bool isTrayShown;
  final bool isSettingsShown;
  final VoidCallback onUndo;
  final ValueChanged<FigureComposerMenu> onMenu;
  final VoidCallback onExport;
  final VoidCallback onTray;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final bool isPhone = isPhoneScreen(context);
    final ThemeData theme = Theme.of(context);
    final VisualDensity density = controlDensity(context);
    final bool isEmpty = state.recipe.isEmpty;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FigureNameButton(
                onPressed: () => onMenu(FigureComposerMenu.rename),
              ),
              Text(
                figureSummary(state.recipe),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall!.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Undo',
          visualDensity: density,
          icon: const Icon(Icons.undo),
          onPressed: state.history.isEmpty ? null : onUndo,
        ),
        IconButton(
          tooltip: 'Redo',
          visualDensity: density,
          icon: const Icon(Icons.redo),
          onPressed: state.future.isEmpty
              ? null
              : ref.read(figureComposerProvider.notifier).redo,
        ),
        if (!isPhone)
          IconButton(
            tooltip: 'Save',
            visualDensity: density,
            icon: const Icon(Icons.save_outlined),
            onPressed: isEmpty ? null : () => onMenu(FigureComposerMenu.save),
          ),
        PopupMenuButton<FigureComposerMenu>(
          tooltip: 'More',
          onSelected: onMenu,
          itemBuilder: (context) => [
            // Phones keep Save here to leave the header room.
            if (isPhone)
              PopupMenuItem(
                value: FigureComposerMenu.save,
                enabled: !isEmpty,
                child: const Text('Save'),
              ),
            const PopupMenuItem(
              value: FigureComposerMenu.rename,
              child: Text('Rename…'),
            ),
            const PopupMenuItem(
              value: FigureComposerMenu.newFigure,
              child: Text('New figure'),
            ),
            const PopupMenuItem(
              value: FigureComposerMenu.openFile,
              child: Text('Open file…'),
            ),
            const PopupMenuItem(
              value: FigureComposerMenu.saveAsFile,
              child: Text('Save as file…'),
            ),
          ],
        ),
        SizedBox(
          height: SeguiControlSize.iconMedium,
          child: VerticalDivider(
            width: isPhone ? SeguiSpacing.sm : SeguiSpacing.lg,
          ),
        ),
        IconButton(
          key: const ValueKey('figure-tray-toggle'),
          tooltip: isPhone || !isTrayShown ? 'Show tray' : 'Hide tray',
          visualDensity: density,
          isSelected: isTrayShown,
          icon: const Icon(Icons.add_box_outlined),
          selectedIcon: const Icon(Icons.add_box),
          onPressed: onTray,
        ),
        IconButton(
          key: const ValueKey('figure-settings-toggle'),
          tooltip:
              isPhone || !isSettingsShown ? 'Show settings' : 'Hide settings',
          visualDensity: density,
          isSelected: isSettingsShown,
          icon: const Icon(Icons.tune_rounded),
          onPressed: onSettings,
        ),
        SizedBox(width: isPhone ? SeguiSpacing.xs : SeguiSpacing.md),
        if (isPhone)
          IconButton.filled(
            tooltip: 'Export',
            icon: const Icon(Icons.ios_share_outlined),
            onPressed: isEmpty ? null : onExport,
          )
        else
          FilledButton.icon(
            icon: const Icon(Icons.ios_share_outlined),
            label: const Text('Export'),
            onPressed: isEmpty ? null : onExport,
          ),
      ],
    );
  }
}

/// Phone header, like the tree viewer's: one row of buttons that open the
/// pages, tray, page setup, and settings as sheets, with undo, file
/// actions, and export.
class FigureComposerPhoneHeader extends ConsumerWidget {
  const FigureComposerPhoneHeader({
    super.key,
    required this.onUndo,
    required this.onMenu,
    required this.onExport,
    required this.onTray,
    required this.onSettings,
  });

  final VoidCallback onUndo;
  final ValueChanged<FigureComposerMenu> onMenu;
  final VoidCallback onExport;
  final VoidCallback onTray;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final bool isEmpty = state.recipe.isEmpty;
    final int pages = state.recipe.pages.length;
    return OutlinedPanel(
      key: const ValueKey('figure-top-panel'),
      padding: const EdgeInsets.fromLTRB(
        SeguiSpacing.xs,
        SeguiSpacing.xxs,
        SeguiSpacing.xs,
        SeguiSpacing.xxs,
      ),
      child: Row(
        children: [
          TextButton.icon(
            key: const ValueKey('figure-pages-button'),
            icon: const Icon(Icons.unfold_more_rounded),
            label: Text(
              pages == 1 ? 'Page 1' : 'Page ${state.page + 1} of $pages',
            ),
            onPressed: () => showResponsiveSheet<void>(
              context: context,
              builder: (context) => const FigurePagesSheet(),
            ),
          ),
          // Narrow phones cannot fit every button at full size, so the
          // group shrinks a little instead of overflowing.
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Undo',
                      icon: const Icon(Icons.undo),
                      onPressed: state.history.isEmpty ? null : onUndo,
                    ),
                    IconButton(
                      key: const ValueKey('figure-tray-toggle'),
                      tooltip: 'Tray',
                      icon: const Icon(Icons.add_box_outlined),
                      onPressed: onTray,
                    ),
                    IconButton(
                      key: const ValueKey('figure-page-setup'),
                      tooltip: 'Page settings',
                      icon: const Icon(Icons.crop_portrait_rounded),
                      onPressed: () => showResponsiveSheet<void>(
                        context: context,
                        builder: (context) => const FigurePageSetupSheet(),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('figure-settings-toggle'),
                      tooltip: 'Settings',
                      icon: const Icon(Icons.tune_rounded),
                      onPressed: onSettings,
                    ),
                    PopupMenuButton<FigureComposerMenu>(
                      tooltip: 'More',
                      onSelected: onMenu,
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: FigureComposerMenu.save,
                          enabled: !isEmpty,
                          child: const Text('Save'),
                        ),
                        const PopupMenuItem(
                          value: FigureComposerMenu.rename,
                          child: Text('Rename…'),
                        ),
                        const PopupMenuItem(
                          value: FigureComposerMenu.newFigure,
                          child: Text('New figure'),
                        ),
                        const PopupMenuItem(
                          value: FigureComposerMenu.openFile,
                          child: Text('Open file…'),
                        ),
                        const PopupMenuItem(
                          value: FigureComposerMenu.saveAsFile,
                          child: Text('Save as file…'),
                        ),
                      ],
                    ),
                    IconButton.filled(
                      tooltip: 'Export',
                      icon: const Icon(Icons.ios_share_outlined),
                      onPressed: isEmpty ? null : onExport,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The figure's name with a button that renames it.
class FigureNameButton extends ConsumerWidget {
  const FigureNameButton({
    super.key,
    required this.onPressed,
    this.style,
  });

  final VoidCallback onPressed;

  /// Style of the name; titleSmall when null.
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String name = ref.watch(figureComposerProvider.select((s) => s.name));
    return Row(
      mainAxisSize: MainAxisSize.min,
      // Room between the name and the rename button.
      spacing: SeguiSpacing.sm,
      children: [
        Flexible(
          child: Text(
            name,
            key: const ValueKey('figure-name'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style ?? Theme.of(context).textTheme.titleSmall,
          ),
        ),
        IconButton(
          key: const ValueKey('figure-rename'),
          tooltip: 'Rename',
          visualDensity: VisualDensity.compact,
          iconSize: SeguiControlSize.iconSmall,
          icon: const Icon(Icons.edit_outlined),
          onPressed: onPressed,
        ),
      ],
    );
  }
}

/// Name and summary of the figure under the page on phones.
class FigureStatusLine extends ConsumerWidget {
  const FigureStatusLine({super.key, required this.onRename});

  final VoidCallback onRename;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureRecipe recipe =
        ref.watch(figureComposerProvider.select((s) => s.recipe));
    final ThemeData theme = Theme.of(context);
    return Padding(
      key: const ValueKey('figure-status'),
      padding: const EdgeInsets.only(left: SeguiSpacing.md),
      child: Row(
        children: [
          Flexible(
            child: FigureNameButton(
              onPressed: onRename,
              style: theme.textTheme.labelMedium,
            ),
          ),
          Expanded(
            child: Text(
              figureSummary(recipe),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall!.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Keyboard shortcuts of the composer: Delete removes the selected panel,
/// Escape clears the selection, the primary key with Z, Shift + Z, or Y
/// undoes and redoes, and with 0 fits the page to the window. Text fields
/// keep their own keys.
class FigureComposerShortcuts extends ConsumerStatefulWidget {
  const FigureComposerShortcuts({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<FigureComposerShortcuts> createState() =>
      _FigureComposerShortcutsState();
}

class _FigureComposerShortcutsState
    extends ConsumerState<FigureComposerShortcuts> {
  final FocusNode _focus = FocusNode(debugLabel: 'figure-composer');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A click outside a text field brings the keys back to the composer;
    // a text field clicked takes focus right after.
    return Listener(
      onPointerDown: (_) {
        if (!_isEditingText()) _focus.requestFocus();
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: (node, event) => _onKey(event),
        child: widget.child,
      ),
    );
  }

  bool _isEditingText() {
    final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
    return focused != null &&
        (focused.widget is EditableText ||
            focused.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_isEditingText()) return KeyEventResult.ignored;
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final LogicalKeyboardKey key = event.logicalKey;
    final bool isPrimary = PlatformKeys.isPrimaryPressed;
    final bool isShift = HardwareKeyboard.instance.isShiftPressed;
    if (isPrimary && key == LogicalKeyboardKey.keyZ) {
      isShift ? composer.redo() : composer.undo();
      return KeyEventResult.handled;
    }
    if (isPrimary && key == LogicalKeyboardKey.digit0) {
      ref.read(figureZoomProvider.notifier).fit(FigureFit.window);
      return KeyEventResult.handled;
    }
    if (isPrimary && key == LogicalKeyboardKey.keyY) {
      composer.redo();
      return KeyEventResult.handled;
    }
    final int? selected = ref.read(figureComposerProvider).selected;
    if (key == LogicalKeyboardKey.escape && selected != null) {
      composer.select(null);
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace) &&
        selected != null &&
        ref.read(figureComposerProvider).selectedPanel != null) {
      composer.removePanel(selected);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
}

/// Pages, panels, and page size of [recipe], such as
/// `2 pages · 3 panels · A4 portrait`.
String figureSummary(FigureRecipe recipe) {
  final int pages = recipe.pages.length;
  final int panels = recipe.pages.fold(0, (n, page) => n + page.panels.length);
  final FigureLayout layout = recipe.layout;
  final String size = layout.pageSize == FigurePageSize.custom
      ? '${_mm(layout.customWidthMm)} × ${_mm(layout.customHeightMm)} mm'
      : '${layout.pageSize.label} '
          '${layout.isLandscape ? 'landscape' : 'portrait'}';
  return '$pages ${pages == 1 ? 'page' : 'pages'} · '
      '$panels ${panels == 1 ? 'panel' : 'panels'} · $size';
}

String _mm(double value) =>
    value == value.roundToDouble() ? '${value.round()}' : '$value';
