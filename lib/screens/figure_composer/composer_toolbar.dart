/// Controls in the composer's top panel: pages, the settings toggle, items
/// to add, zoom, and undo and redo.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/figure_composer/dialogs.dart';
import 'package:segui/screens/figure_composer/inspector.dart';
import 'package:segui/screens/figure_composer/page_canvas.dart';
import 'package:segui/screens/figure_composer/shape_icon.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/services/figures/items.dart';
import 'package:segui/services/figures/page_units.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Two rows: the settings toggle, items to add, zoom, and undo and redo on
/// top, and the pages below.
class FigureComposerToolbar extends StatelessWidget {
  const FigureComposerToolbar({
    super.key,
    required this.isSettingsShown,
    required this.onSettings,
  });

  /// Whether the settings show beside the page.
  final bool isSettingsShown;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    // Tools on top, pages below; each row scrolls or wraps on its own.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.sm,
      children: [
        ViewerToolbar(
          key: const ValueKey('figure-tools-row'),
          children: [
            ViewerToolbarGroup(
              isFirst: true,
              label: 'Settings',
              child: IconButton(
                key: const ValueKey('figure-settings-toggle'),
                tooltip: isSettingsShown ? 'Hide settings' : 'Show settings',
                visualDensity: controlDensity(context),
                isSelected: isSettingsShown,
                icon: const Icon(Icons.tune_rounded),
                onPressed: onSettings,
              ),
            ),
            const ViewerToolbarGroup(
              label: 'Add',
              child: FigureAddControls(),
            ),
            const ViewerToolbarGroup(
              label: 'Zoom',
              child: FigureZoomControls(),
            ),
            const ViewerToolbarGroup(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [FigureRefreshButton(), FigureUndoControls()],
              ),
            ),
          ],
        ),
        const Divider(height: SeguiStroke.thin),
        const ViewerToolbar(
          key: ValueKey('figure-pages-row'),
          children: [
            ViewerToolbarGroup(
              isFirst: true,
              label: 'Pages',
              child: FigurePagesControl(),
            ),
          ],
        ),
      ],
    );
  }
}

/// Adds text, a line, a shape, an image, or a silhouette to the page: icons in the
/// toolbar, or labeled buttons in a sheet.
class FigureAddControls extends ConsumerWidget {
  const FigureAddControls({super.key, this.isLabeled = false, this.onAdded});

  final bool isLabeled;

  /// Called after an item is added, such as to close a sheet.
  final VoidCallback? onAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    void add(VoidCallback action) {
      action();
      onAdded?.call();
    }

    final bool hasSilhouettes = ref
        .watch(figureComposerProvider.select((s) => s.recipe.hasSilhouettes));
    final List<Widget> buttons = [
      FigureAddButton(
        name: 'Text',
        icon: Icons.title_rounded,
        isLabeled: isLabeled,
        onPressed: () => add(composer.addText),
      ),
      FigureAddButton(
        name: 'Line',
        icon: Icons.horizontal_rule_rounded,
        isLabeled: isLabeled,
        onPressed: () => add(composer.addLine),
      ),
      FigureShapeMenu(
        isLabeled: isLabeled,
        onSelected: (shape) => add(() => composer.addShape(shape)),
      ),
      FigureAddButton(
        name: 'Image',
        icon: Icons.image_outlined,
        isLabeled: isLabeled,
        onPressed: () async {
          if (await pickImageForFigure(context, ref)) onAdded?.call();
        },
      ),
      FigureAddButton(
        name: 'Silhouette',
        icon: Icons.pets_outlined,
        isLabeled: isLabeled,
        onPressed: () async {
          if (await pickSilhouetteForFigure(context, ref)) onAdded?.call();
        },
      ),
      if (hasSilhouettes)
        FigureCreditsMenu(isLabeled: isLabeled, onAdded: onAdded),
    ];
    if (isLabeled) {
      return Wrap(
        key: const ValueKey('figure-add-items'),
        spacing: SeguiSpacing.md,
        runSpacing: SeguiSpacing.md,
        children: buttons,
      );
    }
    return Row(
      key: const ValueKey('figure-add-items'),
      mainAxisSize: MainAxisSize.min,
      children: buttons,
    );
  }
}

