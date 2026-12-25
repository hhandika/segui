import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:segui/services/phylopic/phylopic.dart';
import 'package:segui/services/viewers/tree_source.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/tree_view.dart';

export 'package:segui/services/viewers/tree_source.dart';
export 'package:segui/services/viewers/tree_memory.dart';

/// Pages of rows read from a [TreeSource], keeping the most recently used.
/// Notifies listeners when a page that was missing arrives.
class TreeRowCache extends ChangeNotifier {
  TreeRowCache(this.source);

  static const int pageRows = 128;
  static const int maxPages = 64;

  final TreeSource source;
  final LinkedHashMap<int, TreeRowPage> _pages = LinkedHashMap();
  final Set<int> _loading = {};

  // Requests made before the last reset are dropped when they return.
  int _generation = 0;
  TreeLayoutScale _scale = TreeLayoutScale.lengths;
  int? _barLayer;
  List<int> _layers = const [];
  TreeColorBy? _color;
  bool _isDisposed = false;

  /// Drops every page, for a new layout or new drawing settings.
  void reset({
    required TreeLayoutScale scale,
    required List<int> layers,
    TreeColorBy? color,
    int? barLayer,
  }) {
    _generation++;
    _scale = scale;
    _barLayer = barLayer;
    _layers = layers;
    _color = color;
    _pages.clear();
    _loading.clear();
    notifyListeners();
  }

  /// Page [page], or null while it loads.
  TreeRowPage? pageAt(int page) {
    final TreeRowPage? cached = _pages.remove(page);
    if (cached != null) {
      _pages[page] = cached;
      return cached;
    }
    if (_loading.add(page)) _load(page, _generation);
    return null;
  }

  Future<void> _load(int page, int generation) async {
    try {
      final TreeRowPage rows = await source.rows(
        page * pageRows,
        pageRows,
        scale: _scale,
        layers: _layers,
        color: _color,
        barLayer: _barLayer,
      );
      if (_isDisposed || generation != _generation) return;
      _pages[page] = rows;
      while (_pages.length > maxPages) {
        _pages.remove(_pages.keys.first);
      }
    } catch (e) {
      if (kDebugMode) print('Failed reading tree rows: $e');
    } finally {
      if (generation == _generation) _loading.remove(page);
    }
    if (!_isDisposed && generation == _generation) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}

/// Node heights for time trees, else branch lengths, else a cladogram.
TreeLayoutScale defaultTreeScale(TreeSummary summary) {
  if (summary.hasHeights) return TreeLayoutScale.heights;
  if (summary.hasLengths) return TreeLayoutScale.lengths;
  return TreeLayoutScale.cladogram;
}

/// Whether [summary]'s tree has what [scale] needs.
bool canUseScale(TreeSummary summary, TreeLayoutScale scale) => switch (scale) {
      TreeLayoutScale.lengths => summary.hasLengths,
      TreeLayoutScale.heights => summary.hasHeights,
      TreeLayoutScale.cladogram => true,
    };

/// The 95% HPD of node heights when the tree has one, else the first
/// height interval, so time trees show age bars from the start.
int? defaultBarLayer(TreeSummary summary) {
  final List<int> bars = [for (final int i in summary.barLayers) i];
  int? named(bool Function(String name) test) {
    for (final int i in bars) {
      if (test(summary.layers[i])) return i;
    }
    return null;
  }

  return named((name) => name == 'height_95%_HPD') ??
      named((name) => name.startsWith('height'));
}

/// Narrowest and widest tree width, as shares of the fitted width, and the
/// step between them.
const double treeWidthMin = 0.5;

const double treeWidthMax = 3;

const double treeWidthStep = 0.25;

/// Narrowest and widest zoom, as multiples of the width that fits the
/// tree in view.
const double treeZoomMin = 1;

const double treeZoomMax = 64;

/// Ways to root the tree from the viewer.
enum TreeRootAction {
  /// On the middle of the branch above the cursor.
  branch,

  /// At the middle of the longest path between two tips.
  midpoint,

