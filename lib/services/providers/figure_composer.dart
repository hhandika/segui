import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:path/path.dart' as p;
import 'package:segui/services/figures/items.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/page_units.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/figure_export.dart' show FigureResolution;
import 'package:segui/services/providers/settings.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as bridge;
import 'package:segui/src/rust/api/silhouette.dart' show FigureSilhouette;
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
    this.selectedItem,
    this.path,
    this.name = 'Figure',
    this.isNamed = false,
    this.isDirty = false,
    this.isPageSeparate = false,
    this.appliesBorderToAll = false,
    this.history = const [],
    this.future = const [],
    this.fitSizesMm = const [],
  });

  final FigureRecipe recipe;

  /// Page being edited.
  final int page;

  /// Selected panel on [page].
  final int? selected;

  /// Selected item on [page]. Only a panel or an item is selected.
  final int? selectedItem;

  /// Where the figure is saved, if it is.
  final String? path;
  final String name;

  /// Whether [name] was given, so saving needs not ask for one.
  final bool isNamed;
  final bool isDirty;

  /// Whether the pages were set to be edited one at a time.
  final bool isPageSeparate;

  /// Whether border changes go to every panel of the figure.
  final bool appliesBorderToAll;

  /// Earlier recipes, newest last.
  final List<FigureRecipe> history;

  /// Recipes undone, to redo, newest last.
  final List<FigureRecipe> future;

  /// Page sizes in millimeters measured last for fit pages, page by page.
  final List<(double, double)> fitSizesMm;

  FigurePage get currentPage => recipe.pages[page];

  /// The settings the current page is drawn with.
  FigureLayout get currentLayout => recipe.layoutOf(currentPage);

  /// Width and height in millimeters of the current page, as drawn.
  (double, double) get pageSizeMm {
    final FigureLayout layout = currentLayout;
    return layout.pageSize == FigurePageSize.fit && page < fitSizesMm.length
        ? fitSizesMm[page]
        : layout.pageSizeMm;
  }

  /// Whether page settings change every page. Pages that differ are edited
  /// one at a time.
  bool get appliesToAllPages => !isPageSeparate && recipe.isUniform;

  FigurePanel? get selectedPanel {
    final int? index = selected;
    if (index == null || index >= currentPage.panels.length) return null;
    return currentPage.panels[index];
  }

  FigureItem? get currentItem {
    final int? index = selectedItem;
    if (index == null || index >= currentPage.items.length) return null;
    return currentPage.items[index];
  }

  FigureComposerState copyWith({
    FigureRecipe? recipe,
    int? page,
    int? Function()? selected,
    int? Function()? selectedItem,
    String? Function()? path,
    String? name,
    bool? isNamed,
    bool? isDirty,
    bool? isPageSeparate,
    bool? appliesBorderToAll,
    List<FigureRecipe>? history,
    List<FigureRecipe>? future,
    List<(double, double)>? fitSizesMm,
  }) {
    return FigureComposerState(
      recipe: recipe ?? this.recipe,
      page: page ?? this.page,
      selected: selected == null ? this.selected : selected(),
      selectedItem: selectedItem == null ? this.selectedItem : selectedItem(),
      path: path == null ? this.path : path(),
      name: name ?? this.name,
      isNamed: isNamed ?? this.isNamed,
      isDirty: isDirty ?? this.isDirty,
      isPageSeparate: isPageSeparate ?? this.isPageSeparate,
      appliesBorderToAll: appliesBorderToAll ?? this.appliesBorderToAll,
      history: history ?? this.history,
      future: future ?? this.future,
      fitSizesMm: fitSizesMm ?? this.fitSizesMm,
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
      appliesBorderToAll: opened.hasSharedBorder,
    );
  }

  /// Records the measured [sizesMm] of the pages. This is no edit.
  void setFitSizes(List<(double, double)> sizesMm) {
    if (listEquals(sizesMm, state.fitSizesMm)) return;
    state = state.copyWith(fitSizesMm: sizesMm);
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
    final String sourceId = _sourceId(source, id: id);
    final FigurePage page = state.currentPage;
    _edit(
      recipe.copyWith(
        sources: {...recipe.sources, sourceId: source},
        pages: _replacePage(
          state.page,
          page.copyWith(panels: [
            ...page.panels,
            FigurePanel(source: sourceId, border: _sharedBorder),
          ]),
        ),
      ),
      selected: page.panels.length,
    );
  }

  /// Whether a panel of the current page draws [source] as it is.
  bool isOnPage(FigureSource source) => state.currentPage.panels.any(
        (panel) => state.recipe.sources[panel.source]?.sameAs(source) ?? false,
      );

  void select(int? index) {
    _keepLastPanel();
    state = state.copyWith(selected: () => index, selectedItem: () => null);
  }

  /// Selects item [index] of the current page in place of a panel.
  void selectItem(int? index) {
    _keepLastPanel();
    state = state.copyWith(selected: () => null, selectedItem: () => index);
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
    state = state.copyWith(
      page: page,
      selected: () => null,
      selectedItem: () => null,
    );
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
      _edit(_withItemsOnPages(recipe.copyWith(layout: layout)));
      return;
    }
    final FigureLayout shared =
        recipe.layout.copyWith(title: () => layout.title);
    _edit(_withItemsOnPages(recipe.copyWith(
      layout: shared,
      pages: _replacePage(
        state.page,
        state.currentPage.copyWith(
          layout: () => layout.sameAs(shared) ? null : layout,
        ),
      ),
    )));
  }

  /// Turning this on gives every page the settings and grid of the current
  /// one, as one edit. Off, changes stay on the current page.
  void setAppliesToAllPages(bool isOn) {
    if (isOn && !state.recipe.isUniform) {
      _edit(_withItemsOnPages(
        _withSharedPage(state.recipe, state.currentPage),
      ));
    }
    state = state.copyWith(isPageSeparate: !isOn);
  }

  /// Draws the figure like [styled], which only differs in looks.
  void applyStyles(FigureRecipe styled) {
    _edit(_withItemsOnPages(styled));
    state = state.copyWith(
      isPageSeparate: state.isPageSeparate && styled.isUniform,
      appliesBorderToAll: styled.hasSharedBorder,
    );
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

  /// Draws the selected panel's source with [overrides]. A source other
  /// panels share is copied, so only this panel changes.
  void setPanelOverrides(FigurePanelOverrides overrides) {
    final int? index = state.selected;
    final FigurePanel? panel = state.selectedPanel;
    final FigureSource? source =
        panel == null ? null : state.recipe.sources[panel.source];
    if (index == null || panel == null || source == null) return;
    final FigureSource next = source.withOverrides(overrides);
    if (next.sameAs(source)) return;
    final int users = [
      for (final FigurePage page in state.recipe.pages)
        for (final FigurePanel other in page.panels)
          if (other.source == panel.source) other,
    ].length;
    if (users > 1) {
      replacePanelSource(state.page, index, next);
    } else {
      replaceSource(panel.source, next);
    }
  }

  /// Frames the selected panel with [border], or removes its frame with
  /// null: every panel of the figure when [appliesBorderToAll] is on.
  void setPanelBorder(FigurePanelBorder? border) {
    if (!state.appliesBorderToAll) {
      updatePanel((panel) => panel.copyWith(border: () => border));
      return;
    }
    _edit(_withBorder(state.recipe, border));
  }

  /// Turning this on gives every panel the border of the selected one, as
  /// one edit. Off, changes stay on the selected panel.
  void setAppliesBorderToAll(bool isOn) {
    final FigurePanel? panel = state.selectedPanel;
    if (isOn && panel != null) {
      final bool differs = state.recipe.pages.any(
        (page) => page.panels.any((other) => other.border != panel.border),
      );
      if (differs) _edit(_withBorder(state.recipe, panel.border));
    }
    state = state.copyWith(appliesBorderToAll: isOn);
  }

  /// Adds a text in the middle of the current page and selects it.
  void addText() =>
      _addItem(FigureTextItem(box: _centered(const Size(50, 10))));

  /// Adds a line in the middle of the current page and selects it.
  void addLine() {
    final Rect box = _centered(const Size(40, 0));
    _addItem(FigureLineItem(start: box.topLeft, end: box.topRight));
  }

  /// Adds [shape] in the middle of the current page and selects it.
  void addShape(FigureShape shape) {
    final FigureShapeItem item =
        FigureShapeItem.start(shape, _pageSize.center(Offset.zero));
    _addItem(item.withBox(_centered(item.box.size)));
  }

  /// Adds the image [source], [size] pixels large, in its proportions and
  /// at most half the page wide and tall.
  void addImage(FigureSource source, Size size) {
    final FigureRecipe recipe = state.recipe;
    final String id = _sourceId(source);
    final (double pageWidth, double pageHeight) = state.pageSizeMm;
    // Small images keep their size at 96 pixels an inch.
    final double scale = [
      25.4 / 96,
      pageWidth / 2 / size.width,
      pageHeight / 2 / size.height,
    ].reduce(math.min);
    final Size box = Size(
      math.max(size.width * scale, figureMinItemMm),
      math.max(size.height * scale, figureMinItemMm),
    );
    _addItem(
      FigureImageItem(box: _centered(box), source: id),
      recipe: recipe.copyWith(sources: {...recipe.sources, id: source}),
    );
  }

  /// Draws [source], [size] pixels large, in the selected image item. A
  /// proportional image keeps its width.
  void replaceImage(FigureSource source, Size size) {
    final FigureItem? item = state.currentItem;
    if (item is! FigureImageItem) return;
    final String id = _sourceId(source);
    final Rect box = item.box;
    final FigureRecipe recipe = state.recipe;
    _editItems(
      [...state.currentPage.items]..[state.selectedItem!] = item.copyWith(
          source: id,
          box: item.keepRatio
              ? Rect.fromLTWH(
                  box.left,
                  box.top,
                  box.width,
                  math.max(
                    box.width * size.height / size.width,
                    figureMinItemMm,
                  ),
                )
              : box,
        ),
      recipe: recipe.copyWith(sources: {...recipe.sources, id: source}),
    );
  }

  /// Adds [silhouette], [ratio] times as wide as tall, in the middle of the
  /// current page and selects it.
  void addSilhouette(FigureSilhouette silhouette, double ratio) => _addItem(
        FigureSilhouetteItem(
          box: _centered(_silhouetteSize(ratio, figureSilhouetteMm)),
          silhouette: silhouette,
        ),
      );

  /// Draws [silhouette] in the selected silhouette item, as large as the
  /// one before it.
  void replaceSilhouette(FigureSilhouette silhouette, double ratio) {
    final FigureItem? item = state.currentItem;
    if (item is! FigureSilhouetteItem) return;
    final Size size = _silhouetteSize(ratio, item.box.longestSide);
    updateItem(
      state.selectedItem!,
      item
          .copyWith(
            silhouette: silhouette,
            box: Rect.fromCenter(
              center: item.box.center,
              width: size.width,
              height: size.height,
            ),
          )
          .keptOn(_pageSize),
    );
  }

  /// Adds [credits] in small text at the bottom of the current page and
  /// selects it.
  void addCredits(String credits) {
    final Size page = _pageSize;
    final double margin = math.min(figureCreditMarginMm, page.width / 10);
    _addItem(FigureTextItem(
      box: Rect.fromLTWH(
        margin,
        math.max(0, page.height - margin - figureCreditHeightMm),
        page.width - 2 * margin,
        figureCreditHeightMm,
      ),
      text: credits,
      sizePt: figureCreditSizePt,
    ));
  }

  // Size of a silhouette whose longer side is [longest], or less where the
  // page is smaller, in its proportions.
  Size _silhouetteSize(double ratio, double longest) {
    final Size page = _pageSize;
    final double width = math.min(
      math.min(ratio >= 1 ? longest : longest * ratio, page.width),
      page.height * ratio,
    );
    return Size(width, width / ratio);
  }

  /// Puts [item] in place of item [index] of the current page.
  void updateItem(int index, FigureItem item) {
    if (index >= state.currentPage.items.length) return;
    _editItems([...state.currentPage.items]..[index] = item);
  }

  /// Moves the selected item by [delta] millimeters, kept on the page.
  /// [isRepeat] joins the move to the one before it for undo.
  void nudgeItem(Offset delta, {bool isRepeat = false}) {
    final FigureItem? item = state.currentItem;
    if (item == null) return;
    final FigureItem moved = item.moveBy(delta).keptOn(_pageSize);
    if (moved.bounds == item.bounds) return;
    _editItems(
      [...state.currentPage.items]..[state.selectedItem!] = moved,
      isRepeat: isRepeat,
    );
  }

  void removeItem(int index) {
    if (index >= state.currentPage.items.length) return;
    _editItems([...state.currentPage.items]..removeAt(index), selected: null);
  }

  /// Copies item [index] a little below and beside it, and selects the copy.
  void duplicateItem(int index) {
    if (index >= state.currentPage.items.length) return;
    final FigureItem item = state.currentPage.items[index];
    _addItem(item.moveBy(const Offset(5, 5)).keptOn(_pageSize));
  }

  /// Draws item [index] over every other one, or under them.
  void restackItem(int index, {required bool toFront}) {
    final List<FigureItem> items = [...state.currentPage.items];
    if (index >= items.length) return;
    final FigureItem item = items.removeAt(index);
    items.insert(toFront ? items.length : 0, item);
    _editItems(items, selected: toFront ? items.length - 1 : 0);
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

  /// Reads changed source files again, as one undo step. Charts keep the
  /// data they were added with, so only a changed report is counted.
  Future<FigureRefresh> refreshSources() async {
    final Future<String> Function(String path) hash =
        ref.read(figureFileHashProvider);
    Future<String?> hashOf(String path) async {
      try {
        return (await hash(path)).toLowerCase();
      } on Object {
        return null;
      }
    }

    final Map<String, (FigureSource, FigureSource)> changed = {};
    int charts = 0;
    int missing = 0;
    for (final MapEntry(key: id, value: source)
        in state.recipe.sources.entries.toList()) {
      // Charts of unsaved reports have no file.
      if (source.path.isEmpty) continue;
      final String? found = await hashOf(source.path);
      final bool isChanged = found != source.sha256?.toLowerCase();
      if (source.kind == 'chart') {
        if (found != null && source.sha256 != null && isChanged) charts++;
        continue;
      }
      FigureSource next = source;
      if (found != null && isChanged) next = source.withFileChecksum(found);
      bool isMissing = found == null;
      if (source.comparison case final FigureTreeComparison comparison) {
        final String? right = await hashOf(comparison.rightPath);
        isMissing = isMissing || right == null;
        if (right != null && right != comparison.rightSha256?.toLowerCase()) {
          next = next.withRightTree(comparison.rightPath, sha256: right);
        }
      }
      if (isMissing) missing++;
      if (!identical(next, source)) changed[id] = (source, next);
    }
    if (!ref.mounted) return (updated: 0, charts: charts, missing: missing);
    // Sources edited while their files were read keep the edit.
    final Map<String, FigureSource> sources = {...state.recipe.sources};
    int updated = 0;
    for (final MapEntry(key: id, value: (before, after)) in changed.entries) {
      if (!identical(sources[id], before)) continue;
      sources[id] = after;
      updated++;
    }
    if (updated > 0) _edit(state.recipe.copyWith(sources: sources));
    return (updated: updated, charts: charts, missing: missing);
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
    if (!target.accepts(source)) return FigurePanelUpdate.notEditing;
    final List<FigurePage> pages = state.recipe.pages;
    if (target.page >= pages.length ||
        target.index >= pages[target.page].panels.length) {
      return FigurePanelUpdate.missing;
    }
    final FigurePanel panel = pages[target.page].panels[target.index];
    final FigureSource? current = state.recipe.sources[panel.source];
    if (current == null || !target.accepts(current)) {
      return FigurePanelUpdate.missing;
    }
    // The panel keeps its overrides of the edited source.
    final FigureSource edited = source.withOverrides(current.overrides);
    if (current.sameAs(edited)) return FigurePanelUpdate.unchanged;
    replacePanelSource(target.page, target.index, edited);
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
      selectedItem: () => null,
      isDirty: true,
      // Panels may differ again.
      appliesBorderToAll: state.appliesBorderToAll && recipe.hasUniformBorders,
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

  Size get _pageSize {
    final (double width, double height) = state.pageSizeMm;
    return Size(width, height);
  }

  Rect _centered(Size size) => Rect.fromCenter(
        center: _pageSize.center(Offset.zero),
        width: math.min(size.width, _pageSize.width),
        height: math.min(size.height, _pageSize.height),
      );

  void _addItem(FigureItem item, {FigureRecipe? recipe}) {
    final List<FigureItem> items = [...state.currentPage.items, item];
    _editItems(items, recipe: recipe, selected: items.length - 1);
  }

  // Gives the current page [items], in [recipe] when sources change too.
  void _editItems(
    List<FigureItem> items, {
    FigureRecipe? recipe,
    Object? selected = _keep,
    bool isRepeat = false,
  }) {
    final int? item = selected == _keep ? state.selectedItem : selected as int?;
    _edit(
      (recipe ?? state.recipe)
          .copyWith(
            pages: _replacePage(
              state.page,
              state.currentPage.copyWith(items: items),
            ),
          )
          .pruned(),
      selected: null,
      selectedItem: item,
      isRepeat: isRepeat,
    );
  }

  void _keepLastPanel() {
    if (state.selected case final int last) {
      _lastPanel = (page: state.page, index: last);
    }
  }

  // Id of [source] in the figure, or a new one.
  String _sourceId(FigureSource source, {String? id}) {
    final Map<String, FigureSource> sources = state.recipe.sources;
    for (final MapEntry<String, FigureSource> e in sources.entries) {
      if (e.value.sameAs(source)) return e.key;
    }
    return id != null && !sources.containsKey(id)
        ? id
        : newFigureSourceId(source.kind, sources.keys);
  }

  // Border new panels take while borders apply to all.
  FigurePanelBorder? get _sharedBorder {
    if (!state.appliesBorderToAll) return null;
    for (final FigurePage page in state.recipe.pages) {
      if (page.panels.isNotEmpty) return page.panels.first.border;
    }
    return null;
  }

  // [recipe] with every panel framed with [border].
  FigureRecipe _withBorder(FigureRecipe recipe, FigurePanelBorder? border) {
    return recipe.copyWith(pages: [
      for (final FigurePage page in recipe.pages)
        page.copyWith(panels: [
          for (final FigurePanel panel in page.panels)
            panel.copyWith(border: () => border),
        ]),
    ]);
  }

  // [recipe] with items a smaller page would leave out pulled back onto it.
  // Fit pages reach their items instead.
  FigureRecipe _withItemsOnPages(FigureRecipe recipe) {
    return recipe.copyWith(pages: [
      for (final FigurePage page in recipe.pages)
        if (page.items.isEmpty ||
            page.panels.isNotEmpty &&
                recipe.layoutOf(page).pageSize == FigurePageSize.fit)
          page
        else
          page.copyWith(items: [
            for (final FigureItem item in page.items)
              item.keptOn(switch (recipe.layoutOf(page).pageSizeMm) {
                (final double w, final double h) => Size(w, h),
              }),
          ]),
    ]);
  }

  List<FigurePage> _replacePage(int index, FigurePage page) {
    return [...state.recipe.pages]..[index] = page;
  }

  // Applies an edit, keeping the recipe before it for undo unless the edit
  // repeats the last one. Selecting a panel drops a selected item.
  void _edit(
    FigureRecipe recipe, {
    int? page,
    Object? selected = _keep,
    int? selectedItem,
    bool isRepeat = false,
  }) {
    final List<FigureRecipe> history = [
      ...state.history,
      if (!isRepeat || state.history.isEmpty) state.recipe,
    ];
    if (history.length > maxFigureUndo) history.removeAt(0);
    state = state.copyWith(
      recipe: recipe,
      page: page,
      selected: selected == _keep ? null : () => selected as int?,
      selectedItem: selected == _keep ? null : () => selectedItem,
      isDirty: true,
      history: history,
      future: const [],
    );
  }
}

const Object _keep = Object();

/// What reading the source files again found: sources [updated], [charts]
/// whose report changed, and sources with a [missing] file.
typedef FigureRefresh = ({int updated, int charts, int missing});

/// Checksum of a file; faked in tests.
final figureFileHashProvider = Provider<Future<String> Function(String path)>(
  (ref) => (path) => bridge.figureFileSha256(path: path),
);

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
/// Leaving the tree viewer, or adding that file to the composer again,
/// updates the panel instead of the tray.
class FigureEditTarget {
  const FigureEditTarget({
    required this.page,
    required this.index,
    required this.path,
    this.comparison,
    this.source,
  });

  final int page;
  final int index;
  final String path;

  /// The second tree of the panel, when it draws two.
  final FigureTreeComparison? comparison;

  /// What the panel drew when it was opened.
  final FigureSource? source;

  /// Whether [source] draws the file being edited. Two trees stay two, on
  /// either side, so one of them alone never takes their place.
  bool accepts(FigureSource source) => comparison == null
      ? p.equals(path, source.path)
      : source.comparison != null && source.drawsFile(path);
}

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

/// Page sizes of a recipe in millimeters; faked in tests.
final figurePageSizerProvider =
    Provider<Future<List<(double, double)>> Function(String recipe)>(
  (ref) => (recipe) async => [
        for (final bridge.FigurePageMm size
            in await bridge.figurePageSizes(recipe: recipe))
          (size.widthMm, size.heightMm),
      ],
);

/// Measures fit pages after each edit. Pages keep their last size
/// meanwhile, or when a source cannot be read, which the preview reports.
final figureFitProvider = FutureProvider.autoDispose<void>((ref) async {
  final FigureRecipe recipe =
      ref.watch(figureComposerProvider.select((s) => s.recipe));
  if (!recipe.hasFitPages) return;
  bool isCancelled = false;
  ref.onDispose(() => isCancelled = true);
  try {
    final List<(double, double)> sizes =
        await ref.read(figurePageSizerProvider)(recipe.encode());
    if (isCancelled) return;
    ref.read(figureComposerProvider.notifier).setFitSizes(sizes);
  } on AnyhowException {
    return;
  }
});

/// Panel boxes of each page, or the layout error.
final figurePageBoxesProvider =
    Provider<({List<bridge.FigurePageBoxes> pages, String? error})>((ref) {
  final (FigureRecipe recipe, List<(double, double)> sizes) = ref.watch(
    figureComposerProvider.select((s) => (s.recipe, s.fitSizesMm)),
  );
  try {
    return (
      pages: bridge.figureRecipeBoxes(
        recipe: recipe.withFitSizes(sizes).encode(),
      ),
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

  /// Zooms by [factor] from what is shown now, down to the whole page.
  void zoomBy(double factor, FigureFitScales fits) => state = FigureZoom.scale(
        (figureZoomFraction(state, fits) * factor).clamp(
          math.min(figureZoomSteps.first, fits.window),
          figureZoomSteps.last,
        ),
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

/// Unit and resolution page sizes show in, remembered between launches.
final figurePageUnitsProvider =
    NotifierProvider<FigurePageUnitsNotifier, FigurePageUnits>(
        FigurePageUnitsNotifier.new);

class FigurePageUnitsNotifier extends Notifier<FigurePageUnits> {
  static const String _unitKey = 'figureComposerSizeUnit';
  static const String _dpiKey = 'figureComposerDpi';

  @override
  FigurePageUnits build() {
    final SharedPreferences prefs = ref.watch(settingProvider);
    return FigurePageUnits(
      unit: FigureSizeUnit.values.asNameMap()[prefs.getString(_unitKey)] ??
          FigureSizeUnit.mm,
      resolution: switch (prefs.getInt(_dpiKey)) {
        final int dpi => FigureResolution.nearest(dpi),
        null => FigureResolution.print,
      },
    );
  }

  Future<void> setUnit(FigureSizeUnit unit) async {
    state = FigurePageUnits(unit: unit, resolution: state.resolution);
    await ref.read(settingProvider).setString(_unitKey, unit.name);
  }

  Future<void> setResolution(FigureResolution resolution) async {
    state = FigurePageUnits(unit: state.unit, resolution: resolution);
    await ref.read(settingProvider).setInt(_dpiKey, resolution.dpi);
  }
}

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
