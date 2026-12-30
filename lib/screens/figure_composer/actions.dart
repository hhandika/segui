/// Opening the figure composer, adding trees and charts to it, and editing
/// a panel again in its viewer.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/composer_page.dart';
import 'package:segui/screens/figure_composer/dialogs.dart';
import 'package:segui/screens/shared/phylopic/phylopic_sheet.dart';
import 'package:segui/screens/shared/phylopic/silhouette_image.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/figures/source_files.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/services/providers/phylopic.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/src/rust/api/silhouette.dart';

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

/// Opens the saved figure or report at [path] in the composer's state.
/// A report opens as a new figure, so saving never replaces it. Returns
/// whether it opened.
Future<bool> openFigureFile(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final FigureComposer composer = ref.read(figureComposerProvider.notifier);
  const FigureLibrary library = FigureLibrary();
  try {
    final FigureRecipe recipe = await library.read(path);
    await library.isReport(path)
        ? composer.open(recipe, name: figureReportName(path))
        : composer.open(recipe, path: path);
    return true;
  } on Object catch (e) {
    final String message = e is AnyhowException ? e.message : '$e';
    messenger.showSnackBar(
      SnackBar(content: Text('Failed opening the figure: $message')),
    );
    return false;
  }
}

/// Label of the button that runs [loadReport] for a report of [kind].
String loadReportLabel(String? kind) =>
    kind == figureTaskKind ? 'Open in composer' : 'Load into tool';

/// Loads the report at [path] into the tool that wrote it, or into the
/// composer for a figure, and shows it.
Future<void> loadReport(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  final NavigatorState navigator = Navigator.of(context);
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  if (readRunReportHeader(File(path))?.kind == figureTaskKind) {
    if (!await canDiscardFigure(context, ref) || !context.mounted) return;
    if (!await openFigureFile(context, ref, path)) return;
    navigator.popUntil((route) => route.isFirst);
    await openFigureComposer(navigator);
    return;
  }
  try {
    final String? warning = await loadReportIntoTool(ref, path);
    if (warning != null) {
      messenger.showSnackBar(SnackBar(content: Text(warning)));
    }
    navigator.popUntil((route) => route.isFirst);
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Could not load tool: $e')),
    );
  }
}

/// Asks for a saved figure or report and gives the open figure its looks.
Future<void> importFigureStyles(BuildContext context, WidgetRef ref) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  // The button may go away while the file is picked.
  final ProviderContainer container =
      ProviderScope.containerOf(context, listen: false);
  final String? path = await pickFigureFile();
  if (path == null) return;
  try {
    final FigureRecipe styled = await const FigureLibrary().importStyles(
      container.read(figureComposerProvider).recipe,
      path,
    );
    container.read(figureComposerProvider.notifier).applyStyles(styled);
    messenger.showSnackBar(const SnackBar(content: Text('Styles imported')));
  } on Object catch (e) {
    final String message = e is AnyhowException ? e.message : '$e';
    messenger.showSnackBar(
      SnackBar(content: Text('Failed importing styles: $message')),
    );
  }
}

/// Asks for an image and adds it to the current page, or draws it in the
/// selected image item when [isReplacing]. Returns whether one was added.
Future<bool> pickImageForFigure(
  BuildContext context,
  WidgetRef ref, {
  bool isReplacing = false,
}) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  // The button may go away while the file is picked.
  final FigureComposer composer = ref.read(figureComposerProvider.notifier);
  try {
    final image = await pickFigureImage();
    if (image == null) return false;
    isReplacing
        ? composer.replaceImage(image.source, image.size)
        : composer.addImage(image.source, image.size);
    return true;
  } on Object catch (e) {
    final String message = e is AnyhowException ? e.message : '$e';
    messenger.showSnackBar(
      SnackBar(content: Text('Failed adding the image: $message')),
    );
    return false;
  }
}

/// Asks for a silhouette and adds it to the current page, or draws it in
/// the selected silhouette when [isReplacing]. Returns whether one was
/// added.
Future<bool> pickSilhouetteForFigure(
  BuildContext context,
  WidgetRef ref, {
  bool isReplacing = false,
  List<String> names = const [],
}) async {
  // The button may go away while the silhouette is picked.
  final FigureComposer composer = ref.read(figureComposerProvider.notifier);
  final SilhouetteTools tools = ref.read(silhouetteToolsProvider);
  final FigureSilhouette? silhouette = await showPhyloPicSheet(
    context,
    names: names,
    used: ref.read(figureComposerProvider).recipe.pageSilhouettes,
    usedLabel: 'In this figure',
  );
  if (silhouette == null) return false;
  final double ratio = tools.ratio(silhouette);
  isReplacing
      ? composer.replaceSilhouette(silhouette, ratio)
      : composer.addSilhouette(silhouette, ratio);
  return true;
}

/// Credits of the silhouettes in the figure, or null after saying why there
/// are none.
String? _creditsOf(WidgetRef ref, ScaffoldMessengerState messenger) {
  String? credits;
  try {
    credits = ref
        .read(silhouetteToolsProvider)
        .figureCredits(ref.read(figureComposerProvider).recipe.encode());
  } on AnyhowException catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Failed reading the credits: ${e.message}')),
    );
    return null;
  }
  if (credits == null) {
    messenger.showSnackBar(
      const SnackBar(content: Text('No silhouettes to credit')),
    );
  }
  return credits;
}

/// Adds the credits of the silhouettes to the current page. Returns whether
/// there were any.
bool addFigureCredits(BuildContext context, WidgetRef ref) {
  final String? credits = _creditsOf(ref, ScaffoldMessenger.of(context));
  if (credits == null) return false;
  ref.read(figureComposerProvider.notifier).addCredits(credits);
  return true;
}

