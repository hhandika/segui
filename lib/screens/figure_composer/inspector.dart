/// Settings of the selected panel, or of the pages when none is selected.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/figure_composer/composer_toolbar.dart';
import 'package:segui/screens/figure_composer/page_canvas.dart';
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/figure_background.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/design_tokens.dart';

/// Settings beside the page on wide windows.
class FigureInspectorPanel extends StatelessWidget {
  const FigureInspectorPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return OutlinedPanel(
      width: SeguiContentWidth.panel,
      child: ListView(
        key: const ValueKey('figure-settings-panel'),
        padding: const EdgeInsets.all(SeguiSpacing.lg),
        children: const [FigureInspector()],
      ),
    );
  }
}

/// Settings in a bottom sheet on phones, or a dialog on narrow windows.
class FigureInspectorSheet extends ConsumerWidget {
  const FigureInspectorSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool hasPanel = ref.watch(
      figureComposerProvider.select((s) => s.selectedPanel != null),
    );
    return SheetContent(
      title: hasPanel ? 'Panel' : 'Page',
      hasDone: true,
      child: const FigureInspector(),
    );
  }
}

/// Settings of the selected panel, or of the pages when none is selected.
class FigureInspector extends ConsumerWidget {
  const FigureInspector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool hasPanel = ref.watch(
      figureComposerProvider.select((s) => s.selectedPanel != null),
    );
    return hasPanel ? const FigurePanelSettings() : const FigurePageSettings();
  }
}

/// Page settings in a sheet on phones and narrow windows, with the
/// colorblind view and zoom.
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
          FigurePageSettings(),
          ViewerSectionHeading('View'),
          ColorVisionTile(),
          ViewerSectionHeading('Zoom'),
          Align(
            alignment: Alignment.centerLeft,
            child: FigureZoomControls(),
          ),
        ],
      ),
    );
  }
}

/// Page size, the grid of the current page, then spacing, labels, and
/// colors of every page.
class FigurePageSettings extends ConsumerWidget {
  const FigurePageSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const Column(
      key: ValueKey('figure-page-settings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ViewerSectionHeading(
          'Page size',
          isFirst: true,
          description: 'All pages',
        ),
        SizedBox(height: SeguiSpacing.sm),
        FigurePageSizeControl(),
        SizedBox(height: SeguiSpacing.sm),
        ViewerSectionHeading('Orientation'),
        SizedBox(height: SeguiSpacing.sm),
        FigureOrientationControl(),
        SizedBox(height: SeguiSpacing.sm),
        FigureSpacingSettings(),
        FigureLabelSettings(),
        FigureColorSettings(),
        FigureOwnPageSettings(),
      ],
    );
  }
}

