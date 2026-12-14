/// The page being composed: the Typst-drawn page with a panel overlay to
/// select, reorder, and drop tray items on.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/figure_tray.dart';
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// A4 portrait in points, used until the layout is known.
const double _defaultPageWidth = 595.28;
const double _defaultPageHeight = 841.89;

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

/// The current page at the chosen zoom, with its panels.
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
    final FigureZoom zoom = ref.watch(figureZoomProvider);
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            const double pad = SeguiSpacing.xxl;
            final double fitWidth =
                (constraints.maxWidth - 2 * pad) / pageWidth;
            final double fitHeight =
                (constraints.maxHeight - 2 * pad) / pageHeight;
            _reportFits(
              ref,
              (
                window: (fitWidth < fitHeight ? fitWidth : fitHeight) /
                    figureActualScale,
                width: fitWidth / figureActualScale,
              ),
            );
            final double scale = switch (zoom.fit) {
              FigureFit.window => fitWidth < fitHeight ? fitWidth : fitHeight,
              FigureFit.width => fitWidth,
              null => zoom.scale * figureActualScale,
            }
                .clamp(0.05, 8.0);
            final Widget page = SizedBox(
              width: pageWidth * scale,
              height: pageHeight * scale,
              child: FigurePageSurface(
                image: image,
                boxes: boxes?.panels ?? const [],
                scale: scale,
                isDrawing: preview.isLoading,
              ),
            );
            // A page larger than the window scrolls; a fitted one zooms by
            // pinching. Each zoom starts from an unmoved view.
            final Widget view = zoom.fit == FigureFit.window
                ? InteractiveViewer(
                    key: ValueKey(zoom),
                    maxScale: 6,
                    boundaryMargin: const EdgeInsets.all(pad),
                    child: Center(child: page),
                  )
                : SingleChildScrollView(
                    key: ValueKey(zoom),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: constraints.maxWidth,
                          minHeight: constraints.maxHeight,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(pad),
                          child: Center(child: page),
                        ),
                      ),
                    ),
                  );
            return view;
          }),
        ),
        if (error != null) FigureErrorBanner(message: error),
      ],
    );
  }
}

