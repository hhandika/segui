import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/viewers/tree_density.dart';
import 'package:segui/src/rust/api/tree_density.dart';

/// Trees of three tips, ((A,B),C), each with [ranks] as its topology rank.
class FakeDensitySource implements TreeDensitySource {
  FakeDensitySource({
    this.ranks_ = const [0, 0, 1],
    this.topologies = const [0.67, 0.33],
    this.burnin = 0,
  });

  final List<int> ranks_;
  final List<double> topologies;
  final int burnin;

  // Root, inner, A, B, C in preorder.
  static const List<double> _tree = [0, 1.25, 1, 0.5, 2, 0, 2, 1, 2, 2];
  static const List<int> _parents = [-1, 0, 1, 1, 0];

  @override
  TreeDensitySummary get summary => TreeDensitySummary(
        totalTrees: ranks_.length + burnin,
        burninTrees: burnin,
        keptTrees: ranks_.length,
        xMax: 2,
        isTime: false,
        isTipAligned: false,
        topologies: Float64List.fromList(topologies),
        tips: const ['A', 'B', 'C'],
      );

  @override
  Float32List get points => Float32List.fromList([
        for (int t = 0; t < ranks_.length; t++) ..._tree,
      ]);

  @override
  Int32List get parents => Int32List.fromList([
        for (int t = 0; t < ranks_.length; t++) ..._parents,
      ]);

  @override
  Uint32List get offsets => Uint32List.fromList([
        for (int t = 0; t <= ranks_.length; t++) t * 5,
      ]);

  @override
  Uint32List get ranks => Uint32List.fromList(ranks_);

  @override
  Float32List get summaryPoints => Float32List.fromList(_tree);

  @override
  Int32List get summaryParents => Int32List.fromList(_parents);

  @override
  int? firstTreeOf(int rank) {
    final int at = ranks_.indexOf(rank);
    return at < 0 ? null : at + burnin;
  }
}

// A summary tree whose tips end apart: C stops short of A and B.
class _UnevenDensitySource extends FakeDensitySource {
  @override
  Float32List get summaryPoints =>
      Float32List.fromList([0, 1.25, 1, 0.5, 2, 0, 2, 1, 1.5, 2]);
}

