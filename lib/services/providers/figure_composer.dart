import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:path/path.dart' as p;
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as bridge;
import 'package:shared_preferences/shared_preferences.dart';

/// Most edits [FigureComposer.undo] goes back through.
const int maxFigureUndo = 30;

/// Wait after an edit before drawing the preview again.
const Duration figurePreviewDelay = Duration(milliseconds: 300);

/// Preview pixels per CSS pixel, about 1,100 pixels across an A4 page.
const double figurePreviewScale = 1.4;

/// The figure open in the composer.
class FigureComposerState {
  const FigureComposerState({
    this.recipe = const FigureRecipe(),
    this.page = 0,
    this.selected,
    this.path,
    this.name = 'Figure',
    this.isNamed = false,
    this.isDirty = false,
    this.isPageSeparate = false,
    this.history = const [],
    this.future = const [],
  });

  final FigureRecipe recipe;

  /// Page being edited.
  final int page;

  /// Selected panel on [page].
  final int? selected;

  /// Where the figure is saved, if it is.
  final String? path;
  final String name;

  /// Whether [name] was given, so saving needs not ask for one.
  final bool isNamed;
  final bool isDirty;

  /// Whether the pages were set to be edited one at a time.
  final bool isPageSeparate;

  /// Earlier recipes, newest last.
  final List<FigureRecipe> history;

  /// Recipes undone, to redo, newest last.
  final List<FigureRecipe> future;

  FigurePage get currentPage => recipe.pages[page];

  /// The settings the current page is drawn with.
  FigureLayout get currentLayout => recipe.layoutOf(currentPage);

  /// Whether page settings change every page. Pages that differ are edited
  /// one at a time.
  bool get appliesToAllPages => !isPageSeparate && recipe.isUniform;

  FigurePanel? get selectedPanel {
    final int? index = selected;
    if (index == null || index >= currentPage.panels.length) return null;
    return currentPage.panels[index];
  }

  FigureComposerState copyWith({
    FigureRecipe? recipe,
    int? page,
    int? Function()? selected,
    String? Function()? path,
    String? name,
    bool? isNamed,
    bool? isDirty,
    bool? isPageSeparate,
    List<FigureRecipe>? history,
    List<FigureRecipe>? future,
  }) {
    return FigureComposerState(
      recipe: recipe ?? this.recipe,
      page: page ?? this.page,
      selected: selected == null ? this.selected : selected(),
      path: path == null ? this.path : path(),
      name: name ?? this.name,
      isNamed: isNamed ?? this.isNamed,
      isDirty: isDirty ?? this.isDirty,
      isPageSeparate: isPageSeparate ?? this.isPageSeparate,
      history: history ?? this.history,
      future: future ?? this.future,
    );
  }
}

final figureComposerProvider =
    NotifierProvider<FigureComposer, FigureComposerState>(FigureComposer.new);

/// Edits the figure open in the composer.
class FigureComposer extends Notifier<FigureComposerState> {
  // Panel selected last, to return to.
  ({int page, int index})? _lastPanel;

  @override
  FigureComposerState build() => const FigureComposerState();

  /// Starts an empty figure.
  void newFigure() => state = const FigureComposerState();

  /// Opens [recipe], saved at [path] when given.
  void open(FigureRecipe recipe, {String? path, String? name}) {
    final FigureRecipe opened = recipe.pages.isEmpty
        ? recipe.copyWith(pages: [const FigurePage()])
        : recipe;
    state = FigureComposerState(
      recipe: opened,
      path: path,
      name: name ?? (path == null ? 'Figure' : figureRecipeName(path)),
      isNamed: name != null || path != null,
    );
  }

  /// Records that the figure was saved at [path].
  void markSaved(String path) {
    state = state.copyWith(
      path: () => path,
      name: figureRecipeName(path),
      isNamed: true,
      isDirty: false,
    );
  }

