/// A color picker with labeled groups of swatches: the chart palette,
/// black and grays, and more hues in light, mid, and deep shades.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/colors.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/styles/design_tokens.dart';

/// Picks one color from the chart palette and the SEGUL swatch library.
/// Shows the selected color's name and [warning], if any, under the
/// swatches. [keyPrefix] keys the chart palette swatches by index.
class SeguiColorPicker extends ConsumerWidget {
  const SeguiColorPicker({
    super.key,
    required this.selected,
    required this.onChanged,
    this.warning,
    this.keyPrefix = 'color-picker',
  });

  final Color selected;
  final ValueChanged<Color> onChanged;

  /// A short contrast warning for [selected], or null.
  final String? warning;
  final String keyPrefix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorChoices choices =
        ref.watch(colorChoicesProvider(theme.brightness));
    final String paletteName = ref.watch(chartPaletteProvider);
    final PaletteChoice palette = choices.palettes.firstWhere(
      (p) => p.name == paletteName,
      orElse: () => choices.palettes.first,
    );
    final List<ColorPickerGroup> groups =
        ref.watch(colorLibraryProvider).pickerGroups(palette);
    final NamedColor? current = _find(groups);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: SeguiSpacing.md,
      children: [
        for (final (int g, ColorPickerGroup group) in groups.indexed)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: SeguiSpacing.xs,
            children: [
              Text(
                group.label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (group.columns == null)
                ColorSwatchWrap(
                  colors: group.colors,
                  selected: selected,
                  onChanged: onChanged,
                  keyPrefix: g == 0 ? keyPrefix : null,
                )
              else
                ColorSwatchGrid(
                  group: group,
                  selected: selected,
                  onChanged: onChanged,
                ),
            ],
          ),
        ColorPickerStatus(color: current, warning: warning),
      ],
    );
  }

  NamedColor? _find(List<ColorPickerGroup> groups) {
    for (final ColorPickerGroup group in groups) {
      for (final NamedColor c in group.colors) {
        if (c.color.toARGB32() == selected.toARGB32()) return c;
      }
    }
    return null;
  }
}

/// Swatches that wrap onto more rows as needed.
class ColorSwatchWrap extends StatelessWidget {
  const ColorSwatchWrap({
    super.key,
    required this.colors,
    required this.selected,
    required this.onChanged,
    this.keyPrefix,
  });

  final List<NamedColor> colors;
  final Color selected;
  final ValueChanged<Color> onChanged;

  /// Keys each swatch as `<keyPrefix>-<index>` when set.
  final String? keyPrefix;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.sm,
      children: [
        for (final (int i, NamedColor c) in colors.indexed)
          ColorSwatchButton(
            key: keyPrefix == null ? null : ValueKey('$keyPrefix-$i'),
            color: c,
            isSelected: c.color.toARGB32() == selected.toARGB32(),
            onTap: () => onChanged(c.color),
          ),
      ],
    );
  }
}

/// Hues as columns, headed by the hue name, and shades as rows. The
/// group lists its colors hue by hue.
class ColorSwatchGrid extends StatelessWidget {
  const ColorSwatchGrid({
    super.key,
    required this.group,
    required this.selected,
    required this.onChanged,
  });

  final ColorPickerGroup group;
  final Color selected;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) {
    final int columns = group.columns!;
    final int rows = group.colors.length ~/ columns;
    final TextStyle? header = Theme.of(context).textTheme.labelSmall;
    // Menus ask for intrinsic sizes, which LayoutBuilder cannot give.
    return Row(
      spacing: SeguiSpacing.xs,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int h = 0; h < columns; h++)
          // Shrinks swatches to fit every hue on narrow screens.
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: SeguiControlSize.swatch,
              ),
              child: Column(
                spacing: SeguiSpacing.xs,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    // The mid shade carries the plain hue name.
                    group.colors[h * rows + rows ~/ 2].label,
                    style: header,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                  ),
                  for (int r = 0; r < rows; r++)
                    AspectRatio(
                      aspectRatio: 1,
                      child: ColorSwatchButton(
                        color: group.colors[h * rows + r],
                        isSelected:
                            group.colors[h * rows + r].color.toARGB32() ==
                                selected.toARGB32(),
                        onTap: () =>
                            onChanged(group.colors[h * rows + r].color),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A round color choice, ringed when selected, named in its tooltip.
class ColorSwatchButton extends StatelessWidget {
  const ColorSwatchButton({
    super.key,
    required this.color,
    required this.isSelected,
    required this.onTap,
    this.size = SeguiControlSize.swatch,
  });

  final NamedColor color;
  final bool isSelected;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: '${color.label} · ${color.hex}',
      child: Semantics(
        button: true,
        selected: isSelected,
        label: color.label,
        child: InkResponse(
          onTap: onTap,
          radius: size,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: color.color,
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected ? scheme.onSurface : scheme.outlineVariant,
                width: isSelected ? SeguiStroke.regular : SeguiStroke.thin,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The selected color's name and hex code, then a contrast warning.
class ColorPickerStatus extends StatelessWidget {
  const ColorPickerStatus({super.key, required this.color, this.warning});

  final NamedColor? color;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final NamedColor? color = this.color;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: SeguiSpacing.xs,
      children: [
        if (color != null)
          Text(
            '${color.label} · ${color.hex}',
            style: theme.textTheme.bodySmall,
          ),
        if (warning != null)
          Row(
            key: const ValueKey('color-picker-warning'),
            spacing: SeguiSpacing.xs,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: SeguiControlSize.iconSmall,
                color: theme.colorScheme.error,
              ),
              Flexible(
                child: Text(
                  warning!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
