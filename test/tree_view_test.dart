import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/screens/shared/figure_background.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_density_view.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/screens/viewers/tree/tree_shape.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_density.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/api/tree_density.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ((Taxon_A:0.12,Taxon_B:0.34)98:0.56,(Taxon_C:0.1,Taxon_D:0.2,Taxon_E:0.3)85:0.4);
MemoryTreeSource _simple() => MemoryTreeSource(const [
      MemoryTreeNode(),
      MemoryTreeNode(parent: 0, length: 0.56, support: 98),
      MemoryTreeNode(parent: 1, label: 'Taxon_A', length: 0.12),
      MemoryTreeNode(parent: 1, label: 'Taxon_B', length: 0.34),
      MemoryTreeNode(parent: 0, label: 'Primates', length: 0.4, support: 85),
      MemoryTreeNode(parent: 4, label: 'Taxon_C', length: 0.1),
      MemoryTreeNode(parent: 4, label: 'Taxon_D', length: 0.2),
      MemoryTreeNode(parent: 4, label: 'Taxon_E', length: 0.3),
    ]);

String? _label(TreeViewController c) => c.cursorInfo?.label;

TreeMarkSpec _spec(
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
    );

/// A time tree: node heights and a 95% HPD layer, as from BEAST.
/// A tree too big for whole-tree shapes.
class _HugeSource extends MemoryTreeSource {
  _HugeSource() : super(_simple().nodes);

  @override
  Future<List<TreeShapePoint>> shapeLayout(
    TreeShapeKind shape,
    TreeLayoutScale scale,
    double openAngle,
  ) =>
      Future.error(StateError('Too many rows'));
}

/// IQ-TREE labels with two values, SH-aLRT and UFboot, as layers.
class _IqtreeSource extends MemoryTreeSource {
  _IqtreeSource() : super(_simple().nodes);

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

class _TimeTreeSource extends MemoryTreeSource {
  _TimeTreeSource() : super(_simple().nodes);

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

/// Rooting that only records the call, standing in for the Rust tree.
class _RootingSource extends MemoryTreeSource {
  _RootingSource() : super(_simple().nodes);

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
class _CollapsingSource extends MemoryTreeSource {
  _CollapsingSource() : super(_simple().nodes);

  final List<String> calls = [];

