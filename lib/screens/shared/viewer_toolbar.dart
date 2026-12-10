import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/keyboard.dart';
import 'package:segui/styles/design_tokens.dart';

/// Shortcut that shows or hides a viewer's display settings: Cmd + \ on
/// Apple platforms, Ctrl + \ elsewhere.
SingleActivator get viewerSettingsShortcut => SingleActivator(
      LogicalKeyboardKey.backslash,
      meta: PlatformKeys.isApple,
      control: !PlatformKeys.isApple,
    );

/// Shows or hides a viewer's display settings, with the shortcut in its
/// tooltip.
class ViewerSettingsToggle extends StatelessWidget {
  const ViewerSettingsToggle({
    super.key,
    required this.isShown,
    required this.onPressed,
  });

  final bool isShown;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final String shortcut = '${PlatformKeys.primaryLabel} + \\';
    return IconButton(
      tooltip:
          isShown ? 'Hide settings ($shortcut)' : 'Show settings ($shortcut)',
      icon: Icon(
        isShown ? Icons.keyboard_arrow_up_rounded : Icons.tune_rounded,
      ),
      onPressed: onPressed,
    );
  }
}

/// Folds a viewer's overview away on phones, or shows it again, so the
/// view below gets more room.
class ViewerFoldToggle extends StatelessWidget {
  const ViewerFoldToggle({
    super.key,
    required this.isShown,
    required this.onPressed,
  });

  final bool isShown;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: isShown ? 'Hide overview' : 'Show overview',
      icon: Icon(
        isShown
            ? Icons.keyboard_arrow_up_rounded
            : Icons.keyboard_arrow_down_rounded,
      ),
      onPressed: onPressed,
    );
  }
}

/// Controls with an optional muted label, set off from the previous group
/// by a divider. Controls wrap when the group is wider than the toolbar.
class ViewerToolbarGroup extends StatelessWidget {
  const ViewerToolbarGroup({
    super.key,
    required this.child,
    this.label,
    this.isFirst = false,
  });

  final Widget child;
  final String? label;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? label = this.label;
    return Container(
      padding: EdgeInsets.only(
        left: isFirst ? 0 : SeguiSpacing.lg,
        right: SeguiSpacing.lg,
      ),
      decoration: isFirst
          ? null
          : BoxDecoration(
              border: Border(
                left: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
      child: Wrap(
        spacing: SeguiSpacing.sm,
        runSpacing: SeguiSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (label != null)
            Text(
              label,
              style: theme.textTheme.labelSmall!.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Muted heading of a settings section in a viewer panel, set off from the
/// section above by a divider unless [isFirst].
class ViewerSectionHeading extends StatelessWidget {
  const ViewerSectionHeading(this.label, {super.key, this.isFirst = false});

  final String label;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isFirst)
          const SizedBox(height: SeguiSpacing.xs)
        else ...[
          const SizedBox(height: SeguiSpacing.md),
          const Divider(height: SeguiStroke.thin),
          const SizedBox(height: SeguiSpacing.md),
        ],
        Text(
          label,
          style: theme.textTheme.labelMedium!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: SeguiSpacing.xs),
      ],
    );
  }
}