  /// Back to the root from the file.
  original,
}

/// What the tree viewer shows and where its cursor is. Drawing reads it;
/// keys, taps, and toolbar buttons change it.
class TreeViewController extends ChangeNotifier {
  TreeViewController(this.source)
      : scale = defaultTreeScale(source.summary),
        cursor = source.rowNode(0) ?? 0 {
    barLayer = defaultBarLayer(source.summary);
    // Every value of labels such as IQ-TREE `82.1/99` shows, as in the file.
    visibleLayers.addAll([
      for (int i = 1; i < source.summary.supportLayers; i++) i,
    ]);
    rows = TreeRowCache(source);
    _resetRows();
  }

  final TreeSource source;
  late final TreeRowCache rows;

  /// Node at the cursor.
  int cursor;

  /// How nodes are placed across.
  TreeLayoutScale scale;

  /// Whether nodes are placed by level rather than by branch length.
  bool get cladogram => scale == TreeLayoutScale.cladogram;

  /// Layer drawn as node bars, such as a 95% HPD, by index into
  /// [TreeSummary.layers].
  int? barLayer;
  double zoom = treeZoomMin;

  /// Tree width as a share of the fitted width, times the zoom.
  double widthFactor = 1;

  /// Order of sister clades.
  TreeLadder ladder = TreeLadder.fileOrder;

  // Positions across that node bars reach, which can lie past the tree.
  TreeSpan? _barExtent;

  /// Viewport x to hold in place for the last zoom, or null to hold the
  /// middle of the view.
  double? zoomAnchorX;

  /// Changes when the tree is rooted elsewhere, so node lists reload.
  int rootVersion = 0;

  /// Shown layers, by index into [TreeSummary.layers].
  final Set<int> visibleLayers = {0};

  /// Layer coloring the branches, with its range.
  TreeColorBy? colorBy;

  /// Changes when the rows change, so cached drawings can be refreshed.
  int layoutVersion = 0;

  /// Changes when the cursor should be scrolled into view.
  int revealVersion = 0;

  TreeSummary get summary => source.summary;
  List<String> get layers => source.summary.layers;
  int get rowCount => source.rowCount;
  TreeNodeInfo? get cursorInfo => source.nodeInfo(cursor);
  int get cursorRow => cursorInfo?.row ?? 0;

  // Smallest and largest horizontal position of the tree itself.
  (double, double) get _treeRange => switch (scale) {
        TreeLayoutScale.cladogram => (0, summary.cladogramMax),
        TreeLayoutScale.heights when summary.hasHeights => (
            0,
            summary.heightTop,
          ),
        _ => (summary.lengthMin, summary.lengthMax),
      };

  /// Position of the farthest tip, where aligned names start.
  double get tipX => _treeRange.$2;

  /// Smallest and largest horizontal position, widened to node bars that
  /// reach past the tree, such as a root HPD older than the root.
  (double, double) get xRange {
    final (double, double) tree = _treeRange;
    final TreeSpan? bars = _barExtent;
    if (bars == null || cladogram) return tree;
    return (math.min(tree.$1, bars.from), math.max(tree.$2, bars.to));
  }

  // Finds how far node bars reach for the bar layer and scale.
  void _refreshBarExtent() {
    final int? layer = barLayer;
    _barExtent =
        layer == null || cladogram ? null : source.barExtent(layer, scale);
  }

  /// Whether the tree is drawn on node ages.
  bool get isDated => scale == TreeLayoutScale.heights && summary.hasHeights;

  /// Age at horizontal position [x] in the Heights scale.
  double ageAt(double x) => summary.heightTop - x;

  void _resetRows() {
    _refreshBarExtent();
    rows.reset(
      scale: scale,
      barLayer: barLayer,
      layers: [
        for (int i = 0; i < layers.length; i++)
          if (visibleLayers.contains(i)) i,
      ],
      color: colorBy,
    );
  }

  void _relayout() {
    layoutVersion++;
    _resetRows();
  }

  /// Reads rows again after clades were reordered outside the controller,
  /// such as when two trees are untangled. Node numbers stay.
  void reloadRows() {
    _relayout();
    notifyListeners();
  }

  /// Whether the cursor node is selected and drawn highlighted. Trees open
  /// with nothing selected. Clearing
  /// keeps the cursor, so the next move starts from it.
  bool isSelected = false;

  /// Whether the tree changed since it was opened or last saved over its
  /// file: edited tip names, rooting, clade order, or collapsed branches.
  bool hasUnsavedChanges = false;

