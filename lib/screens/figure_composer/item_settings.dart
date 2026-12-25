/// Settings of the selected text, line, shape, image, or silhouette, and of panel
/// borders, which share their strokes and colors.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/figure_composer/inspector.dart';
import 'package:segui/screens/figure_composer/shape_icon.dart';
import 'package:segui/screens/figure_composer/source_location.dart';
import 'package:segui/screens/shared/color_picker.dart';
import 'package:segui/screens/shared/phylopic/silhouette_image.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/services/figures/items.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/phylopic/phylopic.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// The selected item: its own settings, position, and order.
class FigureItemSettings extends ConsumerWidget {
  const FigureItemSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final FigureItem item = state.currentItem!;
    final int index = state.selectedItem!;
    final (double width, double height) = state.pageSizeMm;
    void update(FigureItem item) =>
        composer.updateItem(index, item.keptOn(Size(width, height)));
    return Column(
      // Fields of another item start afresh.
      key: ValueKey('figure-item-settings-${state.page}-$index'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        switch (item) {
          FigureTextItem() => FigureTextSettings(item: item, onChanged: update),
          FigureLineItem() => FigureLineSettings(item: item, onChanged: update),
          FigureShapeItem() =>
            FigureShapeSettings(item: item, onChanged: update),
          FigureImageItem() =>
            FigureImageSettings(item: item, onChanged: update),
          FigureSilhouetteItem() =>
            FigureSilhouetteSettings(item: item, onChanged: update),
        },
        FigureItemPosition(item: item, onChanged: update),
        Wrap(
          spacing: SeguiSpacing.sm,
          runSpacing: SeguiSpacing.md,
          children: [
            TextButton.icon(
              key: const ValueKey('figure-item-front'),
              icon: const Icon(Icons.flip_to_front_rounded),
              label: const Text('Bring to front'),
              onPressed: index == state.currentPage.items.length - 1
                  ? null
                  : () => composer.restackItem(index, toFront: true),
            ),
            TextButton.icon(
              key: const ValueKey('figure-item-back'),
              icon: const Icon(Icons.flip_to_back_rounded),
              label: const Text('Send to back'),
              onPressed: index == 0
                  ? null
                  : () => composer.restackItem(index, toFront: false),
            ),
            TextButton.icon(
              key: const ValueKey('figure-item-duplicate'),
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Duplicate'),
              onPressed: () => composer.duplicateItem(index),
            ),
            TextButton.icon(
              key: const ValueKey('figure-item-remove'),
              icon: const Icon(Icons.delete_outline),
              label: Text('Remove ${item.label.toLowerCase()}'),
              onPressed: () => composer.removeItem(index),
            ),
          ],
        ),
      ],
    );
  }
}

