import 'dart:convert';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/tree_load.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/src/rust/api/tree_view.dart' as rust show tipFormatError;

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

  /// Rows in the current layout: one per tip or folded clade.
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

  /// Tip or folded clade on [row].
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
    if (isSet) summary = _handle.summary();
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
  int removeCladeMarks(List<int> nodes) =>
      _handle.removeCladeMarks(nodes: Uint32List.fromList(nodes));

  @override
  int cladeMarkCountOn(List<int> nodes) =>
      _handle.cladeMarkCountOn(nodes: Uint32List.fromList(nodes));

  @override
  void clearCladeMarks() => _handle.clearCladeMarks();

  @override
  int get cladeMarkCount => _handle.cladeMarkCount();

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
  bool updateCladeMark(int index, TreeMarkSpec spec) =>
      _handle.updateCladeMark(index: index, spec: spec);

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

/// A node of a [MemoryTreeSource].
class MemoryTreeNode {
  const MemoryTreeNode({
    this.parent,
    this.label = '',
    this.length,
    this.support,
  });

  /// Index of the parent node, or null for the root.
  final int? parent;
  final String label;
  final double? length;
  final double? support;
}

/// Small tree held in Dart, such as in tests. Children keep the order of
/// [nodes]; node 0 is the root.
class MemoryTreeSource implements TreeSource {
  MemoryTreeSource(this.nodes) {
    for (int i = 1; i < nodes.length; i++) {
      _children[nodes[i].parent!].add(i);
    }
    _layout();
  }

  final List<MemoryTreeNode> nodes;
  late final List<List<int>> _children = [
    for (int i = 0; i < nodes.length; i++) <int>[],
  ];
  final Set<int> _folded = {};

  @override
  int? labelDecimals;
  TreeTipFormat? _tipFormat;
  // Tip names edited by hand, keyed by the name in the file.
  final Map<String, String> _tipNames = {};
  List<int> _rows = const [];
  Map<int, int> _nodeRows = const {};
  Map<int, double> _nodeYs = const {};

  bool get _hasLengths => nodes.skip(1).any((n) => n.length != null);

  @override
  TreeSummary get summary => TreeSummary(
        tips: nodes.indexed.where((n) => _children[n.$1].isEmpty).length,
        rows: _rows.length,
        hasLengths: _hasLengths,
        rootedness: 'unknown',
        isNetwork: false,
        layers: [_supportName, 'Lengths'],
        supportLayers: 1,
        lengthMin: 0,
        lengthMax: [for (int i = 0; i < nodes.length; i++) _lengthX(i)]
            .reduce(math.max),
        cladogramMax: _height(0).toDouble(),
        isRerooted: false,
        hasHeights: false,
        heightTop: 0,
        barLayers: Uint32List(0),
        overviews: const [TreeOverviewKind.profile, TreeOverviewKind.lineages],
        collapsed: 0,
        longestTip: [
          for (int i = 0; i < nodes.length; i++)
            if (_isLeaf(i)) _name(i),
        ].fold(
          '',
          (longest, label) => label.length > longest.length ? label : longest,
        ),
      );

  @override
  int get rowCount => _rows.length;

  double _lengthX(int node) {
    final int? parent = nodes[node].parent;
    if (parent == null) return 0;
    return _lengthX(parent) + (_hasLengths ? nodes[node].length ?? 0 : 1);
  }

  int _height(int node) =>
      _children[node].fold(0, (h, c) => math.max(h, _height(c) + 1));

  // Memory trees have no node heights, so Heights places nodes by length.
  double _x(int node, TreeLayoutScale scale) =>
      scale == TreeLayoutScale.cladogram
          ? (_height(0) - _height(node)).toDouble()
          : _lengthX(node);

  bool _isLeaf(int node) => _children[node].isEmpty;

  int _tips(int node) =>
      _isLeaf(node) ? 1 : _children[node].fold(0, (sum, c) => sum + _tips(c));

