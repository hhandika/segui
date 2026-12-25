import 'dart:typed_data';

import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/tree_load.dart';
import 'package:segui/src/rust/api/tree_view.dart' as rust
    show tipFormatError, tipGroupError;
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/src/rust/api/tree_view.dart';

/// Opens tree [index] (zero-based) of the file at [path]. The tree stays in
/// Rust and its rows are laid out as the viewer shows them. [progress]
/// reports how far the file has been read. Call [TreeViewData.dispose]
/// when done.
Future<TreeViewData> loadTreeView(
  String path,
  int index, {
  TreeLoadProgress? progress,
}) async {
  final TreeHandle handle = progress == null
      ? await TreeHandle.open(path: path, index: index)
      : await TreeHandle.openWithProgress(
          path: path,
          index: index,
          progress: progress,
        );
  return TreeViewData(RustTreeSource(handle), index: index);
}

/// An open tree and its position in the file.
class TreeViewData {
  TreeViewData(this.source, {this.index = 0});

  final TreeSource source;

  /// Zero-based tree in the file.
  final int index;

  void dispose() => source.dispose();
}

/// Rows of a laid-out tree, from Rust in the app or from Dart in tests.
/// Nodes are numbered by their index in the tree.
abstract class TreeSource {
  TreeSummary get summary;

  /// Decimals of layer values in rows and node details; null picks them.
  int? labelDecimals;

  /// Rows in the current layout, one per tip. A folded clade keeps its rows.
  int get rowCount;

  /// Branches, tips, and layer marks crossing rows [first] to
  /// [first] + [count]. [layers] lists the shown layers; [barLayer] draws
  /// its intervals as node bars.
  Future<TreeRowPage> rows(
    int first,
    int count, {
    required TreeLayoutScale scale,
    required List<int> layers,
    TreeColorBy? color,
    int? barLayer,
  });

  TreeNodeInfo? nodeInfo(int node);

  /// Tip or folded clade on [row]; a clade is on each of its rows.
  int? rowNode(int row);

  /// Folds or unfolds the clade of [node]; returns whether it changed.
  bool toggleFold(int node);

  void unfoldAll();

  /// Unfolds the clades hiding [node] and returns its row.
  int? reveal(int node);

  /// Mean tip distance from the root for [bins] runs of rows, from 0 to 1.
  Future<List<double>> overview(int bins, {required TreeLayoutScale scale});

  /// Tips whose names contain [query], ignoring case, in row order.
  Future<List<int>> findTips(String query);

  Future<List<TreeClade>> namedClades();

  /// Value range of layer [layer], or null when it has no numbers.
  Future<TreeColorBy?> layerRange(int layer);

  Future<String?> subtreeNewick(int node);

  /// Shows tip names with [format]. Throws on an invalid regex, keeping the
  /// last format.
  void setTipFormat(TreeTipFormat format);

  /// [label] as shown, in italic and regular runs.
  List<TreeTipSpan> tipSpans(String label);

  /// Shows [name] for the tip [node], or its name in the file again with
  /// null, an empty name, or the file's name. Returns false for internal
  /// nodes and tips without a name.
  bool setTipName(int node, String? name);

  /// Name of the tip [node] in the file, or null for internal nodes and
  /// unnamed tips.
  String? fileTipName(int node);

  /// Number of tips with an edited name.
  int get editedTipCount;

  /// Format of the file the tree came from.
  TreeSaveFormat get sourceFormat;

  /// Formats that hold this tree without losing parts of it, the file's
  /// own first.
  List<TreeSaveFormat> saveFormats();

  /// Writes the tree as shown to [path] in [format], with the file's other
  /// trees when [allTrees]. Returns the trees written. Throws on a format
  /// or extension that does not fit.
  Future<int> save(String path, TreeSaveFormat format,
      {required bool allTrees});