  @override
  int setCollapse(double? cutoff, int node) {
    calls.add('$cutoff $node');
    return cutoff == null ? node : 0;
  }
}

void main() {
  group('MemoryTreeSource', () {
    test('Lays out tips in rows with clades between them', () async {
      final MemoryTreeSource source = _simple();
      expect(source.rowCount, 5);
      expect(source.summary.tips, 5);
      expect(source.summary.lengthMax, closeTo(0.9, 1e-9));
      final TreeRowPage page = await source.rows(
        0,
        5,
        scale: TreeLayoutScale.lengths,
        layers: const [0],
      );
      expect(page.items.map((i) => i.label), [
        'Taxon_A',
        'Taxon_B',
        'Taxon_C',
        'Taxon_D',
        'Taxon_E',
      ]);
      expect(page.branches, hasLength(8));
      expect(page.connectors, hasLength(3));
      expect(page.marks.map((m) => m.text), containsAll(['98', '85']));
    });

    test('Centers clades between their first and last child', () async {
      final MemoryTreeSource source = _simple();
      expect(source.nodeInfo(1)!.y, 0.5);
      expect(source.nodeInfo(4)!.y, 3);
      // The root sits midway between its clades at 0.5 and 3.
      expect(source.nodeInfo(0)!.y, 1.75);
      expect(source.nodeInfo(0)!.row, 2);
      final TreeRowPage page = await source
          .rows(0, 5, scale: TreeLayoutScale.lengths, layers: const []);
      final TreeConnector root = page.connectors.firstWhere((c) => c.node == 0);
      expect((root.topY, root.bottomY), (0.5, 3.0));
    });

    test('Folds clades into one row', () async {
      final MemoryTreeSource source = _simple();
      expect(source.toggleFold(1), isTrue);
      expect(source.rowCount, 4);
      expect(source.nodeInfo(2)!.row, isNull);
      expect(source.reveal(2), 0);
      expect(source.toggleFold(2), isFalse);
      expect(await source.subtreeNewick(1), '(Taxon_A:0.12,Taxon_B:0.34);');
    });
  });

  group('Multiple selection and clade marks', () {
    test('Adding and taking out nodes keeps the cursor on the last', () {
      final TreeViewController c = TreeViewController(_simple());
      expect(c.selectedNodes, isEmpty);
      c.toggleSelected(2);
      expect(c.selectedNodes, [2]);
      c.toggleSelected(5);
      c.toggleSelected(6);
      expect(c.selectedNodes, [2, 5, 6]);
      expect(c.cursor, 6);
      expect(c.isNodeSelected(5), isTrue);
      // Taking out the cursor moves it back to the last node picked.
      c.toggleSelected(6);
      expect(c.selectedNodes, [2, 5]);
      expect(c.cursor, 5);
      c.toggleSelected(2);
      expect(c.selectionCount, 1);
      // A plain select keeps one node.
      c.toggleSelected(3);
      c.select(7);
      expect(c.selectedNodes, [7]);
      c.toggleSelected(7);
      expect(c.isSelected, isFalse);
      expect(c.selectedNodes, isEmpty);
    });

    test('Clearing drops every selected node', () {
      final TreeViewController c = TreeViewController(_simple())
        ..select(2)
        ..toggleSelected(5);
      c.clearSelection();
      expect(c.selectedNodes, isEmpty);
      c.toggleSelected(3);
      expect(c.selectedNodes, [3]);
    });

    test('Marks highlight, box, and label the selected clades', () {
      final TreeViewController c = TreeViewController(_simple());
      int changes = 0;
      c.addListener(() => changes++);
      expect(
          c.markSelection(_spec(TreeMarkStyle.box)), 'Select a branch first');
      c
        ..select(1)
        ..toggleSelected(4);
      final int version = c.layoutVersion;
      expect(c.markSelection(_spec(TreeMarkStyle.branches)), isNull);
      expect(c.layoutVersion, greaterThan(version));
      final List<TreeCladeMark> marks = c.cladeMarks;
      expect(marks.map((m) => m.node), [1, 4]);
      // The highlight colors the clade and its stem.
      expect(marks.first.nodes, containsAll([1, 2, 3]));
      expect((marks.first.topY, marks.first.bottomY), (0.0, 1.0));
      expect(c.selectionHasMarks, isTrue);

      // A box replaces the branch highlight; a label sits beside it.
      c.select(1);
      c.markSelection(TreeMarkSpec(
        style: TreeMarkStyle.box,
        color: 0xFFD95F02,
        label: '',
        reach: TreeBoxReach.tips,
        radius: 40,
        align: TreeLabelAlign.center,
        alignTo: TreeMarkAlign.clade,
      ));
      c.markSelection(_spec(TreeMarkStyle.label, label: '  Clade A '));
      final List<TreeCladeMark> one =
          c.cladeMarks.where((m) => m.node == 1).toList();
      expect(one.map((m) => m.style), [TreeMarkStyle.box, TreeMarkStyle.label]);
      expect((one.first.reach, one.first.radius), (TreeBoxReach.tips, 40));
      // Taxon_B's branch is the longer one.
      expect(one.first.tipsX, closeTo(0.56 + 0.34, 1e-9));
      expect(one.last.label, 'Clade A');

      expect(c.removeSelectionMarks(), 2);
      expect(c.cladeMarks.map((m) => m.node), [4]);
      c.clearCladeMarks();
      expect(c.hasCladeMarks, isFalse);
      expect(changes, greaterThan(0));
    });

    test('Marks are edited in place', () {
      final TreeViewController c = TreeViewController(_simple())..select(1);
      c.markSelection(_spec(TreeMarkStyle.label, label: 'Old'));
      c.markSelection(_spec(TreeMarkStyle.box));
      final List<TreeMarkEntry> entries = c.selectionMarks;
      expect(entries.map((e) => e.spec.style),
          [TreeMarkStyle.label, TreeMarkStyle.box]);
      expect(entries.first.tips, 2);
      final int version = c.layoutVersion;
      // Another style is refused.
      expect(
          c.updateMark(entries.first.index, _spec(TreeMarkStyle.box)), isFalse);
      expect(
        c.updateMark(
          entries.first.index,
          _spec(
            TreeMarkStyle.label,
            label: ' New ',
            alignTo: TreeMarkAlign.tree,
          ),
        ),
        isTrue,
      );
      expect(c.layoutVersion, greaterThan(version));
      final TreeCladeMark label =
          c.cladeMarks.firstWhere((m) => m.style == TreeMarkStyle.label);
      expect((label.label, label.alignTo), ('New', TreeMarkAlign.tree));
      expect(label.nameTips.map((n) => n.label), ['Taxon_A', 'Taxon_B']);
      expect(c.tipNameFrontier, isNotEmpty);
      c.clearSelection();
      expect(c.selectionMarks, isEmpty);
    });

    test('One label bar spans every selected clade', () {
      final TreeViewController c = TreeViewController(_simple())
        ..select(2)
        ..toggleSelected(6);
      c.markSelection(
        _spec(TreeMarkStyle.label, label: 'Both', align: TreeLabelAlign.top),
      );
      final List<TreeCladeMark> marks = c.cladeMarks;
      expect(marks, hasLength(1));
      expect((marks.single.topY, marks.single.bottomY), (0.0, 3.0));
      expect(marks.single.align, TreeLabelAlign.top);
      // One of the tips alone does not hold the whole label.
      c.select(2);
      expect(c.selectionHasMarks, isFalse);
      expect(c.removeSelectionMarks(), 0);
      c
        ..select(2)
        ..toggleSelected(6);
      expect(c.selectionHasMarks, isTrue);
      expect(c.removeSelectionMarks(), 1);
    });

    test('Nested clade labels stack outward', () {
      final TreeViewController c = TreeViewController(_simple())..select(1);
      c.markSelection(_spec(TreeMarkStyle.label, label: 'Inner'));
      c.select(0);
      c.markSelection(_spec(TreeMarkStyle.label, label: 'All'));
      c.select(4);
      c.markSelection(_spec(TreeMarkStyle.label, label: 'Other'));
      final Map<String, int> columns = {
        for (final TreeCladeMark m in c.cladeMarks) m.label: m.column,
      };
      expect(columns, {'Inner': 0, 'All': 1, 'Other': 0});
    });
  });

  group('TreeViewController', () {
    test('Moves between rows, parents, and children', () {
      final TreeViewController c = TreeViewController(_simple());
      // Trees open with nothing selected; the first move selects the cursor.
      expect(c.isSelected, isFalse);
      c.moveRow(1);
      expect(c.isSelected, isTrue);
      expect(_label(c), 'Taxon_A');
      c.moveRow(1);
      expect(_label(c), 'Taxon_B');
      c.moveRow(10);
      expect(_label(c), 'Taxon_E');
      c.goParent();
      expect(_label(c), 'Primates');
      c.goChild();
      expect(_label(c), 'Taxon_C');
      c.dispose();
    });

    test('Folds the parent of a tip and opens it again', () {
      final TreeViewController c = TreeViewController(_simple());
      final int version = c.layoutVersion;
      c.toggleFold();
      expect(c.cursor, 1);
      expect(c.rowCount, 4);
      expect(c.layoutVersion, greaterThan(version));
      c.goChild();
      expect(c.rowCount, 5);
      c.toggleFold();
      c.unfoldAll();
      expect(c.rowCount, 5);
      c.dispose();
    });

    test('Folds and unfolds the selected clades', () {
      final TreeViewController c = TreeViewController(_simple());
      expect(c.canFoldSelection, isFalse);
      // A tip has nothing to fold.
      c.select(2);
      expect(c.canFoldSelection, isFalse);
      c.toggleSelectionFold();
      expect(c.rowCount, 5);
      // Every selected clade folds, then unfolds; one already folded stays.
      c.toggleFold(1);
      c.toggleSelected(4);
      expect(c.isSelectionFolded, isFalse);
      c.toggleSelectionFold();
      expect(c.rowCount, 2);
      expect(c.isSelectionFolded, isTrue);
      expect(c.selectedNodes, [1, 4]);
      c.toggleSelectionFold();
      expect(c.rowCount, 5);
      // Nodes hidden by the fold leave the selection.
      c.select(4);
      c.toggleSelected(6);
      c.toggleSelectionFold();
      expect(c.rowCount, 3);
      expect(c.selectedNodes, [4]);
      c.dispose();
    });

    test('Finds tips, unfolding clades that hide them', () async {
      final TreeViewController c = TreeViewController(_simple());
      c.toggleFold(5);
      expect(c.rowCount, 3);
      expect(await c.findNext('taxon_d'), 1);
      expect(_label(c), 'Taxon_D');
      expect(c.rowCount, 5);
      expect(await c.findNext('taxon'), 5);
      expect(_label(c), 'Taxon_E');
      expect(await c.findNext('taxon', forward: false), 5);
      expect(_label(c), 'Taxon_D');
      expect(await c.findNext('none'), 0);
      c.dispose();
    });

    test('Changes scale, zoom, layers, and branch colors', () async {
      final TreeViewController c = TreeViewController(_simple());
      expect(c.scale, TreeLayoutScale.lengths);
      // Memory trees have no node heights.
      c.setScale(TreeLayoutScale.heights);
      expect(c.scale, TreeLayoutScale.lengths);
      c.setScale(TreeLayoutScale.cladogram);
      expect(c.cladogram, isTrue);
      expect(c.xRange, (0.0, 2.0));
      c.zoomBy(1);
      expect(c.zoom, 2);
      c.zoomBy(-5);
      expect(c.zoom, 1);
      c.setZoom(1000, anchorX: 40);
      expect(c.zoom, treeZoomMax);
      expect(c.zoomAnchorX, 40);
      c.fit();
      expect(c.zoom, treeZoomMin);
      c.toggleLayer(1);
      expect(c.visibleLayers, {0, 1});
      await c.setColorLayer(0);
      expect(c.colorBy!.min, 85);
      await c.setColorLayer(null);
      expect(c.colorBy, isNull);
      c.dispose();
    });

    test('Edits tip names until reset', () async {
      final MemoryTreeSource source = _simple();
      final TreeViewController c = TreeViewController(source);
      expect(c.selectedTipFileName, isNull);
      c.select(2);
      expect(c.selectedTipFileName, 'Taxon_A');
      expect(c.hasUnsavedChanges, isFalse);
      expect(c.setTipName(2, '  Rattus rattus '), isTrue);
      expect(_label(c), 'Rattus rattus');
      expect(c.selectedTipFileName, 'Taxon_A');
      expect(c.hasUnsavedChanges, isTrue);
      expect(await source.findTips('rattus'), [2]);
      expect(await source.subtreeNewick(1), contains('Rattus rattus'));
      expect(source.editedTipCount, 1);
      // The file's name, or an empty one, removes the edit.
      c.setTipName(2, 'Taxon_A');
      expect(source.editedTipCount, 0);
      c.setTipName(2, 'X');
      c.setTipName(2, '');
      expect(_label(c), 'Taxon_A');
      // Clades and the root have no tip name to edit.
      expect(c.setTipName(4, 'Apes'), isFalse);
      expect(c.setTipName(0, 'Root'), isFalse);
      c.dispose();
    });

    test('Saving over the file clears unsaved changes', () async {
      final MemoryTreeSource source = _simple();
      final TreeViewController c = TreeViewController(source);
      c.setTipName(3, 'Mus');
      final String copy = p.join('out', 'copy.nwk');
      expect(
        await c.save(copy, TreeSaveFormat.newick,
            allTrees: false, isOverwrite: false),
        isNull,
      );
      expect(source.saved[copy], contains('Mus'));
      expect(c.hasUnsavedChanges, isTrue);
      expect(
        await c.save('simple.nwk', TreeSaveFormat.newick,
            allTrees: true, isOverwrite: true),
        isNull,
      );
      expect(c.hasUnsavedChanges, isFalse);
      // Memory trees only save as Newick.
      expect(
        await c.save('simple.nex', TreeSaveFormat.nexus,
            allTrees: true, isOverwrite: false),
        isNotNull,
      );
      c.rotate();
      c.select(1);
      c.rotate();
      expect(c.hasUnsavedChanges, isTrue);
      c.dispose();
    });

    test('Scale bar text adds the unit', () {
      expect(treeScaleBarText(0.05, 2, ''), '0.05');
      expect(treeScaleBarText(0.05, 2, ' subs/site '), '0.05 subs/site');
      expect(treeScaleBarText(10, 0, 'Ma'), '10 Ma');
    });
  });

  group('Scales and node bars', () {
    test('Time trees open on node heights with age bars', () {
      final TreeViewController c = TreeViewController(_TimeTreeSource());
      expect(c.scale, TreeLayoutScale.heights);
      // The age bars reach past the root.
      expect(c.xRange, (-0.2, 0.9));
      expect(c.ageAt(0.9), 0);
      expect(c.barLayer, 3);
      final int layout = c.layoutVersion;
      c.setBarLayer(null);
      expect(c.barLayer, isNull);
      expect(c.layoutVersion, layout);
      c.setScale(TreeLayoutScale.lengths);
      expect(c.scale, TreeLayoutScale.lengths);
      c.dispose();
    });

    test('Marks node support with preset and custom cutoffs', () async {
      final TreeViewController c = TreeViewController(_simple());
      Future<Map<int, TreeSupportClass?>> classes() async {
        final TreeRowPage page = await c.source.rows(
          0,
          10,
          scale: c.scale,
          layers: const [],
        );
        return {for (final TreeNodeMark m in page.marks) m.node: m.support};
      }

      expect(await classes(), isEmpty);
      final int layout = c.layoutVersion;
      c.setSupportSymbols(TreeSupportPreset.bootstrap);
      expect(c.layoutVersion, layout + 1);
      expect(await classes(), {
        1: TreeSupportClass.strong,
        4: TreeSupportClass.strong,
      });
      c.setSupportSymbols(TreeSupportPreset.ufBoot);
      expect(await classes(), {
        1: TreeSupportClass.strong,
        4: TreeSupportClass.weak,
      });
      expect(c.supportInfo().strongText, '≥95');
      expect(c.supportInfo().weakText, '70–95');
      // Crossed cutoffs keep the last ones.
      c.setSupportSymbols(TreeSupportPreset.custom, weak: 90, strong: 80);
      expect(c.supportPreset, TreeSupportPreset.ufBoot);
      c.setSupportSymbols(TreeSupportPreset.custom, weak: 90, strong: 99);
      expect(await classes(), {1: TreeSupportClass.weak});
      final List<TreeShapePoint> points = await c.source.shapeLayout(
        TreeShapeKind.circular,
        c.scale,
        360,
      );
      expect(points.where((p) => p.support != null).length, 1);
      c.setSupportSymbols(null);
      expect(await classes(), isEmpty);
      c.dispose();
    });

    test('Support cutoffs follow the scale of the values', () {
      final MemoryTreeSource source = MemoryTreeSource(const [
        MemoryTreeNode(),
        MemoryTreeNode(parent: 0, support: 0.99),
        MemoryTreeNode(parent: 1, label: 'A'),
        MemoryTreeNode(parent: 1, label: 'B'),
        MemoryTreeNode(parent: 0, label: 'C'),
      ]);
      final TreeSupportInfo info =
          source.supportInfo(TreeSupportPreset.bootstrap);
      expect(info.isFraction, isTrue);
      expect((info.weak, info.strong), (0.5, 0.7));
      expect(info.hasSupport, isTrue);
    });

    test('Other trees open on lengths, or a cladogram without them', () {
      final TreeSummary simple = _simple().summary;
      expect(defaultTreeScale(simple), TreeLayoutScale.lengths);
      expect(defaultBarLayer(simple), isNull);
      expect(canUseScale(simple, TreeLayoutScale.heights), isFalse);
      final TreeSummary noLengths = MemoryTreeSource(const [
        MemoryTreeNode(),
        MemoryTreeNode(parent: 0, label: 'A'),
        MemoryTreeNode(parent: 0, label: 'B'),
      ]).summary;
      expect(defaultTreeScale(noLengths), TreeLayoutScale.cladogram);
    });
  });

  group('Style', () {
    test('Keeps support value names and the custom value', () {
      const TreeViewStyle style = TreeViewStyle(
        supportNames: ['alrt', 'uf'],
        supportPart: 1,
      );
      final TreeViewStyle next = style.copyWith(rowHeight: 30);
      expect(next.supportNames, ['alrt', 'uf']);
      expect(next.supportPart, 1);
      expect(next.copyWith(supportPart: () => null).supportPart, isNull);
      expect(next.copyWith(supportNames: const []).supportNames, isEmpty);
    });

    test('Keeps node support and legend settings', () {
      const TreeViewStyle style = TreeViewStyle(
        supportPreset: TreeSupportPreset.posterior,
        nodeShape: TreeNodeShape.diamond,
        showLegend: true,
      );
      final TreeViewStyle next = style.copyWith(rowHeight: 30);
      expect(next.supportPreset, TreeSupportPreset.posterior);
      expect(next.nodeShape, TreeNodeShape.diamond);
      expect(next.showLegend, isTrue);
      expect(next.copyWith(supportPreset: () => null).supportPreset, isNull);
      expect(
        next.copyWith(legendCorner: TreeLegendCorner.topRight).legendCorner,
        TreeLegendCorner.topRight,
      );
    });

    test('Keeps row height in range and steps it', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final TreeViewStyleNotifier notifier =
          container.read(treeViewStyleProvider.notifier);
      expect(container.read(treeViewStyleProvider).rowHeight, 20);
      notifier.stepRowHeight(2);
      expect(container.read(treeViewStyleProvider).rowHeight, 28);
      notifier.setRowHeight(500);
      expect(container.read(treeViewStyleProvider).rowHeight, treeRowHeightMax);
      // Fitting long trees may go below the usual minimum, to the floor.
      notifier.setRowHeight(0);
      expect(
        container.read(treeViewStyleProvider).rowHeight,
        treeRowHeightFloor,
      );
      const TreeViewStyle style = TreeViewStyle(labelDecimals: 2);
      expect(style.copyWith().labelDecimals, 2);
      expect(style.copyWith(labelDecimals: () => null).labelDecimals, isNull);
    });

    test('Tip name settings carry into the tip format', () {
      const TreeViewStyle style = TreeViewStyle();
      expect(style.tipFormat.italic, TreeItalicRule.off);
      final TreeViewStyle styled = style.copyWith(
        tipFontSize: () => 100,
        tipFind: 'Taxon',
        tipRegex: true,
        tipSpaces: true,
        italicRule: TreeItalicRule.firstWords,
        italicWords: 0,
      );
      expect(styled.tipFontSize, treeTipFontMax);
      expect(styled.italicWords, 1);
      expect(styled.tipFormat.find, 'Taxon');
      expect(styled.tipFormat.isRegex, isTrue);
      expect(styled.copyWith(tipFontSize: () => null).tipFontSize, isNull);
      // Unchanged settings make an equal format, so the tree is not
      // reformatted.
      expect(styled.copyWith(boldTips: true).tipFormat, styled.tipFormat);

      final TreeViewController c = TreeViewController(_simple());
      expect(c.source.tipSpans('Taxon_A').single.text, 'Taxon_A');
      expect(c.setTipFormat(styled.tipFormat), isNull);
      expect(c.source.tipSpans('Taxon_A').single.text, 'Taxon A');
      expect(c.source.tipSpans(''), isEmpty);
      expect(
        c.source.tipFormatError(style
            .copyWith(
              tipFind: '(',
              tipRegex: true,
            )
            .tipFormat),
        isNotNull,
      );
      // Names line up after the farthest tip.
      expect(c.tipX, closeTo(0.9, 1e-9));
      c.dispose();
    });

    test('Rows take the styled height', () {
      final TreeViewController c = TreeViewController(_simple());
      final TreeGeometry geometry = TreeGeometry(
        controller: c,
        viewportWidth: 1000,
        nameWidth: 100,
        rowHeight: 40,
      );
      expect(geometry.height, 200);
      expect(geometry.rowCenter(1), 60);
      expect(geometry.yCenter(0.5), 40);
      // Room for the scale bar adds to the scrollable height.
      final TreeGeometry spaced = TreeGeometry(
        controller: c,
        viewportWidth: 1000,
        nameWidth: 100,
        rowHeight: 40,
        bottomSpace: 30,
      );
      expect(spaced.height, 230);
      // A scale bar at the top moves every row down.
      final TreeGeometry topped = TreeGeometry(
        controller: c,
        viewportWidth: 1000,
        nameWidth: 100,
        rowHeight: 40,
        topSpace: 30,
      );
      expect(topped.rowCenter(0), 50);
      expect(topped.rowAt(70), 1);
      c.dispose();
    });

    test('Values take the chosen decimals', () {
      final TreeViewController c = TreeViewController(_simple());
      c.setLabelDecimals(1);
      expect(
        treeNodeStatus(c.source.nodeInfo(4)),
        'Clade Primates · 3 tips · Support 85.0 · Lengths 0.4',
      );
      c.setLabelDecimals(null);
      expect(treeNodeStatus(c.source.nodeInfo(1)), contains('Support 98 '));
      c.dispose();
    });

    test('Scale bar length sits right, or centered above or below', () {
      const Size label = Size(20, 10);
      ({double lineY, Offset label}) at(TreeScaleBarLabel position) =>
          scaleBarLayout(
            left: 10,
            bottom: 100,
            pixels: 60,
            label: label,
            position: position,
          );
      final right = at(TreeScaleBarLabel.right);
      expect(right.label.dx, greaterThan(70));
      final above = at(TreeScaleBarLabel.above);
      // Centered: 10 + (60 - 20) / 2.
      expect(above.label.dx, 30);
      expect(above.label.dy + label.height, lessThan(above.lineY));
      final below = at(TreeScaleBarLabel.below);
      expect(below.label.dx, 30);
      expect(below.label.dy, greaterThan(below.lineY));
      expect(below.label.dy + label.height, lessThanOrEqualTo(100));
      expect(
        scaleBarSpace(
          const TreeViewStyle(showScaleBar: false),
          TreeCanvasStyle.of(SeguiTheme.lightTheme()),
          TextScaler.noScaling,
        ),
        0,
      );
    });

    test('Scale bar aligns left, center, or right in the view', () {
      const Size label = Size(20, 10);
      double left(TreeScaleBarAlign align, TreeScaleBarLabel position) =>
          scaleBarLeft(
            viewLeft: 100,
            viewWidth: 400,
            pixels: 60,
            label: label,
            style: TreeViewStyle(scaleBarAlign: align, scaleBarLabel: position),
          );
      const double inset = SeguiTreeLayout.inset;
      expect(
          left(TreeScaleBarAlign.left, TreeScaleBarLabel.right), 100 + inset);
      // Bar, gap, and length: 60 + 6 + 20 = 86 wide.
      expect(
        left(TreeScaleBarAlign.center, TreeScaleBarLabel.right),
        100 + (400 - 86) / 2,
      );
      expect(
        left(TreeScaleBarAlign.right, TreeScaleBarLabel.above),
        100 + 400 - inset - 60,
      );
    });

    test('Scale bar lengths show only the decimals they need', () {
      expect(treeLengthDecimals(0.25), 2);
      expect(treeLengthDecimals(2), 0);
      expect(treeLengthDecimals(0.1), 1);
    });

    test('Axis ticks count ages back from the tips', () {
      const TreeScaleMap scale = TreeScaleMap(min: 0, max: 3, width: 300);
      final List<(double, String)> ages = treeAxisTicks(scale, ageTop: 3);
      expect(ages.first, (3.0, '0'));
      expect(ages.last, (0.0, '3'));
      expect(treeAxisTicks(scale, decimals: 2).first.$2, '0.00');
    });
  });