/// Adds one kind of item: an icon, or a labeled button.
class FigureAddButton extends StatelessWidget {
  const FigureAddButton({
    super.key,
    required this.name,
    required this.icon,
    required this.isLabeled,
    required this.onPressed,
    this.tooltip,
  });

  final String name;

  /// Names the icon when it does not add [name].
  final String? tooltip;
  final IconData icon;
  final bool isLabeled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ValueKey<String> key = ValueKey('figure-add-${name.toLowerCase()}');
    if (isLabeled) {
      return FilledButton.tonalIcon(
        key: key,
        icon: Icon(icon),
        label: Text(name),
        onPressed: onPressed,
      );
    }
    return IconButton(
      key: key,
      tooltip: tooltip ?? 'Add ${name.toLowerCase()}',
      visualDensity: controlDensity(context),
      icon: Icon(icon),
      onPressed: onPressed,
    );
  }
}

/// The add button of shapes, which opens a menu of them.
class FigureShapeMenu extends StatelessWidget {
  const FigureShapeMenu({
    super.key,
    required this.isLabeled,
    required this.onSelected,
  });

  final bool isLabeled;
  final ValueChanged<FigureShape> onSelected;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: [
        for (final FigureShape shape in FigureShape.values)
          MenuItemButton(
            key: ValueKey('figure-add-shape-${shape.name}'),
            leadingIcon: FigureShapeIcon(shape: shape),
            onPressed: () => onSelected(shape),
            child: Text(shape.label),
          ),
      ],
      builder: (context, menu, child) => FigureAddButton(
        name: 'Shape',
        icon: Icons.category_outlined,
        isLabeled: isLabeled,
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// Adds or copies the credits of the silhouettes in the figure.
class FigureCreditsMenu extends ConsumerWidget {
  const FigureCreditsMenu({super.key, required this.isLabeled, this.onAdded});

  final bool isLabeled;
  final VoidCallback? onAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          key: const ValueKey('figure-credits-add'),
          leadingIcon: const Icon(Icons.notes_rounded),
          onPressed: () {
            if (addFigureCredits(context, ref)) onAdded?.call();
          },
          child: const Text('Add credits'),
        ),
        MenuItemButton(
          key: const ValueKey('figure-credits-copy'),
          leadingIcon: const Icon(Icons.copy_rounded),
          onPressed: () => copyFigureCredits(context, ref),
          child: const Text('Copy credits'),
        ),
      ],
      builder: (context, menu, child) => FigureAddButton(
        name: 'Credits',
        tooltip: 'Silhouette credits',
        icon: Icons.copyright_rounded,
        isLabeled: isLabeled,
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// Reads changed source files again.
class FigureRefreshButton extends ConsumerWidget {
  const FigureRefreshButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isEmpty =
        ref.watch(figureComposerProvider.select((s) => s.recipe.isEmpty));
    return IconButton(
      key: const ValueKey('figure-refresh'),
      tooltip: 'Refresh',
      visualDensity: controlDensity(context),
      icon: const Icon(Icons.refresh_rounded),
      onPressed: isEmpty ? null : () => refreshFigure(context, ref),
    );
  }
}

/// Undo and redo buttons.
class FigureUndoControls extends ConsumerWidget {
  const FigureUndoControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (bool canUndo, bool canRedo) = ref.watch(
      figureComposerProvider
          .select((s) => (s.history.isNotEmpty, s.future.isNotEmpty)),
    );
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final VisualDensity density = controlDensity(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Undo',
          visualDensity: density,
          icon: const Icon(Icons.undo),
          onPressed: canUndo ? composer.undo : null,
        ),
        IconButton(
          tooltip: 'Redo',
          visualDensity: density,
          icon: const Icon(Icons.redo),
          onPressed: canRedo ? composer.redo : null,
        ),
      ],
    );
  }
}

