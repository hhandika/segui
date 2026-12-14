/// Opening the figure composer, adding trees and charts to its tray, and
/// editing a panel again in its viewer.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/composer_page.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';

/// Route name of the figure composer.
const String figureComposerRoute = 'figure-composer';

/// Opens the figure composer.
Future<void> openFigureComposer(NavigatorState navigator) {
  return navigator.push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: figureComposerRoute),
      builder: (context) => const FigureComposerPage(),
    ),
  );
}

/// Opens the file of panel [index] on [page] in its viewer. Adding that
/// file to the composer again updates the panel.
Future<void> editFigurePanelInViewer(
  BuildContext context,
  WidgetRef ref, {
  required int page,
  required int index,
  required FigureSource source,
}) async {
  // The panel settings may close while the viewer is open, so the target
  // is cleared through the container rather than this widget's ref.
  final ProviderContainer container = ProviderScope.containerOf(context);
  final FigureEditTarget target = (page: page, index: index, path: source.path);
  container.read(figureEditTargetProvider.notifier).set(target);
  try {
    await openFileView(context, File(source.path));
  } finally {
    // Leaving the viewer ends the edit, so a later add of the same file
    // goes to the tray.
    if (container.read(figureEditTargetProvider) == target) {
      container.read(figureEditTargetProvider.notifier).set(null);
    }
  }
}

/// Adds the figure source [json] to the tray and says so, with a button
/// that opens the composer. A file opened from a panel with
/// [editFigurePanelInViewer] updates that panel instead. Shows [error]
/// instead when there is one.
void addToFigureTray(
  WidgetRef ref, {
  required ScaffoldMessengerState? messenger,
  required NavigatorState navigator,
  String? json,
  String? error,
}) {
  if (json == null || error != null) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Failed adding to composer: ${error ?? ''}')),
    );
    return;
  }
  final FigureSource source = FigureSource.parse(json);
  final FigureEditTarget? target = ref.read(figureEditTargetProvider);
  final FigurePanelUpdate update = target == null
      ? FigurePanelUpdate.notEditing
      : ref
          .read(figureComposerProvider.notifier)
          .updateEditedPanel(target, source);
  if (update == FigurePanelUpdate.missing) {
    // The panel moved or went away, so the edit ends here.
    ref.read(figureEditTargetProvider.notifier).set(null);
  }
  if (update == FigurePanelUpdate.unchanged) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Panel already matches')),
    );
    return;
  }
  if (update == FigurePanelUpdate.updated) {
    messenger?.showSnackBar(SnackBar(
      content: const Text('Panel updated'),
      showCloseIcon: true,
      // The composer opened the viewer, so it waits below it.
      action: SnackBarAction(
        label: 'Back to composer',
        onPressed: () => navigator.popUntil(
          (route) =>
              route.settings.name == figureComposerRoute || route.isFirst,
        ),
      ),
    ));
    return;
  }
  ref.read(figureTrayProvider.notifier).add(source);
  messenger?.showSnackBar(SnackBar(
    content: const Text('Added to composer'),
    showCloseIcon: true,
    action: SnackBarAction(
      label: 'Open',
      onPressed: () => openFigureComposer(navigator),
    ),
  ));
}