  /// File name of the selected tip, or null when no tip with a name is
  /// selected.
  String? get selectedTipFileName =>
      isSelected ? source.fileTipName(cursor) : null;

  /// Shows [name] for the tip [node], or its file name again with null.
  /// Returns false for nodes that cannot be renamed.
  bool setTipName(int node, String? name) {
    if (!source.setTipName(node, name)) return false;
    hasUnsavedChanges = true;
    _relayout();
    notifyListeners();
    return true;
  }

  /// Saves the tree to [path] in [format]; see [TreeSource.save]. Saving
  /// over the open file clears [hasUnsavedChanges]. Returns an error
  /// message, or null when it worked.
  Future<String?> save(
    String path,
    TreeSaveFormat format, {
    required bool allTrees,
    required bool isOverwrite,
  }) async {
    try {
      await source.save(path, format, allTrees: allTrees);
    } on AnyhowException catch (e) {
      return e.message;
    } on ArgumentError catch (e) {
      return '${e.message}';
    }
    if (isOverwrite) {
      hasUnsavedChanges = false;
      notifyListeners();
    }
    return null;
  }

  /// Tips of the selected clade, to draw it alone; empty unless one clade
  /// is selected.
  List<String> get selectedClade =>
      selectionCount == 1 ? source.cladeTips(cursor) : const [];

  /// Shows the tree as a figure drew it, from the [settings] of its source
  /// in JSON, as it opens. Returns an error message, or null.
  String? restoreFigure(String settings) {
    final TreeRestoredView restored;
    try {
      restored = source.restoreFigure(settings);
    } on AnyhowException catch (e) {
      return e.message;
    } finally {
      // Node numbers change, even when only part of it was restored.
      cursor = source.rowNode(0) ?? 0;
      isSelected = false;
      _others.clear();
      isRotated = true;
      rootVersion++;
      _relayout();
    }
    collapseCutoff = restored.collapse;
    if (restored.rows case final TreeFigureRows rows) {
      if (canUseScale(summary, rows.scale)) scale = rows.scale;
      visibleLayers
        ..clear()
        ..addAll(rows.layers.where((layer) => layer < layers.length));
      final int? bar = rows.barLayer;
      barLayer = bar != null && bar < layers.length ? bar : null;
      colorBy = rows.color;
    }
    _relayout();
    notifyListeners();
    return null;
  }

  /// The tree as shown as a figure source, or the clade of the tips in
  /// [clade] alone, or the error message.
  Future<({String? source, String? error})> figureSource({
    required TreeFigureSettings settings,
    List<String>? clade,
  }) async {
    try {
      final String json = await source.figureSource(
        rows: figureRows(),
        settings: settings,
        clade: clade,
      );
      return (source: json, error: null);
    } on AnyhowException catch (e) {
      return (source: null, error: e.message);
    }
  }

  /// Rows a figure of the tree as shown draws.
  TreeFigureRows figureRows() {
    return TreeFigureRows(
      scale: scale,
      layers: Uint32List.fromList([
        for (int i = 0; i < layers.length; i++)
          if (visibleLayers.contains(i)) i,
      ]),
      color: colorBy,
      barLayer: barLayer,
      decimals: labelDecimals,
    );
  }

  /// Size of the tree as shown as a figure fitted to its content, or null
  /// when it cannot be measured.
  Future<FigureSize?> figureSize(TreeFigureSettings settings) async {
    try {
      return await source.figureSize(rows: figureRows(), settings: settings);
    } on AnyhowException {
      return null;
    }
  }

  /// Draws the tree as shown as a figure at [path], with the layers,
  /// colors, and node bars on screen. Returns an error message, or null.
  Future<String?> exportFigure(
    String path, {
    required TreeFigureSettings settings,
    required FigureOptions options,
    int? exportId,
  }) async {
    try {
      await source.exportFigure(
        path,
        rows: figureRows(),
        settings: settings,
        options: options,
        exportId: exportId,
      );
    } on AnyhowException catch (e) {
      return e.message;
    }
    return null;
  }

  /// Hides the selection; the cursor stays for the next move.
  void clearSelection() {
    if (!isSelected) return;
    isSelected = false;
    _others.clear();
    notifyListeners();
  }

