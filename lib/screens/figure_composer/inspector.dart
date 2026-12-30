/// Settings of the pages and of the selected panel or item, each in its
/// own tab.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/figure_composer/composer_toolbar.dart';
import 'package:segui/screens/figure_composer/item_settings.dart';
import 'package:segui/screens/figure_composer/page_canvas.dart';
import 'package:segui/screens/figure_composer/source_location.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/figure_background.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Settings beside the page on wide windows.
class FigureInspectorPanel extends StatelessWidget {
  const FigureInspectorPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return OutlinedPanel(
      width: SeguiContentWidth.panel,
      child: const FigureInspector(
        isPinned: true,
        scrollKey: ValueKey('figure-settings-panel'),
      ),
    );
  }
}

/// Settings in a bottom sheet on phones, or a dialog on narrow windows.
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

/// What the settings are about.
enum FigureSettingsTab { page, panel, item }

/// Tabs for the page and the selected panel or item, with the settings of
/// the one shown below.
class FigureInspector extends ConsumerWidget {
  const FigureInspector({super.key, this.isPinned = false, this.scrollKey});

  /// Keeps the tabs in place and scrolls only the settings, as in a panel.
  final bool isPinned;

  /// Key of the settings' scroll view when pinned.
  final Key? scrollKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (int page, bool hasPanel, bool canSelect, String? item) = ref.watch(
      figureComposerProvider.select((s) => (
            s.page,
            s.selectedPanel != null,
            s.currentPage.panels.isNotEmpty,
            s.currentItem?.label,
          )),
    );
    final FigureSettingsTab tab = item != null
        ? FigureSettingsTab.item
        : hasPanel
            ? FigureSettingsTab.panel
            : FigureSettingsTab.page;
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return PinnedTabs(
      isPinned: isPinned,
      scrollKey: scrollKey,
      tabs: SegmentedButton<FigureSettingsTab>(
        key: const ValueKey('figure-settings-tabs'),
        showSelectedIcon: false,
        style: ButtonStyle(visualDensity: controlDensity(context)),
        segments: [
          ButtonSegment(
            value: FigureSettingsTab.page,
            label: Text('Page ${page + 1}'),
          ),
          ButtonSegment(
            value: FigureSettingsTab.panel,
            enabled: canSelect,
            label: const Text('Panel'),
          ),
          if (item != null)
            ButtonSegment(value: FigureSettingsTab.item, label: Text(item)),
        ],
        selected: {tab},
        onSelectionChanged: (tabs) => switch (tabs.first) {
          FigureSettingsTab.page => composer.select(null),
          FigureSettingsTab.panel => composer.selectLastPanel(),
          FigureSettingsTab.item => null,
        },
      ),
      child: switch (tab) {
        FigureSettingsTab.page => const FigurePageSettings(),
        FigureSettingsTab.panel => const FigurePanelSettings(),
        FigureSettingsTab.item => const FigureItemSettings(),
      },
    );
  }
}

/// Page settings in a sheet on phones, with zoom.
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

/// Size, grid, spacing, labels, and colors of every page, or of the
/// current one alone.
class FigurePageSettings extends ConsumerWidget {
  const FigurePageSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool hasPages = ref.watch(
      figureComposerProvider.select((s) => s.recipe.pages.length > 1),
    );
    final bool isFit = ref.watch(figureComposerProvider
        .select((s) => s.currentLayout.pageSize == FigurePageSize.fit));
    return Column(
      key: const ValueKey('figure-page-settings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.md,
      children: [
        if (hasPages) const FigureApplyToAllSwitch(),
        // Room for the label on the field's outline.
        const Padding(
          padding: EdgeInsets.only(top: SeguiSpacing.md),
          child: FigurePageSizeControl(),
        ),
        // A fit page follows its panels.
        if (!isFit) ...[
          const ViewerSectionHeading('Orientation'),
          const FigureOrientationControl(),
        ],
        const ViewerSectionHeading('Grid'),
        const FigureGridControl(),
        const FigureSpacingSettings(),
        const FigureLabelSettings(),
        const FigureColorSettings(),
      ],
    );
  }
}

