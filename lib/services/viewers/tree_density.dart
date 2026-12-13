/// Density trees: the trees of one file drawn over each other, as line
/// segments the viewer paints in a few calls.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:segui/src/rust/api/tree_density.dart';

/// Topology groups drawn in their own color: the three most common, then
/// every other topology together.
const int treeDensityGroups = 4;

/// Trees kept at most, by default.
const int treeDensityMaxTrees = 1000;

/// Widest a density tree gets, as a multiple of the panel width.
const double treeDensityZoomMax = 16;

/// Change of zoom per step.
const double treeDensityZoomStep = 1.5;

/// Shortest and tallest tip rows set by hand.
const double treeDensityRowMin = 2;
const double treeDensityRowMax = 40;

/// Choices for the most trees drawn; 0 draws every tree.
const List<int> treeDensityTreeCaps = [100, 500, 1000, 0];

/// Group of a topology [rank]: its rank for the three most common, else the
/// last group.
int treeDensityGroup(int rank) => math.min(rank, treeDensityGroups - 1);

/// Trees placed on shared tip rows, as flat lists.
abstract class TreeDensitySource {
  TreeDensitySummary get summary;

  /// Across, row pairs of every node, tree after tree.
  Float32List get points;

  /// Parent point of each node within its tree, or -1 for roots.
  Int32List get parents;

  /// Where each tree starts in the nodes, with the node count last.
  Uint32List get offsets;

  /// Topology rank of each tree, 0 for the most common.
  Uint32List get ranks;

  Float32List get summaryPoints;
  Int32List get summaryParents;

  /// Position in the file of the first tree with topology [rank].
  int? firstTreeOf(int rank);
}

/// A density tree laid out in Rust.
class RustTreeDensitySource implements TreeDensitySource {
  RustTreeDensitySource(TreeDensityHandle handle)
      : _handle = handle,
        summary = handle.summary(),
        points = handle.points(),
        parents = handle.parents(),
        offsets = handle.treeOffsets(),
        ranks = handle.topologyRanks(),
        summaryPoints = handle.summaryPoints(),
        summaryParents = handle.summaryParents();

  final TreeDensityHandle _handle;

  @override
  final TreeDensitySummary summary;
  @override
  final Float32List points;
  @override
  final Int32List parents;
  @override
  final Uint32List offsets;
  @override
  final Uint32List ranks;
  @override
  final Float32List summaryPoints;
  @override
  final Int32List summaryParents;

  @override
  int? firstTreeOf(int rank) => _handle.firstTreeOf(rank: rank);
}

/// What a density tree reads: the file, burn-in, the most trees kept (0
/// for all), and how trees are placed.
typedef TreeDensityRequest = ({
  String path,
  double burninPercent,
  int maxTrees,
  TreeDensityAlign align,
  TreeDensityOrder order,
});

/// Reads a density tree.
typedef TreeDensityLoader = Future<TreeDensitySource> Function(
  TreeDensityRequest request,
);

/// Reads a density tree in Rust.
Future<TreeDensitySource> loadTreeDensity(TreeDensityRequest request) async =>
    RustTreeDensitySource(
      await TreeDensityHandle.open(
        path: request.path,
        burninPercent: request.burninPercent,
        maxTrees: request.maxTrees,
        align: request.align,
        order: request.order,
      ),
    );

/// Loads a density tree for a file, again whenever its settings change,
/// and keeps the topology the legend highlights.
class TreeDensityController extends ChangeNotifier {
  TreeDensityController({
    required this.path,
    this.loader = loadTreeDensity,
    this.burninPercent = 10,
    this.maxTrees = treeDensityMaxTrees,
    this.align = TreeDensityAlign.auto,
    this.order = TreeDensityOrder.fewerCrossings,
  });

  final String path;
  final TreeDensityLoader loader;

  /// Share of trees left out from the start, in percent.
  double burninPercent;

  /// Most trees drawn; 0 draws every tree.
  int maxTrees;
  TreeDensityAlign align;
  TreeDensityOrder order;

  /// The density tree, or null before the first load ends.
  TreeDensitySource? data;
  bool isLoading = false;

  /// Why the last load failed, or null.
  String? error;

  /// Topology group drawn in front with the others faded, or null.
  int? highlight;

  /// Tree width as a multiple of the panel width, from 1.
  double zoom = 1;

  /// Tip row height in pixels, or null to fit every tip in the panel.
  double? rowHeight;

  /// Row height that fits every tip in the panel, set by the canvas.
  double fittedRowHeight = treeDensityRowMin;

  /// Whether the tree is wider or taller than the panel.
  bool get isFitted => zoom == 1 && rowHeight == null;

