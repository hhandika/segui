import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/io/file.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_compare.dart';
import 'package:segui/src/rust/api/tree_compare.dart' as rust show nodeYs;

/// How two trees are shown.
enum TreeCompareView {
  /// Side by side, the second tree mirrored, with lines between tips.
  sideBySide,

  /// One tree, with conflicting clades colored and linked.
  conflicts,
}

/// Compares two open trees: in Rust in the app, faked in tests.
abstract class TreeCompareSource {
  /// Compares [left] and [right], untangling both when asked. Throws when no
  /// tips link.
  Future<TreeCompareData> compare(
    TreeSource left,
    TreeSource right, {
    String? associationPath,
    required bool untangle,
  });

  /// Height in rows of each node, or of the folded clade hiding it.
  List<double> nodeYs(TreeSource source, List<int> nodes);

  /// Lines in [links] that cross.
  int crossings(TreeSource left, TreeSource right, List<TreeTipLink> links);
}

/// Compares trees laid out by SEGUL in Rust.
class RustTreeCompareSource implements TreeCompareSource {
  const RustTreeCompareSource();

  @override
  Future<TreeCompareData> compare(
    TreeSource left,
    TreeSource right, {
    String? associationPath,
    required bool untangle,
  }) =>
      compareTrees(
        left: (left as RustTreeSource).handle,
        right: (right as RustTreeSource).handle,
        options: TreeCompareOptions(
          associationPath: associationPath,
          untangle: untangle,
        ),
      );

  @override
  List<double> nodeYs(TreeSource source, List<int> nodes) => [
        ...rust.nodeYs(
          handle: (source as RustTreeSource).handle,
          nodes: nodes,
        ),
      ];

  @override
  int crossings(TreeSource left, TreeSource right, List<TreeTipLink> links) =>
      countLinkCrossings(
        left: (left as RustTreeSource).handle,
        right: (right as RustTreeSource).handle,
        links: links,
      );
}

/// A second tree to compare, with an optional table that links its tips
/// to the open tree's.
typedef TreeCompareFiles = ({String tree, String? tipLinks});

/// Extensions of tip link tables.
const List<String> tipLinkExtensions = ['csv', 'tsv'];

/// Whether [path] is a tree file the viewer opens.
bool isCompareTreeFile(String path) =>
    _hasExtension(path, treeViewerExtensions);

/// Whether [path] is a tip link table.
bool isTipLinkFile(String path) => _hasExtension(path, tipLinkExtensions);

bool _hasExtension(String path, List<String> extensions) {
  final String ext = p.extension(path).toLowerCase().replaceFirst('.', '');
  return extensions.contains(ext);
}

/// Lets the user pick a second tree file. Returns its path, or null.
Future<String?> pickCompareTree() async {
  final XFile? file = await openFile(
    acceptedTypeGroups: [
      XTypeGroup(label: 'Trees', extensions: treeViewerExtensions),
    ],
  );
  return file?.path;
}

/// Lets the user pick a `.csv` or `.tsv` of tip links. Returns its path, or
/// null.
Future<String?> pickTipLinks() async {
  final XFile? file = await openFile(
    acceptedTypeGroups: [
      XTypeGroup(label: 'Tip links', extensions: tipLinkExtensions),
    ],
  );
  return file?.path;
}

/// Two trees and how they compare. The primary tree is the one the viewer
/// opened; the secondary one is owned here and disposed with it.
class TreeCompareController extends ChangeNotifier {
  TreeCompareController({
    required this.primary,
    required this.secondary,
    required this.secondaryName,
    this.associationPath,
    this.view = TreeCompareView.sideBySide,
    this.untangle = true,
    TreeCompareSource? source,
  }) : _source = source ?? const RustTreeCompareSource() {
    _primaryRoot = primary.rootVersion;
    _secondaryRoot = secondary.rootVersion;
    primary.addListener(_onTreeChanged);
    secondary.addListener(_onTreeChanged);
  }

  final TreeViewController primary;
  final TreeViewController secondary;

  /// File name of the second tree.
  final String secondaryName;

  /// Table of tip links, or null to link tips with the same name.
  final String? associationPath;
  final TreeCompareSource _source;

  TreeCompareView view;
  bool untangle;

  /// Whether the second tree is drawn on the left.
  bool isSwapped = false;

  TreeCompareData? data;

  /// Why the trees could not be compared.
  String? error;
  bool isBusy = false;