  /// The tree as shown as a figure source in JSON: the file and every
  /// setting that draws it again. With [clade], the clade of those tips is
  /// drawn alone. Throws when it cannot be recorded.
  Future<String> figureSource({
    required TreeFigureRows rows,
    required TreeFigureSettings settings,
    List<String>? clade,
  });

  /// Names in the file of the tips of the clade of [node]; empty for tips
  /// and clades with unnamed tips.
  List<String> cladeTips(int node);

  /// Shows the tree as a figure drew it, from the [settings] of its source
  /// in JSON. Node numbers change. Throws when the tree no longer fits them.
  TreeRestoredView restoreFigure(String settings);

  /// Size of the figure [exportFigure] draws, fitted to its content. Throws
  /// when it cannot be measured.
  Future<FigureSize> figureSize({
    required TreeFigureRows rows,
    required TreeFigureSettings settings,
  });

  /// Draws the tree as shown, every row, as a figure at [path]. Throws
  /// when the figure cannot be written. A figure export job's [exportId]
  /// lets it stop the export.
  Future<void> exportFigure(
    String path, {
    required TreeFigureRows rows,
    required TreeFigureSettings settings,
    required FigureOptions options,
    int? exportId,
  });

  /// The error of an invalid [format], such as a bad regex, or null.
  String? tipFormatError(TreeTipFormat format);

  /// Roots on the middle of the branch above [node], unfolding every clade.
  /// Returns the new number of [node]. Throws when it cannot be rooted.
  int rootOn(int node);

  /// Roots at the middle of the longest path between two tips. Returns the
  /// new root. Throws without branch lengths.
  int rootAtMidpoint();

  /// Goes back to the root from the file. Returns the root.
  int restoreRoot();

  /// Collapses branches with support below [cutoff] into polytomies, or
  /// brings them back with null. Node numbers change; returns the new
  /// number of [node]. Throws when the support value is missing.
  int setCollapse(double? cutoff, int node);

  /// Orders sister clades by size, or back to the file order.
  void ladderize(TreeLadder order);

  /// Reverses the order of the clades below [node]. Returns false for tips,
  /// which have nothing to rotate. Ladderizing again drops rotations.
  bool rotate(int node);

  /// Positions across that the node bars of [layer] reach in [scale].
  TreeSpan? barExtent(int layer, TreeLayoutScale scale);

  /// Marks node support in rows and shapes with [preset] cutoffs, or none.
  /// [weak] and [strong] are custom cutoffs on value [part] of labels such
  /// as IQ-TREE `82.1/99`. Throws when weak is above strong, keeping the
  /// last cutoffs.
  void setSupportSymbols(
    TreeSupportPreset? preset, {
    double weak = 0,
    double strong = 0,
    int? part,
  });

  /// Cutoffs and legend text for [preset], or bootstrap when null.
  TreeSupportInfo supportInfo(
    TreeSupportPreset? preset, {
    double weak = 0,
    double strong = 0,
    int? part,
  });

  /// Names the values in support labels such as `82.1/99`, in order;
  /// empty names keep the guessed ones. Layer indices stay.
  void setSupportNames(List<String> names);

  /// Where support can be read: `auto`, then `node-label` when internal
  /// labels hold numbers, then each value key with numbers, such as
  /// IQ-TREE `label` or `gCF`.
  List<String> get supportSources;

  /// Where support is read from now, one of [supportSources].
  String get supportSource;

  /// Reads support from [source], one of [supportSources]. Values are
  /// listed again and a collapse by support is redone, so node numbers can
  /// change; returns the new number of [node]. Throws when the new values
  /// cannot collapse the tree, which is then shown whole.
  int setSupportSource(String source, int node);

  /// Overview [kind] in [bins] bars, with positions along [scale].
  Future<TreeOverviewPlot> overviewPlot(
    TreeOverviewKind kind,
    int bins,
    TreeLayoutScale scale,
  );

