/// Controls in the composer's top panel: pages, page size, the grid of
/// the current page, and the colorblind view.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/inspector.dart';
import 'package:segui/screens/figure_composer/page_canvas.dart';
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Pages, page size, grid, and view, in groups set apart by dividers.
class FigureComposerToolbar extends StatelessWidget {
  const FigureComposerToolbar({super.key});

  @override
  Widget build(BuildContext context) {
    return const ViewerToolbar(
      children: [
        ViewerToolbarGroup(
          isFirst: true,
          label: 'Pages',
          child: FigurePagesControl(),
        ),
        ViewerToolbarGroup(label: 'Page size', child: FigurePageSizeControl()),
        ViewerToolbarGroup(label: 'Grid', child: FigureGridControl()),
        ViewerToolbarGroup(label: 'View', child: ColorVisionButton()),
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
            onPressed: () => composer.removePage(state.page),
          ),
      ],
    );
  }
}

/// Paper, orientation, and the width and height of a custom page.
class FigurePageSizeControl extends ConsumerWidget {
  const FigurePageSizeControl({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureLayout layout =
        ref.watch(figureComposerProvider.select((s) => s.recipe.layout));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final ButtonStyle style = ButtonStyle(
      visualDensity: controlDensity(context),
    );
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SegmentedButton<FigurePageSize>(
          key: const ValueKey('figure-paper'),
          showSelectedIcon: false,
          style: style,
          segments: [
            for (final FigurePageSize size in FigurePageSize.values)
              ButtonSegment(value: size, label: Text(size.label)),
          ],
          selected: {layout.pageSize},
          onSelectionChanged: (sizes) =>
              composer.setLayout(layout.withPageSize(sizes.first)),
        ),
        SegmentedButton<bool>(
          key: const ValueKey('figure-orientation'),
          showSelectedIcon: false,
          style: style,
          segments: const [
            ButtonSegment(
              value: false,
              icon: Icon(Icons.crop_portrait_rounded),
              tooltip: 'Portrait',
            ),
            ButtonSegment(
              value: true,
              icon: Icon(Icons.crop_landscape_rounded),
              tooltip: 'Landscape',
            ),
          ],
          selected: {layout.isLandscape},
          onSelectionChanged: (values) =>
              composer.setLayout(layout.withOrientation(values.first)),
        ),
        // Width and height wrap as one, so a narrow sheet keeps them on
        // the same line.
        if (layout.pageSize == FigurePageSize.custom)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: SeguiSpacing.sm,
            children: [
              SizedBox(
                width: SeguiControlSize.figureSizeField,
                child: FigureNumberField(
                  key: const ValueKey('figure-custom-width'),
                  label: 'Width (mm)',
                  value: layout.customWidthMm,
                  min: figureMinPageMm,
                  max: figureMaxPageMm,
                  isDense: true,
                  onChanged: (width) =>
                      composer.setLayout(layout.withCustomSize(widthMm: width)),
                ),
              ),
              SizedBox(
                width: SeguiControlSize.figureSizeField,
                child: FigureNumberField(
                  key: const ValueKey('figure-custom-height'),
                  label: 'Height (mm)',
                  value: layout.customHeightMm,
                  min: figureMinPageMm,
                  max: figureMaxPageMm,
                  isDense: true,
                  onChanged: (height) => composer
                      .setLayout(layout.withCustomSize(heightMm: height)),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Columns and rows of the current page.
class FigureGridControl extends ConsumerWidget {
  const FigureGridControl({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigurePage page =
        ref.watch(figureComposerProvider.select((s) => s.currentPage));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return Wrap(
      spacing: SeguiSpacing.md,
      runSpacing: SeguiSpacing.xs,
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
            onPressed: () => composer.removePage(state.page),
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

/// Page size, the grid of the current page, and the colorblind view in a
/// sheet on phones.
class FigurePageSetupSheet extends StatelessWidget {
  const FigurePageSetupSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return const SheetContent(
      title: 'Page',
      hasDone: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ViewerSectionHeading('Page size', isFirst: true),
          SizedBox(height: SeguiSpacing.sm),
          FigurePageSizeControl(),
          SizedBox(height: SeguiSpacing.sm),
          ViewerSectionHeading('Grid'),
          FigureGridControl(),
          ViewerSectionHeading('View'),
          ColorVisionTile(),
        ],
      ),
    );
  }
}