void main() {
  final String path = p.join('data', 'posterior.trees');

  group('TreeDensityController', () {
    test('Loads again with new settings', () async {
      final List<TreeDensityRequest> requests = [];
      final TreeDensityController c = TreeDensityController(
        path: path,
        loader: (request) async {
          requests.add(request);
          return FakeDensitySource();
        },
      );
      await c.load();
      expect(c.data, isNotNull);
      expect(c.isLoading, isFalse);
      expect(requests.single.burninPercent, 10);
      expect(requests.single.maxTrees, treeDensityMaxTrees);
      c.setBurnin(25);
      c.setMaxTrees(0);
      c.setAlign(TreeDensityAlign.tips);
      c.setOrder(TreeDensityOrder.firstTree);
      await pumpEventQueue();
      expect(requests.last, (
        path: path,
        burninPercent: 25,
        maxTrees: 0,
        align: TreeDensityAlign.tips,
        order: TreeDensityOrder.firstTree,
      ));
      // The same value loads nothing.
      final int count = requests.length;
      c.setBurnin(25);
      expect(requests.length, count);
      c.dispose();
    });

    test('Keeps only the newest load', () async {
      final List<Completer<TreeDensitySource>> loads = [];
      final TreeDensityController c = TreeDensityController(
        path: path,
        loader: (_) {
          loads.add(Completer());
          return loads.last.future;
        },
      );
      final Future<void> first = c.load();
      final Future<void> second = c.load();
      final FakeDensitySource newer = FakeDensitySource();
      loads[1].complete(newer);
      await second;
      loads[0].complete(FakeDensitySource(burnin: 5));
      await first;
      expect(c.data, same(newer));
      c.dispose();
    });

    test('Shows why a load failed', () async {
      final TreeDensityController c = TreeDensityController(
        path: path,
        loader: (_) =>
            Future.error(AnyhowException('Trees need the same tips')),
      );
      await c.load();
      expect(c.error, 'Trees need the same tips');
      expect(c.data, isNull);
      c.dispose();
    });

    test('Groups rare topologies and toggles the highlight', () async {
      final TreeDensityController c = TreeDensityController(
        path: path,
        loader: (_) async => FakeDensitySource(
          ranks_: const [0, 1, 2, 3, 4],
          topologies: const [0.4, 0.2, 0.2, 0.1, 0.1],
        ),
      );
      await c.load();
      expect(c.groupShares, [0.4, 0.2, 0.2, closeTo(0.2, 1e-9)]);
      c.toggleHighlight(1);
      expect(c.highlight, 1);
      c.toggleHighlight(1);
      expect(c.highlight, isNull);
      c.dispose();
    });
  });

  test('Zoom and tip spacing stay in range and fit again', () {
    final TreeDensityController c = TreeDensityController(
        path: path, loader: (_) async => FakeDensitySource());
    int changes = 0;
    c.addListener(() => changes++);
    expect(c.isFitted, isTrue);
    c.zoomBy(-1);
    expect(c.zoom, 1);
    expect(changes, 0);
    c.zoomBy(2);
    expect(c.zoom, closeTo(2.25, 1e-9));
    c.setZoom(100);
    expect(c.zoom, treeDensityZoomMax);
    c.fittedRowHeight = 6;
    // At or below the fitted height, rows fit the panel.
    c.setRowHeight(4);
    expect(c.rowHeight, isNull);
    c.setRowHeight(100);
    expect(c.rowHeight, treeDensityRowMax);
    expect(c.isFitted, isFalse);
    c.fit();
    expect(c.zoom, 1);
    expect(c.rowHeight, isNull);
    c.dispose();
  });

  test('Lines join every node to its parent, by group', () {
    final FakeDensitySource source = FakeDensitySource();
    final TreeDensityLines elbows =
        treeDensityLines(source, width: 200, height: 30, slanted: false);
    // Four edges a tree, two segments of four numbers an edge.
    expect(elbows.groups[0].length, 2 * 4 * 8);
    expect(elbows.groups[1].length, 4 * 8);
    expect(elbows.groups[2], isEmpty);
    expect(elbows.summary.length, 4 * 8);
    final TreeDensityLines slanted =
        treeDensityLines(source, width: 200, height: 30, slanted: true);
    expect(slanted.groups[0].length, 2 * 4 * 4);
    // The first edge runs from the root, x 0 at row 1.25, to the inner
    // node, x 100 at row 0.5, with rows 10 tall.
    expect(slanted.groups[0].sublist(0, 4), [0, 17.5, 100, 10]);
  });

  test('Tip positions come from the summary tree, one per row', () {
    final TreeDensitySource source = _UnevenDensitySource();
    expect(treeDensityTipX(source), [2, 2, 1.5]);
    final TreeDensityLines lines = treeDensityLines(
      source,
      width: 200,
      height: 30,
      slanted: false,
    );
    // Scaled to pixels across, 100 per tree unit.
    expect(lines.tipX, [200, 200, 150]);
  });

  test('Heat pixels follow the colormap', () {
    const List<int> colormap = [0xFF000000, 0xFF808080, 0xFFFF0000];
    final Uint8List pixels =
        treeDensityHeatPixels(Uint8List.fromList([0, 255, 64]), colormap);
    // No lines: clear.
    expect(pixels.sublist(0, 4), [0, 0, 0, 0]);
    // Most lines: the last stop, opaque.
    expect(pixels.sublist(4, 8), [255, 0, 0, 255]);
    // Fewer lines: an earlier stop, see-through, with its color scaled by
    // alpha so the hue stays the stop's.
    final int alpha = pixels[11];
    expect(alpha, lessThan(255));
    expect(pixels[8], (128 * alpha / 255).round());
    for (int i = 0; i < pixels.length; i += 4) {
      for (int c = 0; c < 3; c++) {
        expect(pixels[i + c], lessThanOrEqualTo(pixels[i + 3]));
      }
    }
  });

  test('Status counts trees, burn-in, and topologies', () {
    final TreeDensitySummary summary = FakeDensitySource(burnin: 1).summary;
    expect(
      treeDensityStatus(summary, (n) => '$n'),
      'Density · 3 of 4 trees · 1 burn-in · 2 topologies',
    );
  });
}