  /// Names the figure [name]. Blank names are ignored.
  void rename(String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == state.name && state.isNamed) return;
    state = state.copyWith(name: trimmed, isNamed: true, isDirty: true);
  }

  /// Records that the saved figure moved to [path].
  void renamed(String path) {
    state = state.copyWith(
      path: () => path,
      name: figureRecipeName(path),
      isNamed: true,
    );
  }

  /// Adds [source] as a panel at the end of the current page, reusing its
  /// id when the figure already draws it.
  void addSource(FigureSource source, {String? id}) {
    final FigureRecipe recipe = state.recipe;
    String? sourceId;
    for (final MapEntry<String, FigureSource> e in recipe.sources.entries) {
      if (e.value.sameAs(source)) sourceId = e.key;
    }
    sourceId ??= id != null && !recipe.sources.containsKey(id)
        ? id
        : newFigureSourceId(source.kind, recipe.sources.keys);
    final FigurePage page = state.currentPage;
    _edit(
      recipe.copyWith(
        sources: {...recipe.sources, sourceId: source},
        pages: _replacePage(
          state.page,
          page.copyWith(panels: [
            ...page.panels,
            FigurePanel(source: sourceId),
          ]),
        ),
      ),
      selected: page.panels.length,
    );
  }

  void select(int? index) {
    if (state.selected case final int last) {
      _lastPanel = (page: state.page, index: last);
    }
    state = state.copyWith(selected: () => index);
  }

  /// Selects the panel selected last on this page, or its first one.
  void selectLastPanel() {
    final int panels = state.currentPage.panels.length;
    if (panels == 0 || state.selectedPanel != null) return;
    final ({int page, int index})? last = _lastPanel;
    final bool isHere =
        last != null && last.page == state.page && last.index < panels;
    select(isHere ? last.index : 0);
  }

  void showPage(int page) {
    if (page < 0 || page >= state.recipe.pages.length) return;
    state = state.copyWith(page: page, selected: () => null);
  }

  void addPage() {
    final FigurePage current = state.currentPage;
    final List<FigurePage> pages = [
      ...state.recipe.pages,
      FigurePage(columns: current.columns, rows: current.rows),
    ];
    _edit(state.recipe.copyWith(pages: pages),
        page: pages.length - 1, selected: null);
  }

  void removePage(int page) {
    final List<FigurePage> pages = [...state.recipe.pages]..removeAt(page);
    if (pages.isEmpty) pages.add(const FigurePage());
    FigureRecipe recipe = state.recipe.copyWith(pages: pages);
    // The settings of the only page left become the figure's.
    if (pages.length == 1) recipe = _withSharedPage(recipe, pages.first);
    _edit(
      recipe.pruned(),
      page: state.page.clamp(0, pages.length - 1),
      selected: null,
    );
  }

  /// Changes the grid of every page, or of the current one when pages are
  /// edited one at a time.
  void setGrid({int? columns, int? rows}) {
    FigurePage resize(FigurePage page) => page.copyWith(
          columns: columns?.clamp(1, 6),
          rows: rows?.clamp(1, 8),
        );
    _edit(state.recipe.copyWith(
      pages: state.appliesToAllPages
          ? [for (final FigurePage page in state.recipe.pages) resize(page)]
          : _replacePage(state.page, resize(state.currentPage)),
    ));
  }

  /// Changes the settings of every page, or of the current one when pages
  /// are edited one at a time. The title always belongs to the figure.
  void setLayout(FigureLayout layout) {
    final FigureRecipe recipe = state.recipe;
    if (state.appliesToAllPages) {
      _edit(recipe.copyWith(layout: layout));
      return;
    }
    final FigureLayout shared =
        recipe.layout.copyWith(title: () => layout.title);
    _edit(recipe.copyWith(
      layout: shared,
      pages: _replacePage(
        state.page,
        state.currentPage.copyWith(
          layout: () => layout.sameAs(shared) ? null : layout,
        ),
      ),
    ));
  }

  /// Turning this on gives every page the settings and grid of the current
  /// one, as one edit. Off, changes stay on the current page.
  void setAppliesToAllPages(bool isOn) {
    if (isOn && !state.recipe.isUniform) {
      _edit(_withSharedPage(state.recipe, state.currentPage));
    }
    state = state.copyWith(isPageSeparate: !isOn);
  }

  /// Changes the selected panel with [update].
  void updatePanel(FigurePanel Function(FigurePanel panel) update) {
    final int? index = state.selected;
    final FigurePanel? panel = state.selectedPanel;
    if (index == null || panel == null) return;
    final List<FigurePanel> panels = [...state.currentPage.panels];
    panels[index] = update(panel);
    _edit(state.recipe.copyWith(
      pages: _replacePage(
        state.page,
        state.currentPage.copyWith(panels: panels),
      ),
    ));
  }

  void removePanel(int index) {
    final List<FigurePanel> panels = [...state.currentPage.panels]
      ..removeAt(index);
    _edit(
      state.recipe
          .copyWith(
            pages: _replacePage(
              state.page,
              state.currentPage.copyWith(panels: panels),
            ),
          )
          .pruned(),
      selected: null,
    );
  }

  /// Moves panel [from] to [to] on the current page.
  void movePanel(int from, int to) {
    final List<FigurePanel> panels = [...state.currentPage.panels];
    if (from < 0 || from >= panels.length || from == to) return;
    final FigurePanel panel = panels.removeAt(from);
    final int target = to.clamp(0, panels.length);
    panels.insert(target, panel);
    _edit(
      state.recipe.copyWith(
        pages: _replacePage(
          state.page,
          state.currentPage.copyWith(panels: panels),
        ),
      ),
      selected: target,
    );
  }

  /// Moves panel [index] of the current page to the end of [page].
  void movePanelToPage(int index, int page) {
    if (page == state.page || page < 0) return;
    final List<FigurePage> pages = [...state.recipe.pages];
    if (page >= pages.length) {
      final FigurePage current = state.currentPage;
      pages.add(FigurePage(columns: current.columns, rows: current.rows));
    }
    final List<FigurePanel> from = [...pages[state.page].panels];
    final FigurePanel panel = from.removeAt(index);
    pages[state.page] = pages[state.page].copyWith(panels: from);
    pages[page] = pages[page].copyWith(panels: [...pages[page].panels, panel]);
    _edit(state.recipe.copyWith(pages: pages),
        page: page, selected: pages[page].panels.length - 1);
  }

  /// Points source [id] at [source], such as a moved file.
  void replaceSource(String id, FigureSource source) {
    _edit(state.recipe.copyWith(
      sources: {...state.recipe.sources, id: source},
    ));
  }

  /// Points panel [index] of [page] at [source], such as a tree edited
  /// again in its viewer.
  void replacePanelSource(int page, int index, FigureSource source) {
    final FigureRecipe recipe = state.recipe;
    if (page >= recipe.pages.length) return;
    final List<FigurePanel> panels = [...recipe.pages[page].panels];
    if (index >= panels.length) return;
    final String id = newFigureSourceId(source.kind, recipe.sources.keys);
    panels[index] = panels[index].copyWith(source: id);
    final List<FigurePage> pages = [...recipe.pages]..[page] =
        recipe.pages[page].copyWith(panels: panels);
    _edit(
      recipe.copyWith(
        sources: {...recipe.sources, id: source},
        pages: pages,
      ).pruned(),
      page: page,
      selected: index,
    );
  }

  /// Points the panel of [target] at [source] when the panel still draws
  /// the file of [target], unless it draws [source] already.
  FigurePanelUpdate updateEditedPanel(
    FigureEditTarget target,
    FigureSource source,
  ) {
    if (!p.equals(target.path, source.path)) {
      return FigurePanelUpdate.notEditing;
    }
    final List<FigurePage> pages = state.recipe.pages;
    if (target.page >= pages.length ||
        target.index >= pages[target.page].panels.length) {
      return FigurePanelUpdate.missing;
    }
    final FigurePanel panel = pages[target.page].panels[target.index];
    final FigureSource? current = state.recipe.sources[panel.source];
    if (current == null || !p.equals(current.path, target.path)) {
      return FigurePanelUpdate.missing;
    }
    if (current.sameAs(source)) return FigurePanelUpdate.unchanged;
    replacePanelSource(target.page, target.index, source);
    return FigurePanelUpdate.updated;
  }

  bool get canUndo => state.history.isNotEmpty;

  bool get canRedo => state.future.isNotEmpty;

  void undo() {
    if (state.history.isEmpty) return;
    final List<FigureRecipe> history = [...state.history];
    final FigureRecipe recipe = history.removeLast();
    _restore(recipe, history: history, future: [...state.future, state.recipe]);
  }

  void redo() {
    if (state.future.isEmpty) return;
    final List<FigureRecipe> future = [...state.future];
    final FigureRecipe recipe = future.removeLast();
    _restore(recipe, history: [...state.history, state.recipe], future: future);
  }

  void _restore(
    FigureRecipe recipe, {
    required List<FigureRecipe> history,
    required List<FigureRecipe> future,
  }) {
    state = state.copyWith(
      recipe: recipe,
      page: state.page.clamp(0, recipe.pages.length - 1),
      selected: () => null,
      isDirty: true,
      history: history,
      future: future,
    );
  }

  // [recipe] with every page set like [page].
  FigureRecipe _withSharedPage(FigureRecipe recipe, FigurePage page) {
    return recipe.copyWith(
      layout: recipe.layoutOf(page),
      pages: [
        for (final FigurePage other in recipe.pages)
          other.copyWith(
            columns: page.columns,
            rows: page.rows,
            layout: () => null,
          ),
      ],
    );
  }

  List<FigurePage> _replacePage(int index, FigurePage page) {
    return [...state.recipe.pages]..[index] = page;
  }

  // Applies an edit, keeping the recipe before it for undo.
  void _edit(FigureRecipe recipe, {int? page, Object? selected = _keep}) {
    final List<FigureRecipe> history = [...state.history, state.recipe];
    if (history.length > maxFigureUndo) history.removeAt(0);
    state = state.copyWith(
      recipe: recipe,
      page: page,
      selected: selected == _keep ? null : () => selected as int?,
      isDirty: true,
      history: history,
      future: const [],
    );
  }
}