  // Nodes selected besides the cursor, in the order picked.
  final Set<int> _others = {};

  /// Whether taps add nodes to the selection or take them out, as
  /// Ctrl/Cmd-click does, instead of selecting one node.
  bool isMultiSelect = false;

  void setMultiSelect(bool value) {
    if (value == isMultiSelect) return;
    isMultiSelect = value;
    notifyListeners();
  }

  /// Selected nodes, the cursor last; empty without a selection.
  List<int> get selectedNodes => isSelected ? [..._others, cursor] : const [];

  /// Number of selected nodes.
  int get selectionCount => isSelected ? _others.length + 1 : 0;

  /// Whether [node] is selected.
  bool isNodeSelected(int node) =>
      isSelected && (node == cursor || _others.contains(node));

  /// Adds [node] to the selection, moving the cursor to it, or takes it out
  /// when selected. Taking out the cursor moves it to the last node picked.
  void toggleSelected(int node) {
    if (!isSelected) {
      select(node, reveal: false);
      return;
    }
    if (node == cursor) {
      if (_others.isEmpty) {
        clearSelection();
        return;
      }
      cursor = _others.last;
      _others.remove(cursor);
    } else if (!_others.remove(node)) {
      _others.add(cursor);
      cursor = node;
    }
    notifyListeners();
  }

  // Clade marks placed for the layout of [_marksVersion].
  List<TreeCladeMark>? _marks;
  int _marksVersion = -1;

  /// Highlighted and labeled clades placed on the rows as shown.
  List<TreeCladeMark> get cladeMarks {
    _placeMarks();
    return _marks!;
  }

  // Names of the whole tree that may end farthest right, placed with the
  // marks, which are the only ones to need them.
  List<TreeNameTip>? _tipNames;

  /// Names on every row that may end farthest right, to line marks up
  /// after the tree's names.
  List<TreeNameTip> get tipNameFrontier {
    _placeMarks();
    return _tipNames!;
  }

  void _placeMarks() {
    if (_marks != null && _marksVersion == layoutVersion) return;
    _marks = source.cladeMarks(scale);
    _tipNames = source.tipNameFrontier(scale);
    _marksVersion = layoutVersion;
  }

  /// Marks on the selected clades, with their settings, for editing.
  List<TreeMarkEntry> get selectionMarks =>
      isSelected ? source.cladeMarksOn(selectedNodes) : const [];

  /// Changes the mark at [index] to [spec], keeping its tips. Returns
  /// whether it changed.
  bool updateMark(int index, TreeMarkSpec spec) {
    final bool changed = source.updateCladeMark(index, spec);
    if (changed) _marksChanged();
    return changed;
  }

  /// Whether any clade is marked, shown or not.
  bool get hasCladeMarks => source.cladeMarkCount > 0;

  /// Whether marks other than silhouettes are shown.
  bool get hasOtherMarks =>
      hasCladeMarks &&
      cladeMarks.any((m) => m.style != TreeMarkStyle.silhouette);

  /// Whether a selected clade has a mark.
  bool get selectionHasMarks =>
      isSelected && source.cladeMarkCountOn(selectedNodes) > 0;

  /// Names to look for a silhouette of the selection with, most specific
  /// first: the selected name, or the genus its first and last tips share.
  List<String> get silhouetteNames {
    final TreeNodeInfo? info = cursorInfo;
    if (info == null || !isSelected) return const [];
    // Clade labels may be support values, which name nothing.
    final List<String> names = phyloPicNames(info.label ?? '');
    if (names.isNotEmpty) return names;
    final (int? first, int? last) = (info.firstRow, info.lastRow);
    if (first == null || last == null) return const [];
    final List<String?> genera = [
      for (final int row in [first, last])
        switch (source.rowNode(row)) {
          final int node =>
            phyloPicNames(source.nodeInfo(node)?.label ?? '').lastOrNull,
          null => null,
        },
    ];
    final String? genus = genera.first;
    return genus != null && genus == genera.last ? [genus] : const [];
  }

  /// Whether every selected branch leads to a clade, not to a tip.
  bool get isCladeSelection =>
      isSelected &&
      selectedNodes.every((n) => source.nodeInfo(n)?.isLeaf == false);