/// Page tabs, with buttons that add a page and remove the current one.
class FigurePagesControl extends ConsumerWidget {
  const FigurePagesControl({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final int pages = state.recipe.pages.length;
    return Wrap(
      key: const ValueKey('figure-page-tabs'),
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (int i = 0; i < pages; i++)
          FigurePageChip(index: i, isSelected: i == state.page),
        IconButton(
          tooltip: 'Add page',
          visualDensity: controlDensity(context),
          icon: const Icon(Icons.add),
          onPressed: composer.addPage,
        ),
        if (pages > 1)
          IconButton(
            tooltip: 'Remove page ${state.page + 1}',
            visualDensity: controlDensity(context),
            icon: const Icon(Icons.delete_outline),
            onPressed: () => removeFigurePage(context, ref, state.page),
          ),
      ],
    );
  }
}

/// Paper with its size in millimeters and pixels, the dpi of the pixels, and
/// the width and height of a custom page in either unit.
class FigurePageSizeControl extends ConsumerWidget {
  const FigurePageSizeControl({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureLayout layout =
        ref.watch(figureComposerProvider.select((s) => s.currentLayout));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final (double, double) sizeMm =
        ref.watch(figureComposerProvider.select((s) => s.pageSizeMm));
    final FigurePageUnits units = ref.watch(figurePageUnitsProvider);
    final bool isCustom = layout.pageSize == FigurePageSize.custom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        DropdownButtonFormField<FigurePageSize>(
          key: ValueKey('figure-paper-${layout.pageSize}'),
          isExpanded: true,
          initialValue: layout.pageSize,
          decoration: InputDecoration(
            labelText: 'Page size',
            helperText: units.sizeLabel(sizeMm),
          ),
          items: [
            for (final FigurePageSize size in FigurePageSize.values)
              DropdownMenuItem(value: size, child: Text(size.label)),
          ],
          onChanged: (size) {
            if (size == null) return;
            composer.setLayout(layout.withPageSize(
              size,
              drawnMm: ref.read(figureComposerProvider).pageSizeMm,
            ));
          },
        ),
        Row(
          spacing: SeguiSpacing.md,
          children: [
            if (isCustom)
              SegmentedButton<FigureSizeUnit>(
                key: const ValueKey('figure-size-unit'),
                showSelectedIcon: false,
                style: ButtonStyle(visualDensity: controlDensity(context)),
                segments: [
                  for (final FigureSizeUnit unit in FigureSizeUnit.values)
                    ButtonSegment(value: unit, label: Text(unit.label)),
                ],
                selected: {units.unit},
                onSelectionChanged: (picked) => ref
                    .read(figurePageUnitsProvider.notifier)
                    .setUnit(picked.first),
              ),
            Expanded(
              child: FigureNumberField(
                key: const ValueKey('figure-size-dpi'),
                label: 'DPI',
                value: units.dpi.toDouble(),
                min: figureMinDpi.toDouble(),
                max: figureMaxDpi.toDouble(),
                onChanged: (dpi) => ref
                    .read(figurePageUnitsProvider.notifier)
                    .setDpi(dpi.round()),
              ),
            ),
          ],
        ),
        if (isCustom)
          Row(
            spacing: SeguiSpacing.md,
            children: [
              Expanded(
                child: FigureNumberField(
                  key: const ValueKey('figure-custom-width'),
                  label: 'Width (${units.unit.label})',
                  value: units.fromMm(layout.customWidthMm),
                  min: units.fromMm(figureMinPageMm),
                  max: units.fromMm(figureMaxPageMm),
                  onChanged: (width) => composer.setLayout(
                    layout.withCustomSize(widthMm: units.toMm(width)),
                  ),
                ),
              ),
              Expanded(
                child: FigureNumberField(
                  key: const ValueKey('figure-custom-height'),
                  label: 'Height (${units.unit.label})',
                  value: units.fromMm(layout.customHeightMm),
                  min: units.fromMm(figureMinPageMm),
                  max: units.fromMm(figureMaxPageMm),
                  onChanged: (height) => composer.setLayout(
                    layout.withCustomSize(heightMm: units.toMm(height)),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Portrait or landscape pages.
class FigureOrientationControl extends ConsumerWidget {
  const FigureOrientationControl({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureLayout layout =
        ref.watch(figureComposerProvider.select((s) => s.currentLayout));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return Align(
      alignment: Alignment.centerLeft,
      child: SegmentedButton<bool>(
        key: const ValueKey('figure-orientation'),
        showSelectedIcon: false,
        style: ButtonStyle(visualDensity: controlDensity(context)),
        segments: const [
          ButtonSegment(
            value: false,
            icon: Icon(Icons.crop_portrait_rounded),
            label: Text('Portrait'),
          ),
          ButtonSegment(
            value: true,
            icon: Icon(Icons.crop_landscape_rounded),
            label: Text('Landscape'),
          ),
        ],
        selected: {layout.isLandscape},
        onSelectionChanged: (values) =>
            composer.setLayout(layout.withOrientation(values.first)),
      ),
    );
  }
}

/// Columns and rows of the page grid.
class FigureGridControl extends ConsumerWidget {
  const FigureGridControl({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigurePage page =
        ref.watch(figureComposerProvider.select((s) => s.currentPage));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return Wrap(
      spacing: SeguiSpacing.md,
      runSpacing: SeguiSpacing.md,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FigureCompactStepper(
          label: 'Columns',
          value: page.columns,
          min: 1,
          max: 6,
          onChanged: (value) => composer.setGrid(columns: value),
        ),
        FigureCompactStepper(
          label: 'Rows',
          value: page.rows,
          min: 1,
          max: 8,
          onChanged: (value) => composer.setGrid(rows: value),
        ),
      ],
    );
  }
}

/// A labeled whole number with minus and plus buttons, sized to its
/// content for toolbars.
class FigureCompactStepper extends StatelessWidget {
  const FigureCompactStepper({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final VisualDensity density = controlDensity(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        IconButton(
          tooltip: 'Fewer ${label.toLowerCase()}',
          visualDensity: density,
          icon: const Icon(Icons.remove),
          onPressed: value > min ? () => onChanged(value - 1) : null,
        ),
        Text('$value', key: ValueKey('figure-$label-value')),
        IconButton(
          tooltip: 'More ${label.toLowerCase()}',
          visualDensity: density,
          icon: const Icon(Icons.add),
          onPressed: value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }
}

/// Pages of the figure in a sheet on phones: tap one to show it, or add
/// and remove pages.
class FigurePagesSheet extends ConsumerWidget {
  const FigurePagesSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final List<FigurePage> pages = state.recipe.pages;
    return SheetContent(
      title: 'Pages',
      hasDone: true,
      actions: [
        if (pages.length > 1)
          TextButton.icon(
            icon: const Icon(Icons.delete_outline),
            label: Text('Remove page ${state.page + 1}'),
            onPressed: () => removeFigurePage(context, ref, state.page),
          ),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.add),
          label: const Text('Add page'),
          onPressed: composer.addPage,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (int i, FigurePage page) in pages.indexed)
            ListTile(
              key: ValueKey('figure-page-tile-$i'),
              contentPadding: EdgeInsets.zero,
              selected: i == state.page,
              leading: Icon(
                i == state.page
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
              ),
              title: Text('Page ${i + 1}'),
              subtitle: Text(
                '${page.panels.length} '
                '${page.panels.length == 1 ? 'panel' : 'panels'} · '
                '${page.columns} × ${page.rows} grid',
              ),
              onTap: () {
                composer.showPage(i);
                Navigator.of(context).pop();
              },
            ),
        ],
      ),
    );
  }
}