  late int _primaryRoot;
  late int _secondaryRoot;
  // Tip heights per tree, with the layout they were read for.
  final Map<TreeViewController, (int, List<double>)> _ys = {};
  (int, int, int)? _crossingsKey;
  int _crossings = 0;
  bool _isDisposed = false;

  TreeViewController get left => isSwapped ? secondary : primary;
  TreeViewController get right => isSwapped ? primary : secondary;

  /// Compares the trees again, untangling them when asked.
  Future<void> refresh() async {
    isBusy = true;
    notifyListeners();
    try {
      final TreeCompareData result = await _source.compare(
        left.source,
        right.source,
        associationPath: associationPath,
        untangle: untangle,
      );
      if (_isDisposed) return;
      data = result;
      error = null;
      if (untangle) {
        left.reloadRows();
        right.reloadRows();
      }
    } catch (e) {
      if (_isDisposed) return;
      data = null;
      error = e.toString();
    }
    _ys.clear();
    _crossingsKey = null;
    isBusy = false;
    notifyListeners();
  }

  void setView(TreeCompareView value) {
    if (view == value) return;
    view = value;
    notifyListeners();
  }

  /// Turns untangling on or off. Off puts both trees back in their own
  /// order.
  Future<void> setUntangle(bool value) async {
    if (untangle == value) return;
    untangle = value;
    if (!value) {
      for (final TreeViewController tree in [primary, secondary]) {
        tree.isRotated = true;
        tree.setLadder(tree.ladder);
      }
    }
    await refresh();
  }

  /// Draws each tree on the other side.
  Future<void> swapSides() async {
    isSwapped = !isSwapped;
    await refresh();
  }

  /// Clades of [tree] that differ from the other tree, by node.
  Map<int, TreeCladeStatus> statusOf(TreeViewController tree) {
    final TreeCompareData? result = data;
    if (result == null) return const {};
    final List<TreeNodeStatus> list =
        identical(tree, left) ? result.leftStatus : result.rightStatus;
    return {for (final TreeNodeStatus s in list) s.node: s.status};
  }

  /// Clades of [tree] that sit elsewhere in the other tree.
  List<TreeConflictArc> arcsOf(TreeViewController tree) {
    final TreeCompareData? result = data;
    if (result == null) return const [];
    return identical(tree, left) ? result.leftArcs : result.rightArcs;
  }

  /// Heights in rows of the linked tips of [tree], in link order.
  List<double> tipYs(TreeViewController tree) {
    final TreeCompareData? result = data;
    if (result == null) return const [];
    final (int, List<double>)? cached = _ys[tree];
    if (cached != null && cached.$1 == tree.layoutVersion) return cached.$2;
    final bool isLeft = identical(tree, left);
    final List<double> ys = _source.nodeYs(tree.source, [
      for (final TreeTipLink link in result.links)
        isLeft ? link.left : link.right,
    ]);
    _ys[tree] = (tree.layoutVersion, ys);
    return ys;
  }

  /// Heights in rows of [nodes] in [tree].
  List<double> nodeYs(TreeViewController tree, List<int> nodes) =>
      _source.nodeYs(tree.source, nodes);

  /// Lines between tips that cross, as the trees are folded now.
  int get crossings {
    final TreeCompareData? result = data;
    if (result == null) return 0;
    final (int, int, int) key = (
      left.layoutVersion,
      right.layoutVersion,
      isSwapped ? 1 : 0,
    );
    if (_crossingsKey != key) {
      _crossingsKey = key;
      _crossings = _source.crossings(left.source, right.source, result.links);
    }
    return _crossings;
  }

  /// Short summary: splits that differ and crossing lines.
  String get summary {
    final TreeCompareData? result = data;
    if (result == null) return error ?? 'Comparing';
    final String base = 'RF ${result.rf}/${result.rfTotal} · '
        '${result.links.length} links';
    return switch (view) {
      TreeCompareView.sideBySide => '$base · $crossings crossings',
      TreeCompareView.conflicts => '$base · ${arcsOf(primary).length} moved',
    };
  }

  // Rooting or collapsing changes node numbers, so compare again.
  void _onTreeChanged() {
    if (primary.rootVersion != _primaryRoot ||
        secondary.rootVersion != _secondaryRoot) {
      _primaryRoot = primary.rootVersion;
      _secondaryRoot = secondary.rootVersion;
      refresh();
      return;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    primary.removeListener(_onTreeChanged);
    secondary.removeListener(_onTreeChanged);
    secondary.dispose();
    secondary.source.dispose();
    super.dispose();
  }
}