  /// Zooms in for positive [steps], out for negative ones.
  void zoomBy(int steps) => setZoom(
        zoom * math.pow(treeDensityZoomStep, steps).toDouble(),
      );

  void setZoom(double value) {
    final double next = value.clamp(1, treeDensityZoomMax).toDouble();
    if (next == zoom) return;
    zoom = next;
    notifyListeners();
  }

  /// Sets the tip row height; null, or the fitted height or less, fits.
  void setRowHeight(double? height) {
    final double? next = height == null || height <= fittedRowHeight
        ? null
        : height.clamp(treeDensityRowMin, treeDensityRowMax).toDouble();
    if (next == rowHeight) return;
    rowHeight = next;
    notifyListeners();
  }

  /// Fits the whole tree in the panel again.
  void fit() {
    if (isFitted) return;
    zoom = 1;
    rowHeight = null;
    notifyListeners();
  }

  // Loads started; only the newest one's result is kept.
  int _generation = 0;
  bool _isDisposed = false;

  /// Reads the trees with the current settings.
  Future<void> load() async {
    final int generation = ++_generation;
    isLoading = true;
    error = null;
    notifyListeners();
    TreeDensitySource? loaded;
    String? failure;
    try {
      loaded = await loader((
        path: path,
        burninPercent: burninPercent,
        maxTrees: maxTrees,
        align: align,
        order: order,
      ));
    } on AnyhowException catch (e) {
      failure = e.message;
    } catch (e) {
      failure = '$e';
    }
    if (_isDisposed || generation != _generation) return;
    isLoading = false;
    error = failure;
    if (loaded != null) {
      data = loaded;
      if ((highlight ?? 0) >= _groupCount(loaded)) highlight = null;
    }
    notifyListeners();
  }

  void setBurnin(double percent) {
    if (percent == burninPercent) return;
    burninPercent = percent;
    load();
  }

  void setMaxTrees(int count) {
    if (count == maxTrees) return;
    maxTrees = count;
    load();
  }

  void setAlign(TreeDensityAlign value) {
    if (value == align) return;
    align = value;
    load();
  }

  void setOrder(TreeDensityOrder value) {
    if (value == order) return;
    order = value;
    load();
  }

  /// Highlights topology [group], or clears it when it already is.
  void toggleHighlight(int group) {
    highlight = highlight == group ? null : group;
    notifyListeners();
  }

  /// Share of drawn trees in each group: the three most common topologies,
  /// then the rest.
  List<double> get groupShares {
    final List<double> shares = data?.summary.topologies ?? const [];
    return [
      for (int g = 0; g < math.min(shares.length, treeDensityGroups); g++)
        g < treeDensityGroups - 1
            ? shares[g]
            : shares.skip(g).fold(0.0, (sum, s) => sum + s),
    ];
  }

  int _groupCount(TreeDensitySource source) =>
      math.min(source.summary.topologies.length, treeDensityGroups);

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}

/// Line segments of a density tree in pixels, one list per topology group
/// and one for the summary tree, each as x1, y1, x2, y2 runs.
class TreeDensityLines {
  const TreeDensityLines({
    required this.groups,
    required this.summary,
    this.tipX,
  });

  final List<Float32List> groups;
  final Float32List summary;

  /// Across position of each row's tip in the summary tree, in pixels, or
  /// null when unknown.
  final Float32List? tipX;
}

/// Across position of each row's tip in the summary tree of [source], in
/// tree units, one per row from the top.
Float32List treeDensityTipX(TreeDensitySource source) {
  final int rows = source.summary.tips.length;
  final Float32List tips = Float32List(rows);
  final Float32List points = source.summaryPoints;
  final Int32List parents = source.summaryParents;
  final List<bool> isParent = List.filled(parents.length, false);
  for (final int parent in parents) {
    if (parent >= 0 && parent < isParent.length) isParent[parent] = true;
  }
  for (int i = 0; i < parents.length; i++) {
    if (isParent[i]) continue;
    final int row = points[i * 2 + 1].round();
    if (row >= 0 && row < rows) tips[row] = points[i * 2];
  }
  return tips;
}

