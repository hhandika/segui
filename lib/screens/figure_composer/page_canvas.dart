/// The page being composed: the Typst-drawn page with a panel overlay to
/// select, reorder, and drop tray items on.
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/figure_tray.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// A4 portrait in points, used until the layout is known.
const double _defaultPageWidth = 595.28;
const double _defaultPageHeight = 841.89;

/// Page tabs above the canvas, with a button for a new page.
class FigurePageTabs extends ConsumerWidget {
  const FigurePageTabs({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return SingleChildScrollView(
      key: const ValueKey('figure-page-tabs'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: SeguiSpacing.lg,
        vertical: SeguiSpacing.sm,
      ),
      child: Row(
        spacing: SeguiSpacing.sm,
        children: [
          for (int i = 0; i < state.recipe.pages.length; i++)
            FigurePageChip(index: i, isSelected: i == state.page),
          ActionChip(
            avatar: const Icon(Icons.add),
            label: const Text('Page'),
            onPressed: composer.addPage,
          ),
        ],
      ),
    );
  }
}

/// A page tab. Panels dragged onto it move to that page.
class FigurePageChip extends ConsumerWidget {
  const FigurePageChip({
    super.key,
    required this.index,
    required this.isSelected,
  });

  final int index;
  final bool isSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    return DragTarget<FigurePanelDrag>(
      onWillAcceptWithDetails: (details) => !isSelected,
      onAcceptWithDetails: (details) =>
          composer.movePanelToPage(details.data.index, index),
      builder: (context, candidates, rejected) => ChoiceChip(
        label: Text('Page ${index + 1}'),
        selected: isSelected || candidates.isNotEmpty,
        onSelected: (_) => composer.showPage(index),
      ),
    );
  }
}

/// A panel dragged to a new place.
class FigurePanelDrag {
  const FigurePanelDrag(this.index);

  final int index;
}

/// The current page, scaled to fit, with its panels.
class FigurePageCanvas extends ConsumerWidget {
  const FigurePageCanvas({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final ({List<FigurePageBoxes> pages, String? error}) layout =
        ref.watch(figurePageBoxesProvider);
    final AsyncValue<List<Uint8List>> preview =
        ref.watch(figurePreviewProvider);
    final FigurePageBoxes? boxes =
        state.page < layout.pages.length ? layout.pages[state.page] : null;
    final List<Uint8List> images = preview.value ?? const [];
    final Uint8List? image = state.page < images.length && layout.error == null
        ? images[state.page]
        : null;
    final String? error = layout.error ??
        (preview.hasError && preview.error is FigurePreviewException
            ? preview.error.toString()
            : null);
    final double pageWidth = boxes?.widthPt ?? _defaultPageWidth;
    final double pageHeight = boxes?.heightPt ?? _defaultPageHeight;
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            const double pad = SeguiSpacing.xxl;
            final double scale = [
              (constraints.maxWidth - 2 * pad) / pageWidth,
              (constraints.maxHeight - 2 * pad) / pageHeight,
            ].reduce((a, b) => a < b ? a : b).clamp(0.05, 8.0);
            return InteractiveViewer(
              maxScale: 6,
              boundaryMargin: const EdgeInsets.all(pad),
              child: Center(
                child: SizedBox(
                  width: pageWidth * scale,
                  height: pageHeight * scale,
                  child: FigurePageSurface(
                    image: image,
                    boxes: boxes?.panels ?? const [],
                    scale: scale,
                    isDrawing: preview.isLoading,
                  ),
                ),
              ),
            );
          }),
        ),
        if (error != null) FigureErrorBanner(message: error),
      ],
    );
  }
}

/// The page: its drawing, or a blank page, under the panel overlay. Tray
/// items dropped here join the page.
class FigurePageSurface extends ConsumerWidget {
  const FigurePageSurface({
    super.key,
    required this.image,
    required this.boxes,
    required this.scale,
    required this.isDrawing,
  });

  final Uint8List? image;
  final List<FigurePanelBox> boxes;