const Object _keep = Object();

/// What adding a file opened from a panel did.
enum FigurePanelUpdate {
  /// No panel waits for this file; it goes to the tray.
  notEditing,

  /// The panel now draws the file as edited.
  updated,

  /// The panel draws the file this way already.
  unchanged,

  /// The panel moved or went away; the file goes to the tray.
  missing,
}

/// A panel opened in its viewer to edit, by the path of its source file.
/// Adding that file to the composer again updates the panel instead of the
/// tray.
typedef FigureEditTarget = ({int page, int index, String path});

final figureEditTargetProvider =
    NotifierProvider<FigureEditTargetNotifier, FigureEditTarget?>(
        FigureEditTargetNotifier.new);

class FigureEditTargetNotifier extends Notifier<FigureEditTarget?> {
  @override
  FigureEditTarget? build() => null;

  void set(FigureEditTarget? target) => state = target;
}

/// The recipe of the open figure as JSON, for the bridge.
final figureRecipeJsonProvider = Provider<String>(
  (ref) => ref.watch(figureComposerProvider.select((s) => s.recipe)).encode(),
);

/// Panel boxes of each page, or the layout error.
final figurePageBoxesProvider =
    Provider<({List<bridge.FigurePageBoxes> pages, String? error})>((ref) {
  try {
    return (
      pages:
          bridge.figureRecipeBoxes(recipe: ref.watch(figureRecipeJsonProvider)),
      error: null,
    );
  } on AnyhowException catch (e) {
    return (pages: const <bridge.FigurePageBoxes>[], error: e.message);
  }
});

