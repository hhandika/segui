import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/providers/phylopic.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_density.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/api/tree_density.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'databases_fake.dart';
import 'phylopic_fake.dart';

/// ((Taxon_A:0.12,Taxon_B:0.34)98:0.56,(Taxon_C:0.1,Taxon_D:0.2,Taxon_E:0.3)85:0.4);
MemoryTreeSource simpleTree() => MemoryTreeSource(const [
      MemoryTreeNode(),
      MemoryTreeNode(parent: 0, length: 0.56, support: 98),
      MemoryTreeNode(parent: 1, label: 'Taxon_A', length: 0.12),
      MemoryTreeNode(parent: 1, label: 'Taxon_B', length: 0.34),
      MemoryTreeNode(parent: 0, label: 'Primates', length: 0.4, support: 85),
      MemoryTreeNode(parent: 4, label: 'Taxon_C', length: 0.1),
      MemoryTreeNode(parent: 4, label: 'Taxon_D', length: 0.2),
      MemoryTreeNode(parent: 4, label: 'Taxon_E', length: 0.3),
    ]);

String? cursorLabel(TreeViewController c) => c.cursorInfo?.label;

/// Tips and folded clades shown; a folded clade keeps the rows of its tips.
int shownCount(TreeViewController c) =>
    {for (int row = 0; row < c.rowCount; row++) c.source.rowNode(row)}.length;

TreeMarkSpec markSpec(
  TreeMarkStyle style, {
  String label = '',
  TreeLabelAlign align = TreeLabelAlign.center,
  TreeMarkAlign alignTo = TreeMarkAlign.clade,
}) =>
    TreeMarkSpec(
      style: style,
      color: 0xFF1B9E77,
      label: label,
      reach: TreeBoxReach.names,
      radius: 0,
      align: align,
      alignTo: alignTo,
      textSize: 100,
      bold: false,
      italic: false,
      barWidth: 100,
      shade: false,
    );

/// A time tree: node heights and a 95% HPD layer, as from BEAST.
/// A tree too big for whole-tree shapes.
class HugeSource extends MemoryTreeSource {
  HugeSource() : super(simpleTree().nodes);

  @override
  Future<List<TreeShapePoint>> shapeLayout(
    TreeShapeKind shape,
    TreeLayoutScale scale,
    double openAngle,
  ) =>
      Future.error(StateError('Too many rows'));
}

/// IQ-TREE labels with two values, SH-aLRT and UFboot, as layers.
class IqtreeSource extends MemoryTreeSource {
  IqtreeSource() : super(simpleTree().nodes);

  static const List<String> _guessed = ['SH-aLRT', 'UFboot'];
  List<String> _names = _guessed;

  @override
  void setSupportNames(List<String> names) {
    _names = [
      for (int i = 0; i < _guessed.length; i++)
        i < names.length && names[i].trim().isNotEmpty
            ? names[i].trim()
            : _guessed[i],
    ];
  }

  @override
  TreeSummary get summary {
    final TreeSummary base = super.summary;
    return TreeSummary(
      tips: base.tips,
      rows: base.rows,
      hasLengths: base.hasLengths,
      rootedness: base.rootedness,
      isNetwork: false,
      layers: [..._names, 'Lengths'],
      supportLayers: 2,
      lengthMin: base.lengthMin,
      lengthMax: base.lengthMax,
      cladogramMax: base.cladogramMax,
      isRerooted: false,
      longestTip: base.longestTip,
      hasHeights: false,
      heightTop: 0,
      barLayers: Uint32List(0),
      overviews: base.overviews,
      collapsed: base.collapsed,
      collapseCutoff: base.collapseCutoff,
    );
  }

  @override
  TreeSupportInfo supportInfo(
    TreeSupportPreset? preset, {
    double weak = 0,
    double strong = 0,
    int? part,
  }) {
    final TreeSupportInfo base =
        super.supportInfo(preset, weak: weak, strong: strong);
    final int index = preset == TreeSupportPreset.custom ? part ?? 0 : 1;
    return TreeSupportInfo(
      hasSupport: base.hasSupport,
      isFraction: base.isFraction,
      weak: base.weak,
      strong: base.strong,
      strongText: base.strongText,
      weakText: base.weakText,
      label: base.label,
      parts: _names,
      partIndex: index,
      partName: _names[index],
    );
  }
}

class TimeTreeSource extends MemoryTreeSource {
  TimeTreeSource() : super(simpleTree().nodes);

  // The root's HPD reaches older than the root, left of it.
  @override
  TreeSpan? barExtent(int layer, TreeLayoutScale scale) =>
      const TreeSpan(from: -0.2, to: 0.9);

  @override
  TreeSummary get summary {
    final TreeSummary base = super.summary;
    return TreeSummary(
      tips: base.tips,
      rows: base.rows,
      hasLengths: true,
      rootedness: 'rooted',
      isNetwork: false,
      layers: const ['Support', 'Lengths', 'height', 'height_95%_HPD'],
      supportLayers: 1,
      lengthMin: base.lengthMin,
      lengthMax: base.lengthMax,
      cladogramMax: base.cladogramMax,
      isRerooted: false,
      longestTip: base.longestTip,
      hasHeights: true,
      heightTop: 0.9,
      barLayers: Uint32List.fromList([3]),
      overviews: const [
        TreeOverviewKind.profile,
        TreeOverviewKind.nodeAges,
      ],
      collapsed: 0,
    );
  }
}

/// A tree with seven values, two more than the chips show.
class ManyValuesSource extends MemoryTreeSource {
  ManyValuesSource() : super(simpleTree().nodes);