  /// Usual height of a new silhouette in percent of a row: as tall as the
  /// selected clade, within reason.
  int get silhouetteSize {
    final TreeNodeInfo? info = cursorInfo;
    final (int? first, int? last) = (info?.firstRow, info?.lastRow);
    if (first == null || last == null) return 200;
    return ((last - first + 1) * 100).clamp(100, 600);
  }

  /// Marks the selected clades as [spec] says: their branches, a box
  /// behind each, or one bar over all of them. Returns an error message,
  /// or null when it worked.
  String? markSelection(TreeMarkSpec spec) {
    if (!isSelected) return 'Select a branch first';
    source.addCladeMarks(selectedNodes, spec);
    _marksChanged();
    return null;
  }

  /// Marks the tips of each group of nodes with its own silhouette.
  void markTips(List<({List<int> nodes, TreeMarkSpec spec})> groups) {
    if (groups.isEmpty) return;
    for (final (:List<int> nodes, :TreeMarkSpec spec) in groups) {
      source.addCladeMarks(nodes, spec);
    }
    _marksChanged();
  }

  /// Removes the highlights and labels of the selected clades. Returns how
  /// many marks were removed.
  int removeSelectionMarks() {
    if (!isSelected) return 0;
    final int count = source.removeCladeMarks(selectedNodes);
    if (count > 0) _marksChanged();
    return count;
  }

  /// Removes every highlight and label.
  void clearCladeMarks() {
    if (source.cladeMarkCount == 0) return;
    source.clearCladeMarks();
    _marksChanged();
  }

  /// Labels runs of neighboring tips that share text by [spec], in the
  /// selected clades or the whole tree without a selection. Returns how
  /// many groups were labeled.
  int groupTips(TreeGroupSpec spec) {
    final int count = source.groupTips(isSelected ? selectedNodes : [], spec);
    _marksChanged();
    return count;
  }

  /// Whether some tips are grouped under a label.
  bool get hasTipGroups => source.hasTipGroups;

  /// Whether grouped tips leave their shared text off.
  bool get tipGroupsHidden => source.tipGroupsHidden;

  set tipGroupsHidden(bool hide) {
    if (hide == source.tipGroupsHidden) return;
    source.setTipGroupsHidden(hide);
    _marksChanged();
  }

  void _marksChanged() {
    _marks = null;
    // Clade bars change the room tip names leave, as the layout does.
    layoutVersion++;
    notifyListeners();
  }

  // Selects the cursor again after the selection was cleared, without
  // moving. Returns whether it did.
  bool _reselect() {
    if (isSelected) return false;
    select(cursor);
    return true;
  }

  /// Moves the cursor to [node], selecting it alone, and scrolls it into
  /// view when [reveal].
  void select(int node, {bool reveal = true}) {
    cursor = node;
    isSelected = true;
    _others.clear();
    if (reveal) revealVersion++;
    notifyListeners();
  }

  void moveRow(int delta) {
    if (rowCount == 0 || _reselect()) return;
    final TreeNodeInfo? info = cursorInfo;
    // A folded clade takes several rows; a step leaves it.
    final int from = info != null && info.isFolded
        ? (delta < 0 ? info.firstRow : info.lastRow) ?? cursorRow
        : cursorRow;
    final int row = (from + delta).clamp(0, rowCount - 1);
    final int? node = source.rowNode(row);
    if (node != null) select(node);
  }

  void goParent() {
    if (_reselect()) return;
    final int? parent = cursorInfo?.parent;
    if (parent != null) select(parent);
  }

  /// Opens a folded clade, or moves to the first child.
  void goChild() {
    if (_reselect()) return;
    final TreeNodeInfo? info = cursorInfo;
    if (info == null) return;
    if (info.isFolded) {
      toggleFold();
    } else if (info.firstChild != null) {
      select(info.firstChild!);
    }
  }

  /// Folds or unfolds the clade of [node], or of the cursor. On a tip, folds
  /// its parent.
  void toggleFold([int? node]) {
    final TreeNodeInfo? info = source.nodeInfo(node ?? cursor);
    if (info == null) return;
    final int? target = info.isLeaf ? info.parent : info.node;
    if (target == null || !source.toggleFold(target)) return;
    cursor = target;
    isSelected = true;
    revealVersion++;
    _relayout();
    notifyListeners();
  }