  /// Logical pixels per point.
  final double scale;
  final bool isDrawing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposerState state = ref.watch(figureComposerProvider);
    final ColorScheme colors = Theme.of(context).colorScheme;
    final List<FigurePanel> panels = state.currentPage.panels;
    final Uint8List? image = this.image;
    return DragTarget<FigureTrayDrag>(
      onAcceptWithDetails: (details) => ref
          .read(figureComposerProvider.notifier)
          .addSource(details.data.source, id: details.data.id),
      builder: (context, candidates, rejected) => Material(
        elevation: SeguiElevation.medium,
        color: state.recipe.layout.isDark ? Colors.black : Colors.white,
        shape: candidates.isEmpty
            ? null
            : RoundedRectangleBorder(
                side: BorderSide(
                  color: colors.primary,
                  width: SeguiStroke.regular,
                ),
              ),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => ref.read(figureComposerProvider.notifier).select(null),
          child: Stack(
            children: [
              if (image != null)
                Positioned.fill(
                  child: Image.memory(
                    image,
                    fit: BoxFit.fill,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              if (panels.isEmpty)
                FigureEmptyPageHint(isDark: state.recipe.layout.isDark),
              for (final FigurePanelBox box in boxes)
                if (box.index < panels.length)
                  Positioned(
                    left: box.xPt * scale,
                    top: box.yPt * scale,
                    width: box.widthPt * scale,
                    height: box.heightPt * scale,
                    child: FigurePanelOverlay(
                      index: box.index,
                      panel: panels[box.index],
                      isSelected: state.selected == box.index,
                      showName: image == null,
                    ),
                  ),
              if (isDrawing)
                const Positioned(
                  top: SeguiSpacing.sm,
                  right: SeguiSpacing.sm,
                  child: SizedBox.square(
                    dimension: SeguiControlSize.iconSmall,
                    child: CircularProgressIndicator(
                      strokeWidth: SeguiStroke.regular,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A panel's outline: tap to select, drag onto another panel to swap
/// places, or onto a page tab to move it there.
class FigurePanelOverlay extends ConsumerWidget {
  const FigurePanelOverlay({
    super.key,
    required this.index,
    required this.panel,
    required this.isSelected,
    required this.showName,
  });

  final int index;
  final FigurePanel panel;
  final bool isSelected;

  /// Names the panel while the page has no drawing yet.
  final bool showName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureComposer composer = ref.read(figureComposerProvider.notifier);
    final ThemeData theme = Theme.of(context);
    final FigureSource? source =
        ref.watch(figureComposerProvider).recipe.sources[panel.source];
    final bool isStale = ref.watch(figureSourceStatusProvider).maybeWhen(
          data: (statuses) => switch (statuses[panel.source]) {
            FigureSourceStatus.changed || FigureSourceStatus.missing => true,
            _ => false,
          },
          orElse: () => false,
        );
    final String name = source?.name ?? panel.source;
    final Widget outline = DragTarget<FigurePanelDrag>(
      onWillAcceptWithDetails: (details) => details.data.index != index,
      onAcceptWithDetails: (details) =>
          composer.movePanel(details.data.index, index),
      builder: (context, candidates, rejected) {
        final bool isActive = isSelected || candidates.isNotEmpty;
        return GestureDetector(
          onTap: () => composer.select(index),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: showName
                  ? theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.6)
                  : Colors.transparent,
              border: Border.all(
                color: isActive
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
                width: isActive ? SeguiStroke.regular : SeguiStroke.thin,
              ),
            ),
            child: Stack(
              children: [
                if (showName)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(SeguiSpacing.xs),
                      child: Text(
                        name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                  ),
                if (isStale)
                  Positioned(
                    top: SeguiSpacing.xs,
                    right: SeguiSpacing.xs,
                    child: Tooltip(
                      message: 'Source file changed or missing',
                      child: Icon(
                        Icons.warning_amber_rounded,
                        size: SeguiControlSize.iconSmall,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
    final FigureDragFeedback feedback = FigureDragFeedback(label: name);
    // Phones scroll and zoom with one finger, so dragging waits for a long
    // press there.
    if (isPhoneScreen(context)) {
      return LongPressDraggable<FigurePanelDrag>(
        data: FigurePanelDrag(index),
        feedback: feedback,
        child: outline,
      );
    }
    return Draggable<FigurePanelDrag>(
      data: FigurePanelDrag(index),
      feedback: feedback,
      child: outline,
    );
  }
}

/// Shown on a page without panels.
class FigureEmptyPageHint extends StatelessWidget {
  const FigureEmptyPageHint({super.key, required this.isDark});

  /// The page is black, as a dark figure.
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // The page has the figure's colors, not the app's.
    final Color ink = isDark ? Colors.white70 : Colors.black54;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SeguiSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: SeguiSpacing.md,
          children: [
            Icon(
              Icons.dashboard_customize_outlined,
              size: SeguiControlSize.iconLarge,
              color: ink,
            ),
            Text(
              'Add trees and charts from the tray.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why the page cannot be drawn.
class FigureErrorBanner extends StatelessWidget {
  const FigureErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SeguiSpacing.xl,
          vertical: SeguiSpacing.md,
        ),
        child: Row(
          spacing: SeguiSpacing.md,
          children: [
            Icon(Icons.error_outline, color: colors.onErrorContainer),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: colors.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