  /// Every visible node placed in a whole-tree [shape]. Throws for trees
  /// with too many rows.
  Future<List<TreeShapePoint>> shapeLayout(
    TreeShapeKind shape,
    TreeLayoutScale scale,
    double openAngle,
  );

  /// Marks the clades of [nodes] as [spec] says. A branch or box highlight
  /// replaces an earlier highlight of a clade. A label draws one bar over
  /// the tips of all [nodes], replacing an earlier label of the same tips.
  /// Returns how many marks were added.
  int addCladeMarks(List<int> nodes, TreeMarkSpec spec);

  /// Removes the marks on the clades of [nodes]: highlights of those
  /// clades, and labels whose tips all lie in them. Returns how many.
  int removeCladeMarks(List<int> nodes);

  /// How many marks [removeCladeMarks] would remove for [nodes].
  int cladeMarkCountOn(List<int> nodes);

  void clearCladeMarks();

  /// Silhouettes marking the tree, for their credits.
  List<FigureSilhouette> get silhouettes;

  /// Number of marked clades, shown or not.
  int get cladeMarkCount;

  /// Marked clades placed on the rows as shown on [scale], leaving out
  /// clades hidden in folded clades.
  List<TreeCladeMark> cladeMarks(TreeLayoutScale scale);

  /// Names on every row that may end farthest right on [scale].
  List<TreeNameTip> tipNameFrontier(TreeLayoutScale scale);

  /// The marks [removeCladeMarks] would remove for [nodes], with their
  /// settings.
  List<TreeMarkEntry> cladeMarksOn(List<int> nodes);

  /// Changes the settings of the mark at [index], keeping its tips.
  /// Returns whether it changed; another style is refused.
  bool updateCladeMark(int index, TreeMarkSpec spec);

  /// Whether the silhouette at [index] marks one clade, so it can sit at
  /// its node.
  bool cladeMarkHasNode(int index);

  /// Tips below [nodes] with their names as shown, from the top row down,
  /// each once.
  List<TreeTipName> tipNamesUnder(List<int> nodes);

  /// Labels each run of neighboring tips below [nodes], or in the whole
  /// tree when empty, that share text by [spec], replacing labels an
  /// earlier grouping left there. Returns how many groups were labeled.
  int groupTips(List<int> nodes, TreeGroupSpec spec);

  /// The error of an invalid group [pattern], or null.
  String? tipGroupError(String pattern);

  /// Whether some tips are grouped under a label.
  bool get hasTipGroups;

  /// Whether grouped tips leave their shared text off.
  bool get tipGroupsHidden;

  void setTipGroupsHidden(bool hide);

  void dispose();
}

/// Tree laid out by SEGUL in Rust.
class RustTreeSource implements TreeSource {
  RustTreeSource(this._handle) : summary = _handle.summary();

  final TreeHandle _handle;

  /// The open tree in Rust, for comparing two trees.
  TreeHandle get handle => _handle;

  @override
  TreeSummary summary;

  @override
  int? labelDecimals;

  @override
  int get rowCount => _handle.rowCount();

  @override
  Future<TreeRowPage> rows(
    int first,
    int count, {
    required TreeLayoutScale scale,
    required List<int> layers,
    TreeColorBy? color,
    int? barLayer,
  }) =>
      _handle.rows(
        first: first,
        count: count,
        scale: scale,
        layers: Uint32List.fromList(layers),
        color: color,
        barLayer: barLayer,
        decimals: labelDecimals,
      );

  @override
  TreeNodeInfo? nodeInfo(int node) =>
      _handle.nodeInfo(node: node, decimals: labelDecimals);

  @override
  int? rowNode(int row) => _handle.rowNode(row: row);

  @override
  bool toggleFold(int node) => _handle.toggleFold(node: node);

  @override
  void unfoldAll() => _handle.unfoldAll();

  @override
  int? reveal(int node) => _handle.reveal(node: node);