  // Selected clades; tips have nothing to fold.
  List<TreeNodeInfo> get _selectedClades => [
        for (final int node in selectedNodes)
          if (source.nodeInfo(node) case final TreeNodeInfo info
              when !info.isLeaf)
            info,
      ];

  /// Whether the selection has a clade to fold or unfold.
  bool get canFoldSelection => _selectedClades.isNotEmpty;

  /// Whether every selected clade is folded.
  bool get isSelectionFolded {
    final List<TreeNodeInfo> clades = _selectedClades;
    return clades.isNotEmpty && clades.every((info) => info.isFolded);
  }

  /// Folds the selected clades, or unfolds them when all are folded. Nodes
  /// that end up inside a folded clade leave the selection.
  void toggleSelectionFold() {
    final List<TreeNodeInfo> clades = _selectedClades;
    if (clades.isEmpty) return;
    final bool isFolding = !isSelectionFolded;
    for (final TreeNodeInfo info in clades) {
      if (info.isFolded != isFolding) source.toggleFold(info.node);
    }
    final List<int> shown = [
      for (final int node in selectedNodes)
        if (source.nodeInfo(node)?.row != null) node,
    ];
    if (shown.isNotEmpty) {
      cursor = shown.removeLast();
      _others
        ..clear()
        ..addAll(shown);
    }
    revealVersion++;
    _relayout();
    notifyListeners();
  }

  void unfoldAll() {
    source.unfoldAll();
    revealVersion++;
    _relayout();
    notifyListeners();
  }

  /// Unfolds the clades hiding [node], then moves to it.
  void goTo(int node) {
    final TreeNodeInfo? info = source.nodeInfo(node);
    if (info == null) return;
    if (info.row == null) {
      source.reveal(node);
      _relayout();
    }
    select(node);
  }

  /// Places nodes by [value]. Scales the tree cannot use are ignored.
  void setScale(TreeLayoutScale value) {
    if (value == scale || !canUseScale(summary, value)) return;
    scale = value;
    revealVersion++;
    _relayout();
    notifyListeners();
  }

  /// Decimals of layer values; null picks them.
  int? get labelDecimals => source.labelDecimals;

  /// Shows layer values with [decimals] digits, or picked ones with null.
  void setLabelDecimals(int? decimals) {
    if (decimals == source.labelDecimals) return;
    source.labelDecimals = decimals;
    _resetRows();
    notifyListeners();
  }

  /// Cutoffs of node support symbols; null when they are off.
  TreeSupportPreset? supportPreset;
  double _supportWeak = 0;
  double _supportStrong = 0;
  int? _supportPart;

  /// Marks node support with [preset] cutoffs, or none. Custom cutoffs
  /// read value [part] of labels such as IQ-TREE `82.1/99`. Invalid custom
  /// cutoffs keep the last ones.
  void setSupportSymbols(
    TreeSupportPreset? preset, {
    double weak = 0,
    double strong = 0,
    int? part,
  }) {
    try {
      source.setSupportSymbols(preset, weak: weak, strong: strong, part: part);
    } catch (_) {
      return;
    }
    supportPreset = preset;
    _supportWeak = weak;
    _supportStrong = strong;
    _supportPart = part;
    // Collapsing reads the value the symbols use.
    if (collapseCutoff != null) _collapse(collapseCutoff);
    // Whole-tree shapes lay out again to pick up the symbols.
    _relayout();
    notifyListeners();
  }

  /// Cutoff weak branches are collapsed below, or null when none are.
  double? collapseCutoff;

  /// Collapses branches with support below [cutoff] into polytomies, or
  /// brings them back with null. Returns an error message, or null when it
  /// worked.
  String? setCollapse(double? cutoff) {
    final String? error = _collapse(cutoff);
    if (error != null) return error;
    hasUnsavedChanges = true;
    _relayout();
    notifyListeners();
    return null;
  }