  group('Width, ladder, and bars', () {
    test('Tree width stretches with the zoom and resets with Fit', () {
      final TreeViewController c = TreeViewController(_simple());
      TreeGeometry geometry() =>
          TreeGeometry(controller: c, viewportWidth: 1000, nameWidth: 100);
      final double fitted = geometry().treeWidth;
      c.stepWidth(2);
      expect(c.widthFactor, 1.5);
      c.zoomBy(1);
      expect(geometry().treeWidth, closeTo(fitted * 3, 1e-9));
      c.stepWidth(-10);
      expect(c.widthFactor, treeWidthMin);
      c.fit();
      expect((c.zoom, c.widthFactor), (treeZoomMin, 1.0));
      c.dispose();
    });

    test('Ladderize moves larger clades first and back', () {
      final TreeViewController c = TreeViewController(_simple());
      c.setLadder(TreeLadder.largerFirst);
      expect(c.source.nodeInfo(c.source.rowNode(0)!)!.label, 'Taxon_C');
      c.setLadder(TreeLadder.fileOrder);
      expect(c.source.nodeInfo(c.source.rowNode(0)!)!.label, 'Taxon_A');
      c.dispose();
    });

    test('Rotate flips clades and a ladder pick drops it', () {
      final TreeViewController c = TreeViewController(_simple());
      c.select(c.cursor);
      String? first() => c.source.nodeInfo(c.source.rowNode(0)!)!.label;
      expect(c.rotate(), 'Tips have no clades to rotate');
      c.select(0);
      final int version = c.layoutVersion;
      expect(c.rotate(), isNull);
      expect(first(), 'Taxon_C');
      expect(c.layoutVersion, greaterThan(version));
      // Picking the current order again still drops the rotation.
      c.setLadder(TreeLadder.fileOrder);
      expect(first(), 'Taxon_A');
      c.clearSelection();
      expect(c.rotate(), 'Select a node first');
      c.dispose();
    });

    test('Node bars widen the axis past the root', () {
      final TreeViewController c = TreeViewController(_TimeTreeSource());
      expect(c.xRange, (-0.2, 0.9));
      c.setBarLayer(null);
      expect(c.xRange, (0.0, 0.9));
      c.dispose();
    });

    test('Style keeps the opening angle in range', () {
      const TreeViewStyle style = TreeViewStyle();
      expect(style.shape, TreeViewShape.rectangular);
      expect(style.copyWith(openAngle: 5).openAngle, 30);
      expect(TreeViewShape.circular.isWhole, isTrue);
      expect(TreeViewShape.slanted.isWhole, isFalse);
    });
  });

  group('Rooting', () {
    test('Moves to the rooted node and reloads rows', () {
      final _RootingSource source = _RootingSource();
      final TreeViewController c = TreeViewController(source);
      c.select(c.cursor);
      c.moveRow(2);
      final int layout = c.layoutVersion;
      expect(c.root(TreeRootAction.branch), isNull);
      expect(source.calls, ['branch 5']);
      expect(c.cursor, 5);
      expect(c.rootVersion, 1);
      expect(c.layoutVersion, greaterThan(layout));
      expect(c.root(TreeRootAction.midpoint), isNull);
      expect(c.cursor, 0);
      c.dispose();
    });

    test('Returns the reason rooting failed', () {
      final TreeViewController c = TreeViewController(_simple());
      c.select(c.cursor);
      expect(c.root(TreeRootAction.branch), 'Rooting needs the Rust tree');
      expect(c.rootVersion, 0);
      c.dispose();
    });
  });

  group('Collapsing', () {
    test('Collapses, keeps the cursor, and follows the symbols', () {
      final _CollapsingSource source = _CollapsingSource();
      final TreeViewController c = TreeViewController(source);
      c.select(c.cursor);
      c.moveRow(2);
      final int layout = c.layoutVersion;
      expect(c.setCollapse(70), isNull);
      expect(source.calls, ['70.0 5']);
      expect(c.collapseCutoff, 70);
      expect(c.cursor, 0);
      expect(c.rootVersion, 1);
      expect(c.layoutVersion, greaterThan(layout));
      // A new value for the symbols collapses again.
      c.setSupportSymbols(TreeSupportPreset.ufBoot);
      expect(source.calls, ['70.0 5', '70.0 0']);
      expect(c.setCollapse(null), isNull);
      expect(c.collapseCutoff, isNull);
      c.dispose();
    });

    test('Returns the reason collapsing failed', () {
      final TreeViewController c = TreeViewController(_simple());
      expect(c.setCollapse(70), 'Collapsing needs the Rust tree');
      expect(c.collapseCutoff, isNull);
      c.dispose();
    });
  });