  @override
  Future<List<double>> overview(int bins, {required TreeLayoutScale scale}) =>
      _handle.overview(bins: bins, scale: scale);

  @override
  Future<List<int>> findTips(String query) => _handle.findTips(query: query);

  @override
  Future<List<TreeClade>> namedClades() => _handle.namedClades();

  @override
  Future<TreeColorBy?> layerRange(int layer) =>
      _handle.layerRange(layer: layer);

  @override
  Future<String?> subtreeNewick(int node) => _handle.subtreeNewick(node: node);

  // Shown names, kept until the format changes.
  final Map<String, List<TreeTipSpan>> _spans = {};

  @override
  void setTipFormat(TreeTipFormat format) {
    _handle.setTipFormat(format: format);
    _spans.clear();
    // The longest shown name sizes the name column.
    summary = _handle.summary();
  }

  @override
  List<TreeTipSpan> tipSpans(String label) =>
      _spans[label] ??= _handle.tipSpans(label: label);

  @override
  bool setTipName(int node, String? name) {
    final bool isSet = _handle.setTipName(node: node, name: name);
    // The longest shown name sizes the name column.
    if (isSet) {
      summary = _handle.summary();
      _spans.clear();
    }
    return isSet;
  }

  @override
  String? fileTipName(int node) => _handle.fileTipName(node: node);

  @override
  int get editedTipCount => _handle.editedTipCount();

  @override
  TreeSaveFormat get sourceFormat => _handle.sourceFormat();

  @override
  List<TreeSaveFormat> saveFormats() => _handle.saveFormats();

  @override
  Future<int> save(
    String path,
    TreeSaveFormat format, {
    required bool allTrees,
  }) =>
      _handle.save(path: path, format: format, allTrees: allTrees);

  @override
  Future<FigureSize> figureSize({
    required TreeFigureRows rows,
    required TreeFigureSettings settings,
  }) =>
      _handle.figureSize(rows: rows, settings: settings);

  @override
  Future<void> exportFigure(
    String path, {
    required TreeFigureRows rows,
    required TreeFigureSettings settings,
    required FigureOptions options,
    int? exportId,
  }) =>
      _handle.exportFigure(
        path: path,
        rows: rows,
        settings: settings,
        options: options,
        exportId: exportId,
      );

  @override
  Future<String> figureSource({
    required TreeFigureRows rows,
    required TreeFigureSettings settings,
    List<String>? clade,
  }) =>
      _handle.figureSource(rows: rows, settings: settings, clade: clade);

  @override
  List<String> cladeTips(int node) => _handle.cladeTips(node: node);

  @override
  TreeRestoredView restoreFigure(String settings) {
    try {
      return _handle.restoreFigure(settings: settings);
    } finally {
      summary = _handle.summary();
      _spans.clear();
    }
  }

  @override
  String? tipFormatError(TreeTipFormat format) =>
      rust.tipFormatError(format: format);

  @override
  int rootOn(int node) => _refresh(_handle.rootOn(node: node));

  @override
  int addCladeMarks(List<int> nodes, TreeMarkSpec spec) =>
      _handle.addCladeMarks(nodes: Uint32List.fromList(nodes), spec: spec);

  @override
  int removeCladeMarks(List<int> nodes) {
    final int count =
        _handle.removeCladeMarks(nodes: Uint32List.fromList(nodes));
    // Tips leave their groups with their labels.
    _spans.clear();
    return count;
  }

  @override
  int cladeMarkCountOn(List<int> nodes) =>
      _handle.cladeMarkCountOn(nodes: Uint32List.fromList(nodes));

  @override
  void clearCladeMarks() {
    _handle.clearCladeMarks();
    _spans.clear();
  }

  @override
  int get cladeMarkCount => _handle.cladeMarkCount();

  @override
  List<FigureSilhouette> get silhouettes => _handle.silhouettes();

  @override
  List<TreeCladeMark> cladeMarks(TreeLayoutScale scale) =>
      _handle.cladeMarks(scale: scale);