/// Whether page settings change every page or the current one. Turning it
/// on gives every page the settings of the current one.
class FigureApplyToAllSwitch extends ConsumerWidget {
  const FigureApplyToAllSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isOn = ref.watch(
      figureComposerProvider.select((s) => s.appliesToAllPages),
    );
    return SwitchListTile(
      key: const ValueKey('figure-apply-to-all'),
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: const Text('Apply to all pages'),
      value: isOn,
      onChanged: ref.read(figureComposerProvider.notifier).setAppliesToAllPages,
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
      spacing: SeguiFormLayout.fieldGap,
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
          isExpanded: true,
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
        FigurePanelBorderSettings(
          key: ValueKey('panel-border-${state.page}-$index'),
          border: panel.border,
        ),
        if (source != null && source.kind != 'image')
          FigurePanelOverrideSettings(
            key: ValueKey('panel-overrides-${state.page}-$index'),
            source: source,
          ),
        if (status == FigureSourceStatus.changed ||
            status == FigureSourceStatus.missing)
          FigureSourceWarning(
            id: panel.source,
            isMissing: status == FigureSourceStatus.missing,
          ),
        const Divider(height: SeguiStroke.thin),
        Wrap(
          spacing: SeguiSpacing.sm,
          runSpacing: SeguiSpacing.md,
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
        if (source != null && source.filePaths.isNotEmpty) ...[
          const ViewerSectionHeading('Source file'),
          FigureSourceLocations(source: source),
        ],
      ],
    );
  }
}

/// A changed or missing source file, with buttons to read it again or pick
/// another.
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
    final bool isChart = ref.watch(figureComposerProvider
        .select((s) => s.recipe.sources[id]?.kind == 'chart'));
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
                  : 'Source file changed since it was added.',
              style: TextStyle(color: colors.onErrorContainer),
            ),
            Wrap(
              spacing: SeguiSpacing.sm,
              runSpacing: SeguiSpacing.sm,
              children: [
                // Charts are added again from their report.
                if (!isMissing && !isChart)
                  OutlinedButton.icon(
                    key: const ValueKey('figure-source-update'),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Update'),
                    onPressed: () => refreshFigure(context, ref),
                  ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.link),
                  label: const Text('Relink file'),
                  onPressed: () => _relink(ref),
                ),
              ],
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

/// Margins around the page and the gap between panels.
class FigureSpacingSettings extends ConsumerStatefulWidget {
  const FigureSpacingSettings({super.key});

  @override
  ConsumerState<FigureSpacingSettings> createState() =>
      _FigureSpacingSettingsState();
}

class _FigureSpacingSettingsState extends ConsumerState<FigureSpacingSettings> {
  // Shows a field for each side while all are still the same.
  bool _isCustom = false;