/// The selected panel: its title, caption, span, page, and source file.
class FigurePanelSettings extends ConsumerWidget {
  const FigurePanelSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final FigurePanel panel = state.selectedPanel!;
    final int index = state.selected!;
    final FigureSource? source = state.recipe.sources[panel.source];
    final FigureSourceStatus? status = ref
        .watch(figureSourceStatusProvider)
        .whenOrNull(data: (statuses) => statuses[panel.source]);
    final int pages = state.recipe.pages.length;
    final String? title = panel.title?.trim();
    return Column(
      key: const ValueKey('figure-panel-settings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.md,
      children: [
        ViewerSectionHeading(
          title == null || title.isEmpty ? source?.name ?? 'Panel' : title,
          isFirst: true,
        ),
        FigureTextField(
          key: ValueKey('panel-title-${state.page}-$index'),
          label: 'Title',
          value: panel.title ?? '',
          onChanged: (text) =>
              composer.updatePanel((p) => p.copyWith(title: () => text)),
        ),
        FigureTextField(
          key: ValueKey('caption-${state.page}-$index'),
          label: 'Caption',
          value: panel.caption ?? '',
          onChanged: (text) =>
              composer.updatePanel((p) => p.copyWith(caption: () => text)),
        ),
        SwitchListTile(
          key: ValueKey('panel-label-${state.page}-$index'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Show label'),
          value: !panel.hideLabel,
          onChanged: (show) =>
              composer.updatePanel((p) => p.copyWith(hideLabel: !show)),
        ),
        if (!panel.hideLabel)
          FigureTextField(
            key: ValueKey('panel-own-label-${state.page}-$index'),
            label: 'Label',
            hint: 'Automatic',
            value: panel.label ?? '',
            onChanged: (text) =>
                composer.updatePanel((p) => p.copyWith(label: () => text)),
          ),
        FigureStepper(
          label: 'Columns spanned',
          value: panel.colSpan,
          min: 1,
          max: state.currentPage.columns,
          onChanged: (value) =>
              composer.updatePanel((p) => p.copyWith(colSpan: value)),
        ),
        FigureStepper(
          label: 'Rows spanned',
          value: panel.rowSpan,
          min: 1,
          max: 8,
          onChanged: (value) =>
              composer.updatePanel((p) => p.copyWith(rowSpan: value)),
        ),
        DropdownButtonFormField<int>(
          key: ValueKey('panel-page-${state.page}-$index'),
          initialValue: state.page,
          decoration: const InputDecoration(labelText: 'Page'),
          items: [
            for (int i = 0; i <= pages; i++)
              DropdownMenuItem(
                value: i,
                child: Text(i == pages ? 'New page' : 'Page ${i + 1}'),
              ),
          ],
          onChanged: (page) {
            if (page != null) composer.movePanelToPage(index, page);
          },
        ),
        if (status == FigureSourceStatus.changed ||
            status == FigureSourceStatus.missing)
          FigureSourceWarning(
            id: panel.source,
            isMissing: status == FigureSourceStatus.missing,
          ),
        Wrap(
          spacing: SeguiSpacing.sm,
          runSpacing: SeguiSpacing.xs,
          children: [
            if (source != null)
              TextButton.icon(
                key: const ValueKey('figure-edit-in-viewer'),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('Edit in viewer'),
                onPressed: status == FigureSourceStatus.missing
                    ? null
                    : () => editFigurePanelInViewer(
                          context,
                          ref,
                          page: state.page,
                          index: index,
                          source: source,
                        ),
              ),
            TextButton.icon(
              icon: const Icon(Icons.delete_outline),
              label: const Text('Remove panel'),
              onPressed: () => composer.removePanel(index),
            ),
          ],
        ),
      ],
    );
  }
}

/// A changed or missing source file, with a button to pick it again.
class FigureSourceWarning extends ConsumerWidget {
  const FigureSourceWarning({
    super.key,
    required this.id,
    required this.isMissing,
  });