  group('TreeRowCache', () {
    test('Loads pages on request and drops them on reset', () async {
      final TreeRowCache cache = TreeRowCache(_simple());
      int notified = 0;
      cache.addListener(() => notified++);
      cache.reset(scale: TreeLayoutScale.lengths, layers: const []);
      expect(cache.pageAt(0), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(cache.pageAt(0)!.items, hasLength(5));
      cache.reset(scale: TreeLayoutScale.cladogram, layers: const []);
      expect(cache.pageAt(0), isNull);
      expect(notified, greaterThanOrEqualTo(3));
      cache.dispose();
    });
  });

  group('Whole shapes', () {
    const Size size = Size(600, 400);
    final TreeCanvasStyle style = TreeCanvasStyle.of(SeguiTheme.lightTheme());

    Future<TreeShapeFit> fitOf(
      TreeViewShape shape, {
      TreeViewStyle? viewStyle,
    }) async {
      final List<TreeShapePoint> points = await _simple().shapeLayout(
        shape == TreeViewShape.circular
            ? TreeShapeKind.circular
            : TreeShapeKind.unrooted,
        TreeLayoutScale.lengths,
        360,
      );
      return TreeShapeFit.withScaleBar(
        points: points,
        shape: shape,
        size: size,
        margin: 60,
        zoom: 1,
        pan: Offset.zero,
        viewStyle: viewStyle,
        style: style,
        textScaler: TextScaler.noScaling,
      );
    }

    test('Taps on a branch pick the node it leads to', () async {
      for (final TreeViewShape shape in [
        TreeViewShape.circular,
        TreeViewShape.unrooted,
      ]) {
        final TreeShapeFit fit = await fitOf(shape);
        // Taxon_B hangs off the clade at node 1, 0.34 long.
        final TreeShapePoint tip = fit.points.firstWhere((p) => p.node == 3);
        final TreeShapePoint parent = fit.points[tip.parent!];
        final Offset at = fit.toScreen(tip);
        final Offset start = switch (shape) {
          TreeViewShape.circular => fit.toScreenXY(0, 0) +
              Offset(math.cos(tip.angle), math.sin(tip.angle)) *
                  fit.toLength(parent.depth),
          _ => fit.toScreen(parent),
        };
        expect(fit.nodeAt((start + at) / 2), 3, reason: shape.name);
        expect(fit.nodeAt(const Offset(-200, -200)), isNull);
      }
    });

    test('Scale bar follows the shape', () async {
      const TreeViewStyle viewStyle = TreeViewStyle();
      final TreeShapeFit circular =
          await fitOf(TreeViewShape.circular, viewStyle: viewStyle);
      expect(circular.reserve.bottom, greaterThan(0));
      final ShapeScaleBar flat =
          circular.scaleBar(size, viewStyle, style, TextScaler.noScaling)!;
      expect(
          flat.end.dx - flat.start.dx,
          closeTo(
              double.parse(flat.label.plainText) * circular.depthPixels, 1e-6));

      // Above the tree, the room moves to the top.
      const TreeViewStyle above = TreeViewStyle(scaleBarTop: true);
      final TreeShapeFit onTop =
          await fitOf(TreeViewShape.unrooted, viewStyle: above);
      expect(onTop.reserve.top, greaterThan(0));
      expect(onTop.reserve.bottom, 0);
      // Without a scale bar, no room is kept.
      final TreeShapeFit none = await fitOf(TreeViewShape.circular);
      expect(none.reserve, EdgeInsets.zero);
    });
  });

  test('Name column fits the longest name, up to half the view', () {
    final TreeViewController c = TreeViewController(_simple());
    expect(c.summary.longestTip, 'Taxon_A');
    TreeGeometry geometry(double nameWidth) => TreeGeometry(
          controller: c,
          viewportWidth: 1000,
          nameWidth: nameWidth,
        );
    expect(geometry(80).namesWidth, 80);
    expect(geometry(80).treeWidth, 1000 - 80 - 24);
    expect(geometry(900).namesWidth, 500);
    c.zoomBy(1);
    expect(geometry(80).treeWidth, (1000 - 80 - 24) * 2);
    c.dispose();
  });

  test('Scale maps and ruler steps', () {
    const TreeScaleMap scale = TreeScaleMap(min: 0, max: 2, width: 100);
    expect(scale.toPixel(1), 50);
    expect(scale.toValue(25), 0.5);
    expect(niceStep(0.07), closeTo(0.1, 1e-12));
    expect(niceStep(0.3), closeTo(0.5, 1e-12));
    expect(niceStep(0), 1);
  });

  test('Status names clades and lists layer values', () {
    final MemoryTreeSource source = _simple();
    expect(treeNodeStatus(source.nodeInfo(2)), 'Taxon_A · Lengths 0.12');
    expect(
      treeNodeStatus(source.nodeInfo(4)),
      'Clade Primates · 3 tips · Support 85 · Lengths 0.4',
    );
    expect(treeNodeStatus(source.nodeInfo(0)), 'Root · 5 tips');
  });

  test('Overview y-axis titles read well', () {
    expect(treeAxisValue(31), '31');
    expect(treeAxisValue(2.5), '2.5');
    expect(treeAxisValue(0.43), '0.43');
    expect(treeAxisValue(0.0123), '0.012');
    final TreeOverviewPlot plot = TreeOverviewPlot(
      bars: Float64List(0),
      second: Float64List(0),
      lo: 0,
      hi: 1,
      note: '',
      yLabel: 'Lineages',
      yHi: 31,
      yLog: true,
      aligns: true,
    );
    expect(treeAxisTitle(plot), '31 Lineages, log');
  });

  group('TreeExplorer', () {
    Future<TreeViewData> pumpExplorer(
      WidgetTester tester, {
      TreeSource? source,
      Size size = const Size(1600, 1200),
      String? path,
      int? treeCount,
      ValueChanged<int>? onOpenTree,
      TreeDensityLoader? densityLoader,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final TreeViewData data = TreeViewData(source ?? _simple());
      bool showSidebar = false;
      SharedPreferences.setMockInitialValues({});
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingProvider.overrideWithValue(preferences),
            // The chart needs the native library, which tests do not load.
            timescaleChartProvider.overrideWith(_NoTimescaleChart.new),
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
                  onToggleSidebar: () =>
                      setState(() => showSidebar = !showSidebar),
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

    testWidgets('Shows the summary, layers, canvas, and status',
        (tester) async {
      await pumpExplorer(tester);
      expect(find.text('simple.nwk'), findsOneWidget);
      expect(find.text('5 tips'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Support'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Lengths'), findsOneWidget);
      expect(find.byType(TreeCanvas), findsOneWidget);
      // Nothing is selected on open, so the status shows the hint.
      expect(find.text(treeNodeStatus(null)), findsOneWidget);
      await selectCursor(tester);
      expect(find.text('Taxon_A · Lengths 0.12'), findsOneWidget);
    });

    testWidgets('Tree list tiles paint on a Material', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.byTooltip('Show tree list'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Tree 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Opening another tree keeps the view and tree list',
        (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      final Completer<TreeViewData> second = Completer();
      int index = 0;
      bool showSidebar = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingProvider.overrideWithValue(preferences),
            timescaleChartProvider.overrideWith(_NoTimescaleChart.new),
            treeDataProvider.overrideWith(
              (ref, args) => args.index == 0
                  ? Future.value(TreeViewData(_simple()))
                  : second.future,
            ),
          ],
          child: MaterialApp(
            theme: SeguiTheme.lightTheme(),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => TreeViewBody(
                  path: 'simple.nwk',
                  index: index,
                  treeCount: 2,
                  onOpenTree: (next) => setState(() => index = next),
                  showSidebar: showSidebar,
                  onToggleSidebar: () =>
                      setState(() => showSidebar = !showSidebar),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.widgetWithText(ListTile, 'Tree 2'));
      await tester.pump();
      // While the next tree loads, the current one stays on screen, and
      // the progress bar waits a second.
      expect(find.byType(TreeExplorer), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      // On top of the tree panel, not the toolbars.
      expect(
        tester.getTopLeft(find.byType(LinearProgressIndicator)),
        tester.getTopLeft(find.byType(TreeSidebar)),
      );

      second.complete(TreeViewData(_simple()));
      await tester.pump();
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(TreeSidebar), findsOneWidget);
    });

    testWidgets('Tapping away from the tree clears the selection',
        (tester) async {
      await pumpExplorer(tester);
      await selectCursor(tester);
      final TreeViewController controller =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      // Controls that act on the selection keep it.
      await tester.tap(find.byTooltip('Root'));
      await tester.pumpAndSettle();
      expect(controller.isSelected, isTrue);
      await tester.tap(find.text('Midpoint root'));
      await tester.pumpAndSettle();
      expect(controller.isSelected, isTrue);
      // The status bar is outside the tree, so a tap there clears it.
      await tester.tap(find.byType(TreeStatusBar));
      await tester.pump();
      expect(controller.isSelected, isFalse);
    });

    testWidgets('Keys move the cursor and fold clades', (tester) async {
      await pumpExplorer(tester);
      await selectCursor(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('Taxon_B · Lengths 0.34'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(
        find.text('Clade · 2 tips (folded) · Support 98 · Lengths 0.56'),
        findsOneWidget,
      );
    });

    testWidgets('Tapping a tip selects it; tapping a clade twice folds it',
        (tester) async {
      await pumpExplorer(tester);
      final Offset origin = tester.getTopLeft(find.byType(TreeCanvas));
      final double nameWidth =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).nameWidth;
      final double treeWidth =
          tester.getSize(find.byType(TreeCanvas)).width - nameWidth - 24;
      // Row 3 holds Taxon_D; its name sits far right of its branch.
      await tester.tapAt(origin + const Offset(1100, 3 * 20 + 10));
      await tester.pump();
      expect(find.text('Taxon_D · Lengths 0.2'), findsOneWidget);

      // Primates sits on the same row, 0.4 of the way across.
      final Offset primates =
          origin + Offset(12 + 0.4 / 0.9 * treeWidth, 3 * 20 + 10);
      await tester.tapAt(primates);
      await tester.pump();
      expect(
        find.text('Clade Primates · 3 tips · Support 85 · Lengths 0.4'),
        findsOneWidget,
      );
      await tester.tapAt(primates);
      await tester.pump();
      expect(find.textContaining('3 tips (folded)'), findsOneWidget);
    });

    testWidgets('Finding a tip moves to it and counts matches', (tester) async {
      await pumpExplorer(tester);
      await tester.enterText(find.byType(TextField), 'taxon_e');
      await tester.pump();
      await tester.pump();
      expect(find.text('Taxon_E · Lengths 0.3'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('Rulers start off and a scale bar sits below', (tester) async {
      await pumpExplorer(tester);
      expect(find.byType(TreeRuler), findsNothing);
      expect(
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)))
              .read(treeViewStyleProvider)
              .showScaleBar,
          isTrue);
      expect(find.byTooltip('Fit to window'), findsOneWidget);
      expect(find.text('1×'), findsOneWidget);
    });

    testWidgets('Root menu lists the rooting actions', (tester) async {
      await pumpExplorer(tester);
      await selectCursor(tester);
      await tester.tap(find.byTooltip('Root'));
      await tester.pumpAndSettle();
      expect(find.text('Root on selected branch'), findsOneWidget);
      expect(find.text('Midpoint root'), findsOneWidget);
      final MenuItemButton restore = tester.widget(
        find.widgetWithText(MenuItemButton, 'Restore original root'),
      );
      expect(restore.onPressed, isNull);
      // The memory tree cannot be rooted, so the reason shows.
      await tester.tap(find.text('Root on selected branch'));
      await tester.pumpAndSettle();
      expect(find.text('Rooting needs the Rust tree'), findsOneWidget);
    });

    testWidgets('Ctrl with the wheel zooms and Fit resets', (tester) async {
      await pumpExplorer(tester);
      // Below the last row, where the canvas is empty.
      final Offset center = tester.getCenter(find.byType(TreeCanvas));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, -200),
        ),
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(find.text('2.7×'), findsOneWidget);
      await tester.tap(find.byTooltip('Fit to window'));
      await tester.pump();
      expect(find.text('1×'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      expect(find.text('2×'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pump();
      expect(find.text('1×'), findsOneWidget);
    });

    testWidgets('Heights is off for trees without node heights',
        (tester) async {
      await pumpExplorer(tester);
      final SegmentedButton<TreeLayoutScale> scales =
          tester.widget(find.byType(SegmentedButton<TreeLayoutScale>));
      final ButtonSegment<TreeLayoutScale> heights = scales.segments
          .firstWhere((segment) => segment.value == TreeLayoutScale.heights);
      expect(heights.enabled, isFalse);
      // No interval layers, so no node bar picker.
      expect(find.text('Node bars'), findsNothing);
    });

    testWidgets('Time trees show heights, age rulers, and node bars',
        (tester) async {
      await pumpExplorer(tester, source: _TimeTreeSource());
      final SegmentedButton<TreeLayoutScale> scales =
          tester.widget(find.byType(SegmentedButton<TreeLayoutScale>));
      expect(scales.selected, {TreeLayoutScale.heights});
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      container.read(treeViewStyleProvider.notifier).update(
            container.read(treeViewStyleProvider).copyWith(showTopRuler: true),
          );
      await tester.pumpAndSettle();
      expect(find.byType(TreeRuler), findsOneWidget);
      expect(find.text('Node bars'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tree-node-bars')),
          matching: find.text('height_95%_HPD'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Taller rows keep taps on the right tip', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      container.read(treeViewStyleProvider.notifier).setRowHeight(40);
      await tester.pump();
      final Offset origin = tester.getTopLeft(find.byType(TreeCanvas));
      // Row 3 holds Taxon_D, now 40 px per row.
      await tester.tapAt(origin + const Offset(1100, 3 * 40 + 20));
      await tester.pump();
      expect(find.text('Taxon_D · Lengths 0.2'), findsOneWidget);
      // Five rows fit the canvas many times over, so rows reach the cap.
      await tester.tap(find.byTooltip('Size'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fit all tips'));
      await tester.pump();
      expect(container.read(treeViewStyleProvider).rowHeight, treeRowHeightMax);
      container.read(treeViewStyleProvider.notifier).setRowHeight(20);
    });

    testWidgets('Style panel styles and renames tip names', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      TreeViewStyle style() => container.read(treeViewStyleProvider);
      await tester.tap(find.byTooltip('Labels'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeTipNameSettings), findsOneWidget);
      // Italics and renaming each have their own regex wording.
      expect(find.widgetWithText(ChoiceChip, 'Custom'), findsOneWidget);
      expect(find.text('Rename tips'), findsOneWidget);
      await tester.tap(find.text('Bold'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tree-align-tips')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('_ as space'));
      await tester.pumpAndSettle();
      expect(style().boldTips, isTrue);
      expect(style().alignTips, isTrue);
      expect(style().tipSpaces, isTrue);
      await tester.tap(find.text('Genus species'));
      await tester.pumpAndSettle();
      expect(style().italicRule, TreeItalicRule.genusSpecies);
      await tester.tap(find.text('First words'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More words'));
      await tester.pumpAndSettle();
      expect(style().italicWords, 3);

      Future<void> rename(String from, String to) async {
        await tester.enterText(
          find.byKey(const ValueKey('tree-tip-find')),
          from,
        );
        await tester.enterText(
          find.byKey(const ValueKey('tree-tip-replace')),
          to,
        );
        await tester.pump();
        await tester.ensureVisible(
          find.byKey(const ValueKey('tree-tip-rename')),
        );
        await tester.tap(find.byKey(const ValueKey('tree-tip-rename')));
        await tester.pumpAndSettle();
      }

      final ViewerLinkedText hint = tester.widget(
        find.widgetWithText(
            ViewerLinkedText, 'Support plain text and Rust regex.'),
      );
      expect(hint.link, 'Rust regex');
      expect(hint.onLink, isNotNull);

      // Typing alone renames nothing.
      await tester.enterText(
        find.byKey(const ValueKey('tree-tip-find')),
        '-',
      );
      await tester.pump();
      expect(style().tipFind, isEmpty);
      await rename('-', ' ');
      expect(style().tipFind, '-');
      expect(style().tipReplace, ' ');
      expect(style().tipRegex, isFalse);
      await rename(r'(\w+)_', r'$1 ');
      expect(style().tipRegex, isTrue);
      expect(style().tipAllMatches, isTrue);
      // Not a valid regex: found as written.
      await rename('(', '');
      expect(style().tipFind, '(');
      expect(style().tipRegex, isFalse);
      expect(find.text('Invalid regex'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('tree-tip-reset')));
      await tester.pumpAndSettle();
      expect(style().tipFind, isEmpty);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('tree-tip-find')))
            .controller!
            .text,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      container.read(treeViewStyleProvider.notifier).update(
            const TreeViewStyle(),
          );
    });

    testWidgets('Style panel turns on node symbols and the legend',
        (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      TreeViewStyle style() => container.read(treeViewStyleProvider);
      await tester.tap(find.byTooltip('Support'));
      await tester.pumpAndSettle();
      expect(find.text('Node support'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('tree-support-symbols')),
      );
      await tester.tap(find.byKey(const ValueKey('tree-support-symbols')));
      await tester.pumpAndSettle();
      expect(style().supportPreset, TreeSupportPreset.bootstrap);
      await tester.tap(find.widgetWithText(ChoiceChip, 'UFboot'));
      await tester.pumpAndSettle();
      expect(style().supportPreset, TreeSupportPreset.ufBoot);
      // Custom cutoffs start from the preset's.
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();
      expect((style().supportWeak, style().supportStrong), (70.0, 95.0));
      await tester.tap(find.byTooltip('Lower').first);
      await tester.pumpAndSettle();
      expect(style().supportWeak, 65);
      await tester.ensureVisible(find.byKey(const ValueKey('tree-legend')));
      await tester.tap(find.byKey(const ValueKey('tree-legend')));
      await tester.pumpAndSettle();
      expect(style().showLegend, isTrue);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('tree-legend-symbols')),
        findsOneWidget,
      );
      expect(find.text('≥95'), findsOneWidget);
      expect(find.text('65–95'), findsOneWidget);
      expect(find.byKey(const ValueKey('tree-legend-colors')), findsNothing);
      final TreeViewController controller =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      await controller.setColorLayer(1);
      await tester.pump();
      expect(find.byKey(const ValueKey('tree-legend-colors')), findsOneWidget);

      // Whole-tree shapes keep the legend.
      container.read(treeViewStyleProvider.notifier).update(
            style().copyWith(shape: TreeViewShape.circular),
          );
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('tree-legend-symbols')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      container.read(treeViewStyleProvider.notifier).update(
            const TreeViewStyle(),
          );
    });

    testWidgets('Style panel names the values of IQ-TREE labels',
        (tester) async {
      await pumpExplorer(tester, source: _IqtreeSource());
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      TreeViewStyle style() => container.read(treeViewStyleProvider);
      // Both values show from the start.
      expect(find.widgetWithText(FilterChip, 'SH-aLRT'), findsOneWidget);
      final TreeViewController controller =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      expect(controller.visibleLayers, {0, 1});

      await tester.tap(find.byTooltip('Support'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('tree-support-symbols')),
      );
      await tester.tap(find.byKey(const ValueKey('tree-support-symbols')));
      await tester.pumpAndSettle();
      expect(find.text('Value names'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('tree-support-name-0')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('tree-support-name-0')),
        'alrt',
      );
      await tester.pumpAndSettle();
      expect(style().supportNames, ['alrt', 'UFboot']);
      expect(controller.layers.first, 'alrt');

      // Custom cutoffs start on the value the preset read.
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();
      expect(style().supportPart, 1);
      expect(find.byKey(const ValueKey('tree-support-part')), findsOneWidget);

      await tester.ensureVisible(find.text('Reset'));
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(style().supportNames, isEmpty);
      expect(controller.layers.first, 'SH-aLRT');
      expect(tester.takeException(), isNull);
      container.read(treeViewStyleProvider.notifier).update(
            const TreeViewStyle(),
          );
    });

    testWidgets('Legend shows the node bars of time trees', (tester) async {
      await pumpExplorer(tester, source: _TimeTreeSource());
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      container.read(treeViewStyleProvider.notifier).update(
            const TreeViewStyle(showLegend: true),
          );
      await tester.pump();
      expect(find.byKey(const ValueKey('tree-legend-bars')), findsOneWidget);
      expect(find.byKey(const ValueKey('tree-legend-symbols')), findsNothing);
      container.read(treeViewStyleProvider.notifier).update(
            const TreeViewStyle(),
          );
    });

    testWidgets('Style panel collapses weak branches', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.byTooltip('Support'));
      await tester.pumpAndSettle();
      final Finder collapse = find.byKey(const ValueKey('tree-collapse'));
      await tester.ensureVisible(collapse);
      await tester.pumpAndSettle();
      // The memory tree cannot collapse, so the reason shows.
      await tester.tap(collapse);
      await tester.pumpAndSettle();
      expect(find.text('Collapsing needs the Rust tree'), findsOneWidget);
      expect(find.text('Collapse below'), findsNothing);
    });

    testWidgets('Style panel sets the axis to a scale bar', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      await tester.tap(find.byTooltip('Branches'));
      await tester.pumpAndSettle();
      expect(find.text('Branches'), findsWidgets);
      // The memory tree has no intervals, so no bar settings.
      expect(
        find.descendant(
          of: find.byType(TreeStylePanel),
          matching: find.text('Node bars'),
        ),
        findsNothing,
      );
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Axis'));
      await tester.pumpAndSettle();
      // The scale bar starts on, with its options; they hide with the bar.
      expect(container.read(treeViewStyleProvider).showScaleBar, isTrue);
      expect(find.text('End marks'), findsOneWidget);
      final Finder scaleBar = find.widgetWithText(FilterChip, 'Scale bar');
      await tester.ensureVisible(scaleBar);
      await tester.pumpAndSettle();
      await tester.tap(scaleBar);
      await tester.pumpAndSettle();
      expect(find.text('End marks'), findsNothing);
      await tester.tap(scaleBar);
      await tester.pumpAndSettle();
      expect(find.text('End marks'), findsOneWidget);
      // Both rulers and the scale bar show together.
      await tester.tap(find.text('Top ruler'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bottom ruler'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeRuler), findsNWidgets(2));
      await tester.ensureVisible(find.text('Above'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Above'));
      await tester.pumpAndSettle();
      expect(
        container.read(treeViewStyleProvider).scaleBarLabel,
        TreeScaleBarLabel.above,
      );
      expect(const TreeViewStyle().scaleBarLabel, TreeScaleBarLabel.below);
      // End marks start off.
      expect(container.read(treeViewStyleProvider).scaleBarEnds, isFalse);
      await tester.tap(find.text('End marks'));
      await tester.pumpAndSettle();
      expect(container.read(treeViewStyleProvider).scaleBarEnds, isTrue);
      // A set length, then back to a picked one.
      await tester.enterText(
        find.byKey(const ValueKey('tree-scale-bar-length')),
        '0.25',
      );
      await tester.pump();
      expect(container.read(treeViewStyleProvider).scaleBarLength, 0.25);
      await tester.enterText(
        find.byKey(const ValueKey('tree-scale-bar-length')),
        '-1',
      );
      await tester.pump();
      expect(find.text('Above 0'), findsOneWidget);
      expect(container.read(treeViewStyleProvider).scaleBarLength, 0.25);
      await tester.ensureVisible(find.byTooltip('Auto length'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Auto length'));
      await tester.pump();
      expect(container.read(treeViewStyleProvider).scaleBarLength, isNull);
      await tester.tap(find.text('Top'));
      await tester.pumpAndSettle();
      // The bar starts centered below the tree, with its length below it.
      expect(container.read(treeViewStyleProvider).scaleBarAlign,
          TreeScaleBarAlign.center);
      await tester.tap(find.text('Left'));
      await tester.pumpAndSettle();
      final TreeViewStyle placed = container.read(treeViewStyleProvider);
      expect(placed.scaleBarTop, isTrue);
      expect(placed.scaleBarAlign, TreeScaleBarAlign.left);
      await tester.tap(find.text('Top ruler'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bottom ruler'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeRuler), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Labels'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('More Value decimals'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More Value decimals'));
      await tester.pumpAndSettle();
      expect(container.read(treeViewStyleProvider).labelDecimals, 0);
    });

    testWidgets('Fit all tips leaves room for the scale bar', (tester) async {
      // A star of 60 tips, too many to reach the tallest rows.
      final MemoryTreeSource star = MemoryTreeSource([
        const MemoryTreeNode(),
        for (int i = 0; i < 60; i++)
          MemoryTreeNode(parent: 0, label: 'T$i', length: 1),
      ]);
      await pumpExplorer(tester, source: star);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      final TreeViewStyleNotifier notifier =
          container.read(treeViewStyleProvider.notifier);
      notifier.update(const TreeViewStyle(showScaleBar: true));
      await tester.pump();
      await tester.tap(find.byTooltip('Size'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fit all tips'));
      await tester.pump();
      final TreeViewStyle style = container.read(treeViewStyleProvider);
      final double space = scaleBarSpace(
        style,
        TreeCanvasStyle.of(SeguiTheme.lightTheme()),
        TextScaler.noScaling,
      );
      final double view = tester.getSize(find.byType(TreeCanvas)).height;
      expect(space, greaterThan(0));
      expect(style.rowHeight * 60, lessThanOrEqualTo(view - space + 1e-6));
      expect(style.rowHeight * 60, greaterThan(view - space - 60));
      notifier.update(const TreeViewStyle());
    });

    testWidgets('Shapes draw in rows or as a whole tree', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      final TreeViewStyleNotifier notifier =
          container.read(treeViewStyleProvider.notifier);
      notifier.update(const TreeViewStyle(shape: TreeViewShape.slanted));
      await tester.pump();
      expect(find.byType(TreeCanvas), findsOneWidget);
      expect(tester.takeException(), isNull);

      notifier.update(const TreeViewStyle(shape: TreeViewShape.circular));
      await tester.pumpAndSettle();
      expect(find.byType(TreeShapeView), findsOneWidget);
      expect(find.byType(TreeRuler), findsNothing);
      // Tapping a tip selects it.
      final TreeShapeView view = tester.widget(find.byType(TreeShapeView));
      final List<TreeShapePoint> points = await view.controller.source
          .shapeLayout(TreeShapeKind.circular, view.controller.scale, 360);
      final Size size = tester.getSize(find.byType(TreeShapeView));
      final TreeShapeFit fit = TreeShapeFit(
        points: points,
        shape: TreeViewShape.circular,
        size: size,
        margin: view.nameWidth,
        zoom: 1,
        pan: Offset.zero,
      );
      final TreeShapePoint tip = points.firstWhere((p) => p.node == 6);
      await tester.tapAt(
        tester.getTopLeft(find.byType(TreeShapeView)) + fit.toScreen(tip),
      );
      await tester.pump();
      expect(find.text('Taxon_D · Lengths 0.2'), findsOneWidget);
      notifier.update(const TreeViewStyle());
      await tester.pumpAndSettle();
    });

    testWidgets('Big trees ask to fold clades for whole shapes',
        (tester) async {
      await pumpExplorer(tester, source: _HugeSource());
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      container
          .read(treeViewStyleProvider.notifier)
          .update(const TreeViewStyle(shape: TreeViewShape.unrooted));
      await tester.pumpAndSettle();
      expect(find.text('Fold clades to draw this shape'), findsOneWidget);
      await tester.tap(find.text('Show rectangular tree'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeCanvas), findsOneWidget);
    });

    testWidgets('The header fits a phone screen', (tester) async {
      // Layout overflows fail the test.
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      expect(find.byType(TreePhoneHeader), findsOneWidget);
      // Style and find sit in the header.
      expect(
        find.descendant(
          of: find.byType(TreePhoneHeader),
          matching: find.byType(TreeStyleMenu),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Find tip'), findsOneWidget);
      // Style sits just before view settings.
      expect(
        tester.getTopRight(find.byType(TreeStyleMenu)).dx,
        lessThanOrEqualTo(
            tester.getTopLeft(find.byTooltip('View settings')).dx),
      );
      // The toolbar moves into a sheet.
      expect(find.byType(TreeToolbar), findsNothing);
      expect(find.byTooltip('View settings'), findsOneWidget);
      // Phones fold zoom in the status bar to one button.
      expect(find.byTooltip('Zoom out'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(TreeZoomToggle),
          matching: find.byType(TextButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(TreeStatusBar),
          matching: find.byTooltip('Zoom out'),
        ),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(find.byTooltip('Zoom out')).dy,
        greaterThanOrEqualTo(
          tester.getBottomLeft(find.byType(TreeCanvas)).dy,
        ),
      );
      await tester.tap(find.byTooltip('Hide zoom'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Zoom out'), findsNothing);
      // The overview sits apart from the controls, under its own label.
      expect(
        find.descendant(
          of: find.byType(TreeOverviewPanel),
          matching: find.byType(TreeOverview),
        ),
        findsOneWidget,
      );
      // Its label names the plot it shows.
      expect(
        find.descendant(
          of: find.byType(TreeOverviewPanel),
          matching: find.text('Root-to-tip'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('The phone overview folds away for a taller tree',
        (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      final double top = tester.getTopLeft(find.byType(TreeCanvas)).dy;
      await tester.tap(find.byTooltip('Hide overview'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeOverview), findsNothing);
      expect(tester.getTopLeft(find.byType(TreeCanvas)).dy, lessThan(top));
      await tester.tap(find.byTooltip('Show overview'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeOverview), findsOneWidget);
    });

    testWidgets('Phone sheets hold the settings and the tree list',
        (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('View settings'));
      await tester.pumpAndSettle();
      for (final String section in [
        'Scale',
        'Shape',
        'Clade order',
      ]) {
        expect(find.text(section), findsOneWidget);
      }
      // Style moved to the header.
      expect(find.text('Style'), findsNothing);
      // Selection has its own sheet.
      expect(find.byType(TreeSelectionList), findsNothing);
      // Bottom sheets close with a swipe, so they have no Done.
      expect(find.text('Done'), findsNothing);
      // The tree stays in view while finding, so find is not in the sheet.
      expect(find.byType(TreeFindField), findsNothing);
      await tester.tap(find.text('Cladogram'));
      await tester.pumpAndSettle();
      final TreeCanvas canvas = tester.widget(find.byType(TreeCanvas));
      expect(canvas.controller.scale, TreeLayoutScale.cladogram);
      final ProviderContainer styles =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      final Finder larger = find.text('Larger clades first');
      await tester.ensureVisible(larger);
      await tester.tap(larger);
      await tester.pumpAndSettle();
      expect(styles.read(treeViewStyleProvider).ladder, TreeLadder.largerFirst);

      // Color by and the overview list their choices as radio buttons.
      final Finder support = find.descendant(
        of: find.byType(SheetRadioChoice<int?>),
        matching: find.text('Support'),
      );
      await tester.ensureVisible(support);
      await tester.tap(support);
      await tester.pumpAndSettle();
      expect(canvas.controller.colorBy?.layer, isNotNull);
      final Finder lineages = find.descendant(
        of: find.byType(SheetRadioChoice<TreeOverviewKind>),
        matching: find.text('Lineages through time'),
      );
      await tester.ensureVisible(lineages);
      await tester.tap(lineages);
      await tester.pumpAndSettle();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      expect(
        container.read(treeViewStyleProvider).overview,
        TreeOverviewKind.lineages,
      );
      // Tall sheets reach the top, so close it as a swipe would.
      Navigator.of(tester.element(find.byType(TreeSettingsSheet))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Trees and clades'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Tree 1'), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'Tree 1'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeSidebar), findsNothing);
    });

    testWidgets('Phone sheet picks the shape from radio buttons',
        (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('View settings'));
      await tester.pumpAndSettle();
      final Finder circular = find.descendant(
        of: find.byType(SheetRadioChoice<TreeViewShape>),
        matching: find.text('Circular'),
      );
      await tester.ensureVisible(circular);
      await tester.tap(circular);
      await tester.pumpAndSettle();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      expect(
        container.read(treeViewStyleProvider).shape,
        TreeViewShape.circular,
      );
    });

    testWidgets('Overviews name their plot once', (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      final TreeViewStyle style = container.read(treeViewStyleProvider);
      container
          .read(treeViewStyleProvider.notifier)
          .update(style.copyWith(overview: TreeOverviewKind.lineages));
      await tester.pumpAndSettle();
      // The lineages note repeats the axis, so only the name shows.
      expect(find.text('Lineages through time'), findsOneWidget);
      expect(find.textContaining('test plot'), findsNothing);
    });

    test('Overview notes leave out what the axis says', () {
      expect(treeOverviewNote(TreeOverviewKind.lineages, 'up to 9'), isEmpty);
      expect(
        treeOverviewNote(TreeOverviewKind.branchLengths, '3 tip, 2 internal'),
        '3 tip, 2 internal',
      );
    });

    testWidgets('Phone selection opens in its own sheet', (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      await selectCursor(tester);
      await tester.tap(find.byTooltip('Selection'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeSelectionList), findsOneWidget);
      // The tree stays in view above the short sheet.
      expect(
        tester.getTopLeft(find.byType(TreeSelectionList)).dy,
        greaterThan(915 / 2),
      );
      // The first tip is selected, and tips cannot rotate.
      final ListTile rotate = tester.widget(
        find.widgetWithText(ListTile, 'Rotate selected branch'),
      );
      expect(rotate.enabled, isFalse);
      expect(find.text('Tips have nothing to rotate'), findsOneWidget);
      // Tips have nothing to fold either; a clade does.
      final Finder fold = find.byKey(const ValueKey('tree-fold-chip'));
      expect(tester.widget<ActionChip>(fold).onPressed, isNull);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(4, reveal: false);
      await tester.pumpAndSettle();
      await tester.tap(fold);
      await tester.pumpAndSettle();
      expect(c.rowCount, 3);
      expect(find.text('Unfold'), findsOneWidget);
      c.select(2, reveal: false);
      await tester.pumpAndSettle();
      final ListTile midpoint =
          tester.widget(find.widgetWithText(ListTile, 'Midpoint root'));
      expect(midpoint.enabled, isTrue);
    });

    testWidgets('Zoom buttons and fit reach whole tree shapes', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      container
          .read(treeViewStyleProvider.notifier)
          .update(const TreeViewStyle(shape: TreeViewShape.circular));
      await tester.pumpAndSettle();
      double shapeZoom() {
        final CustomPaint paint = tester.widget(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is TreeShapePainter,
          ),
        );
        return (paint.painter! as TreeShapePainter).fit.zoom;
      }

      expect(shapeZoom(), 1);
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      expect(shapeZoom(), greaterThan(1));
      await tester.tap(find.byTooltip('Fit to window'));
      await tester.pumpAndSettle();
      expect(shapeZoom(), 1);
    });

    testWidgets('Pinching up and down changes row height', (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      final double before = container.read(treeViewStyleProvider).rowHeight;
      final Offset middle = tester.getCenter(find.byType(TreeCanvas));
      final TestGesture top = await tester.startGesture(
        middle - const Offset(0, 40),
        pointer: 1,
      );
      final TestGesture bottom = await tester.startGesture(
        middle + const Offset(0, 40),
        pointer: 2,
      );
      await tester.pump();
      await top.moveBy(const Offset(0, -40));
      await bottom.moveBy(const Offset(0, 40));
      await tester.pump();
      await top.up();
      await bottom.up();
      await tester.pumpAndSettle();
      expect(
        container.read(treeViewStyleProvider).rowHeight,
        greaterThan(before),
      );
    });

    testWidgets('Double-tapping empty space fits the tree', (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      final TreeCanvas canvas = tester.widget(find.byType(TreeCanvas));
      canvas.controller.zoomBy(2);
      await tester.pumpAndSettle();
      expect(canvas.controller.zoom, greaterThan(treeZoomMin));
      // Below the last row, where no node is.
      final Offset empty =
          tester.getBottomLeft(find.byType(TreeCanvas)) + const Offset(8, -8);
      await tester.tapAt(empty);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(empty);
      await tester.pumpAndSettle();
      expect(canvas.controller.zoom, treeZoomMin);
    });

    test('Double taps must be close in time and place', () {
      final TreeEmptyDoubleTap taps = TreeEmptyDoubleTap();
      final DateTime start = DateTime(2026);
      expect(taps.tap(Offset.zero, now: start), isFalse);
      expect(
        taps.tap(
          const Offset(4, 4),
          now: start.add(const Duration(milliseconds: 100)),
        ),
        isTrue,
      );
      expect(taps.tap(Offset.zero, now: start), isFalse);
      expect(
        taps.tap(Offset.zero, now: start.add(const Duration(seconds: 1))),
        isFalse,
      );
      expect(
        taps.tap(
          const Offset(300, 0),
          now: start.add(const Duration(milliseconds: 1100)),
        ),
        isFalse,
      );
    });

    testWidgets('Long-pressing a node on phones opens its actions',
        (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      final TreeCanvas canvas = tester.widget(find.byType(TreeCanvas));
      final Rect box = tester.getRect(find.byType(TreeCanvas));
      final TreeGeometry geometry = TreeGeometry(
        controller: canvas.controller,
        viewportWidth: box.width,
        nameWidth: canvas.nameWidth,
        rowHeight: canvas.viewStyle.rowHeight,
      );
      // A point on the second row that picks a node.
      final double y = geometry.rowCenter(1);
      Offset? hit;
      for (double x = 0; x < box.width; x += 4) {
        if (nodeAt(canvas.controller, geometry, Offset(x, y)) != null) {
          hit = Offset(x, y);
          break;
        }
      }
      expect(hit, isNotNull);
      await tester.longPressAt(box.topLeft + hit!);
      await tester.pumpAndSettle();
      expect(find.byType(TreeSelectionList), findsOneWidget);
    });

    testWidgets('Vertical trees turn the canvas and size like rows',
        (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      TreeViewStyle style() => container.read(treeViewStyleProvider);
      final TreeViewStyleNotifier styles =
          container.read(treeViewStyleProvider.notifier);
      for (final (TreeViewShape shape, int turns) in [
        (TreeViewShape.vertical, 1),
        (TreeViewShape.verticalUp, 3),
      ]) {
        styles.update(style().copyWith(shape: shape));
        await tester.pumpAndSettle();
        expect(find.byType(TreeShapeView), findsNothing);
        final RotatedBox box = tester.widget(
          find.ancestor(
            of: find.byType(TreeCanvas),
            matching: find.byType(RotatedBox),
          ),
        );
        expect(box.quarterTurns, turns, reason: shape.name);
      }
      // The size sheet sets tip spacing as it does for rectangular trees.
      await tester.tap(find.byTooltip('Tree size'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeSizePresetCard), findsNWidgets(3));
      await tester.tap(find.text('Readable'));
      await tester.pumpAndSettle();
      expect(style().rowHeight, SeguiTreeLayout.row);
      await tester.tap(find.text('Shape'));
      await tester.pumpAndSettle();
      expect(style().showTipNames, isFalse);
      // Few tips here, so fitting spreads them across the panel's width.
      expect(style().rowHeight, greaterThan(SeguiTreeLayout.row));
    });

    testWidgets('Circular trees size as a whole drawing', (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      final TreeViewStyleNotifier styles =
          container.read(treeViewStyleProvider.notifier);
      styles.update(
        container
            .read(treeViewStyleProvider)
            .copyWith(shape: TreeViewShape.circular),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tree size'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeSizePresetCard), findsNWidgets(2));
      expect(find.text('Readable'), findsNothing);
      expect(find.byType(Slider), findsNothing);
      expect(
        find.descendant(
          of: find.widgetWithText(TreeSizePresetCard, 'Shape'),
          matching: find.byIcon(Icons.donut_large_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Shape'));
      await tester.pumpAndSettle();
      expect(container.read(treeViewStyleProvider).showTipNames, isFalse);
      final TreeSizePresetCard shape = tester.widget(
        find.widgetWithText(TreeSizePresetCard, 'Shape'),
      );
      expect(shape.isSelected, isTrue);
    });

    testWidgets('The tree keeps clear of the panel outline', (tester) async {
      await pumpExplorer(tester);
      expect(
        find.ancestor(
          of: find.byType(TreeCanvas),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Padding &&
                w.padding == const EdgeInsets.all(SeguiTreeLayout.panelInset),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Size controls speak of tips', (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tree size'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tip spacing'), findsOneWidget);
      expect(find.text('Every tip, named'), findsOneWidget);
      expect(find.byTooltip('Fit all tips'), findsOneWidget);
    });

    testWidgets('Shape hides labels so the branches use the width',
        (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      TreeViewStyle style() => container.read(treeViewStyleProvider);
      await tester.tap(find.byTooltip('Tree size'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shape'));
      await tester.pumpAndSettle();
      expect(style().showTipNames, isFalse);
      expect(style().showBranchLabels, isFalse);
      final TreeCanvas canvas = tester.widget(find.byType(TreeCanvas));
      expect(canvas.nameWidth, 0);
      final TreeSizePresetCard shape = tester.widget(
        find.widgetWithText(TreeSizePresetCard, 'Shape'),
      );
      expect(shape.isSelected, isTrue);

      await tester.tap(find.text('Readable'));
      await tester.pumpAndSettle();
      expect(style().showTipNames, isTrue);
      expect(style().showBranchLabels, isTrue);
      expect(style().rowHeight, SeguiTreeLayout.row);
    });

    testWidgets('Style switches hide tip names and branch labels',
        (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      TreeViewStyle style() => container.read(treeViewStyleProvider);
      await tester.tap(find.byTooltip('Labels'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SwitchListTile, 'Branch labels'));
      await tester.pumpAndSettle();
      expect(style().showBranchLabels, isFalse);
      await tester.tap(find.widgetWithText(SwitchListTile, 'Tip names'));
      await tester.pumpAndSettle();
      expect(style().showTipNames, isFalse);
      // Tip name settings hide with the names.
      expect(find.byType(TreeTipNameSettings), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Branches'));
      await tester.pumpAndSettle();

      // Labels read a step above helper text.
      final Text title = tester.widget(find.text('Show selection'));
      final Text helper = tester
          .widget(find.text('Off draws the selected node like the others.'));
      final ThemeData theme =
          Theme.of(tester.element(find.text('Show selection')));
      expect(title.style!.fontSize, theme.textTheme.bodyMedium!.fontSize);
      expect(helper.style!.color, theme.colorScheme.onSurfaceVariant);
    });

    testWidgets('Sheet sections head with title text', (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('View settings'));
      await tester.pumpAndSettle();
      final Text scale = tester.widget(
        find.descendant(
          of: find.byType(SheetSection),
          matching: find.text('Scale'),
        ),
      );
      final ThemeData theme = Theme.of(tester.element(find.text('Scale')));
      expect(scale.style, theme.textTheme.titleSmall);
    });

    test('The phone hint names the tree gestures', () {
      expect(treeNodeStatus(null, isTouch: true), contains('hold for actions'));
    });

    testWidgets('Phone tree size opens in its own sheet', (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tree size'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeSizeSheet), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(2));
      // The tree stays in view above the short sheet.
      expect(
        tester.getTopLeft(find.byType(TreeSizeSheet)).dy,
        greaterThan(915 / 2),
      );
      final TreeCanvas canvas = tester.widget(find.byType(TreeCanvas));
      final TreeViewController controller = canvas.controller;
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));

      await tester.drag(find.byType(Slider).last, const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(controller.widthFactor, greaterThan(1));

      // Presets are cards that say what they do.
      expect(find.byType(TreeSizePresetCard), findsNWidgets(3));
      await tester.tap(find.text('Fit to panel'));
      await tester.pumpAndSettle();
      expect(controller.widthFactor, 1);
      final double fitted = container.read(treeViewStyleProvider).rowHeight;
      expect(fitted, isNot(SeguiTreeLayout.row));

      await tester.tap(find.text('Readable'));
      await tester.pumpAndSettle();
      expect(
        container.read(treeViewStyleProvider).rowHeight,
        SeguiTreeLayout.row,
      );
      expect(controller.zoom, treeZoomMin);
    });

    testWidgets('Phone find takes over the header row', (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Find tip'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeFindField), findsOneWidget);
      // Slim, so it fits the header row.
      expect(
        tester.getSize(find.byType(TreeFindField)).height,
        lessThanOrEqualTo(SeguiControlSize.avatar),
      );
      expect(find.byTooltip('Find tip'), findsNothing);
      // The tree stays on screen while finding.
      expect(find.byType(TreeCanvas), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'taxon');
      await tester.pump();
      await tester.pump();
      expect(find.text('Taxon_A · Lengths 0.12'), findsOneWidget);
      await tester.tap(find.byTooltip('Next match'));
      await tester.pump();
      expect(find.text('Taxon_B · Lengths 0.34'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous match'));
      await tester.pump();
      expect(find.text('Taxon_A · Lengths 0.12'), findsOneWidget);

      await tester.tap(find.byTooltip('Close find'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeFindField), findsNothing);
      expect(find.byTooltip('Find tip'), findsOneWidget);
    });

    test('Short overview plots leave out the zero label', () {
      expect(treeAxisFitsZero(SeguiTreeLayout.overview, 16, 16), isTrue);
      expect(treeAxisFitsZero(SeguiTreeLayout.overviewCompact, 16, 16), isTrue);
      expect(
        treeAxisFitsZero(24, 16, 16),
        isFalse,
      );
    });

    testWidgets('The toolbar groups controls under labels', (tester) async {
      await pumpExplorer(tester);
      // Zoom sits in the toolbar, not under the tree.
      expect(
        find.descendant(
          of: find.byType(TreeToolbar),
          matching: find.byTooltip('Zoom in'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(TreeStatusBar),
          matching: find.byTooltip('Zoom in'),
        ),
        findsNothing,
      );
      for (final String label in [
        'Scale',
        'Zoom',
        'Size',
        'Layout',
        'Selection',
        'Style',
        'Values',
        'Color by',
        'Overview',
      ]) {
        expect(
          find.descendant(
            of: find.byType(ViewerToolbarGroup),
            matching: find.text(label),
          ),
          findsWidgets,
          reason: label,
        );
      }
    });

    testWidgets('Compare opens a dialog, or a sheet on phones', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.byTooltip('Compare with another tree'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Compare trees'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Compare trees'), findsNothing);
    });

    testWidgets('Phone settings open compare in a sheet', (tester) async {
      await pumpExplorer(tester, size: const Size(412, 915));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('View settings'));
      await tester.pumpAndSettle();
      final Finder tile = find.text('Compare with another tree');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Compare trees'), findsOneWidget);
    });

    testWidgets('Overview sits after Color by', (tester) async {
      await pumpExplorer(tester);
      final Finder layers = find.byType(TreeLayerBar);
      final Finder colorBy =
          find.descendant(of: layers, matching: find.text('Color by'));
      final Finder overview =
          find.descendant(of: layers, matching: find.text('Overview'));
      expect(overview, findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TreeToolbar),
          matching: find.text('Overview'),
        ),
        findsNothing,
      );
      expect(
        tester.getTopLeft(overview).dx,
        greaterThan(tester.getTopLeft(colorBy).dx),
      );
    });

    testWidgets('Desktop find is wide and steps through matches',
        (tester) async {
      await pumpExplorer(tester);
      expect(
        tester.getSize(find.byType(TreeFindField)).width,
        greaterThanOrEqualTo(SeguiTreeLayout.findFieldMin),
      );
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(
                  IconButton, Icons.keyboard_arrow_down_rounded),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TreeFindField), 'Taxon');
      await tester.pumpAndSettle();
      final TreeViewController controller =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      await tester.tap(find.byTooltip('Next match'));
      await tester.pumpAndSettle();
      final int first = controller.cursor;
      await tester.tap(find.byTooltip('Next match'));
      await tester.pumpAndSettle();
      expect(controller.cursor, isNot(first));
      await tester.tap(find.byTooltip('Previous match'));
      await tester.pumpAndSettle();
      expect(controller.cursor, first);
      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byType(TreeFindField),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        isEmpty,
      );
    });

    testWidgets('The settings hide and come back with the shortcut',
        (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      await tester.tap(find.byTooltip(RegExp(r'^Hide settings')));
      await tester.pumpAndSettle();
      expect(find.byType(TreeToolbar), findsNothing);
      expect(find.byType(TreeLayerBar), findsNothing);
      // Zoom moves under the tree while the toolbar is hidden.
      expect(
        find.descendant(
          of: find.byType(TreeStatusBar),
          matching: find.byTooltip('Zoom in'),
        ),
        findsOneWidget,
      );
      // The header row stays.
      expect(find.text('simple.nwk'), findsOneWidget);
      expect(find.byType(TreeFindField), findsOneWidget);
      expect(container.read(treeViewStyleProvider).showSettings, isFalse);

      final SingleActivator shortcut = viewerSettingsShortcut;
      final LogicalKeyboardKey modifier = shortcut.meta
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      expect(find.byType(TreeToolbar), findsOneWidget);
      expect(container.read(treeViewStyleProvider).showSettings, isTrue);
    });

    testWidgets('Overview switches to a plot', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      final Finder menu = find.byType(TreeOverviewMenu);
      expect(
        find.descendant(of: menu, matching: find.text('Root-to-tip')),
        findsOneWidget,
      );
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      // The memory tree offers the profile and lineages through time.
      expect(find.text('Tip depth density'), findsNothing);
      await tester.tap(find.text('Lineages through time').last);
      await tester.pumpAndSettle();
      expect(
        container.read(treeViewStyleProvider).overview,
        TreeOverviewKind.lineages,
      );
      expect(
        find.descendant(of: menu, matching: find.text('Lineages through time')),
        findsOneWidget,
      );
      container
          .read(treeViewStyleProvider.notifier)
          .update(const TreeViewStyle());
    });

    testWidgets('Empty clicks and Esc clear the selection', (tester) async {
      await pumpExplorer(tester);
      final Offset origin = tester.getTopLeft(find.byType(TreeCanvas));
      // Below the last row, nothing is near.
      await tester.tapAt(origin + const Offset(400, 300));
      await tester.pump();
      expect(find.textContaining('Click a node to select it'), findsOneWidget);
      // The first arrow selects the same node again without moving.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('Taxon_A · Lengths 0.12'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('Taxon_B · Lengths 0.34'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.textContaining('Click a node to select it'), findsOneWidget);
      // A click on a name selects again.
      await tester.tapAt(origin + const Offset(1100, 3 * 20 + 10));
      await tester.pump();
      expect(find.text('Taxon_D · Lengths 0.2'), findsOneWidget);
    });

    testWidgets('Ctrl-click and Select multiple add to the selection',
        (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      final Offset origin = tester.getTopLeft(find.byType(TreeCanvas));
      // Names of Taxon_A and Taxon_D.
      await tester.tapAt(origin + const Offset(1100, 10));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(origin + const Offset(1100, 3 * 20 + 10));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(c.selectionCount, 2);
      expect(find.textContaining('2 selected'), findsWidgets);
      // A plain click selects one node again.
      await tester.tapAt(origin + const Offset(1100, 10));
      await tester.pump();
      expect(c.selectionCount, 1);

      await tester.tap(find.byKey(const ValueKey('tree-multi-select')));
      await tester.pump();
      expect(c.isMultiSelect, isTrue);
      await tester.tapAt(origin + const Offset(1100, 20 + 10));
      await tester.pump();
      expect(c.selectionCount, 2);

      // The box button boxes each selected clade.
      await tester.tap(find.byKey(const ValueKey('tree-box-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tip ends'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('tree-mark-apply')));
      await tester.pumpAndSettle();
      expect(c.selectionCount, 2);
      expect(
        c.cladeMarks.map((m) => (m.style, m.reach, m.radius)).toSet(),
        {(TreeMarkStyle.box, TreeBoxReach.tips, 20)},
      );
      expect(c.cladeMarks, hasLength(2));

      // A clade label over both is one bar, placed at the bottom.
      await tester.tap(find.byKey(const ValueKey('tree-mark-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add clade label…'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('tree-mark-label')),
        'Clade X',
      );
      await tester.tap(find.text('Bottom'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('tree-mark-apply')));
      await tester.pumpAndSettle();
      final List<TreeCladeMark> labels =
          c.cladeMarks.where((m) => m.style == TreeMarkStyle.label).toList();
      expect(labels, hasLength(1));
      expect(labels.single.align, TreeLabelAlign.bottom);
      expect(labels.single.alignTo, TreeMarkAlign.clade);

      // Edit picks one of the marks and saves it in place.
      await tester.tap(find.byKey(const ValueKey('tree-mark-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit mark…'));
      await tester.pumpAndSettle();
      expect(find.text('Edit box'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tree-mark-edit-pick')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Label · Clade X').last);
      await tester.pumpAndSettle();
      expect(find.text('Edit label'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('tree-mark-label')),
        'Clade Y',
      );
      await tester.tap(find.text('Whole tree'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('tree-mark-apply')));
      await tester.pumpAndSettle();
      final TreeCladeMark edited =
          c.cladeMarks.singleWhere((m) => m.style == TreeMarkStyle.label);
      expect(edited.label, 'Clade Y');
      expect(edited.alignTo, TreeMarkAlign.tree);
      expect(edited.align, TreeLabelAlign.bottom);
      expect(c.cladeMarks, hasLength(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Copy and rooting need a selection', (tester) async {
      await pumpExplorer(tester);
      final TreeCanvas canvas = tester.widget(find.byType(TreeCanvas));
      final TreeViewController c = canvas.controller;
      c.clearSelection();
      expect(c.root(TreeRootAction.branch), 'Select a node first');
      await tester.pump();
      await tester.tap(find.byTooltip('Root'));
      await tester.pumpAndSettle();
      final MenuItemButton branch = tester.widget(
        find.widgetWithText(MenuItemButton, 'Root on selected branch'),
      );
      expect(branch.onPressed, isNull);
    });

    testWidgets('Toolbar names the selection and gates its actions',
        (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      IconButton button(String tooltip) => tester.widget(find.widgetWithIcon(
          IconButton,
          switch (tooltip) {
            'copy' => Icons.copy_rounded,
            'edit' => Icons.edit_outlined,
            _ => Icons.close_rounded,
          }));
      expect(find.text('Nothing selected'), findsOneWidget);
      expect(button('copy').onPressed, isNull);
      expect(find.byTooltip('Copy subtree · select a branch first'),
          findsOneWidget);
      expect(button('edit').onPressed, isNull);
      expect(button('clear').onPressed, isNull);
      // A clade turns on Copy, but not Edit name.
      c.select(4, reveal: false);
      await tester.pump();
      expect(find.text('Clade · 3 tips'), findsOneWidget);
      expect(button('copy').onPressed, isNotNull);
      expect(button('edit').onPressed, isNull);
      // A tip turns on both.
      c.select(2, reveal: false);
      await tester.pump();
      expect(find.text('Taxon_A'), findsWidgets);
      expect(button('edit').onPressed, isNotNull);
      await tester.tap(find.byTooltip('Clear selection'));
      await tester.pump();
      expect(c.isSelected, isFalse);
      expect(find.text('Nothing selected'), findsOneWidget);
    });

    testWidgets('Fold button folds the selected branch', (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      final Finder fold = find.byKey(const ValueKey('tree-fold-button'));
      double left(Finder finder) => tester.getTopLeft(finder).dx;
      final Finder box = find.byKey(const ValueKey('tree-box-button'));
      expect(
        left(find.byKey(const ValueKey('tree-multi-select'))),
        lessThan(left(box)),
      );
      expect(left(box), lessThan(left(fold)));
      expect(tester.widget<IconButton>(fold).onPressed, isNull);
      c.select(4, reveal: false);
      await tester.pump();
      await tester.tap(find.byTooltip('Fold selected branch'));
      await tester.pumpAndSettle();
      expect(c.rowCount, 3);
      expect(c.selectedNodes, [4]);
      await tester.tap(find.byTooltip('Unfold selected branch'));
      await tester.pumpAndSettle();
      expect(c.rowCount, 5);
      c.select(2, reveal: false);
      await tester.pump();
      expect(tester.widget<IconButton>(fold).onPressed, isNull);
    });

    testWidgets('Edit name renames the selected tip until reset',
        (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(2, reveal: false);
      await tester.pump();
      await tester.tap(find.byTooltip('Edit name'));
      await tester.pumpAndSettle();
      expect(find.text('Edit name'), findsOneWidget);
      expect(find.text('Reset'), findsNothing);
      await tester.enterText(
          find.byKey(const ValueKey('tree-tip-name')), 'Rattus rattus');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(_label(c), 'Rattus rattus');
      expect(find.text('Rattus rattus · Lengths 0.12'), findsOneWidget);
      expect(find.byTooltip('Save tree · unsaved changes'), findsNothing);
      // F2 opens it again, now with Reset to the file's name.
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(find.text('In the file: Taxon_A. Save the tree to keep it.'),
          findsOneWidget);
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(_label(c), 'Taxon_A');
    });

    testWidgets('Clicking the selected tip again edits its name',
        (tester) async {
      await pumpExplorer(tester);
      final Offset origin = tester.getTopLeft(find.byType(TreeCanvas));
      // Row 2 holds Taxon_A; its name sits right of the branches.
      final Offset name = origin + const Offset(1100, 2 * 20 + 10);
      await tester.tapAt(name);
      await tester.pump(const Duration(milliseconds: 500));
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      expect(c.selectedTipFileName, isNotNull);
      await tester.tapAt(name);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tree-tip-name')), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tree-tip-name')), findsNothing);
    });

    testWidgets('Save shows with a file and overwrites it', (tester) async {
      final MemoryTreeSource source = _simple();
      await pumpExplorer(tester, source: source, path: 'simple.nwk');
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      expect(find.byTooltip('Save tree'), findsOneWidget);
      c.setTipName(3, 'Mus');
      await tester.pump();
      expect(find.byTooltip('Save tree · unsaved changes'), findsOneWidget);
      await tester.tap(find.byTooltip('Save tree · unsaved changes'));
      await tester.pumpAndSettle();
      expect(find.text('Save tree'), findsOneWidget);
      expect(find.text('Replace simple.nwk'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(source.saved['simple.nwk'], contains('Mus'));
      expect(find.text('Saved to simple.nwk'), findsOneWidget);
      expect(find.byTooltip('Save tree'), findsOneWidget);
    });

    testWidgets('Selection follows Layout and keeps its width', (tester) async {
      await pumpExplorer(tester);
      final List<String?> labels = [
        for (final ViewerToolbarGroup group in tester.widgetList(
          find.descendant(
            of: find.byType(TreeToolbar),
            matching: find.byType(ViewerToolbarGroup),
          ),
        ))
          group.label,
      ];
      expect(labels.indexOf('Selection'), labels.indexOf('Layout') + 1);
      // Selecting does not move the groups after it.
      final Offset style = tester.getTopLeft(find.text('Style'));
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(4, reveal: false);
      await tester.pump();
      expect(tester.getTopLeft(find.text('Style')), style);
      c.clearSelection();
      await tester.pump();
      expect(
        tester.getTopLeft(find.byTooltip('Edit name · select a named tip')).dx,
        lessThan(tester.getTopLeft(find.text('Nothing selected')).dx),
      );
    });

    testWidgets('Density switch shows for files with many trees',
        (tester) async {
      await pumpExplorer(tester, path: 'simple.nwk', treeCount: 1);
      expect(find.byKey(const ValueKey('tree-density-switch')), findsNothing);
    });

    testWidgets('Density draws every tree with its own toolbar',
        (tester) async {
      final List<int> opened = [];
      await pumpExplorer(
        tester,
        path: 'posterior.trees',
        treeCount: 3,
        onOpenTree: opened.add,
        densityLoader: (_) async => _DensitySource(),
      );
      await tester.tap(find.text('Density'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(TreeDensityPanel), findsOneWidget);
      expect(find.byType(TreeToolbar), findsNothing);
      expect(find.byType(TreeDensityControls), findsOneWidget);
      // Finding and saving act on one tree.
      expect(find.byTooltip('Save tree'), findsNothing);
      expect(
          find.text('Density · 3 of 3 trees · 2 topologies'), findsOneWidget);
      // The legend highlights a topology and opens its first tree.
      await tester.tap(find.byKey(const ValueKey('tree-density-topology-1')));
      await tester.pump();
      final InputChip chip = tester.widget(
        find.byKey(const ValueKey('tree-density-topology-1')),
      );
      expect(chip.selected, isTrue);
      await tester.tap(find.byTooltip('Open this tree').last);
      await tester.pump();
      expect(opened, [2]);
      expect(find.byType(TreeDensityPanel), findsNothing);
      expect(find.byType(TreeToolbar), findsOneWidget);
      // The opened tree leads back to the density tree.
      await tester.tap(find.byKey(const ValueKey('tree-back-to-density')));
      await tester.pump();
      expect(find.byType(TreeDensityPanel), findsOneWidget);
      expect(find.byKey(const ValueKey('tree-back-to-density')), findsNothing);
      expect(find.text('Heatmap'), findsOneWidget);
      expect(find.text('Glow'), findsNothing);
      // Slanted at first, as DensiTree draws; rectangular on request.
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      expect(container.read(treeViewStyleProvider).densitySlanted, isTrue);
      await tester.tap(find.text('Rectangular'));
      await tester.pump();
      expect(container.read(treeViewStyleProvider).densitySlanted, isFalse);
      container
          .read(treeViewStyleProvider.notifier)
          .update(const TreeViewStyle());
    });

    testWidgets('Density zooms and spaces tips', (tester) async {
      await pumpExplorer(
        tester,
        path: 'posterior.trees',
        treeCount: 3,
        densityLoader: (_) async => _DensitySource(),
      );
      await tester.tap(find.text('Density'));
      await tester.pump();
      await tester.pump();
      final TreeDensityPanel panel =
          tester.widget(find.byType(TreeDensityPanel));
      final TreeDensityController d = panel.controller;
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      expect(d.zoom, treeDensityZoomStep);
      expect(find.text('1.5×'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      expect(d.zoom, closeTo(2.25, 1e-9));
      // The canvas grows past the panel and scrolls.
      final Size canvas = tester.getSize(find.byType(TreeDensityCanvas));
      final Size view = tester.getSize(find.byType(TreeDensityPanel));
      expect(canvas.width, greaterThan(view.width));
      d.setRowHeight(treeDensityRowMax);
      await tester.pump();
      expect(tester.getSize(find.byType(TreeDensityCanvas)).height,
          greaterThanOrEqualTo(3 * treeDensityRowMax));
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pump();
      expect(d.isFitted, isTrue);
    });

    testWidgets('Density axis sets its unit and hides', (tester) async {
      final Finder densityAxis = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is TreeDensityAxisPainter,
      );
      await pumpExplorer(
        tester,
        path: 'posterior.trees',
        treeCount: 3,
        densityLoader: (_) async => _DensitySource(),
      );
      await tester.tap(find.text('Density'));
      await tester.pump();
      await tester.pump();
      expect(densityAxis, findsOneWidget);
      await tester.tap(find.byTooltip('Axis'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeDensityAxisSettings), findsOneWidget);
      await tester.tap(find.text('Ma'));
      await tester.pump();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      expect(container.read(treeViewStyleProvider).axisUnit, 'Ma');
      await tester.tap(find.byKey(const ValueKey('tree-density-axis')));
      await tester.pump();
      expect(densityAxis, findsNothing);
      container
          .read(treeViewStyleProvider.notifier)
          .update(const TreeViewStyle());
    });

    testWidgets('D switches density on and off', (tester) async {
      await pumpExplorer(
        tester,
        path: 'posterior.trees',
        treeCount: 3,
        densityLoader: (_) async => _DensitySource(),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.pump();
      expect(find.byType(TreeDensityPanel), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.pump();
      expect(find.byType(TreeDensityPanel), findsNothing);
    });

    testWidgets('Phones set density from a sheet', (tester) async {
      await pumpExplorer(
        tester,
        size: const Size(400, 800),
        path: 'posterior.trees',
        treeCount: 3,
        densityLoader: (_) async => _DensitySource(),
      );
      await tester.tap(find.byType(ReportSettingsButton));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Density tree'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Density tree'));
      await tester.pumpAndSettle();
      expect(find.byType(TreeDensityPanel), findsOneWidget);
      expect(find.byTooltip('Show one tree'), findsOneWidget);
      await tester.tap(find.byTooltip('Density settings'));
      await tester.pumpAndSettle();
      expect(find.text('Density settings'), findsWidgets);
      expect(find.text('Burn-in 10%'), findsOneWidget);
    });

    testWidgets('Export figure shows with a file', (tester) async {
      await pumpExplorer(tester);
      expect(find.byTooltip('Export figure'), findsNothing);
      await pumpExplorer(tester, path: 'simple.nwk');
      await tester.tap(find.byTooltip('Export figure'));
      await tester.pumpAndSettle();
      expect(find.text('Export figure'), findsOneWidget);
      expect(find.byKey(const ValueKey('figure-format')), findsOneWidget);
    });

    testWidgets('Export figure stays while exporting', (tester) async {
      await pumpExplorer(tester, path: 'simple.nwk');
      await tester.tap(find.byTooltip('Export figure'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('figure-format')), findsOneWidget);
      expect(find.byTooltip('Export figure'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Export figure'), findsOneWidget);
      // Opens again after the first sheet closed.
      await tester.tap(find.byTooltip('Export figure'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('figure-format')), findsOneWidget);
    });

    testWidgets('Phones save or export from one menu', (tester) async {
      await pumpExplorer(
        tester,
        size: const Size(400, 800),
        path: 'simple.nwk',
      );
      expect(find.byTooltip('Export figure'), findsNothing);
      await tester.tap(find.byTooltip('Save or export'));
      await tester.pumpAndSettle();
      expect(find.text('Save tree'), findsOneWidget);
      await tester.tap(find.text('Export figure'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('figure-format')), findsOneWidget);
    });

    testWidgets('Save hides without a file', (tester) async {
      await pumpExplorer(tester);
      expect(find.byTooltip('Save tree'), findsNothing);
    });

    testWidgets('Show selection off keeps keys moving', (tester) async {
      await pumpExplorer(tester);
      await selectCursor(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      container
          .read(treeViewStyleProvider.notifier)
          .update(const TreeViewStyle(showSelection: false));
      await tester.pump();
      final CustomPaint paint = tester.widget(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is TreePainter,
        ),
      );
      expect((paint.painter! as TreePainter).viewStyle.showSelection, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('Taxon_B · Lengths 0.34'), findsOneWidget);
      container
          .read(treeViewStyleProvider.notifier)
          .update(const TreeViewStyle());
    });

    testWidgets('Cladogram turns off the length ruler', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      container.read(treeViewStyleProvider.notifier).update(
            container.read(treeViewStyleProvider).copyWith(
                  showTopRuler: true,
                  showBottomRuler: true,
                ),
          );
      await tester.pumpAndSettle();
      expect(find.byType(TreeRuler), findsNWidgets(2));
      await tester.tap(find.text('Cladogram').first);
      await tester.pump();
      expect(find.byType(TreeRuler), findsOneWidget);
      expect(find.text('Cladogram'), findsNWidgets(2));
    });

    testWidgets('Find field is as tall as the header buttons', (tester) async {
      await pumpExplorer(tester);
      final double field = tester.getSize(find.byType(TreeFindField)).height;
      // The visible button, without its touch target padding.
      final double button = tester
          .getSize(
            find
                .descendant(
                  of: find.byType(ViewerSettingsToggle),
                  matching: find.byType(Material),
                )
                .first,
          )
          .height;
      expect(field, button);
    });

    testWidgets('Style panel calls branch width thickness', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.byTooltip('Branches'));
      await tester.pumpAndSettle();
      expect(find.text('Thickness'), findsWidgets);
      expect(find.text('Width'), findsNothing);
    });

    testWidgets('Custom background paints the tree area', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      FigureBackgroundTheme area() =>
          tester.widget(find.byType(FigureBackgroundTheme));
      expect(area().color, isNull);
      await tester.tap(find.byTooltip('Branches'));
      await tester.pumpAndSettle();
      final Finder toggle =
          find.byKey(const ValueKey('tree-background-switch'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(container.read(treeViewStyleProvider).background, 0xFFFFFFFF);
      expect(area().color, const Color(0xFFFFFFFF));
      container.read(treeViewStyleProvider.notifier).update(
            container
                .read(treeViewStyleProvider)
                .copyWith(background: () => 0xFF102040),
          );
      await tester.pumpAndSettle();
      final BuildContext inside = tester.element(find.byType(TreeCanvas));
      expect(Theme.of(inside).brightness, Brightness.dark);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Support from picks where support is read', (tester) async {
      final _SourcesSource source = _SourcesSource();
      await pumpExplorer(tester, source: source);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      await tester.tap(find.byTooltip('Support'));
      await tester.pumpAndSettle();
      final Finder picker = find.byKey(const ValueKey('tree-support-source'));
      await tester.ensureVisible(picker);
      expect(
        find.descendant(of: picker, matching: find.text('Auto')),
        findsOneWidget,
      );
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('gCF').last);
      await tester.pumpAndSettle();
      expect(source.supportSource, 'gCF');
      expect(container.read(treeViewStyleProvider).supportSource, 'gCF');
    });

    testWidgets('Legend settings show with the legend', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      await tester.tap(find.byTooltip('Support'));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const ValueKey('tree-legend-background')), findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('tree-legend')));
      await tester.tap(find.byKey(const ValueKey('tree-legend')));
      await tester.pumpAndSettle();
      final Finder outline = find.descendant(
        of: find.byKey(const ValueKey('tree-legend-background')),
        matching: find.text('Outline'),
      );
      await tester.ensureVisible(outline);
      await tester.tap(outline);
      await tester.pumpAndSettle();
      final Finder bars = find.byKey(const ValueKey('tree-legend-item-bars'));
      await tester.ensureVisible(bars);
      await tester.tap(bars);
      await tester.pumpAndSettle();
      final TreeViewStyle style = container.read(treeViewStyleProvider);
      expect(style.legendBackground, TreeLegendBackground.outline);
      expect(style.legendItems.contains(TreeLegendItem.bars), isFalse);
    });
  });

  testWidgets('Trees are counted after the open tree loads', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final Completer<TreeViewData> tree = Completer();
    int counts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingProvider.overrideWithValue(preferences),
          timescaleChartProvider.overrideWith(_NoTimescaleChart.new),
          treeDataProvider.overrideWith((ref, args) => tree.future),
          treeCountProvider.overrideWith((ref, path) {
            counts++;
            return Future.value(2);
          }),
        ],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: TreeFileView(file: File('simple.nwk')),
        ),
      ),
    );
    await tester.pump();
    expect(counts, 0);

    tree.complete(TreeViewData(_simple()));
    await tester.pump();
    await tester.pump();
    expect(counts, 1);
    expect(find.byType(TreeExplorer), findsOneWidget);
  });
}

/// A timescale chart that never loads.
class _NoTimescaleChart extends TimescaleChartNotifier {
  @override
  Future<TimescaleChart> build() => Future.error(UnsupportedError('No chart'));
}

/// A tree whose support can come from node labels or a `gCF` value.
class _SourcesSource extends MemoryTreeSource {
  _SourcesSource() : super(_simple().nodes);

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
class _DensitySource implements TreeDensitySource {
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