/// Text, its size, weight, alignment, and color.
class FigureTextSettings extends StatelessWidget {
  const FigureTextSettings({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final FigureTextItem item;
  final ValueChanged<FigureItem> onChanged;

  @override
  Widget build(BuildContext context) {
    final ButtonStyle style = ButtonStyle(
      visualDensity: controlDensity(context),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        const ViewerSectionHeading('Text', isFirst: true),
        FigureTextField(
          key: const ValueKey('figure-item-text'),
          label: 'Text',
          value: item.text,
          isMultiline: true,
          onChanged: (text) => onChanged(item.copyWith(text: text)),
        ),
        FigureNumberField(
          key: const ValueKey('figure-item-text-size'),
          label: 'Size (pt)',
          value: item.sizePt,
          min: 4,
          max: 144,
          onChanged: (size) => onChanged(item.copyWith(sizePt: size)),
        ),
        Wrap(
          spacing: SeguiSpacing.md,
          runSpacing: SeguiSpacing.md,
          children: [
            SegmentedButton<String>(
              key: const ValueKey('figure-item-text-style'),
              showSelectedIcon: false,
              multiSelectionEnabled: true,
              emptySelectionAllowed: true,
              style: style,
              segments: const [
                ButtonSegment(
                  value: 'bold',
                  icon: Icon(Icons.format_bold_rounded),
                  tooltip: 'Bold',
                ),
                ButtonSegment(
                  value: 'italic',
                  icon: Icon(Icons.format_italic_rounded),
                  tooltip: 'Italic',
                ),
              ],
              selected: {
                if (item.bold) 'bold',
                if (item.italic) 'italic',
              },
              onSelectionChanged: (styles) => onChanged(item.copyWith(
                bold: styles.contains('bold'),
                italic: styles.contains('italic'),
              )),
            ),
            SegmentedButton<FigureTextAlign>(
              key: const ValueKey('figure-item-text-align'),
              showSelectedIcon: false,
              style: style,
              segments: const [
                ButtonSegment(
                  value: FigureTextAlign.left,
                  icon: Icon(Icons.format_align_left_rounded),
                  tooltip: 'Align left',
                ),
                ButtonSegment(
                  value: FigureTextAlign.center,
                  icon: Icon(Icons.format_align_center_rounded),
                  tooltip: 'Center',
                ),
                ButtonSegment(
                  value: FigureTextAlign.right,
                  icon: Icon(Icons.format_align_right_rounded),
                  tooltip: 'Align right',
                ),
              ],
              selected: {item.align},
              onSelectionChanged: (aligns) =>
                  onChanged(item.copyWith(align: aligns.first)),
            ),
          ],
        ),
        FigureColorSetting(
          keyPrefix: 'figure-item-color',
          label: 'Custom color',
          color: item.color,
          onChanged: (color) => onChanged(item.copyWith(color: () => color)),
        ),
      ],
    );
  }
}

/// Thickness, style, color, and arrowheads of a line.
class FigureLineSettings extends StatelessWidget {
  const FigureLineSettings({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final FigureLineItem item;
  final ValueChanged<FigureItem> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        const ViewerSectionHeading('Line', isFirst: true),
        FigureStrokeSettings(
          keyPrefix: 'figure-item-stroke',
          widthLabel: 'Thickness (pt)',
          stroke: item.stroke,
          onChanged: (stroke) => onChanged(item.copyWith(stroke: stroke)),
        ),
        SwitchListTile(
          key: const ValueKey('figure-item-start-arrow'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Arrow at start'),
          value: item.startArrow,
          onChanged: (on) => onChanged(item.copyWith(startArrow: on)),
        ),
        SwitchListTile(
          key: const ValueKey('figure-item-end-arrow'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Arrow at end'),
          value: item.endArrow,
          onChanged: (on) => onChanged(item.copyWith(endArrow: on)),
        ),
      ],
    );
  }
}

/// Outline, direction, border, fill, and corners of a shape.
class FigureShapeSettings extends StatelessWidget {
  const FigureShapeSettings({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final FigureShapeItem item;
  final ValueChanged<FigureItem> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        const ViewerSectionHeading('Shape', isFirst: true),
        DropdownButtonFormField<FigureShape>(
          key: ValueKey('figure-item-shape-${item.shape.name}'),
          initialValue: item.shape,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Shape'),
          items: [
            for (final FigureShape shape in FigureShape.values)
              DropdownMenuItem(
                value: shape,
                child: Row(
                  spacing: SeguiSpacing.md,
                  children: [
                    FigureShapeIcon(shape: shape),
                    Text(shape.label),
                  ],
                ),
              ),
          ],
          onChanged: (shape) {
            if (shape != null) onChanged(item.withShape(shape));
          },
        ),
        if (item.shape.hasDirection)
          SegmentedButton<FigureDirection>(
            key: const ValueKey('figure-item-direction'),
            showSelectedIcon: false,
            style: ButtonStyle(visualDensity: controlDensity(context)),
            segments: const [
              ButtonSegment(
                value: FigureDirection.left,
                icon: Icon(Icons.arrow_back_rounded),
                tooltip: 'Point left',
              ),
              ButtonSegment(
                value: FigureDirection.up,
                icon: Icon(Icons.arrow_upward_rounded),
                tooltip: 'Point up',
              ),
              ButtonSegment(
                value: FigureDirection.down,
                icon: Icon(Icons.arrow_downward_rounded),
                tooltip: 'Point down',
              ),
              ButtonSegment(
                value: FigureDirection.right,
                icon: Icon(Icons.arrow_forward_rounded),
                tooltip: 'Point right',
              ),
            ],
            selected: {item.direction},
            onSelectionChanged: (directions) =>
                onChanged(item.withDirection(directions.first)),
          ),
        FigureStrokeSettings(
          keyPrefix: 'figure-item-stroke',
          widthLabel: 'Border (pt)',
          // Without a fill, no border would leave nothing to see.
          minWidth: item.fill == null ? figureMinStrokePt : 0,
          stroke: item.stroke,
          onChanged: (stroke) => onChanged(item.copyWith(stroke: stroke)),
        ),
        if (item.shape != FigureShape.ellipse)
          FigureNumberField(
            key: const ValueKey('figure-item-radius'),
            label: 'Corner radius (pt)',
            value: item.radiusPt,
            max: 200,
            onChanged: (radius) => onChanged(item.copyWith(radiusPt: radius)),
          ),
        FigureColorSetting(
          keyPrefix: 'figure-item-fill',
          label: 'Fill',
          start: const Color(0xFFE0E0E0),
          color: item.fill,
          onChanged: (fill) => onChanged(item.copyWith(
            fill: () => fill,
            stroke: fill == null && item.stroke.widthPt == 0
                ? item.stroke.copyWith(widthPt: 1)
                : null,
          )),
        ),
        if (item.fill != null)
          FigureNumberField(
            key: const ValueKey('figure-item-fill-opacity'),
            label: 'Fill opacity (%)',
            value: (item.fillOpacity * 100).roundToDouble(),
            max: 100,
            onChanged: (percent) =>
                onChanged(item.copyWith(fillOpacity: percent / 100)),
          ),
      ],
    );
  }
}

/// Proportions, border, description, and file of an image.
class FigureImageSettings extends ConsumerWidget {
  const FigureImageSettings({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final FigureImageItem item;
  final ValueChanged<FigureItem> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureStroke? border = item.border;
    final FigureSourceStatus? status = ref
        .watch(figureSourceStatusProvider)
        .whenOrNull(data: (statuses) => statuses[item.source]);
    final FigureSource? source = ref.watch(
      figureComposerProvider.select((s) => s.recipe.sources[item.source]),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        ViewerSectionHeading(source?.name ?? 'Image', isFirst: true),
        if (status == FigureSourceStatus.changed ||
            status == FigureSourceStatus.missing)
          FigureSourceWarning(
            id: item.source,
            isMissing: status == FigureSourceStatus.missing,
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('figure-item-replace-image'),
            icon: const Icon(Icons.image_search_rounded),
            label: const Text('Replace image'),
            onPressed: () =>
                pickImageForFigure(context, ref, isReplacing: true),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('figure-item-keep-ratio'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Keep proportions'),
          value: item.keepRatio,
          onChanged: (on) => onChanged(item.copyWith(keepRatio: on)),
        ),
        SwitchListTile(
          key: const ValueKey('figure-item-border-switch'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Border'),
          value: border != null,
          onChanged: (on) => onChanged(
            item.copyWith(border: () => on ? const FigureStroke() : null),
          ),
        ),
        if (border != null)
          FigureStrokeSettings(
            keyPrefix: 'figure-item-stroke',
            widthLabel: 'Border (pt)',
            stroke: border,
            onChanged: (stroke) =>
                onChanged(item.copyWith(border: () => stroke)),
          ),
        FigureTextField(
          key: const ValueKey('figure-item-alt'),
          label: 'Alt text',
          hint: 'Describe the image',
          value: item.alt ?? '',
          onChanged: (text) => onChanged(item.copyWith(alt: text)),
        ),
        if (source != null && source.filePaths.isNotEmpty) ...[
          const ViewerSectionHeading('Source file'),
          FigureSourceLocations(source: source),
        ],
      ],
    );
  }
}

/// Drawing, color, opacity, direction, and description of a silhouette.
class FigureSilhouetteSettings extends ConsumerWidget {
  const FigureSilhouetteSettings({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final FigureSilhouetteItem item;
  final ValueChanged<FigureItem> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int? color = item.color;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        const ViewerSectionHeading('Silhouette', isFirst: true),
        SilhouettePreview(
          silhouette: item.silhouette,
          color: color == null
              ? Theme.of(context).colorScheme.onSurface
              : Color(color),
          flip: item.flip,
          changeLabel: 'Replace',
          onChange: () => pickSilhouetteForFigure(
            context,
            ref,
            isReplacing: true,
            names: phyloPicNames(item.silhouette.name),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('figure-item-flip'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Flip'),
          value: item.flip,
          onChanged: (on) => onChanged(item.copyWith(flip: on)),
        ),
        FigureColorSetting(
          keyPrefix: 'figure-item-silhouette-color',
          label: 'Custom color',
          color: color,
          onChanged: (color) => onChanged(item.copyWith(color: () => color)),
        ),
        FigureNumberField(
          key: const ValueKey('figure-item-opacity'),
          label: 'Opacity (%)',
          value: (item.opacity * 100).roundToDouble(),
          max: 100,
          onChanged: (percent) =>
              onChanged(item.copyWith(opacity: percent / 100)),
        ),
        FigureTextField(
          key: const ValueKey('figure-item-alt'),
          label: 'Alt text',
          hint: item.silhouette.name,
          value: item.alt ?? '',
          onChanged: (text) => onChanged(item.copyWith(alt: text)),
        ),
      ],
    );
  }
}

/// Where an item sits on the page and how large it is, in millimeters.
class FigureItemPosition extends ConsumerWidget {
  const FigureItemPosition({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final FigureItem item;
  final ValueChanged<FigureItem> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (double width, double height) = ref.watch(
      figureComposerProvider.select((s) => s.pageSizeMm),
    );
    final Size page = Size(width, height);
    final FigureItem item = this.item;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        const ViewerSectionHeading('Position (mm)'),
        ...switch (item) {
          FigureLineItem(:final Offset start, :final Offset end) => [
              FigureNumberPair(
                keyPrefix: 'figure-item-start',
                labels: const ('Start X', 'Start Y'),
                values: (start.dx, start.dy),
                max: (width, height),
                onChanged: (x, y) => _moveEnds(item, Offset(x, y), end),
              ),
              FigureNumberPair(
                keyPrefix: 'figure-item-end',
                labels: const ('End X', 'End Y'),
                values: (end.dx, end.dy),
                max: (width, height),
                onChanged: (x, y) => _moveEnds(item, start, Offset(x, y)),
              ),
            ],
          FigureBoxItem(:final Rect box) => [
              FigureNumberPair(
                keyPrefix: 'figure-item-position',
                labels: const ('X', 'Y'),
                values: (box.left, box.top),
                max: (width, height),
                onChanged: (x, y) => onChanged(
                  item.withBox(Offset(x, y) & box.size).keptOn(page),
                ),
              ),
              FigureNumberPair(
                keyPrefix: 'figure-item-size',
                labels: const ('Width', 'Height'),
                values: (box.width, box.height),
                min: figureMinItemMm,
                max: (width, height),
                onChanged: (w, h) => onChanged(
                  item
                      .withBox(box.topLeft & _sized(item, Size(w, h)))
                      .keptOn(page),
                ),
              ),
            ],
        },
      ],
    );
  }

  // A line needs two ends.
  void _moveEnds(FigureLineItem line, Offset start, Offset end) {
    if (start != end) onChanged(line.copyWith(start: start, end: end));
  }

  // Silhouettes and proportional images change both sides with either.
  Size _sized(FigureBoxItem item, Size size) {
    final bool keepsRatio = switch (item) {
      FigureSilhouetteItem() => true,
      FigureImageItem(:final bool keepRatio) => keepRatio,
      _ => false,
    };
    if (!keepsRatio) return size;
    final double ratio = item.box.width / item.box.height;
    return size.width != item.box.width
        ? Size(size.width, size.width / ratio)
        : Size(size.height * ratio, size.height);
  }
}

/// Two numbers beside each other.
class FigureNumberPair extends StatelessWidget {
  const FigureNumberPair({
    super.key,
    required this.keyPrefix,
    required this.labels,
    required this.values,
    required this.max,
    required this.onChanged,
    this.min = 0,
  });

  final String keyPrefix;
  final (String, String) labels;
  final (double, double) values;
  final double min;
  final (double, double) max;
  final void Function(double first, double second) onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: SeguiSpacing.md,
      children: [
        Expanded(
          child: FigureNumberField(
            key: ValueKey('$keyPrefix-1'),
            label: labels.$1,
            value: values.$1,
            min: min,
            max: max.$1,
            onChanged: (value) => onChanged(value, values.$2),
          ),
        ),
        Expanded(
          child: FigureNumberField(
            key: ValueKey('$keyPrefix-2'),
            label: labels.$2,
            value: values.$2,
            min: min,
            max: max.$2,
            onChanged: (value) => onChanged(values.$1, value),
          ),
        ),
      ],
    );
  }
}

/// Width, style, and color of a line or border.
class FigureStrokeSettings extends StatelessWidget {
  const FigureStrokeSettings({
    super.key,
    required this.keyPrefix,
    required this.widthLabel,
    required this.stroke,
    required this.onChanged,
    this.minWidth = figureMinStrokePt,
  });

