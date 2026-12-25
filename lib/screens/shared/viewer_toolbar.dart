import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/keyboard.dart';
import 'package:segui/styles/decoration.dart';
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
    final Widget controls = Wrap(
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
    );
    return Padding(
      padding: const EdgeInsets.only(right: SeguiSpacing.lg),
      child: LayoutBuilder(
        // In a scrolling toolbar the width is open, so the controls keep
        // one line instead of wrapping.
        builder: (context, constraints) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // One height in every toolbar, centered on the group, so tall
            // controls such as sliders leave it the same.
            if (!isFirst) ...[
              Container(
                key: const ValueKey('viewer-toolbar-divider'),
                width: SeguiStroke.thin,
                height: SeguiControlSize.toolbarDivider,
                color: theme.colorScheme.outlineVariant,
              ),
              const SizedBox(width: SeguiSpacing.lg),
            ],
            if (constraints.hasBoundedWidth)
              Flexible(child: controls)
            else
              controls,
          ],
        ),
      ),
    );
  }
}

/// Viewer toolbar groups: wrapped onto more lines when the panel is wide,
/// or kept on one line that scrolls sideways when it is narrow, so no
/// group overflows.
class ViewerToolbar extends StatefulWidget {
  const ViewerToolbar({
    super.key,
    required this.children,
    this.runSpacing = SeguiSpacing.md,
    this.wrapWidth = expandedScreenSize,
    this.isSingleLine = false,
  });

  /// The groups, usually [ViewerToolbarGroup]s.
  final List<Widget> children;

  /// Gap between wrapped lines.
  final double runSpacing;

  /// Narrowest width that wraps the groups instead of scrolling them.
  final double wrapWidth;

  /// Whether the groups keep one line at any width, and scroll when they do
  /// not fit.
  final bool isSingleLine;

  @override
  State<ViewerToolbar> createState() => _ViewerToolbarState();
}

class _ViewerToolbarState extends State<ViewerToolbar> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!widget.isSingleLine && constraints.maxWidth >= widget.wrapWidth) {
          return Wrap(
            runSpacing: widget.runSpacing,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: widget.children,
          );
        }
        return Scrollbar(
          controller: _scroll,
          child: SingleChildScrollView(
            key: const ValueKey('viewer-toolbar-scroll'),
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            // Room for the scrollbar under the controls. Single lines
            // rarely scroll, so they leave it out.
            padding: EdgeInsets.only(
              bottom: widget.isSingleLine ? 0 : SeguiSpacing.md,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: widget.children,
            ),
          ),
        );
      },
    );
  }
}

/// A choice in a [ViewerChoiceMenu]; one with a reason is turned off and
/// says why.
typedef ViewerChoice<T> = ({T value, String label, String? reason});

/// A button as wide as the picked choice, which opens a menu of [choices],
/// for compact toolbars. It looks like the dropdowns of full toolbars, which
/// take the width of their widest choice.
class ViewerChoiceMenu<T> extends StatelessWidget {
  const ViewerChoiceMenu({
    super.key,
    required this.value,
    required this.choices,
    required this.onSelected,
    this.maxLabelWidth = double.infinity,
    this.selectedLabel,
    this.tapGroup,
  });

  final T value;
  final List<ViewerChoice<T>> choices;
  final ValueChanged<T> onSelected;

  /// Widest label on the button; longer ones are cut.
  final double maxLabelWidth;

  /// Shorter label for the button, or null for the picked choice's own.
  final String? selectedLabel;

  /// Tap region the menu belongs to, or null for none.
  final Object? tapGroup;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return MenuAnchor(
      menuChildren: [
        for (final ViewerChoice<T> choice in choices)
          TapRegion(
            groupId: tapGroup,
            child: ViewerMenuItem(
              icon: choice.value == value ? Icons.check_rounded : null,
              label: choice.label,
              reason: choice.reason,
              onPressed: () => onSelected(choice.value),
            ),
          ),
      ],
      builder: (context, menu, _) => TextButton.icon(
        style: TextButton.styleFrom(
          visualDensity: controlDensity(context),
          minimumSize: Size.zero,
          padding: dropdownPadding,
          foregroundColor: theme.colorScheme.onSurface,
          iconColor: theme.colorScheme.onSurfaceVariant,
          iconSize: SeguiControlSize.icon,
          textStyle: theme.textTheme.titleMedium,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SeguiRadius.sm),
          ),
        ),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.arrow_drop_down_rounded),
        label: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxLabelWidth),
          child: Text(
            selectedLabel ??
                choices.firstWhere((choice) => choice.value == value).label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// A menu item, turned off with its [reason] shown after the label.
class ViewerMenuItem extends StatelessWidget {
  const ViewerMenuItem({
    super.key,
    required this.icon,
    required this.label,
    required this.reason,
    required this.onPressed,
  });

  /// Icon before the label, or null to leave its room empty.
  final IconData? icon;
  final String label;
  final String? reason;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return MenuItemButton(
      leadingIcon: Icon(icon),
      onPressed: reason == null ? onPressed : null,
      trailingIcon: reason == null
          ? null
          : Text(
              reason!,
              style: theme.textTheme.bodySmall!.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
      child: Text(label),
    );
  }
}

/// Muted heading of a settings section in a viewer panel, set off from the
/// section above by a divider unless [isFirst].
class ViewerSectionHeading extends StatelessWidget {
  const ViewerSectionHeading(
    this.label, {
    super.key,
    this.isFirst = false,
    this.description,
    this.link,
    this.onLink,
  });

  final String label;
  final bool isFirst;

  /// Short help shown under the heading.
  final String? description;

  /// Words of [description] that open [onLink] when tapped.
  final String? link;
  final VoidCallback? onLink;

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
        Text(label, style: theme.textTheme.titleSmall),
        if (description case final String text) ...[
          const SizedBox(height: SeguiSpacing.xxs),
          ViewerLinkedText(text: text, link: link, onLink: onLink),
        ],
        const SizedBox(height: SeguiSpacing.xs),
      ],
    );
  }
}

/// Muted help text, with [link] words that open [onLink] when tapped.
class ViewerLinkedText extends StatefulWidget {
  const ViewerLinkedText({
    super.key,
    required this.text,
    this.link,
    this.onLink,
  });

  final String text;
  final String? link;
  final VoidCallback? onLink;

  @override
  State<ViewerLinkedText> createState() => _ViewerLinkedTextState();
}

class _ViewerLinkedTextState extends State<ViewerLinkedText> {
  final TapGestureRecognizer _tap = TapGestureRecognizer();

  @override
  void dispose() {
    _tap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final String? link = widget.link;
    final int start = link == null ? -1 : widget.text.indexOf(link);
    if (link == null || start < 0 || widget.onLink == null) {
      return Text(widget.text, style: style);
    }
    _tap.onTap = widget.onLink;
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: widget.text.substring(0, start)),
          TextSpan(
            text: link,
            recognizer: _tap,
            mouseCursor: SystemMouseCursors.click,
            style: TextStyle(
              color: theme.colorScheme.primary,
              decoration: TextDecoration.underline,
              decorationColor: theme.colorScheme.primary,
            ),
          ),
          TextSpan(text: widget.text.substring(start + link.length)),
        ],
      ),
    );
  }
}
