import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:path/path.dart' as p;
import 'package:segui/services/figures/source_files.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/natural_sort.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/viewer_files.dart';
import 'package:segui/services/viewers/viewer_format.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/tree_compare.dart';
import 'package:segui/src/rust/api/tree_compare.dart' as rust
    show
        exportTanglegram,
        linksBelow,
        matchingRoot,
        nodeYs,
        tanglegramFigureSource,
        tanglegramSize;
import 'package:segui/src/rust/api/tree_view.dart';

/// How two trees are shown.
enum TreeCompareView {
  /// Side by side, the second tree mirrored, with lines between tips.
  sideBySide,

  /// One tree, with conflicting clades colored and linked.
  conflicts,
}

/// Line color that asks a figure for its own line color, which suits its
/// theme: fully transparent, so never a color a line is drawn in.
const int figureLineColor = 0x00000000;

/// Color as `0xAARRGGBB` and width of one line, where they differ from the
/// settings for all lines; null follows them.
typedef TreeLinkStyle = ({int? color, double? width});

/// Narrowest and widest a line between linked tips gets, in pixels. Figures
/// draw a line of 1 at their own line width, and others in proportion.
const double treeLinkWidthMin = 1;
const double treeLinkWidthMax = 8;

/// How lines between linked tips are colored. Colors of single lines stay
/// over any of these.
enum TreeLinkColorMode {
  /// One color for every line.
  plain,

  /// The color of the marked clade a tip sits in, left tree first.
  cladeMarks,

  /// Lines of tips in moved clades in the conflict color.
  status,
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

  /// Node of [to] to root on with the branch above [node] of [from], so
  /// both trees share a root, or null when none matches.
  int? matchingRoot(
    TreeSource from,
    TreeSource to,
    List<TreeTipLink> links, {
    required bool fromIsLeft,
    required int node,
  });

  /// Indexes into [links] of the links whose tip in [source] is [node] or
  /// below it.
  List<int> linksBelow(
    TreeSource source,
    List<TreeTipLink> links, {
    required bool isLeft,
    required int node,
  });

  /// Size of the figure [exportTanglegram] draws.
  Future<FigureSize> tanglegramSize(
    TreeSource left,
    TreeSource right, {
    required TreeFigureRows leftRows,
    required TreeFigureRows rightRows,
    required List<TreeLinkPaint> links,
    required TreeFigureSettings settings,
  });

  /// Both trees with their links as a figure source in JSON, for the
  /// figure composer.
  Future<String> tanglegramSource(
    TreeSource left,
    TreeSource right, {
    required TreeFigureRows leftRows,
    required TreeFigureRows rightRows,
    required List<TreeLinkPaint> links,
    required TreeFigureSettings settings,
    String? associationPath,
    required bool untangle,
  });

  /// Draws both trees with their links as a figure at [path].
  Future<void> exportTanglegram(
    TreeSource left,
    TreeSource right, {
    required TreeFigureRows leftRows,
    required TreeFigureRows rightRows,
    required List<TreeLinkPaint> links,
    required String path,
    required TreeFigureSettings settings,
    required FigureOptions options,
    int? exportId,
  });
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

  @override
  int? matchingRoot(
    TreeSource from,
    TreeSource to,
    List<TreeTipLink> links, {
    required bool fromIsLeft,
    required int node,
  }) =>
      rust.matchingRoot(
        from: (from as RustTreeSource).handle,
        to: (to as RustTreeSource).handle,
        links: links,
        fromIsLeft: fromIsLeft,
        node: node,
      );

  @override
  List<int> linksBelow(
    TreeSource source,
    List<TreeTipLink> links, {
    required bool isLeft,
    required int node,
  }) =>
      [
        ...rust.linksBelow(
          handle: (source as RustTreeSource).handle,
          links: links,
          isLeft: isLeft,
          node: node,
        ),
      ];

