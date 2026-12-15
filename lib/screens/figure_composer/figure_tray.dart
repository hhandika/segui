/// The figure tray: trees and charts collected for composed figures.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/composer_toolbar.dart';
import 'package:segui/screens/figure_composer/saved_figures.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Tray and saved figures beside the page on wide windows.
class FigureTrayPanel extends StatelessWidget {
  const FigureTrayPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return OutlinedPanel(
      width: toolListWidth,
      child: ListView(
        key: const ValueKey('figure-tray-panel'),
        padding: const EdgeInsets.all(SeguiSpacing.lg),
        children: const [
          FigureTraySection(),
          SizedBox(height: SeguiSpacing.xl),
          SavedFiguresSection(),
        ],
      ),
    );
  }
}

/// Tray and saved figures in a sheet on narrow windows, with the items
/// phones have no toolbar for. Adding one or opening a figure closes the
/// sheet.
class FigureTraySheet extends StatelessWidget {
  const FigureTraySheet({super.key});

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.of(context).pop();
    return SheetContent(
      title: 'Tray',
      hasDone: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isPhoneScreen(context)) ...[
            FigureAddControls(isLabeled: true, onAdded: close),
            const SizedBox(height: SeguiSpacing.xl),
          ],
          FigureTraySection(onAdded: close),
          const SizedBox(height: SeguiSpacing.xl),
          SavedFiguresSection(onOpened: close),
        ],
      ),
    );
  }
}

/// Tray items to add to the page, by tap or drag.
class FigureTraySection extends ConsumerWidget {
  const FigureTraySection({super.key, this.onAdded});

  /// Called after an item is added, such as to close a sheet.
  final VoidCallback? onAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Map<String, FigureSource> tray = ref.watch(figureTrayProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Tray',
          action: tray.isEmpty
              ? null
              : TextButton(
                  onPressed: () =>
                      ref.read(figureTrayProvider.notifier).clear(),
                  child: const Text('Clear'),
                ),
        ),
        if (tray.isEmpty)
          const FigurePanelNote(text: 'Add trees and charts from Export figure')
        else
          for (final MapEntry<String, FigureSource> e in tray.entries)
            // Material keeps ink splashes above the panel background.
            Material(
              type: MaterialType.transparency,
              child: FigureTrayTile(
                id: e.key,
                source: e.value,
                onAdded: onAdded,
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
      contentPadding: EdgeInsets.zero,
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
        icon: const Icon(Icons.close_rounded),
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
      color: getIconColor(context),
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
