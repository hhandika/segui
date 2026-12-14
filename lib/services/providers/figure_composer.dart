import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as bridge;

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
    this.history = const [],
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

  /// Earlier recipes, newest last.
  final List<FigureRecipe> history;

  FigurePage get currentPage => recipe.pages[page];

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
    List<FigureRecipe>? history,
  }) {
    return FigureComposerState(
      recipe: recipe ?? this.recipe,
      page: page ?? this.page,
      selected: selected == null ? this.selected : selected(),
      path: path == null ? this.path : path(),
      name: name ?? this.name,
      isNamed: isNamed ?? this.isNamed,
      isDirty: isDirty ?? this.isDirty,
      history: history ?? this.history,
    );
  }
}

final figureComposerProvider =
    NotifierProvider<FigureComposer, FigureComposerState>(FigureComposer.new);

/// Edits the figure open in the composer.
class FigureComposer extends Notifier<FigureComposerState> {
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

  void select(int? index) => state = state.copyWith(selected: () => index);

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
    _edit(
      state.recipe.copyWith(pages: pages).pruned(),
      page: state.page.clamp(0, pages.length - 1),
      selected: null,
    );
  }

  void setGrid({int? columns, int? rows}) {
    final FigurePage page = state.currentPage;
    _edit(state.recipe.copyWith(
      pages: _replacePage(
        state.page,
        page.copyWith(
          columns: columns?.clamp(1, 6),
          rows: rows?.clamp(1, 8),
        ),
      ),
    ));
  }

  void setLayout(FigureLayout layout) =>
      _edit(state.recipe.copyWith(layout: layout));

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
    if (page >= pages.length) pages.add(const FigurePage());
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

  bool get canUndo => state.history.isNotEmpty;

  void undo() {
    if (state.history.isEmpty) return;
    final List<FigureRecipe> history = [...state.history];
    final FigureRecipe recipe = history.removeLast();
    state = state.copyWith(
      recipe: recipe,
      page: state.page.clamp(0, recipe.pages.length - 1),
      selected: () => null,
      isDirty: true,
      history: history,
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
    );
  }
}

const Object _keep = Object();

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