  final String keyPrefix;
  final String widthLabel;
  final FigureStroke stroke;
  final ValueChanged<FigureStroke> onChanged;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        Row(
          spacing: SeguiSpacing.md,
          children: [
            Expanded(
              child: FigureNumberField(
                key: ValueKey('$keyPrefix-width'),
                label: widthLabel,
                value: stroke.widthPt,
                min: minWidth,
                max: 50,
                onChanged: (width) =>
                    onChanged(stroke.copyWith(widthPt: width)),
              ),
            ),
            Expanded(
              child: DropdownButtonFormField<FigureDash>(
                key: ValueKey('$keyPrefix-dash-${stroke.dash.name}'),
                initialValue: stroke.dash,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Style'),
                items: [
                  for (final FigureDash dash in FigureDash.values)
                    DropdownMenuItem(value: dash, child: Text(dash.label)),
                ],
                onChanged: (dash) => onChanged(stroke.copyWith(dash: dash)),
              ),
            ),
          ],
        ),
        FigureColorSetting(
          keyPrefix: '$keyPrefix-color',
          label: 'Custom color',
          color: stroke.color,
          onChanged: (color) => onChanged(stroke.copyWith(color: () => color)),
        ),
      ],
    );
  }
}

/// Turns a color on or off and picks it. Off follows the page.
class FigureColorSetting extends StatelessWidget {
  const FigureColorSetting({
    super.key,
    required this.keyPrefix,
    required this.label,
    required this.color,
    required this.onChanged,
    this.start = const Color(0xFF000000),
  });

