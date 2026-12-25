import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_source.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/src/rust/api/tree_view.dart';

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
  // Heights of the first and last child of each internal node.
  Map<int, (double, double)> _spans = const {};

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
  // Rust layout; rows are the heights rounded. A folded clade keeps the rows
  // of its tips, and the nodes in it have no row.
  void _layout() {
    final List<int> rows = [];
    final Map<int, int> nodeRows = {};
    final Map<int, double> nodeYs = {};
    final Map<int, (double, double)> spans = {};
    double place(int node, int? hiddenBy) {
      final double y;
      if (_isLeaf(node)) {
        y = rows.length.toDouble();
        rows.add(hiddenBy ?? node);
      } else {
        final int? hides = hiddenBy ?? (_folded.contains(node) ? node : null);
        final List<double> childYs = [
          for (final int c in _children[node]) place(c, hides)
        ];
        y = (childYs.first + childYs.last) / 2;
        spans[node] = (childYs.first, childYs.last);
      }
      if (hiddenBy == null) {
        nodeYs[node] = y;
        nodeRows[node] = y.round();
      }
      return y;
    }

    place(0, null);
    _rows = rows;
    _nodeRows = nodeRows;
    _nodeYs = nodeYs;
    _spans = spans;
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
      if (_spans[node] case (final double topY, final double bottomY)
          when !_folded.contains(node)) {
        final int top = topY.round();
        final int bottom = bottomY.round();
        if (top < end && bottom >= first) {
          connectors.add(TreeConnector(
            node: node,
            x: x,
            top: top,
            bottom: bottom,
            topY: topY,
            bottomY: bottomY,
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
        for (final int node in {
          for (int row = first; row < end; row++) _rows[row],
        })
          TreeRowItem(
            row: _nodeRows[node]!,
            node: node,
            x: _x(node, scale),
            label: _name(node),
            isFolded: _folded.contains(node),
            tips: _tips(node),
            foldTop: _folded.contains(node) ? _spans[node]?.$1 : null,
            foldBottom: _folded.contains(node) ? _spans[node]?.$2 : null,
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
      firstRow: _endRow(node, isFirst: true),
      lastRow: _endRow(node, isFirst: false),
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

  // First or last row the tips of [node] take.
  int? _endRow(int node, {required bool isFirst}) {
    if (!_nodeRows.containsKey(node)) return null;
    if (_folded.contains(node)) {
      return isFirst ? _rows.indexOf(node) : _rows.lastIndexOf(node);
    }
    if (_isLeaf(node)) return _nodeRows[node];
    return _endRow(
      isFirst ? _children[node].first : _children[node].last,
      isFirst: isFirst,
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
      'settings': {
        'rows': _rows.toSet().length,
        if (clade != null) 'clade': clade
      },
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
    String text =
        _tipFormat?.spaces == true ? label.replaceAll('_', ' ') : label;
    if (_groupHide && _groupedNames().contains(label)) {
      final List<String> words = text.split(_groupSeparator);
      if (words.length > _groupWords) {
        text = words.skip(_groupWords).join(' ');
      }
    }
    return [if (text.isNotEmpty) TreeTipSpan(text: text, isItalic: false)];
  }

  // Tips grouped under labels, the words they share, and whether the
  // shared words are hidden. Memory trees group by words only.
  final Set<int> _groupTips = {};
  int _groupWords = 2;
  bool _groupHide = false;
  static final RegExp _groupSeparator = RegExp(r'[_\s]+');

  @override
  int groupTips(List<int> nodes, TreeGroupSpec spec) {
    final Set<int>? scope = nodes.isEmpty ? null : _tipsUnder(nodes);
    final Set<int> inScope = scope ?? _tipsUnder(const [0]);
    _marks.removeWhere((m) =>
        m.spec.style == TreeMarkStyle.label &&
        _tipsUnder(m.nodes).every(
          (t) => inScope.contains(t) && _groupTips.contains(t),
        ));
    _groupTips.removeAll(inScope);
    _groupWords = math.max(1, spec.words);
    _groupHide = spec.hideShared;
    final List<({String key, List<int> tips})> runs = [];
    bool isOpen = false;
    for (final int tip in _tipOrder()) {
      final List<String> words = _name(tip).split(_groupSeparator);
      final String? key = inScope.contains(tip) && words.length >= _groupWords
          ? words.take(_groupWords).join(' ')
          : null;
      if (key == null) {
        isOpen = false;
      } else if (isOpen && runs.last.key == key) {
        runs.last.tips.add(tip);
      } else {
        runs.add((key: key, tips: [tip]));
        isOpen = true;
      }
    }
    for (final run in runs) {
      final List<String> words = run.key.split(' ');
      final String text = spec.abbreviate && words.length > 1
          ? '${words.first[0]}. ${words.skip(1).join(' ')}'
          : run.key;
      _marks.add((
        nodes: run.tips,
        spec: TreeMarkSpec(
          style: TreeMarkStyle.label,
          color: spec.mark.color,
          label: text,
          reach: spec.mark.reach,
          radius: spec.mark.radius,
          align: spec.mark.align,
          alignTo: spec.mark.alignTo,
          textSize: spec.mark.textSize,
          bold: spec.mark.bold,
          italic: spec.mark.italic,
          barWidth: spec.mark.barWidth,
          shade: spec.mark.shade,
          direction: spec.mark.direction,
        ),
      ));
      _groupTips.addAll(run.tips);
    }
    return runs.length;
  }

  // Tips from the top row down.
  List<int> _tipOrder() {
    final List<int> order = [];
    void walk(int node) {
      if (_isLeaf(node)) {
        order.add(node);
        return;
      }
      _children[node].forEach(walk);
    }

    walk(0);
    return order;
  }

  // Shown names of grouped tips still under a label.
  Set<String> _groupedNames() {
    final Set<int> labeled = {
      for (final mark in _marks)
        if (mark.spec.style == TreeMarkStyle.label) ..._tipsUnder(mark.nodes),
    };
    return {
      for (final int tip in _groupTips)
        if (labeled.contains(tip)) _name(tip),
    };
  }

  @override
  String? tipGroupError(String pattern) {
    try {
      RegExp(pattern);
      return null;
    } on FormatException catch (e) {
      return e.message;
    }
  }

  @override
  bool get hasTipGroups => _groupedNames().isNotEmpty;

  @override
  bool get tipGroupsHidden => _groupHide;

  @override
  void setTipGroupsHidden(bool hide) => _groupHide = hide;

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
    if (spec.style == TreeMarkStyle.silhouette && spec.silhouette == null) {
      return 0;
    }
    final TreeMarkSpec added = _cleaned(spec);
    final int group = _group(added);
    if (_isBeside(added)) {
      final Set<int> tips = _tipsUnder(nodes);
      _marks.removeWhere((m) {
        if (_group(m.spec) != group) return false;
        final Set<int> other = _tipsUnder(m.nodes);
        return other.length == tips.length && other.containsAll(tips);
      });
      _marks.add((nodes: List.of(nodes), spec: added));
      return 1;
    }
    for (final int node in nodes) {
      _marks.removeWhere(
        (m) => _group(m.spec) == group && m.nodes.first == node,
      );
      _marks.add((nodes: [node], spec: added));
    }
    return nodes.length;
  }

  // [spec] with a trimmed label, and repeating only beside the names.
  TreeMarkSpec _cleaned(TreeMarkSpec spec) => TreeMarkSpec(
        style: spec.style,
        color: spec.color,
        label: spec.label.trim(),
        reach: spec.reach,
        radius: spec.radius,
        align: spec.align,
        alignTo: spec.alignTo,
        textSize: spec.textSize,
        bold: spec.bold,
        italic: spec.italic,
        barWidth: spec.barWidth,
        shade: spec.shade,
        direction: spec.direction,
        silhouette: spec.silhouette,
        side: spec.side,
        size: spec.size,
        flip: spec.flip,
        opacity: spec.opacity,
        eachTip: spec.eachTip && !_isAtNode(spec),
      );

  // Marks replace earlier ones of the same group.
  int _group(TreeMarkSpec spec) => switch (spec.style) {
        TreeMarkStyle.branches || TreeMarkStyle.box => 0,
        TreeMarkStyle.label => 1,
        TreeMarkStyle.silhouette => _isAtNode(spec)
            ? 2
            : spec.eachTip
                ? 3
                : 4,
      };

  bool _isAtNode(TreeMarkSpec spec) =>
      spec.style == TreeMarkStyle.silhouette &&
      spec.side != TreeSilhouetteSide.before &&
      spec.side != TreeSilhouetteSide.after;

  // Whether a mark of [spec] sits beside the names of all its clades.
  bool _isBeside(TreeMarkSpec spec) =>
      spec.style == TreeMarkStyle.label ||
      (spec.style == TreeMarkStyle.silhouette && !_isAtNode(spec));

  // Position across of the leftmost tip below [nodes].
  double _namesX(List<int> nodes, TreeLayoutScale scale) => _tipsUnder(nodes)
      .map((t) => _x(t, scale))
      .fold(double.infinity, math.min);

  // Tips below any of [nodes].
  Set<int> _tipsUnder(List<int> nodes) =>
      {for (final int n in nodes) ..._tipsOf(n)};

  // Marks [removeCladeMarks] removes for [nodes].
  List<({List<int> nodes, TreeMarkSpec spec})> _marksOn(List<int> nodes) {
    final Set<int> tips = _tipsUnder(nodes);
    return [
      for (final mark in _marks)
        if (_isBeside(mark.spec)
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
  bool cladeMarkHasNode(int index) =>
      index >= 0 &&
      index < _marks.length &&
      _marks[index].nodes.length == 1 &&
      !_isLeaf(_marks[index].nodes.first);

  @override
  List<TreeTipName> tipNamesUnder(List<int> nodes) => [
        for (final int tip in _tipsUnder(nodes))
          TreeTipName(node: tip, name: this.nodes[tip].label),
      ];

  @override
  bool updateCladeMark(int index, TreeMarkSpec spec) {
    if (index < 0 || index >= _marks.length) return false;
    final mark = _marks[index];
    if (mark.spec.style != spec.style) return false;
    if (_isAtNode(spec) && !cladeMarkHasNode(index)) return false;
    _marks[index] = (nodes: mark.nodes, spec: _cleaned(spec));
    return true;
  }

  // Every row's name between rows [top] and [bottom]; enough for tests,
  // which need no frontier.
  List<TreeNameTip> _names(TreeLayoutScale scale, double top, double bottom) {
    return [
      for (final int node in {
        for (int row = 0; row < _rows.length; row++)
          if (row >= top && row <= bottom) _rows[row],
      })
        TreeNameTip(
          x: _x(node, scale),
          y: _nodeYs[node] ?? 0,
          label: nodes[node].label,
          isFolded: _folded.contains(node),
          tips: _folded.contains(node) ? _tipsOf(node).length : 0,
          foldHeight:
              _folded.contains(node) ? _spans[node]!.$2 - _spans[node]!.$1 : 0,
        ),
    ];
  }

  @override
  List<TreeNameTip> tipNameFrontier(TreeLayoutScale scale) =>
      _names(scale, double.negativeInfinity, double.infinity);

  @override
  void clearCladeMarks() => _marks.clear();

  @override
  List<FigureSilhouette> get silhouettes =>
      [for (final mark in _marks) mark.spec.silhouette].nonNulls.toList();

  @override
  int get cladeMarkCount => _marks.length;

  @override
  List<TreeCladeMark> cladeMarks(TreeLayoutScale scale) {
    final List<TreeCladeMark> placed = [];
    // Bars stack outward where clades overlap; smaller clades sit nearest.
    final List<List<(double, double)>> after = [];
    final List<List<(double, double)>> before = [];
    for (final mark in _marks) {
      final bool isLabel = _isBeside(mark.spec);
      final bool isSilhouette = mark.spec.style == TreeMarkStyle.silhouette;
      final bool isBefore =
          isSilhouette && mark.spec.side == TreeSilhouetteSide.before;
      final List<List<(double, double)>> columns = isBefore ? before : after;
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
          final int? first = _endRow(node, isFirst: true);
          final int? last = _endRow(node, isFirst: false);
          if (first != null && last != null) {
            top = math.min(top, first.toDouble());
            bottom = math.max(bottom, last.toDouble());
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
      double drawTop = top - 0.5;
      double drawBottom = bottom + 0.5;
      if (isSilhouette) {
        final double most = isBefore ? bottom - top + 1 : rowCount.toDouble();
        final double height = math.min(mark.spec.size / 100, most);
        drawTop = ((top + bottom - height) / 2)
            .clamp(-0.5, math.max(-0.5, rowCount - 0.5 - height));
        drawBottom = drawTop + height;
        final double y = _nodeYs[node] ?? (top + bottom) / 2;
        const double gap = 0.12;
        final double size = mark.spec.size / 100;
        switch (mark.spec.side) {
          case TreeSilhouetteSide.above:
            drawBottom = y - gap;
            drawTop = math.max(-0.5, drawBottom - size);
          case TreeSilhouetteSide.below:
            drawTop = y + gap;
            drawBottom = math.min(rowCount - 0.5, drawTop + size);
          case TreeSilhouetteSide.node:
            drawTop = y - size / 2;
            drawBottom = y + size / 2;
          case TreeSilhouetteSide.before || TreeSilhouetteSide.after:
            if (mark.spec.eachTip) {
              final double half = math.min(size, 1) / 2;
              drawTop = top - half;
              drawBottom = top + half;
            }
        }
      }
      if (isLabel) {
        column = columns.indexWhere(
          (spans) => spans.every((s) => drawBottom <= s.$1 || drawTop >= s.$2),
        );
        if (column < 0) {
          columns.add([]);
          column = columns.length - 1;
        }
        columns[column].add((drawTop, drawBottom));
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
        textSize: mark.spec.textSize,
        bold: mark.spec.bold,
        italic: mark.spec.italic,
        barWidth: mark.spec.barWidth,
        shade: mark.spec.shade,
        direction: mark.spec.direction,
        silhouette: mark.spec.silhouette,
        side: mark.spec.side,
        flip: mark.spec.flip,
        opacity: mark.spec.opacity,
        size: mark.spec.size,
        eachTip: mark.spec.eachTip,
        nodeY: _nodeYs[node] ?? (top + bottom) / 2,
        tips: [
          if (isSilhouette)
            for (final int tip in {
              for (int row = 0; row < _rows.length; row++)
                if (clade.contains(_rows[row])) _rows[row],
            })
              TreeMarkTip(
                node: tip,
                x: _x(tip, scale),
                y: _nodeYs[tip] ?? 0,
                foldHeight: _folded.contains(tip)
                    ? _spans[tip]!.$2 - _spans[tip]!.$1
                    : null,
              ),
        ],
        drawTop: drawTop,
        drawBottom: drawBottom,
        namesX: isLabel ? _namesX(mark.nodes, scale) : _x(node, scale),
        nodes: Uint32List.fromList(
          mark.spec.style == TreeMarkStyle.branches ? clade : const [],
        ),
        nameTips: mark.spec.style == TreeMarkStyle.branches
            ? const []
            : _names(
                scale,
                isSilhouette && !isBefore ? math.min(top, drawTop) : top,
                isSilhouette && !isBefore
                    ? math.max(bottom, drawBottom)
                    : bottom,
              ),
      ));
    }
    return placed;
  }

  @override
  void dispose() {}
}