  @override
  Future<FigureSize> tanglegramSize(
    TreeSource left,
    TreeSource right, {
    required TreeFigureRows leftRows,
    required TreeFigureRows rightRows,
    required List<TreeLinkPaint> links,
    required TreeFigureSettings settings,
  }) =>
      rust.tanglegramSize(
        left: (left as RustTreeSource).handle,
        right: (right as RustTreeSource).handle,
        leftRows: leftRows,
        rightRows: rightRows,
        links: links,
        settings: settings,
      );

  @override
  Future<String> tanglegramSource(
    TreeSource left,
    TreeSource right, {
    required TreeFigureRows leftRows,
    required TreeFigureRows rightRows,
    required List<TreeLinkPaint> links,
    required TreeFigureSettings settings,
    String? associationPath,
    required bool untangle,
  }) =>
      rust.tanglegramFigureSource(
        left: (left as RustTreeSource).handle,
        right: (right as RustTreeSource).handle,
        leftRows: leftRows,
        rightRows: rightRows,
        links: links,
        settings: settings,
        options: TreeCompareOptions(
          associationPath: associationPath,
          untangle: untangle,
        ),
      );

  @override
  Future<void> exportTanglegram(
    TreeSource left,
    TreeSource right, {
    required TreeFigureRows leftRows,
    required TreeFigureRows rightRows,
    required List<TreeLinkPaint> links,
    required String path,
    required TreeFigureSettings settings,
    required FigureOptions options,
    int? exportId,
  }) =>
      rust.exportTanglegram(
        left: (left as RustTreeSource).handle,
        right: (right as RustTreeSource).handle,
        leftRows: leftRows,
        rightRows: rightRows,
        links: links,
        path: path,
        settings: settings,
        options: options,
        exportId: exportId,
      );
}

/// A second tree to compare, with an optional table that links its tips
/// to the open tree's.
///
/// [index] is the zero-based tree in the file.
typedef TreeCompareFiles = ({String tree, int index, String? tipLinks});

/// The tree the viewer has open: its file, zero-based position, and the
/// trees in the file, or null while counting.
typedef OpenTree = ({String path, int index, int? count});

/// Trees in the file at [path], or null when they cannot be counted.
Future<int?> countCompareTrees(String path) async {
  try {
    return await countTreeFile(path: path);
  } catch (_) {
    // Opening the tree says what is wrong with the file.
    return null;
  }
}

/// Tree to compare first in the file at [path], which holds [count] trees:
/// the first one, or in the file of the [open] tree, the one beside it.
int defaultCompareIndex(String path, int? count, OpenTree? open) {
  if (open == null || !p.equals(path, open.path)) return 0;
  final int next = open.index + 1;
  return next < (count ?? 0) ? next : math.max(open.index - 1, 0);
}

/// Extensions of tip link tables.
const List<String> tipLinkExtensions = ['csv', 'tsv'];

/// Whether [path] is a tree file the viewer opens. NEXUS files are read to
/// tell trees from alignments.
Future<bool> isCompareTreeFile(String path) async =>
    (await treeFilesOf([File(path)])).isNotEmpty;

/// Whether [path] is a tip link table.
bool isTipLinkFile(String path) => _hasExtension(path, tipLinkExtensions);

bool _hasExtension(String path, List<String> extensions) {
  final String ext = p.extension(path).toLowerCase().replaceFirst('.', '');
  return extensions.contains(ext);
}

/// Paths of the trees among [files], in the same order, to compare with the
/// tree at [openPath], which is left out. Files opened as another format,
/// listed in [formats], follow that format.
Future<List<String>> compareTreesOf(
  Iterable<File> files, {
  String? openPath,
  Map<String, ViewerFormat> formats = const {},
}) async {
  final List<File> others = [
    for (final File file in files)
      if (openPath == null || !p.equals(file.path, openPath)) file,
  ];
  final Set<String> trees = {
    for (final File file in await treeFilesOf(
      others.where((file) => !formats.containsKey(file.path)),
    ))
      file.path,
  };
  return [
    for (final File file in others)
      if (trees.contains(file.path) ||
          formats[file.path]?.kind == FileContentKind.tree)
        file.path,
  ];
}

