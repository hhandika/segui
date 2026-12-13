/// Settings of the selected panel, the page, and the whole figure.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/side_panel.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/design_tokens.dart';

/// Panel, page, and figure settings, top to bottom, in the side panel on
/// wide windows.
class FigureInspectorPanel extends StatelessWidget {
  const FigureInspectorPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return const SidePanel(
      width: SeguiContentWidth.panel,
      isEnd: true,
      children: [FigureInspector()],
    );
  }
}

/// Panel, page, and figure settings in a sheet on narrower windows.
class FigureInspectorSheet extends StatelessWidget {
  const FigureInspectorSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return const SheetContent(
      title: 'Settings',
      hasDone: true,
      child: FigureInspector(),
    );
  }
}

/// Panel, page, and figure settings, top to bottom.
class FigureInspector extends ConsumerWidget {
  const FigureInspector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool hasPanel = ref.watch(
      figureComposerProvider.select((s) => s.selectedPanel != null),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasPanel) const FigurePanelSettings(),
        FigurePageSettings(isFirst: !hasPanel),
        const FigureLayoutSettings(),
      ],
    );
  }
}

/// The selected panel: its span, caption, page, and source file.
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.md,
      children: [
        ViewerSectionHeading(source?.name ?? 'Panel', isFirst: true),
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
        FigureTextField(
          key: ValueKey('caption-${state.page}-$index'),
          label: 'Caption',
          value: panel.caption ?? '',
          onChanged: (text) =>
              composer.updatePanel((p) => p.copyWith(caption: () => text)),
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
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.delete_outline),
            label: const Text('Remove panel'),
            onPressed: () => composer.removePanel(index),
          ),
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

/// Grid of the current page.
class FigurePageSettings extends ConsumerWidget {
  const FigurePageSettings({super.key, this.isFirst = false});

  /// Whether the section is at the top, without a divider above.
  final bool isFirst;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final FigurePage page = state.currentPage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.md,
      children: [
        ViewerSectionHeading('Page ${state.page + 1}', isFirst: isFirst),
        FigureStepper(
          label: 'Columns',
          value: page.columns,
          min: 1,
          max: 6,
          onChanged: (value) => composer.setGrid(columns: value),
        ),
        FigureStepper(
          label: 'Rows',
          value: page.rows,
          min: 1,
          max: 8,
          onChanged: (value) => composer.setGrid(rows: value),
        ),
        if (state.recipe.pages.length > 1)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.delete_outline),
              label: const Text('Remove page'),
              onPressed: () => composer.removePage(state.page),
            ),
          ),
      ],
    );
  }
}

/// Paper, margins, labels, title, and colors of the whole figure.
class FigureLayoutSettings extends ConsumerWidget {
  const FigureLayoutSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureLayout layout =
        ref.watch(figureComposerProvider.select((s) => s.recipe.layout));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    void set(FigureLayout next) => composer.setLayout(next);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.lg,
      children: [
        const ViewerSectionHeading('Figure'),
        FigureTextField(
          label: 'Title',
          value: layout.title ?? '',
          onChanged: (text) => set(layout.copyWith(title: () => text)),
        ),
        DropdownButtonFormField<FigurePageSize>(
          key: ValueKey('paper-${layout.pageSize}'),
          initialValue: layout.pageSize,
          decoration: const InputDecoration(labelText: 'Paper'),
          items: [
            for (final FigurePageSize size in FigurePageSize.values)
              DropdownMenuItem(value: size, child: Text(size.label)),
          ],
          onChanged: (size) {
            if (size != null) set(layout.copyWith(pageSize: size));
          },
        ),
        if (layout.pageSize == FigurePageSize.custom)
          Row(
            spacing: SeguiSpacing.md,
            children: [
              Expanded(
                child: FigureNumberField(
                  label: 'Width (mm)',
                  value: layout.customWidthMm,
                  min: 30,
                  onChanged: (v) => set(layout.copyWith(customWidthMm: v)),
                ),
              ),
              Expanded(
                child: FigureNumberField(
                  label: 'Height (mm)',
                  value: layout.customHeightMm,
                  min: 30,
                  onChanged: (v) => set(layout.copyWith(customHeightMm: v)),
                ),
              ),
            ],
          ),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Portrait')),
            ButtonSegment(value: true, label: Text('Landscape')),
          ],
          selected: {layout.landscape},
          onSelectionChanged: (v) => set(layout.copyWith(landscape: v.first)),
        ),
        Row(
          spacing: SeguiSpacing.md,
          children: [
            Expanded(
              child: FigureNumberField(
                label: 'Margin (mm)',
                value: layout.marginMm,
                onChanged: (v) => set(layout.copyWith(marginMm: v)),
              ),
            ),
            Expanded(
              child: FigureNumberField(
                label: 'Gap (mm)',
                value: layout.columnGutterMm,
                onChanged: (v) => set(
                  layout.copyWith(columnGutterMm: v, rowGutterMm: v),
                ),
              ),
            ),
          ],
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
            if (labels != null) set(layout.copyWith(panelLabels: labels));
          },
        ),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Light')),
            ButtonSegment(value: true, label: Text('Dark')),
          ],
          selected: {layout.isDark},
          onSelectionChanged: (v) => set(layout.copyWith(isDark: v.first)),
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
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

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
      decoration: InputDecoration(labelText: widget.label),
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
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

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
      decoration: InputDecoration(labelText: widget.label),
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