  @override
  List<TreeNameTip> tipNameFrontier(TreeLayoutScale scale) =>
      _handle.tipNameFrontier(scale: scale);

  @override
  List<TreeMarkEntry> cladeMarksOn(List<int> nodes) =>
      _handle.cladeMarksOn(nodes: Uint32List.fromList(nodes));

  @override
  bool cladeMarkHasNode(int index) => _handle.cladeMarkHasNode(index: index);

  @override
  List<TreeTipName> tipNamesUnder(List<int> nodes) =>
      _handle.tipNamesUnder(nodes: Uint32List.fromList(nodes));

  @override
  bool updateCladeMark(int index, TreeMarkSpec spec) {
    final bool changed = _handle.updateCladeMark(index: index, spec: spec);
    if (changed) _spans.clear();
    return changed;
  }

  @override
  int groupTips(List<int> nodes, TreeGroupSpec spec) {
    final int count =
        _handle.groupTips(nodes: Uint32List.fromList(nodes), spec: spec);
    _spans.clear();
    return count;
  }

  @override
  String? tipGroupError(String pattern) => rust.tipGroupError(pattern: pattern);

  @override
  bool get hasTipGroups => _handle.hasTipGroups();

  @override
  bool get tipGroupsHidden => _handle.tipGroupsHidden();

  @override
  void setTipGroupsHidden(bool hide) {
    _handle.setTipGroupsHidden(hidden: hide);
    _spans.clear();
  }

  @override
  int rootAtMidpoint() => _refresh(_handle.rootAtMidpoint());

  @override
  int restoreRoot() => _refresh(_handle.restoreRoot());

  @override
  int setCollapse(double? cutoff, int node) =>
      _refresh(_handle.setCollapse(cutoff: cutoff, node: node));

  // Rooting changes the lengths and rootedness in the summary.
  int _refresh(int node) {
    summary = _handle.summary();
    return node;
  }

  @override
  void ladderize(TreeLadder order) => _handle.ladderize(order: order);

  @override
  bool rotate(int node) => _handle.rotate(node: node);

  @override
  TreeSpan? barExtent(int layer, TreeLayoutScale scale) =>
      _handle.barExtent(layer: layer, scale: scale);

  @override
  void setSupportSymbols(
    TreeSupportPreset? preset, {
    double weak = 0,
    double strong = 0,
    int? part,
  }) =>
      _handle.setSupportSymbols(
        preset: preset,
        weak: weak,
        strong: strong,
        partIndex: part,
      );

  @override
  TreeSupportInfo supportInfo(
    TreeSupportPreset? preset, {
    double weak = 0,
    double strong = 0,
    int? part,
  }) =>
      _handle.supportInfo(
        preset: preset,
        weak: weak,
        strong: strong,
        partIndex: part,
      );

  @override
  void setSupportNames(List<String> names) {
    _handle.setSupportNames(names: names);
    // Layer names live in the summary.
    summary = _handle.summary();
  }

  @override
  List<String> get supportSources => _handle.supportSources();

  @override
  String get supportSource => _handle.supportSource();

  @override
  int setSupportSource(String source, int node) {
    try {
      return _handle.setSupportSource(source: source, node: node);
    } finally {
      // Value names and the collapse live in the summary, even on failure.
      summary = _handle.summary();
    }
  }

  @override
  Future<TreeOverviewPlot> overviewPlot(
    TreeOverviewKind kind,
    int bins,
    TreeLayoutScale scale,
  ) =>
      _handle.overviewPlot(kind: kind, bins: bins, scale: scale);

  @override
  Future<List<TreeShapePoint>> shapeLayout(
    TreeShapeKind shape,
    TreeLayoutScale scale,
    double openAngle,
  ) =>
      _handle.shapeLayout(shape: shape, scale: scale, openAngle: openAngle);

  @override
  void dispose() => _handle.dispose();
}