/// Paths of the trees among [recents], and directly inside its folders, to
/// compare with the tree at [openPath], which is left out. Follows the order
/// of [recents], with a folder's trees by name. Files and folders that are
/// gone or cannot be read are skipped.
Future<List<String>> recentTreesOf(
  Iterable<ViewerRecent> recents, {
  String? openPath,
  Map<String, ViewerFormat> formats = const {},
}) async {
  final List<List<File>> files = await Future.wait(recents.map(_filesOf));
  final Set<String> seen = {};
  return compareTreesOf(
    [
      for (final File file in files.expand((files) => files))
        if (seen.add(p.normalize(file.path))) file,
    ],
    openPath: openPath,
    formats: formats,
  );
}

// The file, or the files in the folder, that [recent] still points to.
Future<List<File>> _filesOf(ViewerRecent recent) async {
  try {
    final String? path = await FileSystemEntity.type(recent.path) ==
            FileSystemEntityType.notFound
        ? await relocateToDocuments(recent.path)
        : recent.path;
    if (path == null) return const [];
    if (!recent.isFolder) return [File(path)];
    return (await listViewerFiles(Directory(path)))
      ..sort(
        (a, b) => compareNatural(p.basename(a.path), p.basename(b.path)),
      );
  } on FileSystemException {
    return const [];
  }
}

