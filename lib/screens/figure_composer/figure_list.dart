/// Header and row menu shared by the tray and saved figures.
library;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// A count with a Select button, or the selection's count and actions.
class FigureListHeader extends StatelessWidget {
  const FigureListHeader({
    super.key,
    required this.title,
    required this.isSelecting,
    required this.selected,
    required this.onSelect,
    required this.onDone,
    required this.actions,
  });

  /// Shown when not selecting, such as the item count; may be empty.
  final String title;
  final bool isSelecting;

  /// How many items are selected.
  final int selected;
  final VoidCallback onSelect;
  final VoidCallback onDone;

  /// Buttons acting on the selection.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    if (!isSelecting) {
      return SectionHeader(
        title: title,
        action: TextButton(
          key: const ValueKey('figure-list-select'),
          onPressed: onSelect,
          child: const Text('Select'),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: '$selected selected',
          action: IconButton(
            key: const ValueKey('figure-list-done'),
            tooltip: 'Done',
            icon: const Icon(Icons.close_rounded),
            onPressed: onDone,
          ),
        ),
        Wrap(spacing: SeguiSpacing.xs, children: actions),
      ],
    );
  }
}

/// One item of a [FigureRowMenu].
class FigureMenuAction<T> {
  const FigureMenuAction({
    required this.value,
    required this.label,
    required this.icon,
    this.isDestructive = false,
  });

  final T value;
  final String label;
  final IconData icon;

  /// Shown last in the error color, after a divider, such as Remove.
  final bool isDestructive;
}

/// A row's ⋮ menu: a popup on larger screens and a bottom sheet on phones.
class FigureRowMenu<T> extends StatelessWidget {
  const FigureRowMenu({
    super.key,
    required this.title,
    required this.actions,
    required this.onSelected,
  });

  /// Heading of the sheet on phones, such as the item's name.
  final String title;
  final List<FigureMenuAction<T>> actions;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    if (isPhoneScreen(context)) {
      return IconButton(
        tooltip: 'More',
        icon: Icon(Icons.adaptive.more_rounded),
        onPressed: () async {
          final T? value = await showModalBottomSheet<T>(
            context: context,
            builder: (context) =>
                FigureRowMenuSheet<T>(title: title, actions: _ordered),
          );
          if (value != null && context.mounted) onSelected(value);
        },
      );
    }
    return PopupMenuButton<T>(
      tooltip: 'More',
      icon: Icon(Icons.adaptive.more_rounded),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final (int i, FigureMenuAction<T> action) in _ordered.indexed) ...[
          if (_startsDestructive(i)) const PopupMenuDivider(),
          PopupMenuItem<T>(
            value: action.value,
            child: FigureMenuLabel(action: action),
          ),
        ],
      ],
    );
  }

  List<FigureMenuAction<T>> get _ordered => [
        ...actions.where((a) => !a.isDestructive),
        ...actions.where((a) => a.isDestructive),
      ];

  bool _startsDestructive(int i) {
    final List<FigureMenuAction<T>> ordered = _ordered;
    return i > 0 && ordered[i].isDestructive && !ordered[i - 1].isDestructive;
  }
}

/// The actions of a [FigureRowMenu] in a bottom sheet. Pops the picked
/// action's value.
class FigureRowMenuSheet<T> extends StatelessWidget {
  const FigureRowMenuSheet({
    super.key,
    required this.title,
    required this.actions,
  });

  final String title;

  /// In order, destructive ones last.
  final List<FigureMenuAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(SeguiSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SeguiSpacing.xl,
                0,
                SeguiSpacing.xl,
                SeguiSpacing.md,
              ),
              child: Text(
                title,
                style: theme.textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            for (final (int i, FigureMenuAction<T> action)
                in actions.indexed) ...[
              if (i > 0 &&
                  action.isDestructive &&
                  !actions[i - 1].isDestructive)
                const CommonDivider(),
              ListTile(
                shape: const RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.all(Radius.circular(SeguiRadius.lg)),
                ),
                title: FigureMenuLabel(action: action),
                onTap: () => Navigator.of(context).pop(action.value),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Icon and label of a menu action, in the error color when destructive.
class FigureMenuLabel extends StatelessWidget {
  const FigureMenuLabel({super.key, required this.action});

  final FigureMenuAction<Object?> action;

  @override
  Widget build(BuildContext context) {
    final Color? color =
        action.isDestructive ? Theme.of(context).colorScheme.error : null;
    return Row(
      children: [
        Icon(action.icon, color: color),
        const SizedBox(width: SeguiSpacing.lg),
        Flexible(child: Text(action.label, style: TextStyle(color: color))),
      ],
    );
  }
}