/// Page images of the open figure, drawn a moment after the last edit.
/// While drawing, the last pages stay available.
final figurePreviewProvider =
    FutureProvider.autoDispose<List<Uint8List>>((ref) async {
  final String recipe = ref.watch(figureRecipeJsonProvider);
  if (ref.watch(figureComposerProvider.select((s) => s.recipe.isEmpty))) {
    return const [];
  }
  bool isCancelled = false;
  ref.onDispose(() => isCancelled = true);
  await Future<void>.delayed(figurePreviewDelay);
  if (isCancelled) throw const _Superseded();
  try {
    return await ref.read(_previewQueueProvider).run(
          () => isCancelled,
          () => bridge.renderFigurePreview(
            recipe: recipe,
            scale: figurePreviewScale,
          ),
        );
  } on AnyhowException catch (e) {
    throw FigurePreviewException(e.message);
  }
});

/// Draws one preview at a time. A drawing that started cannot stop, so
/// later edits wait for it, and only the newest of them draws.
class _PreviewQueue {
  Future<void>? _running;

  Future<T> run<T>(
    bool Function() isCancelled,
    Future<T> Function() draw,
  ) async {
    for (Future<void>? running = _running;
        running != null;
        running = _running) {
      await running;
      if (isCancelled()) throw const _Superseded();
    }
    final Future<T> drawing = draw();
    final Future<void> done = drawing.then<void>((_) {}, onError: (_) {});
    _running = done;
    try {
      return await drawing;
    } finally {
      if (identical(_running, done)) _running = null;
    }
  }
}

final _previewQueueProvider = Provider<_PreviewQueue>((ref) => _PreviewQueue());