  // Internal nodes sit midway between their first and last child, like the
  // Rust layout; rows are the heights rounded.
  void _layout() {
    final List<int> rows = [];
    final Map<int, int> nodeRows = {};
    final Map<int, double> nodeYs = {};
    double place(int node) {
      final double y;
      if (_isLeaf(node) || _folded.contains(node)) {
        y = rows.length.toDouble();
        rows.add(node);
      } else {
        final List<double> childYs = [
          for (final int c in _children[node]) place(c)
        ];
        y = (childYs.first + childYs.last) / 2;
      }
      nodeYs[node] = y;
      nodeRows[node] = y.round();
      return y;
    }

    place(0);
    _rows = rows;
    _nodeRows = nodeRows;
    _nodeYs = nodeYs;
  }

  String? _layerText(int node, int layer) => switch (layer) {
        0 => _isLeaf(node) ? null : _number(nodes[node].support),
        1 => node == 0 ? null : _number(nodes[node].length),
        _ => null,
      };

  String? _number(double? value) {
    if (value == null) return null;
    final int? decimals = labelDecimals;
    if (decimals != null) return value.toStringAsFixed(decimals);
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toString();
  }

  @override
  Future<TreeRowPage> rows(
    int first,
    int count, {
    required TreeLayoutScale scale,
    required List<int> layers,
    TreeColorBy? color,
    int? barLayer,
  }) async {
    final int end = math.min(first + count, _rows.length);
    final List<TreeBranch> branches = [];
    final List<TreeConnector> connectors = [];
    final List<TreeNodeMark> marks = [];
    for (final MapEntry<int, int> entry in _nodeRows.entries) {
      final int node = entry.key;
      final int row = entry.value;
      final double x = _x(node, scale);
      if (row >= first && row < end) {
        final int? parent = nodes[node].parent;
        branches.add(TreeBranch(
          node: node,
          row: row,
          y: _nodeYs[node]!,
          parentY: parent == null ? null : _nodeYs[parent],
          from: parent == null ? x : _x(parent, scale),
          to: x,
          isRoot: parent == null,
        ));
        final List<String> texts = [
          for (final int layer in layers)
            if (_layerText(node, layer) case final String text) text,
        ];
        final TreeSupportClass? support = _supportClass(node);
        if (texts.isNotEmpty || support != null) {
          marks.add(TreeNodeMark(
            node: node,
            text: texts.isEmpty ? null : texts.join('/'),
            support: support,
          ));
        }
      }
      if (!_isLeaf(node) && !_folded.contains(node)) {
        final int top = _nodeRows[_children[node].first]!;
        final int bottom = _nodeRows[_children[node].last]!;
        if (top < end && bottom >= first) {
          connectors.add(TreeConnector(
            node: node,
            x: x,
            top: top,
            bottom: bottom,
            topY: _nodeYs[_children[node].first]!,
            bottomY: _nodeYs[_children[node].last]!,
          ));
        }
      }
    }
    return TreeRowPage(
      first: first,
      count: count,
      branches: branches,
      connectors: connectors,
      items: [
        for (int row = first; row < end; row++)
          TreeRowItem(
            row: row,
            node: _rows[row],
            x: _x(_rows[row], scale),
            label: _name(_rows[row]),
            isFolded: _folded.contains(_rows[row]),
            tips: _tips(_rows[row]),
          ),
      ],
      marks: marks,
    );
  }

  @override
  TreeNodeInfo? nodeInfo(int node) {
    if (node < 0 || node >= nodes.length) return null;
    return TreeNodeInfo(
      node: node,
      label: _name(node).isEmpty ? null : _name(node),
      isLeaf: _isLeaf(node),
      isRoot: node == 0,
      isFolded: _folded.contains(node),
      tips: _tips(node),
      row: _nodeRows[node],
      y: _nodeYs[node],
      parent: nodes[node].parent,
      firstChild: _isLeaf(node) ? null : _children[node].first,
      values: [
        for (final (int layer, String name) in const [
          (0, 'Support'),
          (1, 'Lengths'),
        ])
          if (_layerText(node, layer) case final String value)
            TreeLayerValue(name: name, value: value),
      ],
    );
  }

  @override
  int? rowNode(int row) => row >= 0 && row < _rows.length ? _rows[row] : null;

  @override
  bool toggleFold(int node) {
    if (_isLeaf(node)) return false;
    if (!_folded.remove(node)) _folded.add(node);
    _layout();
    return true;
  }

