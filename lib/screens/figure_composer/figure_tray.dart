/// The figure tray: trees and charts collected for composed figures.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/styles/design_tokens.dart';

/// App bar button that opens the composer, with the tray count.
class FigureTrayButton extends ConsumerWidget {
  const FigureTrayButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int count = ref.watch(figureTrayProvider).length;
    return IconButton(
      key: const ValueKey('figure-tray-button'),
      tooltip: 'Compose figure',
      onPressed: () => openFigureComposer(Navigator.of(context)),
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        child: const Icon(Icons.dashboard_customize_outlined),
      ),
    );
  }
}

/// Tray items to add to the page, by tap or drag.
class FigureTrayList extends ConsumerWidget {
  const FigureTrayList({super.key, this.onAdded});

  /// Called after an item is added, such as to close a sheet.
  final VoidCallback? onAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Map<String, FigureSource> tray = ref.watch(figureTrayProvider);
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SeguiSpacing.xl,
            SeguiSpacing.lg,
            SeguiSpacing.sm,
            SeguiSpacing.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text('Tray', style: theme.textTheme.titleSmall),
              ),
              if (tray.isNotEmpty)
                TextButton(
                  onPressed: () =>
                      ref.read(figureTrayProvider.notifier).clear(),
                  child: const Text('Clear'),
                ),
            ],
          ),
        ),
        if (tray.isEmpty)
          Padding(
            padding: const EdgeInsets.all(SeguiSpacing.xl),
            child: Text(
              'Use Add to figure when exporting a tree or chart.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final MapEntry<String, FigureSource> e in tray.entries)
                  FigureTrayTile(id: e.key, source: e.value, onAdded: onAdded),
              ],
            ),
          ),
      ],
    );
  }
}

/// One tray item. Drag it onto the page, or tap to add it at the end.
class FigureTrayTile extends ConsumerWidget {
  const FigureTrayTile({
    super.key,
    required this.id,
    required this.source,
    this.onAdded,
  });

  final String id;
  final FigureSource source;
  final VoidCallback? onAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget tile = ListTile(
      dense: true,
      leading: FigureSourceIcon(source: source),
      title: Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: source.path.isEmpty
          ? null
          : Text(
              p.basename(source.path),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      onTap: () => _add(ref),
      trailing: IconButton(
        tooltip: 'Remove from tray',
        icon: const Icon(Icons.close),
        onPressed: () => ref.read(figureTrayProvider.notifier).remove(id),
      ),
    );
    return Draggable<FigureTrayDrag>(
      data: FigureTrayDrag(id, source),
      feedback: FigureDragFeedback(label: source.name),
      childWhenDragging: Opacity(opacity: 0.5, child: tile),
      child: tile,
    );
  }

  void _add(WidgetRef ref) {
    ref.read(figureComposerProvider.notifier).addSource(source, id: id);
    onAdded?.call();
  }
}

/// A tray item dragged onto the page.
class FigureTrayDrag {
  const FigureTrayDrag(this.id, this.source);

  final String id;
  final FigureSource source;
}

/// Tree or chart icon of a source.
class FigureSourceIcon extends StatelessWidget {
  const FigureSourceIcon({super.key, required this.source});

  final FigureSource source;

  @override
  Widget build(BuildContext context) {
    return Icon(
      source.isTree ? Icons.account_tree_outlined : Icons.bar_chart_outlined,
    );
  }
}

/// What follows the pointer while dragging a panel or tray item.
class FigureDragFeedback extends StatelessWidget {
  const FigureDragFeedback({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      elevation: SeguiElevation.high,
      borderRadius: BorderRadius.circular(SeguiRadius.sm),
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SeguiSpacing.lg,
          vertical: SeguiSpacing.sm,
        ),
        child: Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}