  final String id;
  final bool isMissing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Card.filled(
      color: colors.errorContainer,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(SeguiSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: SeguiSpacing.sm,
          children: [
            Text(
              isMissing
                  ? 'Source file not found.'
                  : 'Source file changed since this panel was added.',
              style: TextStyle(color: colors.onErrorContainer),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.link),
              label: const Text('Relink file'),
              onPressed: () => _relink(ref),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _relink(WidgetRef ref) async {
    final FigureSource? source =
        ref.read(figureComposerProvider).recipe.sources[id];
    if (source == null) return;
    final FigureSource? relinked = await relinkFigureSource(source);
    if (relinked == null || !ref.context.mounted) return;
    ref.read(figureComposerProvider.notifier).replaceSource(id, relinked);
  }
}

/// Margin around the page and the gap between panels.
class FigureSpacingSettings extends ConsumerWidget {
  const FigureSpacingSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureLayout layout =
        ref.watch(figureComposerProvider.select((s) => s.recipe.layout));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.md,
      children: [
        const ViewerSectionHeading('Spacing'),
        Row(
          spacing: SeguiSpacing.md,
          children: [
            Expanded(
              child: FigureNumberField(
                label: 'Margin (mm)',
                value: layout.marginMm,
                onChanged: (v) =>
                    composer.setLayout(layout.copyWith(marginMm: v)),
              ),
            ),
            Expanded(
              child: FigureNumberField(
                label: 'Gap (mm)',
                value: layout.columnGutterMm,
                onChanged: (v) => composer.setLayout(
                  layout.copyWith(columnGutterMm: v, rowGutterMm: v),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The current page alone: its grid, and a switch that overrides the
/// margin and background of every page for it.
class FigureOwnPageSettings extends ConsumerWidget {
  const FigureOwnPageSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final FigurePage page = state.currentPage;
    final bool isOverridden = page.marginMm != null || page.background != null;
    return Column(
      key: const ValueKey('figure-this-page-settings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.sm,
      children: [
        ViewerSectionHeading(
          'Page ${state.page + 1}',
          description: 'This page only',
        ),
        const Text('Grid'),
        const FigureGridControl(),
        SwitchListTile(
          key: const ValueKey('figure-page-override-switch'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Override page settings'),
          value: isOverridden,
          // Turning it on starts from the settings of every page; off
          // drops this page's own.
          onChanged: (on) => composer.updatePage(
            (p) => p.copyWith(
              marginMm: () => on ? state.recipe.layout.marginMm : null,
              background: () => null,
            ),
          ),
        ),
        if (isOverridden) ...[
          FigureNumberField(
            key: ValueKey('figure-page-margin-${state.page}'),
            label: 'Margin (mm)',
            value: page.marginMm ?? state.recipe.layout.marginMm,
            onChanged: (v) =>
                composer.updatePage((p) => p.copyWith(marginMm: () => v)),
          ),
          FigureBackgroundSetting(
            key: ValueKey('figure-own-background-${state.page}'),
            keyPrefix: 'figure-own-background',
            background:
                page.background == null ? null : Color(page.background!),
            onChanged: (color) => composer.updatePage(
              (p) => p.copyWith(
                // Keeps the override on when the background is cleared.
                marginMm: () => p.marginMm ?? state.recipe.layout.marginMm,
                background: () => color?.toARGB32(),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Figure title, panel labels, panel titles, and text sizes.
class FigureLabelSettings extends ConsumerWidget {
  const FigureLabelSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureLayout layout =
        ref.watch(figureComposerProvider.select((s) => s.recipe.layout));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.md,
      children: [
        const ViewerSectionHeading('Labels'),
        FigureTextField(
          label: 'Title',
          value: layout.title ?? '',
          onChanged: (text) =>
              composer.setLayout(layout.copyWith(title: () => text)),
        ),
        DropdownButtonFormField<FigurePanelLabels>(
          key: ValueKey('labels-${layout.panelLabels}'),
          initialValue: layout.panelLabels,
          decoration: const InputDecoration(labelText: 'Panel labels'),
          items: [
            for (final FigurePanelLabels labels in FigurePanelLabels.values)
              DropdownMenuItem(value: labels, child: Text(labels.label)),
          ],
          onChanged: (labels) {
            if (labels != null) {
              composer.setLayout(layout.copyWith(panelLabels: labels));
            }
          },
        ),
        if (layout.panelLabels != FigurePanelLabels.none)
          FigureTextField(
            key: const ValueKey('figure-label-suffix'),
            label: 'Label suffix',
            hint: 'Such as . or )',
            value: layout.labelSuffix ?? '',
            onChanged: (text) => composer.setLayout(
              layout.copyWith(labelSuffix: () => text.isEmpty ? null : text),
            ),
          ),
        DropdownButtonFormField<FigurePanelTitle>(
          key: ValueKey('panel-titles-${layout.panelTitle}'),
          initialValue: layout.panelTitle,
          decoration: const InputDecoration(labelText: 'Panel titles'),
          items: [
            for (final FigurePanelTitle place in FigurePanelTitle.values)
              DropdownMenuItem(value: place, child: Text(place.label)),
          ],
          onChanged: (place) {
            if (place != null) {
              composer.setLayout(layout.copyWith(panelTitle: place));
            }
          },
        ),
        Row(
          spacing: SeguiSpacing.md,
          children: [
            Expanded(
              child: FigureNumberField(
                key: const ValueKey('figure-label-size'),
                label: 'Label size (pt)',
                value: layout.labelSizePt,
                min: 4,
                max: 48,
                onChanged: (v) =>
                    composer.setLayout(layout.copyWith(labelSizePt: v)),
              ),
            ),
            Expanded(
              child: FigureNumberField(
                key: const ValueKey('figure-caption-size'),
                label: 'Caption size (pt)',
                value: layout.captionSizePt,
                min: 4,
                max: 48,
                onChanged: (v) =>
                    composer.setLayout(layout.copyWith(captionSizePt: v)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Light or dark theme, or a custom background for every page.
class FigureColorSettings extends ConsumerWidget {
  const FigureColorSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureLayout layout =
        ref.watch(figureComposerProvider.select((s) => s.recipe.layout));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.md,
      children: [
        const ViewerSectionHeading('Theme'),
        // A custom background sets the colors itself.
        if (layout.background == null)
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Light')),
              ButtonSegment(value: true, label: Text('Dark')),
            ],
            selected: {layout.isDark},
            onSelectionChanged: (v) =>
                composer.setLayout(layout.copyWith(isDark: v.first)),
          ),
        FigureBackgroundSetting(
          keyPrefix: 'figure-page-background',
          background:
              layout.background == null ? null : Color(layout.background!),
          onChanged: (color) => composer.setLayout(
            layout.copyWith(background: () => color?.toARGB32()),
          ),
        ),
      ],
    );
  }
}

/// A whole number with minus and plus buttons.
class FigureStepper extends StatelessWidget {
  const FigureStepper({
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
    return Row(
      children: [
        Expanded(child: Text(label)),
        IconButton(
          tooltip: 'Fewer',
          icon: const Icon(Icons.remove),
          onPressed: value > min ? () => onChanged(value - 1) : null,
        ),
        SizedBox(
          width: SeguiControlSize.icon,
          child: Text('$value', textAlign: TextAlign.center),
        ),
        IconButton(
          tooltip: 'More',
          icon: const Icon(Icons.add),
          onPressed: value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }
}

/// Text that updates the figure when editing ends.
class FigureTextField extends StatefulWidget {
  const FigureTextField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  /// Shown while the field is empty.
  final String? hint;

  @override
  State<FigureTextField> createState() => _FigureTextFieldState();
}

class _FigureTextFieldState extends State<FigureTextField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(FigureTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Undo and other edits change the value from outside.
    if (widget.value != oldWidget.value && widget.value != _controller.text) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
      ),
      onSubmitted: (_) => _commit(),
      onTapOutside: (_) => _commit(),
    );
  }

  void _commit() {
    if (_controller.text != widget.value) widget.onChanged(_controller.text);
  }
}

/// A number that updates the figure when editing ends.
class FigureNumberField extends StatefulWidget {
  const FigureNumberField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1000,
    this.isDense = false,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  /// Draws a shorter field, as in a toolbar.
  final bool isDense;

  @override
  State<FigureNumberField> createState() => _FigureNumberFieldState();
}

class _FigureNumberFieldState extends State<FigureNumberField> {
  late final TextEditingController _controller =
      TextEditingController(text: _format(widget.value));

  @override
  void didUpdateWidget(FigureNumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      _controller.text = _format(widget.value);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      decoration: InputDecoration(
        labelText: widget.label,
        isDense: widget.isDense,
      ),
      onSubmitted: (_) => _commit(),
      onTapOutside: (_) => _commit(),
    );
  }

  void _commit() {
    final double? value = double.tryParse(_controller.text);
    if (value == null) {
      _controller.text = _format(widget.value);
      return;
    }
    final double clamped = value.clamp(widget.min, widget.max);
    if (clamped != widget.value) widget.onChanged(clamped);
    _controller.text = _format(clamped);
  }

  String _format(double value) =>
      value == value.roundToDouble() ? '${value.round()}' : '$value';
}