/// Why the preview could not be drawn.
class FigurePreviewException implements Exception {
  const FigurePreviewException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _Superseded implements Exception {
  const _Superseded();
}

/// Whether each source of the open figure still matches its file, by id.
final figureSourceStatusProvider =
    FutureProvider.autoDispose<Map<String, bridge.FigureSourceStatus>>(
        (ref) async {
  final Map<String, FigureSource> sources =
      ref.watch(figureComposerProvider.select((s) => s.recipe.sources));
  if (sources.isEmpty) return const {};
  final List<bridge.FigureSourceCheck> checks = await bridge.checkFigureSources(
    recipe: FigureRecipe(pages: const [], sources: sources).encode(),
  );
  return {for (final check in checks) check.id: check.status};
});

/// Figures saved in the library, newest first.
final savedFiguresProvider =
    FutureProvider.autoDispose<List<SavedFigure>>((ref) async {
  return const FigureLibrary().list();
});

/// Logical pixels per point at 100% zoom.
const double figureActualScale = 96 / 72;

/// Zoom steps of the composer page, as fractions of the actual size.
const List<double> figureZoomSteps = [
  0.25,
  0.5,
  0.75,
  1,
  1.25,
  1.5,
  2,
  3,
  4,
];

/// How the page fits the composer.
enum FigureFit { window, width }

/// Zoom of the composer page: fitted to the window or its width, or a
/// fraction of the actual size.
class FigureZoom {
  const FigureZoom.fit(FigureFit this.fit) : scale = 1;
  const FigureZoom.scale(this.scale) : fit = null;

  final FigureFit? fit;

  /// Fraction of the actual size when [fit] is null.
  final double scale;

  @override
  bool operator ==(Object other) =>
      other is FigureZoom && other.fit == fit && other.scale == scale;

  @override
  int get hashCode => Object.hash(fit, scale);
}

final figureZoomProvider =
    NotifierProvider<FigureZoomNotifier, FigureZoom>(FigureZoomNotifier.new);

class FigureZoomNotifier extends Notifier<FigureZoom> {
  @override
  FigureZoom build() => const FigureZoom.fit(FigureFit.window);

  void fit(FigureFit fit) => state = FigureZoom.fit(fit);

  void set(double scale) => state = FigureZoom.scale(
        scale.clamp(figureZoomSteps.first, figureZoomSteps.last),
      );

  /// Next step above [current], the fraction of the actual size shown now.
  void zoomIn(double current) => set(figureZoomSteps.firstWhere(
        (step) => step > current + 0.001,
        orElse: () => figureZoomSteps.last,
      ));

  /// Next step below [current].
  void zoomOut(double current) => set(figureZoomSteps.lastWhere(
        (step) => step < current - 0.001,
        orElse: () => figureZoomSteps.first,
      ));
}

/// The fractions of the actual size that fit the current page to the
/// window and to its width, as the page was last laid out.
typedef FigureFitScales = ({double window, double width});

final figureFitScalesProvider =
    NotifierProvider<FigureFitScalesNotifier, FigureFitScales>(
        FigureFitScalesNotifier.new);

class FigureFitScalesNotifier extends Notifier<FigureFitScales> {
  @override
  FigureFitScales build() => (window: 1, width: 1);

  void set(FigureFitScales scales) {
    if (scales != state) state = scales;
  }
}

/// The fraction of the actual size [zoom] shows, given the [fits].
double figureZoomFraction(FigureZoom zoom, FigureFitScales fits) =>
    switch (zoom.fit) {
      FigureFit.window => fits.window,
      FigureFit.width => fits.width,
      null => zoom.scale,
    };

/// Whether the tray and settings show beside the page, remembered between
/// launches. Null follows the window.
typedef FigureSidePanels = ({bool? tray, bool? settings});

final figureSidePanelsProvider =
    NotifierProvider<FigureSidePanelsNotifier, FigureSidePanels>(
        FigureSidePanelsNotifier.new);

class FigureSidePanelsNotifier extends Notifier<FigureSidePanels> {
  static const String _trayKey = 'figureComposerTray';
  static const String _settingsKey = 'figureComposerSettings';

  @override
  FigureSidePanels build() {
    final SharedPreferences prefs = ref.watch(settingProvider);
    return (
      tray: prefs.getBool(_trayKey),
      settings: prefs.getBool(_settingsKey)
    );
  }

  Future<void> setTray(bool isShown) async {
    state = (tray: isShown, settings: state.settings);
    await ref.read(settingProvider).setBool(_trayKey, isShown);
  }

  Future<void> setSettings(bool isShown) async {
    state = (tray: state.tray, settings: isShown);
    await ref.read(settingProvider).setBool(_settingsKey, isShown);
  }
}