// The zoom controls in the toolbar need the fits of this layout. They are
// stored after the frame, so the layout itself changes no state.
void _reportFits(WidgetRef ref, FigureFitScales fits) {
  if (ref.read(figureFitScalesProvider) == fits) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    ref.read(figureFitScalesProvider.notifier).set(fits);
  });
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
    final Color pageColor = state.currentPage.pageColor(state.recipe.layout);
    final Uint8List? image = this.image;
    return DragTarget<FigureTrayDrag>(
      onAcceptWithDetails: (details) => ref
          .read(figureComposerProvider.notifier)
          .addSource(details.data.source, id: details.data.id),
      builder: (context, candidates, rejected) => Material(
        elevation: SeguiElevation.medium,
        color: pageColor,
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
                  // Previews the drawing only; exports keep their colors.
                  child: ColorVisionFilter(
                    child: Image.memory(
                      image,
                      fit: BoxFit.fill,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                ),
              if (panels.isEmpty)
                FigureEmptyPageHint(
                  isDark: ThemeData.estimateBrightnessForColor(pageColor) ==
                      Brightness.dark,
                ),
              for (final FigurePanelBox box in boxes)
                if (box.index < panels.length)
                  Positioned(
                    left: box.xPt * scale,
                    // The outline takes in the title row above the panel.
                    top: (box.yPt - box.titleHeightPt) * scale,
                    width: box.widthPt * scale,
                    height: box.heightPt * scale,
                    child: FigurePanelOverlay(
                      index: box.index,
                      panel: panels[box.index],
                      isSelected: state.selected == box.index,
                      showName: image == null,
                      titleHeight: box.titleHeightPt * scale,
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

/// A panel's outline: tap to select, double-tap to edit its title, drag
/// onto another panel to swap places, or onto a page tab to move it there.
class FigurePanelOverlay extends ConsumerStatefulWidget {
  const FigurePanelOverlay({
    super.key,
    required this.index,
    required this.panel,
    required this.isSelected,
    required this.showName,
    this.titleHeight = 0,
  });

  final int index;
  final FigurePanel panel;
  final bool isSelected;

  /// Names the panel while the page has no drawing yet.
  final bool showName;

  /// Height of the panel's title row on screen, or 0 without a title.
  final double titleHeight;

  @override
  ConsumerState<FigurePanelOverlay> createState() => _FigurePanelOverlayState();
}

class _FigurePanelOverlayState extends ConsumerState<FigurePanelOverlay> {
  bool _isEditing = false;

  @override
  Widget build(BuildContext context) {
    final int index = widget.index;
    final FigurePanel panel = widget.panel;
    final bool isSelected = widget.isSelected;
    final bool showName = widget.showName;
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
          onDoubleTap: () {
            composer.select(index);
            setState(() => _isEditing = true);
          },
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
                if (_isEditing)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: FigureInlineTitle(
                      key: ValueKey('figure-inline-title-$index'),
                      title: panel.title ?? '',
                      onDone: (title) {
                        setState(() => _isEditing = false);
                        if (title != null && title != (panel.title ?? '')) {
                          ref.read(figureComposerProvider.notifier).updatePanel(
                                (p) => p.copyWith(title: () => title),
                              );
                        }
                      },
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

/// A panel's title typed on the page. Enter or a tap elsewhere keeps it;
/// Escape drops the edit.
class FigureInlineTitle extends StatefulWidget {
  const FigureInlineTitle({
    super.key,
    required this.title,
    required this.onDone,
  });

  final String title;

  /// Called with the title kept, or null when the edit is dropped.
  final ValueChanged<String?> onDone;

  @override
  State<FigureInlineTitle> createState() => _FigureInlineTitleState();
}

class _FigureInlineTitleState extends State<FigureInlineTitle> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.title);
  bool _isDone = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      elevation: SeguiElevation.medium,
      color: theme.colorScheme.surface,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => _finish(null),
        },
        child: TextField(
          controller: _controller,
          autofocus: true,
          style: theme.textTheme.bodySmall,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'Panel title',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (text) => _finish(text),
          onTapOutside: (_) => _finish(_controller.text),
        ),
      ),
    );
  }

  void _finish(String? title) {
    if (_isDone) return;
    _isDone = true;
    widget.onDone(title);
  }
}

/// Shown on a page without panels.
class FigureEmptyPageHint extends StatelessWidget {
  const FigureEmptyPageHint({super.key, required this.isDark});

  /// The page is dark, so the hint is light.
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

/// Zoom out, the zoom shown with a menu of fits and steps, and zoom in,
/// as in the alignment viewer's toolbar.
class FigureZoomControls extends ConsumerWidget {
  const FigureZoomControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FigureZoomNotifier zoom = ref.read(figureZoomProvider.notifier);
    final double scale = figureZoomFraction(
      ref.watch(figureZoomProvider),
      ref.watch(figureFitScalesProvider),
    );
    final VisualDensity density = controlDensity(context);
    return KeyedSubtree(
      key: const ValueKey('figure-zoom'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Zoom out',
            visualDensity: density,
            icon: const Icon(Icons.remove_rounded),
            onPressed: scale > figureZoomSteps.first + 0.001
                ? () => zoom.zoomOut(scale)
                : null,
          ),
          PopupMenuButton<FigureZoomChoice>(
            key: const ValueKey('figure-zoom-menu'),
            tooltip: 'Zoom',
            onSelected: (choice) => switch (choice) {
              FigureZoomChoice(fit: final FigureFit fit) => zoom.fit(fit),
              FigureZoomChoice(:final double scale) => zoom.set(scale),
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: FigureZoomChoice(fit: FigureFit.window),
                child: Text('Fit to window'),
              ),
              const PopupMenuItem(
                value: FigureZoomChoice(fit: FigureFit.width),
                child: Text('Fit to width'),
              ),
              const PopupMenuItem(
                value: FigureZoomChoice(scale: 1),
                child: Text('Actual size'),
              ),
              const PopupMenuDivider(),
              for (final double step in figureZoomSteps)
                PopupMenuItem(
                  value: FigureZoomChoice(scale: step),
                  child: Text(figureZoomLabel(step)),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SeguiSpacing.xs,
              ),
              child: Text(
                figureZoomLabel(scale),
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Zoom in',
            visualDensity: density,
            icon: const Icon(Icons.add_rounded),
            onPressed: scale < figureZoomSteps.last - 0.001
                ? () => zoom.zoomIn(scale)
                : null,
          ),
        ],
      ),
    );
  }
}

/// A choice of the zoom menu: a fit, or a fraction of the actual size.
class FigureZoomChoice {
  const FigureZoomChoice({this.fit, this.scale = 1});

  final FigureFit? fit;
  final double scale;
}

/// [scale] as a percentage, such as `125%`.
String figureZoomLabel(double scale) => '${(scale * 100).round()}%';
