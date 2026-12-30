/// Hex codes of the chosen colors, to copy into other programs.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/colors.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// The codes of each group. Selecting one copies it.
class ColorCodesCard extends StatelessWidget {
  const ColorCodesCard({super.key, required this.groups});

  final List<ColorCodeGroup> groups;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // Same card as the preview.
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(SeguiFormLayout.cardRadius),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      padding: const EdgeInsets.all(SeguiFormLayout.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SeguiSpacing.md,
        children: [
          Text('Palette Hex Codes', style: theme.textTheme.titleMedium),
          for (final ColorCodeGroup group in groups)
            ColorCodeList(group: group, showsLabel: groups.length > 1),
        ],
      ),
    );
  }
}

/// The codes of [group] with **Copy all** on the same row.
class ColorCodeList extends StatelessWidget {
  const ColorCodeList({
    super.key,
    required this.group,
    required this.showsLabel,
  });

  final ColorCodeGroup group;
  final bool showsLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.xs,
      children: [
        if (showsLabel)
          Text(
            group.label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: SeguiSpacing.sm,
          children: [
            Expanded(
              child: Wrap(
                spacing: SeguiSpacing.sm,
                runSpacing: SeguiSpacing.xs,
                children: [
                  for (final NamedColor color in group.colors)
                    ActionChip(
                      avatar: ColorCodeSwatch(color: color.color),
                      label: Text(
                        group.showsNames
                            ? '${color.label} · ${color.hex}'
                            : color.hex,
                      ),
                      tooltip: 'Copy ${color.hex}',
                      onPressed: () =>
                          _copy(context, color.hex, 'Copied ${color.hex}'),
                    ),
                ],
              ),
            ),
            if (group.colors.length > 1)
              CopyAllButton(
                key: ValueKey('copy-all-${group.label}'),
                onPressed: () => _copy(
                  context,
                  group.text,
                  'Copied ${group.colors.length} colors',
                ),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _copy(BuildContext context, String text, String message) async {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Copies every code. Phones show only the icon.
class CopyAllButton extends StatelessWidget {
  const CopyAllButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (isPhoneScreen(context)) {
      return IconButton(
        icon: const Icon(Icons.copy_outlined),
        tooltip: 'Copy all',
        onPressed: onPressed,
      );
    }
    return TextButton.icon(
      icon: const Icon(Icons.copy_outlined),
      label: const Text('Copy all'),
      onPressed: onPressed,
    );
  }
}

/// A round sample of [color].
class ColorCodeSwatch extends StatelessWidget {
  const ColorCodeSwatch({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
          width: SeguiStroke.thin,
        ),
      ),
      child: const SizedBox.square(dimension: SeguiControlSize.iconSmall),
    );
  }
}