/// Copies the credits of the silhouettes in the figure.
Future<void> copyFigureCredits(BuildContext context, WidgetRef ref) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final String? credits = _creditsOf(ref, messenger);
  if (credits != null) await copySilhouetteCredits(messenger, credits);
}

/// Opens the file of panel [index] on [page] in its viewer, with both
/// trees compared when the panel draws two. Leaving the tree viewer after
/// a change updates the panel, as adding the file to the composer does.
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
  final FigureEditTarget target = FigureEditTarget(
    page: page,
    index: index,
    path: source.path,
    comparison: source.comparison,
    source: source,
  );
  container.read(figureEditTargetProvider.notifier).set(target);
  try {
    await openFileView(context, File(source.path));
  } finally {
    // Leaving the viewer ends the edit, so a later add of the same file
    // goes to the tray.
    if (container.read(figureEditTargetProvider) == target) {
      container.read(figureEditTargetProvider.notifier).set(null);
    }
    // The viewer may have saved over the file.
    container.invalidate(figureSourceStatusProvider);
  }
}

/// Points the panel of [target] at [json], the source of its file as edited
/// in the viewer, and says so.
void updateFigurePanel(
  WidgetRef ref, {
  required ScaffoldMessengerState? messenger,
  required FigureEditTarget target,
  String? json,
  String? error,
}) {
  final FigurePanelUpdate? update = json == null || error != null
      ? null
      : ref
          .read(figureComposerProvider.notifier)
          .updateEditedPanel(target, FigureSource.parse(json));
  final String? message = switch (update) {
    FigurePanelUpdate.updated => 'Panel updated',
    FigurePanelUpdate.unchanged => null,
    FigurePanelUpdate.notEditing =>
      'Panel not updated. Compare two trees to update it',
    FigurePanelUpdate.missing => 'Panel not found',
    null when error != null => 'Failed updating the panel: $error',
    null => 'Panel not updated. Compare two trees to update it',
  };
  if (message == null) return;
  messenger?.showSnackBar(
    SnackBar(content: Text(message), showCloseIcon: true),
  );
}

/// Reads the changed source files of the open figure again and says what
/// was found.
Future<void> refreshFigure(BuildContext context, WidgetRef ref) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  // The button may go away while the files are read.
  final ProviderContainer container =
      ProviderScope.containerOf(context, listen: false);
  final FigureRefresh found =
      await ref.read(figureComposerProvider.notifier).refreshSources();
  container
    ..invalidate(figureSourceStatusProvider)
    ..invalidate(figurePreviewProvider);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(figureRefreshMessage(found))));
}

/// What [found] says to the user.
String figureRefreshMessage(FigureRefresh found) => [
      if (found.updated > 0) 'Figure updated',
      if (found.charts > 0) 'Add changed charts again to update them',
      if (found.missing > 0)
        found.missing == 1
            ? 'A file was not found'
            : '${found.missing} files were not found',
      if (found.updated + found.charts + found.missing == 0)
        'Figure is up to date',
    ].join('. ');

/// Adds the figure source [json] to the tray and to the composer's current
/// page, unless the page draws it already, and says so, with a button
/// that opens the composer. A file opened from a panel with
/// [editFigurePanelInViewer] updates that panel instead. Shows [error]
/// instead when there is one. With [isNew], it is always added.
/// On phones, the source's files are first copied where they stay.
Future<void> addToFigureTray(
  WidgetRef ref, {
  required ScaffoldMessengerState? messenger,
  required NavigatorState navigator,
  String? json,
  String? error,
  bool isNew = false,
}) async {
  // Messages with a button stay, and would hold this one back.
  messenger?.hideCurrentSnackBar();
  if (json == null || error != null) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Failed adding to composer: ${error ?? ''}')),
    );
    return;
  }
  // The viewer may close while the files are copied.
  final ProviderContainer container =
      ProviderScope.containerOf(navigator.context, listen: false);
  final String kept;
  try {
    kept = await keepFigureSourceFiles(json);
  } on Object catch (e) {
    final String message = e is AnyhowException ? e.message : '$e';
    messenger?.showSnackBar(
      SnackBar(content: Text('Failed adding to composer: $message')),
    );
    return;
  }
  final FigureSource source = FigureSource.parse(kept);
  final FigureEditTarget? target =
      isNew ? null : container.read(figureEditTargetProvider);
  final FigurePanelUpdate update = target == null
      ? FigurePanelUpdate.notEditing
      : container
          .read(figureComposerProvider.notifier)
          .updateEditedPanel(target, source);
  if (update == FigurePanelUpdate.missing) {
    // The panel moved or went away, so the edit ends here.
    container.read(figureEditTargetProvider.notifier).set(null);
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
        // Leaves as the back button does, so later edits are kept.
        onPressed: () {
          if (container.read(figureEditTargetProvider) == target) {
            navigator.maybePop();
          }
        },
      ),
    ));
    return;
  }
  final String id = container.read(figureTrayProvider.notifier).add(source);
  final FigureComposer composer =
      container.read(figureComposerProvider.notifier);
  final int page = container.read(figureComposerProvider).page + 1;
  final bool isOnPage = composer.isOnPage(source);
  if (!isOnPage) composer.addSource(source, id: id);
  final FigureEditTarget? edited = container.read(figureEditTargetProvider);
  messenger?.showSnackBar(SnackBar(
    content: Text(isOnPage ? 'Already on page $page' : 'Added to page $page'),
    showCloseIcon: true,
    action: SnackBarAction(
      label: 'Open',
      // A viewer opened from the composer leads back to it.
      onPressed: () =>
          edited == null ? openFigureComposer(navigator) : navigator.maybePop(),
    ),
  ));
}