  @override
  Widget build(BuildContext context) {
    final FigureLayout layout =
        ref.watch(figureComposerProvider.select((s) => s.currentLayout));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final FigureMargins margins = layout.margins;
    final bool isCustom = _isCustom || !margins.isUniform;
    void setMargins(FigureMargins margins) =>
        composer.setLayout(layout.copyWith(margins: margins));
    final Widget gap = FigureNumberField(
      key: const ValueKey('figure-gap'),
      label: 'Gap (mm)',
      value: layout.columnGutterMm,
      onChanged: (v) => composer.setLayout(
        layout.copyWith(columnGutterMm: v, rowGutterMm: v),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        const ViewerSectionHeading('Spacing'),
        SwitchListTile(
          key: const ValueKey('figure-custom-margins'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Custom margins'),
          value: isCustom,
          onChanged: (isOn) {
            setState(() => _isCustom = isOn);
            if (!isOn && !margins.isUniform) {
              setMargins(FigureMargins.all(margins.top));
            }
          },
        ),
        if (isCustom) ...[
          Row(
            spacing: SeguiSpacing.md,
            children: [
              Expanded(
                child: FigureNumberField(
                  key: const ValueKey('figure-margin-top'),
                  label: 'Top (mm)',
                  value: margins.top,
                  onChanged: (v) => setMargins(margins.copyWith(top: v)),
                ),
              ),
              Expanded(
                child: FigureNumberField(
                  key: const ValueKey('figure-margin-bottom'),
                  label: 'Bottom (mm)',
                  value: margins.bottom,
                  onChanged: (v) => setMargins(margins.copyWith(bottom: v)),
                ),
              ),
            ],
          ),
          Row(
            spacing: SeguiSpacing.md,
            children: [
              Expanded(
                child: FigureNumberField(
                  key: const ValueKey('figure-margin-left'),
                  label: 'Left (mm)',
                  value: margins.left,
                  onChanged: (v) => setMargins(margins.copyWith(left: v)),
                ),
              ),
              Expanded(
                child: FigureNumberField(
                  key: const ValueKey('figure-margin-right'),
                  label: 'Right (mm)',
                  value: margins.right,
                  onChanged: (v) => setMargins(margins.copyWith(right: v)),
                ),
              ),
            ],
          ),
          gap,
        ] else
          Row(
            spacing: SeguiSpacing.md,
            children: [
              Expanded(
                child: FigureNumberField(
                  key: const ValueKey('figure-margin'),
                  label: 'Margin (mm)',
                  value: margins.top,
                  onChanged: (v) => setMargins(FigureMargins.all(v)),
                ),
              ),
              Expanded(child: gap),
            ],
          ),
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
        ref.watch(figureComposerProvider.select((s) => s.currentLayout));
    final bool isFirstPage =
        ref.watch(figureComposerProvider.select((s) => s.page == 0));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        const ViewerSectionHeading('Labels'),
        // The figure title is drawn on the first page only.
        if (isFirstPage)
          FigureTextField(
            key: const ValueKey('figure-title'),
            label: 'Figure title',
            value: layout.title ?? '',
            onChanged: (text) =>
                composer.setLayout(layout.copyWith(title: () => text)),
          ),
        DropdownButtonFormField<FigurePanelLabels>(
          key: ValueKey('labels-${layout.panelLabels}'),
          isExpanded: true,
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
          isExpanded: true,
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

/// Light or dark theme, or a custom background.
class FigureColorSettings extends ConsumerWidget {
  const FigureColorSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureLayout layout =
        ref.watch(figureComposerProvider.select((s) => s.currentLayout));
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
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
    this.isMultiline = false,
    this.suffix,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  /// Shown at the end of the field, such as a reset button.
  final Widget? suffix;

  /// Shown while the field is empty.
  final String? hint;

  /// Grows with its lines; Enter starts a new one.
  final bool isMultiline;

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
        suffixIcon: widget.suffix,
      ),
      maxLines: widget.isMultiline ? null : 1,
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
      decoration: InputDecoration(
        labelText: widget.label,
      ),
      onSubmitted: (_) => _commit(),
      onTapOutside: (_) => _commit(),
    );
  }

  void _commit() {
    // What is shown is rounded, so text left alone changes nothing.
    if (_controller.text == _format(widget.value)) return;
    final double? value = double.tryParse(_controller.text);
    if (value == null) {
      _controller.text = _format(widget.value);
      return;
    }
    final double clamped = value.clamp(widget.min, widget.max);
    if (clamped != widget.value) widget.onChanged(clamped);
    _controller.text = _format(clamped);
  }

  String _format(double value) {
    final double shown = (value * 100).roundToDouble() / 100;
    return shown == shown.roundToDouble() ? '${shown.round()}' : '$shown';
  }
}