  @override
  void unfoldAll() {
    _folded.clear();
    _layout();
  }

  @override
  int? reveal(int node) {
    for (int? n = nodes[node].parent; n != null; n = nodes[n].parent) {
      _folded.remove(n);
    }
    _layout();
    return _nodeRows[node];
  }

  @override
  Future<List<double>> overview(int bins,
      {required TreeLayoutScale scale}) async {
    final double max = _rows.map((n) => _x(n, scale)).fold(0, math.max);
    return [
      for (int bin = 0; bin < bins; bin++)
        max == 0 ? 0 : _x(_rows[bin * _rows.length ~/ bins], scale) / max,
    ];
  }

  @override
  Future<List<int>> findTips(String query) async {
    if (query.isEmpty) return const [];
    final String lower = query.toLowerCase();
    final List<int> tips = [];
    void visit(int node) {
      if (_isLeaf(node)) {
        if (_name(node).toLowerCase().contains(lower)) tips.add(node);
      }
      _children[node].forEach(visit);
    }

    visit(0);
    return tips;
  }

  @override
  Future<List<TreeClade>> namedClades() async => [
        for (int i = 0; i < nodes.length; i++)
          if (!_isLeaf(i) &&
              nodes[i].label.isNotEmpty &&
              double.tryParse(nodes[i].label) == null)
            TreeClade(node: i, name: nodes[i].label, tips: _tips(i)),
      ];

  @override
  Future<TreeColorBy?> layerRange(int layer) async {
    final List<double> values = [
      for (int i = 0; i < nodes.length; i++)
        if (switch (layer) {
          0 => _isLeaf(i) ? null : nodes[i].support,
          1 => i == 0 ? null : nodes[i].length,
          _ => null,
        }
            case final double value)
          value,
    ];
    if (values.isEmpty) return null;
    return TreeColorBy(
      layer: layer,
      min: values.reduce(math.min),
      max: values.reduce(math.max),
    );
  }

  @override
  Future<String?> subtreeNewick(int node) async {
    String write(int n) {
      final String inner = _isLeaf(n)
          ? _name(n)
          : '(${_children[n].map(write).join(',')})${nodes[n].label}';
      final double? length = nodes[n].length;
      return n == node || length == null ? inner : '$inner:$length';
    }

    return '${write(node)};';
  }

  // A tip's edited name, or the node's label from the file.
  String _name(int node) {
    final String label = nodes[node].label;
    return _isLeaf(node) ? _tipNames[label] ?? label : label;
  }