  @override
  TreeSummary get summary {
    final TreeSummary base = super.summary;
    return TreeSummary(
      tips: base.tips,
      rows: base.rows,
      hasLengths: base.hasLengths,
      rootedness: base.rootedness,
      isNetwork: base.isNetwork,
      layers: [for (int i = 0; i < 7; i++) 'value $i'],
      supportLayers: base.supportLayers,
      lengthMin: base.lengthMin,
      lengthMax: base.lengthMax,
      cladogramMax: base.cladogramMax,
      isRerooted: base.isRerooted,
      longestTip: base.longestTip,
      hasHeights: base.hasHeights,
      heightTop: base.heightTop,
      barLayers: base.barLayers,
      overviews: base.overviews,
      collapsed: base.collapsed,
    );
  }
}

/// Rooting that only records the call, standing in for the Rust tree.
class RootingSource extends MemoryTreeSource {
  RootingSource() : super(simpleTree().nodes);

  final List<String> calls = [];

  @override
  int rootOn(int node) {
    calls.add('branch $node');
    return node;
  }

  @override
  int rootAtMidpoint() {
    calls.add('midpoint');
    return 0;
  }
}

/// Collapsing that only records the call, standing in for the Rust tree.
class CollapsingSource extends MemoryTreeSource {
  CollapsingSource() : super(simpleTree().nodes);

  final List<String> calls = [];

  @override
  int setCollapse(double? cutoff, int node) {
    calls.add('$cutoff $node');
    return cutoff == null ? node : 0;
  }
}

Future<TreeViewData> pumpExplorer(
  WidgetTester tester, {
  TreeSource? source,
  Size size = const Size(1600, 1200),
  String? path,
  int? treeCount,
  ValueChanged<int>? onOpenTree,
  TreeDensityLoader? densityLoader,
  TimescaleChartNotifier Function() timescale = NoTimescaleChart.new,
  FakeDatabaseClient? phyloPic,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final TreeViewData data = TreeViewData(source ?? simpleTree());
  bool showSidebar = false;
  SharedPreferences.setMockInitialValues({});
  final SharedPreferences preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingProvider.overrideWithValue(preferences),
        // The chart needs the native library, which tests do not load.
        timescaleChartProvider.overrideWith(timescale),
        phyloPicClientProvider.overrideWithValue(phyloPic ?? fakePhyloPic()),
        silhouetteToolsProvider.overrideWithValue(const FakeSilhouetteTools()),
      ],
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          // The parent owns the tree list toggle, as the file view does.
          body: StatefulBuilder(
            builder: (context, setState) => TreeExplorer(
              fileName: 'simple.nwk',
              path: path,
              treeCount: treeCount,
              onOpenTree: onOpenTree,
              densityLoader: densityLoader ?? loadTreeDensity,
              data: data,
              showSidebar: showSidebar,
              onToggleSidebar: () => setState(() => showSidebar = !showSidebar),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return data;
}

// Selects the cursor node, as trees open with nothing selected.
Future<void> selectCursor(WidgetTester tester) async {
  final TreeViewController controller =
      tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
  controller.select(controller.cursor, reveal: false);
  await tester.pump();
}

/// A timescale chart without intervals, which needs no native library.
class EmptyTimescaleChart extends TimescaleChartNotifier {
  @override
  Future<TimescaleChart> build() async => FakeTimescaleChart();
}

class FakeTimescaleChart extends Fake implements TimescaleChart {
  @override
  List<TimescaleBand> bands({
    required TimescaleThemeKind theme,
    required List<TimescaleRank> ranks,
    required TimescaleAges ages,
    required double xMin,
    required double xMax,
    required double width,
    required double minWidth,
  }) =>
      const [];
}

/// A timescale chart that never loads.
class NoTimescaleChart extends TimescaleChartNotifier {
  @override
  Future<TimescaleChart> build() => Future.error(UnsupportedError('No chart'));
}

/// A tree whose support can come from node labels or a `gCF` value.
class SourcesSource extends MemoryTreeSource {
  SourcesSource() : super(simpleTree().nodes);

  String _source = 'auto';

  @override
  List<String> get supportSources => const ['auto', 'node-label', 'gCF'];

  @override
  String get supportSource => _source;

  @override
  int setSupportSource(String source, int node) {
    _source = source;
    return node;
  }
}

/// Three trees of three tips: two of the most common topology, then one.
class DensitySource implements TreeDensitySource {
  static const List<double> _tree = [0, 1.25, 1, 0.5, 2, 0, 2, 1, 2, 2];
  static const List<int> _parents = [-1, 0, 1, 1, 0];

  @override
  TreeDensitySummary get summary => TreeDensitySummary(
        totalTrees: 3,
        burninTrees: 0,
        keptTrees: 3,
        xMax: 2,
        isTime: false,
        isTipAligned: false,
        topologies: Float64List.fromList([0.67, 0.33]),
        tips: const ['A', 'B', 'C'],
      );

  @override
  Float32List get points =>
      Float32List.fromList([for (int t = 0; t < 3; t++) ..._tree]);

  @override
  Int32List get parents =>
      Int32List.fromList([for (int t = 0; t < 3; t++) ..._parents]);

  @override
  Uint32List get offsets => Uint32List.fromList([0, 5, 10, 15]);

  @override
  Uint32List get ranks => Uint32List.fromList([0, 0, 1]);

  @override
  Float32List get summaryPoints => Float32List.fromList(_tree);

  @override
  Int32List get summaryParents => Int32List.fromList(_parents);

  @override
  int? firstTreeOf(int rank) => rank == 0 ? 0 : 2;
}