/// Places [source] in a [width] by [height] area, with rows spread down and
/// `0` to `x_max` across. Slanted trees join nodes straight; others with an
/// elbow, as rectangular trees do.
TreeDensityLines treeDensityLines(
  TreeDensitySource source, {
  required double width,
  required double height,
  required bool slanted,
}) {
  final TreeDensitySummary summary = source.summary;
  final double xScale = summary.xMax > 0 ? width / summary.xMax : 0;
  final double rowHeight = height / math.max(1, summary.tips.length);
  final int perEdge = slanted ? 4 : 8;
  final List<int> counts = List.filled(treeDensityGroups, 0);
  final Uint32List offsets = source.offsets;
  final int trees = offsets.length - 1;
  for (int t = 0; t < trees; t++) {
    // Every node but the root has one edge.
    counts[treeDensityGroup(source.ranks[t])] +=
        (offsets[t + 1] - offsets[t] - 1) * perEdge;
  }
  final List<Float32List> groups = [
    for (final int count in counts) Float32List(count),
  ];
  final List<int> filled = List.filled(treeDensityGroups, 0);
  for (int t = 0; t < trees; t++) {
    final int group = treeDensityGroup(source.ranks[t]);
    filled[group] = _addEdges(
      groups[group],
      filled[group],
      source.points,
      source.parents,
      offsets[t],
      offsets[t + 1],
      xScale,
      rowHeight,
      slanted,
    );
  }
  final int summaryNodes = source.summaryParents.length;
  final Float32List summaryLines =
      Float32List(math.max(0, summaryNodes - 1) * perEdge);
  _addEdges(
    summaryLines,
    0,
    source.summaryPoints,
    source.summaryParents,
    0,
    summaryNodes,
    xScale,
    rowHeight,
    slanted,
  );
  final Float32List tipX = treeDensityTipX(source);
  for (int i = 0; i < tipX.length; i++) {
    tipX[i] *= xScale;
  }
  return TreeDensityLines(groups: groups, summary: summaryLines, tipX: tipX);
}

// Writes the edges of nodes [start] to [end] into [out] from [at]; returns
// where the next edge goes.
int _addEdges(
  Float32List out,
  int at,
  Float32List points,
  Int32List parents,
  int start,
  int end,
  double xScale,
  double rowHeight,
  bool slanted,
) {
  for (int i = start; i < end; i++) {
    final int parent = parents[i];
    if (parent < 0) continue;
    final int p = start + parent;
    final double cx = points[i * 2] * xScale;
    final double cy = (points[i * 2 + 1] + 0.5) * rowHeight;
    final double px = points[p * 2] * xScale;
    final double py = (points[p * 2 + 1] + 0.5) * rowHeight;
    if (slanted) {
      out
        ..[at++] = px
        ..[at++] = py
        ..[at++] = cx
        ..[at++] = cy;
    } else {
      out
        ..[at++] = px
        ..[at++] = py
        ..[at++] = px
        ..[at++] = cy
        ..[at++] = px
        ..[at++] = cy
        ..[at++] = cx
        ..[at++] = cy;
    }
  }
  return at;
}

/// Colors pixels by how many lines crossed them: [alpha] holds one byte per
/// pixel (more lines, higher), and [colormap] holds ARGB stops from sparse to
/// dense. Returns RGBA bytes, clear where no line went. The brightest pixel
/// gets the last stop; a square root keeps rare paths visible.
Uint8List treeDensityHeatPixels(Uint8List alpha, List<int> colormap) {
  final Uint8List out = Uint8List(alpha.length * 4);
  int top = 0;
  for (final int a in alpha) {
    if (a > top) top = a;
  }
  if (top == 0 || colormap.isEmpty) return out;
  final int last = colormap.length - 1;
  for (int i = 0; i < alpha.length; i++) {
    final int a = alpha[i];
    if (a == 0) continue;
    final double share = math.sqrt(a / top);
    final int argb = colormap[(share * last).round()];
    final int o = i * 4;
    // Sparse paths stay see-through. Images from raw pixels take
    // premultiplied color; straight color with a lower alpha would shift
    // hues, such as dark purple turning pink.
    final double opacity = math.min(1.0, 0.25 + share);
    out[o] = (((argb >> 16) & 0xFF) * opacity).round();
    out[o + 1] = (((argb >> 8) & 0xFF) * opacity).round();
    out[o + 2] = ((argb & 0xFF) * opacity).round();
    out[o + 3] = (opacity * 255).round();
  }
  return out;
}

/// Runs [treeDensityHeatPixels] off the UI thread.
Future<Uint8List> treeDensityHeatPixelsAsync(
  Uint8List alpha,
  List<int> colormap,
) =>
    compute(
      (({Uint8List alpha, List<int> colormap}) args) =>
          treeDensityHeatPixels(args.alpha, args.colormap),
      (alpha: alpha, colormap: colormap),
    );

/// Status line text, such as `Density · 1,000 of 10,000 trees · 10% burn-in
/// · 37 topologies`.
String treeDensityStatus(TreeDensitySummary summary, String Function(int) n) {
  final int topologies = summary.topologies.length;
  return [
    'Density',
    '${n(summary.keptTrees)} of ${n(summary.totalTrees)} trees',
    if (summary.burninTrees > 0) '${n(summary.burninTrees)} burn-in',
    '${n(topologies)} ${topologies == 1 ? 'topology' : 'topologies'}',
  ].join(' · ');
}