  final String keyPrefix;
  final String label;

  /// `0xAARRGGBB`, or null when off.
  final int? color;
  final ValueChanged<int?> onChanged;

  /// First color when turned on.
  final Color start;

  @override
  Widget build(BuildContext context) {
    final int? color = this.color;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.sm,
      children: [
        SwitchListTile(
          key: ValueKey('$keyPrefix-switch'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(label),
          value: color != null,
          onChanged: (on) => onChanged(on ? start.toARGB32() : null),
        ),
        if (color != null)
          SeguiColorPicker(
            keyPrefix: keyPrefix,
            selected: Color(color),
            onChanged: (color) => onChanged(color.toARGB32()),
          ),
      ],
    );
  }
}

/// Frame of the selected panel, or of every panel.
class FigurePanelBorderSettings extends ConsumerWidget {
  const FigurePanelBorderSettings({super.key, required this.border});

  final FigurePanelBorder? border;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final (bool appliesToAll, bool hasPanels) = ref.watch(
      figureComposerProvider.select(
        (s) => (s.appliesBorderToAll, s.recipe.panelCount > 1),
      ),
    );
    final FigurePanelBorder? border = this.border;
    return Column(
      key: const ValueKey('figure-panel-border'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        SwitchListTile(
          key: const ValueKey('figure-panel-border-switch'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Border'),
          value: border != null,
          onChanged: (on) =>
              composer.setPanelBorder(on ? const FigurePanelBorder() : null),
        ),
        if (border != null) ...[
          FigureStrokeSettings(
            keyPrefix: 'figure-panel-border',
            widthLabel: 'Width (pt)',
            stroke: border.stroke,
            onChanged: (stroke) =>
                composer.setPanelBorder(border.copyWith(stroke: stroke)),
          ),
          Row(
            spacing: SeguiSpacing.md,
            children: [
              Expanded(
                child: FigureNumberField(
                  key: const ValueKey('figure-panel-border-radius'),
                  label: 'Radius (pt)',
                  value: border.radiusPt,
                  max: 50,
                  onChanged: (radius) => composer
                      .setPanelBorder(border.copyWith(radiusPt: radius)),
                ),
              ),
              Expanded(
                child: FigureNumberField(
                  key: const ValueKey('figure-panel-border-padding'),
                  label: 'Padding (pt)',
                  value: border.paddingPt,
                  max: 50,
                  onChanged: (padding) => composer
                      .setPanelBorder(border.copyWith(paddingPt: padding)),
                ),
              ),
            ],
          ),
        ],
        if (hasPanels)
          SwitchListTile(
            key: const ValueKey('figure-border-apply-to-all'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Apply to all panels'),
            value: appliesToAll,
            onChanged: composer.setAppliesBorderToAll,
          ),
      ],
    );
  }
}

/// Text and legend of the selected panel in place of its source's, so a
/// panel can differ from the viewer it came from.
class FigurePanelOverrideSettings extends ConsumerWidget {
  const FigurePanelOverrideSettings({super.key, required this.source});