  // Collapses the tree and keeps the cursor on the same node.
  String? _collapse(double? cutoff) {
    final int node;
    try {
      node = source.setCollapse(cutoff, cursor);
    } on AnyhowException catch (e) {
      return e.message;
    } on UnsupportedError catch (e) {
      return e.message ?? 'Collapsing is not available';
    }
    collapseCutoff = cutoff;
    cursor = node;
    // Node numbers change, and rotations are dropped.
    rootVersion++;
    _others.clear();
    revealVersion++;
    isRotated = false;
    return null;
  }

  /// Cutoffs and legend text of the symbols in use, or of [preset] with
  /// custom cutoffs on value [part].
  TreeSupportInfo supportInfo([TreeSupportPreset? preset, int? part]) =>
      source.supportInfo(
        preset ?? supportPreset,
        weak: _supportWeak,
        strong: _supportStrong,
        part: part ?? _supportPart,
      );

  /// Names the values in support labels such as IQ-TREE `82.1/99`; empty
  /// names keep the guessed ones.
  void setSupportNames(List<String> names) {
    source.setSupportNames(names);
    _resetRows();
    notifyListeners();
  }

  /// Where support can be read, as in [TreeSource.supportSources].
  List<String> get supportSources => source.supportSources;

  /// Where support is read from now.
  String get supportSource => source.supportSource;

  /// Reads support from [value], keeping the shown values, branch colors,
  /// and node bars by name. Returns an error message, or null when it
  /// worked.
  String? setSupportSource(String value) {
    if (value == supportSource) return null;
    final List<String> before = layers;
    final Set<String> shown = {for (final int i in visibleLayers) before[i]};
    final String? bar = barLayer == null ? null : before[barLayer!];
    String? error;
    try {
      cursor = source.setSupportSource(value, cursor);
    } on AnyhowException catch (e) {
      error = e.message;
      collapseCutoff = null;
      cursor = source.rowNode(0) ?? 0;
    }
    final List<String> after = layers;
    visibleLayers
      ..clear()
      ..addAll([
        for (int i = 0; i < after.length; i++)
          if (shown.contains(after[i]) || i < summary.supportLayers) i,
      ]);
    final int index = bar == null ? -1 : after.indexOf(bar);
    barLayer = index < 0 ? null : index;
    // Colors by index would point at another value; pick again.
    colorBy = null;
    // Node numbers can change, and rotations are dropped.
    rootVersion++;
    _others.clear();
    revealVersion++;
    isRotated = false;
    _relayout();
    notifyListeners();
    return error;
  }

  /// Shows tip names with [format]. Returns the error of an invalid one,
  /// keeping the last format.
  String? setTipFormat(TreeTipFormat format) {
    try {
      source.setTipFormat(format);
    } on AnyhowException catch (e) {
      return e.message;
    }
    notifyListeners();
    return null;
  }

  /// Draws [layer] as node bars, or none with null.
  void setBarLayer(int? layer) {
    if (layer == barLayer) return;
    barLayer = layer;
    _resetRows();
    notifyListeners();
  }

  /// Zooms to [value], keeping the tree at viewport x [anchorX] in place,
  /// or the middle of the view.
  void setZoom(double value, {double? anchorX}) {
    final double next = value.clamp(treeZoomMin, treeZoomMax).toDouble();
    if (next == zoom) return;
    zoom = next;
    zoomAnchorX = anchorX;
    notifyListeners();
  }

  /// Doubles or halves the zoom [step] times.
  void zoomBy(int step, {double? anchorX}) =>
      setZoom(zoom * math.pow(2, step), anchorX: anchorX);

  /// Shows the whole tree width.
  void fit() {
    widthFactor = 1;
    zoomAnchorX = null;
    setZoom(treeZoomMin);
    notifyListeners();
  }

  /// Makes the tree [steps] quarters of the fitted width wider, or narrower
  /// with a negative number, from half to three times its fitted width.
  void stepWidth(int steps) {
    final double next = (widthFactor + steps * treeWidthStep)
        .clamp(treeWidthMin, treeWidthMax)
        .toDouble();
    if (next == widthFactor) return;
    // The view keeps its middle in place, as for a zoom.
    widthFactor = next;
    zoomAnchorX = null;
    notifyListeners();
  }

  /// Sets the tree width to [factor] times its fitted width, within the
  /// width limits.
  void setWidthFactor(double factor) {
    final double next = factor.clamp(treeWidthMin, treeWidthMax).toDouble();
    if (next == widthFactor) return;
    widthFactor = next;
    zoomAnchorX = null;
    notifyListeners();
  }