  @override
  bool setTipName(int node, String? name) {
    final String? label = fileTipName(node);
    if (label == null) return false;
    final String trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == label) {
      _tipNames.remove(label);
    } else {
      _tipNames[label] = trimmed;
    }
    return true;
  }

  @override
  String? fileTipName(int node) {
    if (node < 0 || node >= nodes.length || !_isLeaf(node)) return null;
    final String label = nodes[node].label;
    return label.isEmpty ? null : label;
  }

  @override
  int get editedTipCount => _tipNames.length;

  @override
  TreeSaveFormat get sourceFormat => TreeSaveFormat.newick;

  @override
  List<TreeSaveFormat> saveFormats() => const [TreeSaveFormat.newick];

  /// Paths and text written by [save], for tests.
  final Map<String, String> saved = {};

  /// Paths and options passed to [exportFigure], for tests.
  final Map<String, FigureOptions> figures = {};

  // Memory trees have no file, so their source names none.
  @override
  Future<String> figureSource({
    required TreeFigureRows rows,
    required TreeFigureSettings settings,
    List<String>? clade,
  }) async {
    return jsonEncode({
      'kind': 'tree',
      'path': '',
      'name': 'Tree',
      'settings': {'rows': rowCount, if (clade != null) 'clade': clade},
    });
  }

  @override
  List<String> cladeTips(int node) => _isLeaf(node)
      ? const []
      : [for (final int tip in _tipsOf(node)) fileTipName(tip) ?? ''];

  /// Settings passed to [restoreFigure], for tests.
  String? restored;

  @override
  TreeRestoredView restoreFigure(String settings) {
    restored = settings;
    return const TreeRestoredView();
  }

  /// Size [figureSize] returns, for tests.
  FigureSize figureSizeResult = const FigureSize(widthPt: 200, heightPt: 100);

  // Memory trees report [figureSizeResult] instead of measuring.
  @override
  Future<FigureSize> figureSize({
    required TreeFigureRows rows,
    required TreeFigureSettings settings,
  }) async =>
      figureSizeResult;

  // Memory trees record figure requests instead of drawing them.
  @override
  Future<void> exportFigure(
    String path, {
    required TreeFigureRows rows,
    required TreeFigureSettings settings,
    required FigureOptions options,
    int? exportId,
  }) async {
    figures[path] = options;
  }

  // Memory trees save as Newick into [saved].
  @override
  Future<int> save(
    String path,
    TreeSaveFormat format, {
    required bool allTrees,
  }) async {
    if (!saveFormats().contains(format)) {
      throw ArgumentError('This tree cannot be saved in this format');
    }
    saved[path] = (await subtreeNewick(0))!;
    return 1;
  }

  // Memory trees only show underscores as spaces, in regular text.
  @override
  void setTipFormat(TreeTipFormat format) => _tipFormat = format;

  @override
  List<TreeTipSpan> tipSpans(String label) {
    final String text =
        _tipFormat?.spaces == true ? label.replaceAll('_', ' ') : label;
    return [if (text.isNotEmpty) TreeTipSpan(text: text, isItalic: false)];
  }

  // Dart regexes stand in for Rust ones in memory trees.
  @override
  String? tipFormatError(TreeTipFormat format) {
    for (final (bool isRegex, String pattern) in [
      (format.isRegex && format.find.isNotEmpty, format.find),
      (format.italic == TreeItalicRule.pattern, format.italicPattern),
    ]) {
      if (!isRegex) continue;
      try {
        RegExp(pattern);
      } on FormatException catch (e) {
        return e.message;
      }
    }
    return null;
  }

  @override
  int rootOn(int node) => throw UnsupportedError('Rooting needs the Rust tree');

  @override
  int rootAtMidpoint() => throw UnsupportedError('Rooting needs the Rust tree');

  @override
  int restoreRoot() => 0;

  @override
  int setCollapse(double? cutoff, int node) =>
      throw UnsupportedError('Collapsing needs the Rust tree');

  // Children of each node as given, kept once the tree is ladderized.
  List<List<int>>? _fileOrder;

  List<List<int>> _keepFileOrder() => _fileOrder ??= [
        for (final List<int> children in _children) [...children],
      ];

  @override
  bool rotate(int node) {
    if (node < 0 || node >= _children.length || _children[node].length < 2) {
      return false;
    }
    _keepFileOrder();
    final List<int> reversed = _children[node].reversed.toList();
    _children[node]
      ..clear()
      ..addAll(reversed);
    _layout();
    return true;
  }

  @override
  void ladderize(TreeLadder order) {
    final List<List<int>> file = _keepFileOrder();
    for (int i = 0; i < _children.length; i++) {
      final List<int> children = [...file[i]];
      switch (order) {
        case TreeLadder.fileOrder:
          break;
        case TreeLadder.largerFirst:
          mergeSort(children, compare: (a, b) => _tips(b).compareTo(_tips(a)));
        case TreeLadder.smallerFirst:
          mergeSort(children, compare: (a, b) => _tips(a).compareTo(_tips(b)));
      }
      _children[i]
        ..clear()
        ..addAll(children);
    }
    _layout();
  }

  @override
  TreeSpan? barExtent(int layer, TreeLayoutScale scale) => null;

  TreeSupportPreset? _supportPreset;
  double _supportWeak = 0;
  double _supportStrong = 0;
  // Memory trees hold one support value per node, named here.
  String _supportName = 'Support';

  @override
  void setSupportNames(List<String> names) {
    final String name = names.isEmpty ? '' : names.first.trim();
    _supportName = name.isEmpty ? 'Support' : name;
  }

  String _supportSource = 'auto';

  @override
  List<String> get supportSources => [
        'auto',
        if (nodes.any((n) => n.support != null)) 'node-label',
      ];

  @override
  String get supportSource => _supportSource;

  @override
  int setSupportSource(String source, int node) {
    _supportSource = source;
    return node;
  }

  @override
  void setSupportSymbols(
    TreeSupportPreset? preset, {
    double weak = 0,
    double strong = 0,
    int? part,
  }) {
    if (preset == TreeSupportPreset.custom && weak > strong) {
      throw ArgumentError('Weak cutoff must not be above the strong cutoff');
    }
    _supportPreset = preset;
    _supportWeak = weak;
    _supportStrong = strong;
  }

  // Whether every support value is between 0 and 1.
  bool get _isFraction {
    final List<double> values = [
      for (final MemoryTreeNode node in nodes)
        if (node.support case final double v) v,
    ];
    return values.isNotEmpty && values.every((v) => v >= 0 && v <= 1);
  }

  // Weak and strong cutoffs of [preset] on the tree's scale. Memory trees
  // hold one value per node, so SH-aLRT with UFboot uses UFboot cutoffs.
  (double, double) _cutoffs(
    TreeSupportPreset preset,
    double weak,
    double strong,
  ) {
    final double divisor = _isFraction ? 100 : 1;
    return switch (preset) {
      TreeSupportPreset.bootstrap => (50 / divisor, 70 / divisor),
      TreeSupportPreset.ufBoot || TreeSupportPreset.alrtUfBoot => (
          70 / divisor,
          95 / divisor
        ),
      TreeSupportPreset.posterior => _isFraction ? (0.5, 0.95) : (50.0, 95.0),
      TreeSupportPreset.custom => (weak, strong),
    };
  }

  TreeSupportClass? _supportClass(int node) {
    final TreeSupportPreset? preset = _supportPreset;
    final double? value = nodes[node].support;
    if (preset == null || value == null || _isLeaf(node) || node == 0) {
      return null;
    }
    final (double weak, double strong) =
        _cutoffs(preset, _supportWeak, _supportStrong);
    if (value >= strong) return TreeSupportClass.strong;
    if (value >= weak) return TreeSupportClass.weak;
    return null;
  }

  @override
  TreeSupportInfo supportInfo(
    TreeSupportPreset? preset, {
    double weak = 0,
    double strong = 0,
    int? part,
  }) {
    final TreeSupportPreset chosen = preset ?? TreeSupportPreset.bootstrap;
    final (double lo, double hi) = _cutoffs(chosen, weak, strong);
    return TreeSupportInfo(
      hasSupport: nodes.any((n) => n.support != null),
      isFraction: _isFraction,
      weak: lo,
      strong: hi,
      strongText: '≥${_number(hi)}',
      weakText: '${_number(lo)}–${_number(hi)}',
      label: switch (chosen) {
        TreeSupportPreset.bootstrap => 'Bootstrap',
        TreeSupportPreset.ufBoot => 'UFboot',
        TreeSupportPreset.posterior => 'Posterior',
        TreeSupportPreset.alrtUfBoot => 'SH-aLRT/UFboot',
        TreeSupportPreset.custom => 'Custom',
      },
      parts: [_supportName],
      partIndex: 0,
      partName: _supportName,
    );
  }

  @override
  Future<TreeOverviewPlot> overviewPlot(
    TreeOverviewKind kind,
    int bins,
    TreeLayoutScale scale,
  ) async {
    final List<double> bars = kind == TreeOverviewKind.profile
        ? await overview(bins, scale: scale)
        : List<double>.generate(bins, (i) => (i + 1) / bins);
    return TreeOverviewPlot(
      bars: Float64List.fromList(bars),
      second: Float64List(0),
      lo: 0,
      hi: summary.lengthMax,
      note: kind == TreeOverviewKind.profile ? '' : 'test plot',
      yLabel: kind == TreeOverviewKind.profile ? '' : 'Test count',
      yHi: kind == TreeOverviewKind.profile ? 0 : bins.toDouble(),
      yLog: false,
      aligns: kind == TreeOverviewKind.lineages ||
          kind == TreeOverviewKind.tipDepths,
    );
  }

  // Vertical: rows across, depth down. Circular and unrooted: rows around a
  // circle, with depth as the radius, enough for tests.
  @override
  Future<List<TreeShapePoint>> shapeLayout(
    TreeShapeKind shape,
    TreeLayoutScale scale,
    double openAngle,
  ) async {
    final List<TreeShapePoint> points = [];
    final Map<int, int> index = {};
    final int rows = math.max(1, _rows.length);
    void place(int node, int? parent) {
      index[node] = points.length;
      final double row = (_nodeRows[node] ?? 0).toDouble();
      final double depth = _x(node, scale);
      final double angle = row / rows * openAngle * math.pi / 180;
      final bool isVertical = shape == TreeShapeKind.vertical;
      final bool isLeaf = _isLeaf(node) || _folded.contains(node);
      points.add(TreeShapePoint(
        node: node,
        parent: parent,
        x: isVertical ? row : depth * math.cos(angle),
        y: isVertical ? depth : depth * math.sin(angle),
        angle: isVertical ? 0 : angle,
        depth: depth,
        isLeaf: isLeaf,
        support: isLeaf ? null : _supportClass(node),
      ));
      if (isLeaf) return;
      for (final int child in _children[node]) {
        place(child, index[node]);
      }
    }

    place(0, null);
    return points;
  }

  // Marks in the order added; nodes keep their numbers here. A label
  // lists every clade it spans, a highlight its one clade.
  final List<({List<int> nodes, TreeMarkSpec spec})> _marks = [];

  // Tips below [node].
  Set<int> _tipsOf(int node) {
    if (_isLeaf(node)) return {node};
    return {for (final int child in _children[node]) ..._tipsOf(child)};
  }

  @override
  int addCladeMarks(List<int> nodes, TreeMarkSpec spec) {
    if (nodes.isEmpty) return 0;
    if (spec.style == TreeMarkStyle.label) {
      final Set<int> tips = _tipsUnder(nodes);
      _marks.removeWhere((m) {
        if (m.spec.style != TreeMarkStyle.label) return false;
        final Set<int> other = _tipsUnder(m.nodes);
        return other.length == tips.length && other.containsAll(tips);
      });
      _marks.add((
        nodes: List.of(nodes),
        spec: TreeMarkSpec(
          style: spec.style,
          color: spec.color,
          label: spec.label.trim(),
          reach: spec.reach,
          radius: spec.radius,
          align: spec.align,
          alignTo: spec.alignTo,
        ),
      ));
      return 1;
    }
    for (final int node in nodes) {
      _marks.removeWhere(
        (m) => m.spec.style != TreeMarkStyle.label && m.nodes.first == node,
      );
      _marks.add((nodes: [node], spec: spec));
    }
    return nodes.length;
  }

  // Tips below any of [nodes].
  Set<int> _tipsUnder(List<int> nodes) =>
      {for (final int n in nodes) ..._tipsOf(n)};

  // Marks [removeCladeMarks] removes for [nodes].
  List<({List<int> nodes, TreeMarkSpec spec})> _marksOn(List<int> nodes) {
    final Set<int> tips = _tipsUnder(nodes);
    return [
      for (final mark in _marks)
        if (mark.spec.style == TreeMarkStyle.label
            ? tips.containsAll(_tipsUnder(mark.nodes))
            : nodes.contains(mark.nodes.first))
          mark,
    ];
  }

  @override
  int removeCladeMarks(List<int> nodes) {
    final Set<({List<int> nodes, TreeMarkSpec spec})> on =
        _marksOn(nodes).toSet();
    _marks.removeWhere(on.contains);
    return on.length;
  }

  @override
  int cladeMarkCountOn(List<int> nodes) => _marksOn(nodes).length;

  @override
  List<TreeMarkEntry> cladeMarksOn(List<int> nodes) {
    final Set<({List<int> nodes, TreeMarkSpec spec})> on =
        _marksOn(nodes).toSet();
    return [
      for (int i = 0; i < _marks.length; i++)
        if (on.contains(_marks[i]))
          TreeMarkEntry(
            index: i,
            spec: _marks[i].spec,
            tips: _tipsUnder(_marks[i].nodes).length,
          ),
    ];
  }

  @override
  bool updateCladeMark(int index, TreeMarkSpec spec) {
    if (index < 0 || index >= _marks.length) return false;
    final mark = _marks[index];
    if (mark.spec.style != spec.style) return false;
    _marks[index] = (
      nodes: mark.nodes,
      spec: TreeMarkSpec(
        style: spec.style,
        color: spec.color,
        label: spec.label.trim(),
        reach: spec.reach,
        radius: spec.radius,
        align: spec.align,
        alignTo: spec.alignTo,
      ),
    );
    return true;
  }

  // Every row's name between rows [top] and [bottom]; enough for tests,
  // which need no frontier.
  List<TreeNameTip> _names(TreeLayoutScale scale, double top, double bottom) {
    return [
      for (int row = 0; row < _rows.length; row++)
        if (row >= top && row <= bottom)
          TreeNameTip(
            x: _x(_rows[row], scale),
            label: nodes[_rows[row]].label,
            isFolded: _folded.contains(_rows[row]),
            tips: _folded.contains(_rows[row]) ? _tipsOf(_rows[row]).length : 0,
          ),
    ];
  }

  @override
  List<TreeNameTip> tipNameFrontier(TreeLayoutScale scale) =>
      _names(scale, double.negativeInfinity, double.infinity);

  @override
  void clearCladeMarks() => _marks.clear();

  @override
  int get cladeMarkCount => _marks.length;

  @override
  List<TreeCladeMark> cladeMarks(TreeLayoutScale scale) {
    final List<TreeCladeMark> placed = [];
    // Bars stack outward where clades overlap; smaller clades sit nearest.
    final List<List<(double, double)>> columns = [];
    for (final mark in _marks) {
      final bool isLabel = mark.spec.style == TreeMarkStyle.label;
      final int node = mark.nodes.first;
      if (!isLabel && !_nodeYs.containsKey(node)) continue;
      final List<int> clade = [];
      double top = double.infinity;
      double bottom = double.negativeInfinity;
      double tipsX = _x(node, scale);
      void walk(int node, bool isShown) {
        if (isShown) clade.add(node);
        tipsX = math.max(tipsX, _x(node, scale));
        if (isShown && (_isLeaf(node) || _folded.contains(node))) {
          final double? y = _nodeYs[node];
          if (y != null) {
            top = math.min(top, y);
            bottom = math.max(bottom, y);
          }
        }
        final bool showsChildren = isShown && !_folded.contains(node);
        for (final int child in _children[node]) {
          walk(child, showsChildren);
        }
      }

      for (final int marked in mark.nodes) {
        walk(marked, true);
      }
      if (!top.isFinite) continue;
      int column = 0;
      if (isLabel) {
        column = columns.indexWhere(
          (spans) => spans.every((s) => bottom < s.$1 || top > s.$2),
        );
        if (column < 0) {
          columns.add([]);
          column = columns.length - 1;
        }
        columns[column].add((top, bottom));
      }
      placed.add(TreeCladeMark(
        node: node,
        style: mark.spec.style,
        label: isLabel ? mark.spec.label : '',
        color: mark.spec.color,
        x: _x(node, scale),
        tipsX: tipsX,
        reach: mark.spec.reach,
        radius: mark.spec.radius,
        align: mark.spec.align,
        alignTo: mark.spec.alignTo,
        topY: top,
        bottomY: bottom,
        column: column,
        nodes: Uint32List.fromList(
          mark.spec.style == TreeMarkStyle.branches ? clade : const [],
        ),
        nameTips: mark.spec.style == TreeMarkStyle.branches
            ? const []
            : _names(scale, top, bottom),
      ));
    }
    return placed;
  }

  @override
  void dispose() {}
}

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

  /// Whether a selected clade has a mark.
  bool get selectionHasMarks =>
      isSelected && source.cladeMarkCountOn(selectedNodes) > 0;

  /// Marks the selected clades as [spec] says: their branches, a box
  /// behind each, or one bar over all of them. Returns an error message,
  /// or null when it worked.
  String? markSelection(TreeMarkSpec spec) {
    if (!isSelected) return 'Select a branch first';
    source.addCladeMarks(selectedNodes, spec);
    _marksChanged();
    return null;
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
    final int row = (cursorRow + delta).clamp(0, rowCount - 1);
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