  final FigureSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final FigurePanelOverrides overrides = source.overrides;
    final bool isChart = source.kind == 'chart';
    void set(FigurePanelOverrides next) => composer.setPanelOverrides(next);
    return Column(
      key: const ValueKey('figure-panel-overrides'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        ViewerSectionHeading(isChart ? 'Plot' : 'Tree'),
        _OverrideField(
          fieldKey: const ValueKey('figure-override-title'),
          label: isChart ? 'Plot title' : 'Tree title',
          drawn: source.drawnTitle,
          overrideText: overrides.title,
          onChanged: (text) => set(overrides.copyWith(title: () => text)),
        ),
        _OverrideField(
          fieldKey: const ValueKey('figure-override-x-label'),
          label: isChart ? 'X axis title' : 'Axis title',
          drawn: source.drawnXLabel,
          overrideText: overrides.xLabel,
          onChanged: (text) => set(overrides.copyWith(xLabel: () => text)),
        ),
        if (isChart)
          _OverrideField(
            fieldKey: const ValueKey('figure-override-y-label'),
            label: 'Y axis title',
            drawn: source.drawnYLabel,
            overrideText: overrides.yLabel,
            onChanged: (text) => set(overrides.copyWith(yLabel: () => text)),
          ),
        if (source.hasLegend)
          DropdownButtonFormField<FigureLegendPosition?>(
            key: const ValueKey('figure-override-legend'),
            isExpanded: true,
            initialValue: overrides.legend,
            decoration: const InputDecoration(labelText: 'Legend'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Default')),
              for (final FigureLegendPosition position
                  in FigureLegendPosition.values)
                DropdownMenuItem(value: position, child: Text(position.label)),
            ],
            onChanged: (position) =>
                set(overrides.copyWith(legend: () => position)),
          ),
      ],
    );
  }
}

// A text of the source the panel can replace, with a button to go back to
// the source's. Null [onChanged] text restores it.
class _OverrideField extends StatelessWidget {
  const _OverrideField({
    required this.fieldKey,
    required this.label,
    required this.drawn,
    required this.overrideText,
    required this.onChanged,
  });

  final Key fieldKey;
  final String label;

  /// The source's text.
  final String drawn;
  final String? overrideText;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return FigureTextField(
      key: fieldKey,
      label: label,
      hint: 'None',
      value: overrideText ?? drawn,
      onChanged: (text) => onChanged(text == drawn ? null : text),
      suffix: overrideText == null
          ? null
          : IconButton(
              tooltip: 'Reset $label',
              icon: const Icon(Icons.restart_alt_rounded),
              onPressed: () => onChanged(null),
            ),
    );
  }
}
