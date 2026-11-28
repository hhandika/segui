import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:segui/src/rust/api/tree_view.dart';

/// Opens tree [index] (zero-based) of the file at [path]. The tree stays in
/// Rust and its rows are laid out as the viewer shows them. Call
/// [TreeViewData.dispose] when done.
Future<TreeViewData> loadTreeView(String path, int index) async {
  final TreeHandle handle = await TreeHandle.open(path: path, index: index);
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

  /// Roots on the middle of the branch above [node], unfolding every clade.
  /// Returns the new number of [node]. Throws when it cannot be rooted.
  int rootOn(int node);

  /// Roots at the middle of the longest path between two tips. Returns the
  /// new root. Throws without branch lengths.
  int rootAtMidpoint();

  /// Goes back to the root from the file. Returns the root.
  int restoreRoot();

  void dispose();
}

/// Tree laid out by SEGUL in Rust.
class RustTreeSource implements TreeSource {
  RustTreeSource(this._handle) : summary = _handle.summary();

  final TreeHandle _handle;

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

  @override
  int rootOn(int node) => _refresh(_handle.rootOn(node: node));

  @override
  int rootAtMidpoint() => _refresh(_handle.rootAtMidpoint());

  @override
  int restoreRoot() => _refresh(_handle.restoreRoot());

  // Rooting changes the lengths and rootedness in the summary.
  int _refresh(int node) {
    summary = _handle.summary();
    return node;
  }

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
        layers: const ['Support', 'Lengths'],
        lengthMin: 0,
        lengthMax: [for (int i = 0; i < nodes.length; i++) _lengthX(i)]
            .reduce(math.max),
        cladogramMax: _height(0).toDouble(),
        isRerooted: false,
        hasHeights: false,
        heightTop: 0,
        barLayers: Uint32List(0),
        longestTip: [
          for (int i = 0; i < nodes.length; i++)
            if (_isLeaf(i)) nodes[i].label,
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
          from: parent == null ? x : _x(parent, scale),
          to: x,
          isRoot: parent == null,
        ));
        final List<String> texts = [
          for (final int layer in layers)
            if (_layerText(node, layer) case final String text) text,
        ];
        if (texts.isNotEmpty) {
          marks.add(TreeNodeMark(node: node, text: texts.join('/')));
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
            label: nodes[_rows[row]].label,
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
      label: nodes[node].label.isEmpty ? null : nodes[node].label,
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
        if (nodes[node].label.toLowerCase().contains(lower)) tips.add(node);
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
          ? nodes[n].label
          : '(${_children[n].map(write).join(',')})${nodes[n].label}';
      final double? length = nodes[n].length;
      return n == node || length == null ? inner : '$inner:$length';
    }

    return '${write(node)};';
  }

  @override
  int rootOn(int node) => throw UnsupportedError('Rooting needs the Rust tree');

  @override
  int rootAtMidpoint() => throw UnsupportedError('Rooting needs the Rust tree');

  @override
  int restoreRoot() => 0;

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

  /// Smallest and largest horizontal position.
  (double, double) get xRange => switch (scale) {
        TreeLayoutScale.cladogram => (0, summary.cladogramMax),
        TreeLayoutScale.heights when summary.hasHeights => (
            0,
            summary.heightTop
          ),
        _ => (summary.lengthMin, summary.lengthMax),
      };

  /// Age at horizontal position [x] in the Heights scale.
  double ageAt(double x) => summary.heightTop - x;

  void _resetRows() {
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

  /// Moves the cursor to [node], scrolling it into view when [reveal].
  void select(int node, {bool reveal = true}) {
    cursor = node;
    if (reveal) revealVersion++;
    notifyListeners();
  }

  void moveRow(int delta) {
    if (rowCount == 0) return;
    final int row = (cursorRow + delta).clamp(0, rowCount - 1);
    final int? node = source.rowNode(row);
    if (node != null) select(node);
  }

  void goParent() {
    final int? parent = cursorInfo?.parent;
    if (parent != null) select(parent);
  }

  /// Opens a folded clade, or moves to the first child.
  void goChild() {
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
  void fit() => setZoom(treeZoomMin);

  /// Roots the tree by [action] and moves to the rooted node. Returns an
  /// error message, or null when it worked.
  String? root(TreeRootAction action) {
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
    rootVersion++;
    revealVersion++;
    // A rerooted tree has no node heights.
    if (!canUseScale(summary, scale)) scale = defaultTreeScale(summary);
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