/// Lets the user pick a second tree file. Returns its path, or null.
Future<String?> pickCompareTree() async {
  final XFile? file = await openFile(
    acceptedTypeGroups: [
      XTypeGroup(
        label: 'Trees',
        extensions: [...treeViewerExtensions, ...nexusExtensions],
      ),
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
    _ladders = (primary.ladder, secondary.ladder);
    _selections = {
      primary: _selectionOf(primary),
      secondary: _selectionOf(secondary),
    };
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

  /// Whether both trees scroll as one.
  bool scrollTogether = true;

  /// Whether rooting acts on both trees.
  bool rootBoth = false;

  /// How lines between tips are colored.
  TreeLinkColorMode linkColorMode = TreeLinkColorMode.plain;

  /// Color of plain lines as `0xAARRGGBB`, or null for the theme's.
  int? linkColor;

  /// Width of lines without their own.
  double linkWidth = treeLinkWidthMin;

  TreeCompareData? data;

  /// Why the trees could not be compared.
  String? error;
  bool isBusy = false;

  /// The tree selected last, which selection actions act on.
  TreeViewController get active => _active;
  late TreeViewController _active = primary;

  late int _primaryRoot;
  late int _secondaryRoot;
  late (TreeLadder, TreeLadder) _ladders;
  late Map<TreeViewController, (bool, int)> _selections;
  // Tip heights per tree, with the layout they were read for.
  final Map<TreeViewController, (int, List<double>)> _ys = {};
  (int, int, int)? _crossingsKey;
  int _crossings = 0;
  // Comparisons started; only the newest one is kept.
  int _generation = 0;
  // Changes while rooting both trees are handled once, at the end.
  bool _isBatch = false;
  // Styles of single lines and the lines selected, by [_linkKey].
  final Map<String, TreeLinkStyle> _styles = {};
  final Set<String> _selectedLinks = {};
  // Links below each selected node, with what they were found for.
  final Map<TreeViewController, ((int, int), Map<int, Set<int>>)> _below = {};
  int _dataVersion = 0;
  List<String> _keys = const [];
  int _keysVersion = -1;
  bool _isDisposed = false;

  TreeViewController get left => isSwapped ? secondary : primary;
  TreeViewController get right => isSwapped ? primary : secondary;

  /// The tree that is not [tree].
  TreeViewController otherOf(TreeViewController tree) =>
      identical(tree, primary) ? secondary : primary;

  /// Compares the trees again, untangling them when asked.
  Future<void> refresh() async {
    final int generation = ++_generation;
    isBusy = true;
    notifyListeners();
    TreeCompareData? result;
    String? failure;
    try {
      result = await _source.compare(
        left.source,
        right.source,
        associationPath: associationPath,
        untangle: untangle,
      );
    } catch (e) {
      failure = e.toString();
    }
    // A newer comparison started meanwhile, so this one is stale.
    if (_isDisposed || generation != _generation) return;
    data = result;
    error = failure;
    _dataVersion++;
    if (result != null && untangle) {
      left.reloadRows();
      right.reloadRows();
    }
    _ys.clear();
    _below.clear();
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
      _isBatch = true;
      for (final TreeViewController tree in [primary, secondary]) {
        tree.isRotated = true;
        tree.setLadder(tree.ladder);
      }
      _isBatch = false;
    }
    await refresh();
  }

  /// Draws each tree on the other side.
  Future<void> swapSides() async {
    isSwapped = !isSwapped;
    await refresh();
  }

  void setScrollTogether(bool value) {
    if (scrollTogether == value) return;
    scrollTogether = value;
    notifyListeners();
  }

  void setRootBoth(bool value) {
    if (rootBoth == value) return;
    rootBoth = value;
    notifyListeners();
  }

  void setLinkColorMode(TreeLinkColorMode value) {
    if (linkColorMode == value) return;
    linkColorMode = value;
    notifyListeners();
  }

  /// Draws plain lines in [color], or the theme's color with null.
  void setLinkColor(int? color) {
    if (linkColor == color) return;
    linkColor = color;
    notifyListeners();
  }

  /// Roots the selected tree by [action], or both when [rootBoth] is on:
  /// on a branch, the other tree roots on the branch that splits off the
  /// same linked tips. Returns an error message, or null when it worked.
  Future<String?> root(TreeRootAction action) async {
    final TreeViewController from = active;
    if (!rootBoth) return from.root(action);
    final TreeViewController other = otherOf(from);
    int? target;
    if (action == TreeRootAction.branch) {
      if (!from.isSelected) return 'Select a node first';
      final TreeCompareData? result = data;
      if (result == null) return error ?? 'The trees could not be compared';
      // Found before rooting, which numbers nodes again.
      target = _source.matchingRoot(
        from.source,
        other.source,
        result.links,
        fromIsLeft: identical(from, left),
        node: from.cursor,
      );
      if (target == null) return 'No matching clade in the other tree';
    }
    _isBatch = true;
    String? failure;
    try {
      failure = from.root(action);
      if (failure == null) {
        if (target != null) other.select(target);
        failure = other.root(action);
      }
    } finally {
      _isBatch = false;
    }
    _active = from;
    _syncState();
    await refresh();
    return failure;
  }

  /// Selects only the lines [links], and nothing in the trees.
  void selectLinks(Iterable<int> links) {
    _selectedLinks.clear();
    toggleLinks(links);
  }

  /// Adds the lines [links] to the selection, or takes them out when all
  /// are selected.
  void toggleLinks(Iterable<int> links) {
    final TreeCompareData? result = data;
    if (result == null) return;
    final Set<String> keys = {for (final int i in links) _linkKey(result, i)};
    if (_selectedLinks.containsAll(keys)) {
      _selectedLinks.removeAll(keys);
    } else {
      _selectedLinks.addAll(keys);
      _clearTrees();
    }
    notifyListeners();
  }

  /// Deselects every line.
  void clearLinks() {
    if (_selectedLinks.isEmpty) return;
    _selectedLinks.clear();
    notifyListeners();
  }

  /// Deselects every line, and the nodes of both trees.
  void clearSelection() {
    if (!hasLinkTarget) return;
    _selectedLinks.clear();
    _clearTrees();
    notifyListeners();
  }

  /// Lines selected one by one, in link order.
  List<int> get selectedLinks {
    final TreeCompareData? result = data;
    if (result == null || _selectedLinks.isEmpty) return const [];
    return [
      for (int i = 0; i < result.links.length; i++)
        if (_selectedLinks.contains(_linkKey(result, i))) i,
    ];
  }

  /// Whether lines or nodes are selected, so styles apply to some lines
  /// instead of all.
  bool get hasLinkTarget =>
      _selectedLinks.isNotEmpty || primary.isSelected || secondary.isSelected;

  /// Lines that styles apply to: the selected lines, or those of the
  /// selected clades, or all.
  List<int> get styledLinks => hasLinkTarget
      ? (highlightedLinks.toList()..sort())
      : [for (int i = 0; i < (data?.links.length ?? 0); i++) i];

  /// Sets the color or width of [styledLinks]; null keeps the current one.
  /// Without a selection, sets that of lines without their own.
  void styleLinks({int? color, double? width}) {
    final double? drawn = width?.clamp(treeLinkWidthMin, treeLinkWidthMax);
    final TreeCompareData? result = data;
    if (!hasLinkTarget) {
      linkColor = color ?? linkColor;
      linkWidth = drawn ?? linkWidth;
    } else if (result != null) {
      for (final int i in styledLinks) {
        final String key = _linkKey(result, i);
        final TreeLinkStyle? old = _styles[key];
        _styles[key] = (color: color ?? old?.color, width: drawn ?? old?.width);
      }
    }
    notifyListeners();
  }

  /// Whether [resetLinks] changes anything.
  bool get canResetLinks {
    final TreeCompareData? result = data;
    if (result == null) return false;
    if (hasLinkTarget) {
      return _styles.isNotEmpty &&
          styledLinks.any((i) => _styles.containsKey(_linkKey(result, i)));
    }
    return _styles.isNotEmpty ||
        linkColor != null ||
        linkWidth != treeLinkWidthMin ||
        linkColorMode != TreeLinkColorMode.plain;
  }

  /// Gives [styledLinks] the settings for all lines again. Without a
  /// selection, resets those settings and every line.
  void resetLinks() {
    final TreeCompareData? result = data;
    if (!hasLinkTarget) {
      _styles.clear();
      linkColor = null;
      linkWidth = treeLinkWidthMin;
      linkColorMode = TreeLinkColorMode.plain;
    } else if (result != null) {
      for (final int i in styledLinks) {
        _styles.remove(_linkKey(result, i));
      }
    }
    notifyListeners();
  }

  /// Colors and widths lines as a figure recorded them, by the file names
  /// of their left and right tips. A color or width that every line shares
  /// becomes the setting for all lines.
  void restoreLinks(Map<(String, String), TreeLinkStyle> links) {
    if (links.isEmpty) return;
    final Set<int?> colors = {for (final s in links.values) s.color};
    final Set<double?> widths = {for (final s in links.values) s.width};
    final bool isOneColor = colors.length == 1;
    final bool isOneWidth = widths.length == 1;
    if (isOneColor) linkColor = colors.single;
    if (isOneWidth) linkWidth = widths.single ?? treeLinkWidthMin;
    for (final MapEntry<(String, String), TreeLinkStyle> e in links.entries) {
      final TreeLinkStyle style = (
        color: isOneColor ? null : e.value.color,
        width: isOneWidth ? null : e.value.width,
      );
      if (style.color == null && style.width == null) continue;
      final (String left, String right) = e.key;
      _styles[isSwapped
          ? _tipsKey(primary: right, secondary: left)
          : _tipsKey(primary: left, secondary: right)] = style;
    }
    notifyListeners();
  }

  /// What a line joins: the shown name of its tips, or both names when they
  /// differ.
  String linkName(int link) {
    final TreeTipLink? tips = data?.links[link];
    if (tips == null) return '';
    final String a = left.source.nodeInfo(tips.left)?.label ?? 'Unnamed tip';
    final String b = right.source.nodeInfo(tips.right)?.label ?? 'Unnamed tip';
    return a == b ? a : '$a – $b';
  }

  /// Width of each line, in link order.
  List<double> get linkWidths {
    final TreeCompareData? result = data;
    if (result == null) return const [];
    return [
      for (int i = 0; i < result.links.length; i++)
        (_styles.isEmpty ? null : _styles[_linkKey(result, i)]?.width) ??
            linkWidth,
    ];
  }

  /// Color of each line as `0xAARRGGBB`, in link order: its own color,
  /// then the color [linkColorMode] gives, then [linkColor] or [plain].
  /// [moved] colors lines of moved tips.
  List<int> linkColors({required int plain, required int moved}) {
    final TreeCompareData? result = data;
    if (result == null) return const [];
    final int base = linkColor ?? plain;
    final List<double> leftYs =
        linkColorMode == TreeLinkColorMode.cladeMarks ? tipYs(left) : const [];
    final List<double> rightYs =
        linkColorMode == TreeLinkColorMode.cladeMarks ? tipYs(right) : const [];
    final List<TreeCladeMark> leftMarks =
        leftYs.isEmpty || !left.hasCladeMarks ? const [] : left.cladeMarks;
    final List<TreeCladeMark> rightMarks =
        rightYs.isEmpty || !right.hasCladeMarks ? const [] : right.cladeMarks;
    return [
      for (int i = 0; i < result.links.length; i++)
        (_styles.isEmpty ? null : _styles[_linkKey(result, i)]?.color) ??
            switch (linkColorMode) {
              TreeLinkColorMode.plain => null,
              TreeLinkColorMode.cladeMarks =>
                _markColor(leftMarks, leftYs[i]) ??
                    _markColor(rightMarks, rightYs[i]),
              TreeLinkColorMode.status => i < result.linkStatus.length &&
                      result.linkStatus[i] == TreeLinkStatus.moved
                  ? moved
                  : null,
            } ??
            base,
    ];
  }

  /// Selected lines, or those of the tips below the selected nodes of either
  /// tree, drawn over the rest.
  Set<int> get highlightedLinks {
    final TreeCompareData? result = data;
    if (result == null) return const {};
    if (_selectedLinks.isNotEmpty) return selectedLinks.toSet();
    return {
      for (final TreeViewController tree in [left, right])
        if (tree.isSelected)
          for (final int node in tree.selectedNodes)
            ..._linksBelow(tree, node, result),
    };
  }

  /// Size of both trees as shown, with their links, as a figure.
  Future<FigureSize?> figureSize(
    TreeFigureSettings settings, {
    required List<int> colors,
  }) async {
    try {
      return await _source.tanglegramSize(
        left.source,
        right.source,
        leftRows: left.figureRows(),
        rightRows: right.figureRows(),
        links: _paints(colors),
        settings: settings,
      );
    } on AnyhowException {
      return null;
    }
  }

  /// Draws both trees as shown, with their links in [colors], as a figure
  /// at [path]. Returns an error message, or null.
  Future<String?> exportFigure(
    String path, {
    required TreeFigureSettings settings,
    required FigureOptions options,
    required List<int> colors,
    int? exportId,
  }) async {
    if (data == null) return error ?? 'The trees could not be compared';
    try {
      await _source.exportTanglegram(
        left.source,
        right.source,
        leftRows: left.figureRows(),
        rightRows: right.figureRows(),
        links: _paints(colors),
        path: path,
        settings: settings,
        options: options,
        exportId: exportId,
      );
    } on AnyhowException catch (e) {
      return e.message;
    }
    return null;
  }

  /// Both trees as shown, with their links in [colors], as a figure
  /// source in JSON for the figure composer, or an error message.
  Future<({String? source, String? error})> figureSource({
    required TreeFigureSettings settings,
    required List<int> colors,
  }) async {
    if (data == null) {
      return (source: null, error: error ?? 'The trees could not be compared');
    }
    try {
      final String json = await _source.tanglegramSource(
        left.source,
        right.source,
        leftRows: left.figureRows(),
        rightRows: right.figureRows(),
        links: _paints(colors),
        settings: settings,
        associationPath: associationPath,
        untangle: untangle,
      );
      return (source: json, error: null);
    } on AnyhowException catch (e) {
      return (source: null, error: e.message);
    }
  }

  List<TreeLinkPaint> _paints(List<int> colors) {
    final List<TreeTipLink> links = data?.links ?? const [];
    final List<double> widths = linkWidths;
    return [
      for (int i = 0; i < links.length; i++)
        TreeLinkPaint(
          left: links[i].left,
          right: links[i].right,
          color: i < colors.length && colors[i] != figureLineColor
              ? colors[i]
              : null,
          width: widths[i] == treeLinkWidthMin ? null : widths[i],
        ),
    ];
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

  // Links whose tip in [tree] is [node] or below it, read once per layout.
  Set<int> _linksBelow(
    TreeViewController tree,
    int node,
    TreeCompareData result,
  ) {
    final (int, int) key = (tree.layoutVersion, _dataVersion);
    if (_below[tree]?.$1 != key) _below[tree] = (key, {});
    final Map<int, Set<int>> byNode = _below[tree]!.$2;
    final Set<int>? cached = byNode[node];
    if (cached != null) return cached;
    final Set<int> found = _source
        .linksBelow(
          tree.source,
          result.links,
          isLeft: identical(tree, left),
          node: node,
        )
        .toSet();
    return byNode[node] = found;
  }

  // Name the style and selection of a line are kept by, so they last
  // through rerooting and swapping sides: the file names of both tips, the
  // primary tree's first. Read once per comparison.
  String _linkKey(TreeCompareData result, int i) {
    if (_keysVersion != _dataVersion) {
      _keysVersion = _dataVersion;
      _keys = [
        for (final TreeTipLink link in result.links)
          isSwapped
              ? _tipsKey(
                  primary: _fileName(right, link.right),
                  secondary: _fileName(left, link.left),
                )
              : _tipsKey(
                  primary: _fileName(left, link.left),
                  secondary: _fileName(right, link.right),
                ),
      ];
    }
    return _keys[i];
  }

  String _tipsKey({required String primary, required String secondary}) =>
      '$primary\u0000$secondary';

  String _fileName(TreeViewController tree, int tip) =>
      tree.source.fileTipName(tip) ?? '#$tip';

  // Deselects the nodes of both trees, without the lines following.
  void _clearTrees() {
    _isBatch = true;
    primary.clearSelection();
    secondary.clearSelection();
    _isBatch = false;
    _selections = {
      primary: _selectionOf(primary),
      secondary: _selectionOf(secondary),
    };
  }

  // Color of the smallest marked clade whose rows hold [y].
  int? _markColor(List<TreeCladeMark> marks, double y) {
    if (y < 0) return null;
    TreeCladeMark? best;
    for (final TreeCladeMark mark in marks) {
      if (y < mark.topY - 0.01 || y > mark.bottomY + 0.01) continue;
      // One on every tip skips the tips between that it does not mark.
      if (mark.eachTip && !mark.tips.any((t) => (t.y - y).abs() < 0.01)) {
        continue;
      }
      if (best == null || mark.bottomY - mark.topY < best.bottomY - best.topY) {
        best = mark;
      }
    }
    return best?.color;
  }

  (bool, int) _selectionOf(TreeViewController tree) =>
      (tree.isSelected, tree.cursor);

  // Records roots, clade orders, and selections as they are now.
  void _syncState() {
    _primaryRoot = primary.rootVersion;
    _secondaryRoot = secondary.rootVersion;
    _ladders = (primary.ladder, secondary.ladder);
    _selections = {
      primary: _selectionOf(primary),
      secondary: _selectionOf(secondary),
    };
  }

  // Follows the selection, and compares again when node numbers or clade
  // order change.
  void _onTreeChanged() {
    if (_isBatch) return;
    for (final TreeViewController tree in [primary, secondary]) {
      final (bool, int) now = _selectionOf(tree);
      if (now != _selections[tree] && tree.isSelected) {
        _active = tree;
        _selectedLinks.clear();
      }
    }
    if (!_active.isSelected && otherOf(_active).isSelected) {
      _active = otherOf(_active);
    }
    // Rooting or collapsing changes node numbers.
    final bool isRerooted = primary.rootVersion != _primaryRoot ||
        secondary.rootVersion != _secondaryRoot;
    // A new clade order undoes untangling.
    final bool isReordered =
        untangle && (primary.ladder, secondary.ladder) != _ladders;
    _syncState();
    if (isRerooted || isReordered) {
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
