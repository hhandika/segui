/// Opening the figure composer and adding trees and charts to its tray.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/composer_page.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/figure_tray.dart';

/// Route name of the figure composer.
const String figureComposerRoute = 'figure-composer';

/// Opens the full-screen figure composer.
Future<void> openFigureComposer(NavigatorState navigator) {
  return navigator.push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      settings: const RouteSettings(name: figureComposerRoute),
      builder: (context) => const FigureComposerPage(),
    ),
  );
}

/// Adds the figure source [json] to the tray and says so, with a button
/// that opens the composer. Shows [error] instead when there is one.
void addToFigureTray(
  WidgetRef ref, {
  required ScaffoldMessengerState? messenger,
  required NavigatorState navigator,
  String? json,
  String? error,
}) {
  if (json == null || error != null) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Failed adding to figure: ${error ?? ''}')),
    );
    return;
  }
  ref.read(figureTrayProvider.notifier).add(FigureSource.parse(json));
  messenger?.showSnackBar(SnackBar(
    content: const Text('Added to figure tray'),
    action: SnackBarAction(
      label: 'Open',
      onPressed: () => openFigureComposer(navigator),
    ),
  ));
}