  /// Zoom times tree width: how much wider than fitted the tree is.
  double get stretch => zoom * widthFactor;

  /// Whether a clade was rotated since the tree was last ladderized.
  bool isRotated = false;

  /// Orders sister clades by size, or back to the file order. Drops
  /// rotations, even for the current order.
  void setLadder(TreeLadder order) {
    if (order == ladder && !isRotated) return;
    ladder = order;
    isRotated = false;
    source.ladderize(order);
    hasUnsavedChanges = true;
    revealVersion++;
    _relayout();
    notifyListeners();
  }

  /// Reverses the order of the clades below the selected node. Returns an
  /// error message, or null when it worked.
  String? rotate() {
    if (!isSelected) return 'Select a node first';
    if (!source.rotate(cursor)) return 'Tips have no clades to rotate';
    isRotated = true;
    hasUnsavedChanges = true;
    revealVersion++;
    _relayout();
    notifyListeners();
    return null;
  }

  /// Roots the tree by [action] and moves to the rooted node. Returns an
  /// error message, or null when it worked.
  String? root(TreeRootAction action) {
    if (action == TreeRootAction.branch && !isSelected) {
      return 'Select a node first';
    }
    final int node;
    try {
      node = switch (action) {
        TreeRootAction.branch => source.rootOn(cursor),
        TreeRootAction.midpoint => source.rootAtMidpoint(),
        TreeRootAction.original => source.restoreRoot(),
      };
    } on AnyhowException catch (e) {
      return e.message;
    } on UnsupportedError catch (e) {
      return e.message ?? 'Rooting is not available';
    }
    cursor = node;
    isSelected = true;
    hasUnsavedChanges = true;
    rootVersion++;
    _others.clear();
    revealVersion++;
    // A rerooted tree has no node heights.
    if (!canUseScale(summary, scale)) scale = defaultTreeScale(summary);
    // A rerooted tree is in its new file order.
    ladder = TreeLadder.fileOrder;
    isRotated = false;
    _relayout();
    notifyListeners();
    return null;
  }

  void toggleLayer(int layer) {
    if (!visibleLayers.remove(layer)) visibleLayers.add(layer);
    _resetRows();
    notifyListeners();
  }

  /// Colors branches by [layer], or turns colors off with null. Layers
  /// without numbers turn colors off.
  Future<void> setColorLayer(int? layer) async {
    colorBy = layer == null ? null : await source.layerRange(layer);
    _resetRows();
    notifyListeners();
  }

  /// Moves to the next tip matching [query] after the cursor, or the first.
  /// Returns the number of matches.
  Future<int> findNext(String query, {bool forward = true}) async {
    final List<int> matches = await source.findTips(query);
    if (matches.isEmpty) return 0;
    final int at = matches.indexOf(cursor);
    final int next = at < 0
        ? (forward ? 0 : matches.length - 1)
        : (at + (forward ? 1 : -1)) % matches.length;
    goTo(matches[next]);
    return matches.length;
  }

  @override
  void dispose() {
    rows.dispose();
    super.dispose();
  }
}

/// Maps tree positions to pixels for a tree [width] pixels wide at the
/// current zoom, starting [inset] pixels from the left.
class TreeScaleMap {
  const TreeScaleMap({
    required this.min,
    required this.max,
    required this.width,
    this.inset = 0,
  });

  final double min;
  final double max;
  final double width;
  final double inset;

  double toPixel(double x) {
    final double span = max - min;
    final double fraction = span > 0 ? (x - min) / span : 1;
    return inset + fraction * width;
  }

  double toValue(double pixel) =>
      width > 0 ? min + (pixel - inset) / width * (max - min) : min;
}

/// Smallest of 1, 2, or 5 times a power of ten at or above [value], for
/// ruler ticks.
double niceStep(double value) {
  if (value <= 0 || !value.isFinite) return 1;
  final num power = math.pow(10, (math.log(value) / math.ln10).floor());
  for (final int m in const [1, 2, 5, 10]) {
    if (m * power >= value) return (m * power).toDouble();
  }
  return 10.0 * power;
}
