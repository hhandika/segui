/// A custom background for the tree viewer, the figure composer, and
/// exported figures, and the theme that reads on it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/color_picker.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

/// Turns a custom background on or off and picks its color. Off keeps
/// the default background.
class FigureBackgroundSetting extends StatelessWidget {
  const FigureBackgroundSetting({
    super.key,
    required this.background,
    required this.onChanged,
    this.keyPrefix = 'figure-background',
  });

  /// The custom background, or null for the default.
  final Color? background;
  final ValueChanged<Color?> onChanged;
  final String keyPrefix;

  /// First color when the custom background is turned on.
  static const Color start = Color(0xFFFFFFFF);

  @override
  Widget build(BuildContext context) {
    final Color? background = this.background;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.sm,
      children: [
        SwitchListTile(
          key: ValueKey('$keyPrefix-switch'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Custom background'),
          value: background != null,
          onChanged: (on) => onChanged(on ? start : null),
        ),
        if (background != null)
          SeguiColorPicker(
            keyPrefix: keyPrefix,
            selected: background,
            onChanged: onChanged,
          ),
      ],
    );
  }
}

/// Draws [child] on [color] with a theme that reads on it: light or dark
/// as the color asks, with the color as its surface. Without a color,
/// [child] keeps the current theme.
class FigureBackgroundTheme extends ConsumerWidget {
  const FigureBackgroundTheme({
    super.key,
    required this.color,
    required this.child,
  });

  final Color? color;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color? color = this.color;
    if (color == null) return child;
    final ThemeData current = Theme.of(context);
    final Brightness brightness = ThemeData.estimateBrightnessForColor(color);
    final ThemeData base = brightness == current.brightness
        ? current
        : brightness == Brightness.dark
            ? SeguiTheme.darkTheme(
                colors: ref.watch(seguiColorsProvider(Brightness.dark)),
              )
            : SeguiTheme.lightTheme(
                colors: ref.watch(seguiColorsProvider(Brightness.light)),
              );
    return Theme(
      data: base.copyWith(
        colorScheme: base.colorScheme.copyWith(surface: color),
      ),
      child: ColoredBox(color: color, child: child),
    );
  }
}
