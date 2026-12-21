import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/screens/viewers/tree/tree_shape.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'tree_test_utils.dart';

void main() {
  group('MemoryTreeSource', () {
    test('Lays out tips in rows with clades between them', () async {
      final MemoryTreeSource source = simpleTree();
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
      final MemoryTreeSource source = simpleTree();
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

    test('Folds clades without moving the rest', () async {
      final MemoryTreeSource source = simpleTree();
      expect(source.toggleFold(4), isTrue);
      expect(source.rowCount, 5);
      expect(source.nodeInfo(4)!.y, 3);
      expect(source.nodeInfo(1)!.y, 0.5);
      expect([for (int row = 0; row < 5; row++) source.rowNode(row)],
          [2, 3, 4, 4, 4]);
      // Drawn once, as tall as the line joining its children.
      final TreeRowPage page = await source
          .rows(0, 5, scale: TreeLayoutScale.lengths, layers: const []);
      final TreeRowItem fold = page.items.last;
      expect(page.items, hasLength(3));
      expect((fold.node, fold.row), (4, 3));
      expect((fold.foldTop, fold.foldBottom), (2.0, 4.0));
      // The triangle takes the place of the line joining the clade.
      expect(page.connectors.map((c) => c.node), isNot(contains(4)));
      source.unfoldAll();
      expect(source.toggleFold(1), isTrue);
      expect(source.nodeInfo(2)!.row, isNull);
      expect(source.reveal(2), 0);
      expect(source.toggleFold(2), isFalse);
      expect(await source.subtreeNewick(1), '(Taxon_A:0.12,Taxon_B:0.34);');
    });
  });

  group('Multiple selection and clade marks', () {
    test('Adding and taking out nodes keeps the cursor on the last', () {
      final TreeViewController c = TreeViewController(simpleTree());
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
      final TreeViewController c = TreeViewController(simpleTree())
        ..select(2)
        ..toggleSelected(5);
      c.clearSelection();
      expect(c.selectedNodes, isEmpty);
      c.toggleSelected(3);
      expect(c.selectedNodes, [3]);
    });

    test('Marks highlight, box, and label the selected clades', () {
      final TreeViewController c = TreeViewController(simpleTree());
      int changes = 0;
      c.addListener(() => changes++);
      expect(c.markSelection(markSpec(TreeMarkStyle.box)),
          'Select a branch first');
      c
        ..select(1)
        ..toggleSelected(4);
      final int version = c.layoutVersion;
      expect(c.markSelection(markSpec(TreeMarkStyle.branches)), isNull);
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
        textSize: 100,
        bold: false,
        italic: false,
        barWidth: 100,
        shade: false,
      ));
      c.markSelection(markSpec(TreeMarkStyle.label, label: '  Clade A '));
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
      final TreeViewController c = TreeViewController(simpleTree())..select(1);
      c.markSelection(markSpec(TreeMarkStyle.label, label: 'Old'));
      c.markSelection(markSpec(TreeMarkStyle.box));
      final List<TreeMarkEntry> entries = c.selectionMarks;
      expect(entries.map((e) => e.spec.style),
          [TreeMarkStyle.label, TreeMarkStyle.box]);
      expect(entries.first.tips, 2);
      final int version = c.layoutVersion;
      // Another style is refused.
      expect(c.updateMark(entries.first.index, markSpec(TreeMarkStyle.box)),
          isFalse);
      expect(
        c.updateMark(
          entries.first.index,
          markSpec(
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
      final TreeViewController c = TreeViewController(simpleTree())
        ..select(2)
        ..toggleSelected(6);
      c.markSelection(
        markSpec(TreeMarkStyle.label, label: 'Both', align: TreeLabelAlign.top),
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
      final TreeViewController c = TreeViewController(simpleTree())..select(1);
      c.markSelection(markSpec(TreeMarkStyle.label, label: 'Inner'));
      c.select(0);
      c.markSelection(markSpec(TreeMarkStyle.label, label: 'All'));
      c.select(4);
      c.markSelection(markSpec(TreeMarkStyle.label, label: 'Other'));
      final Map<String, int> columns = {
        for (final TreeCladeMark m in c.cladeMarks) m.label: m.column,
      };
      expect(columns, {'Inner': 0, 'All': 1, 'Other': 0});
    });
  });

  group('TreeViewController', () {
    test('Moves between rows, parents, and children', () {
      final TreeViewController c = TreeViewController(simpleTree());
      // Trees open with nothing selected; the first move selects the cursor.
      expect(c.isSelected, isFalse);
      c.moveRow(1);
      expect(c.isSelected, isTrue);
      expect(cursorLabel(c), 'Taxon_A');
      c.moveRow(1);
      expect(cursorLabel(c), 'Taxon_B');
      c.moveRow(10);
      expect(cursorLabel(c), 'Taxon_E');
      c.goParent();
      expect(cursorLabel(c), 'Primates');
      c.goChild();
      expect(cursorLabel(c), 'Taxon_C');
      c.dispose();
    });

    test('Folds the parent of a tip and opens it again', () {
      final TreeViewController c = TreeViewController(simpleTree());
      final int version = c.layoutVersion;
      c.toggleFold();
      expect(c.cursor, 1);
      expect(shownCount(c), 4);
      expect(c.layoutVersion, greaterThan(version));
      c.goChild();
      expect(shownCount(c), 5);
      c.toggleFold();
      c.unfoldAll();
      expect(shownCount(c), 5);
      c.dispose();
    });

    test('Arrows step over the rows of a folded clade', () {
      final TreeViewController c = TreeViewController(simpleTree());
      c.toggleFold(4);
      c.moveRow(-1);
      expect(cursorLabel(c), 'Taxon_B');
      c.moveRow(1);
      expect(c.cursor, 4);
      c.moveRow(1);
      expect(c.cursor, 4);
      c.dispose();
    });

    test('Folds and unfolds the selected clades', () {
      final TreeViewController c = TreeViewController(simpleTree());
      expect(c.canFoldSelection, isFalse);
      // A tip has nothing to fold.
      c.select(2);
      expect(c.canFoldSelection, isFalse);
      c.toggleSelectionFold();
      expect(shownCount(c), 5);
      // Every selected clade folds, then unfolds; one already folded stays.
      c.toggleFold(1);
      c.toggleSelected(4);
      expect(c.isSelectionFolded, isFalse);
      c.toggleSelectionFold();
      expect(shownCount(c), 2);
      expect(c.isSelectionFolded, isTrue);
      expect(c.selectedNodes, [1, 4]);
      c.toggleSelectionFold();
      expect(shownCount(c), 5);
      // Nodes hidden by the fold leave the selection.
      c.select(4);
      c.toggleSelected(6);
      c.toggleSelectionFold();
      expect(shownCount(c), 3);
      expect(c.selectedNodes, [4]);
      c.dispose();
    });

    test('Finds tips, unfolding clades that hide them', () async {
      final TreeViewController c = TreeViewController(simpleTree());
      c.toggleFold(5);
      expect(shownCount(c), 3);
      expect(await c.findNext('taxon_d'), 1);
      expect(cursorLabel(c), 'Taxon_D');
      expect(shownCount(c), 5);
      expect(await c.findNext('taxon'), 5);
      expect(cursorLabel(c), 'Taxon_E');
      expect(await c.findNext('taxon', forward: false), 5);
      expect(cursorLabel(c), 'Taxon_D');
      expect(await c.findNext('none'), 0);
      c.dispose();
    });

    test('Changes scale, zoom, layers, and branch colors', () async {
      final TreeViewController c = TreeViewController(simpleTree());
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
      final MemoryTreeSource source = simpleTree();
      final TreeViewController c = TreeViewController(source);
      expect(c.selectedTipFileName, isNull);
      c.select(2);
      expect(c.selectedTipFileName, 'Taxon_A');
      expect(c.hasUnsavedChanges, isFalse);
      expect(c.setTipName(2, '  Rattus rattus '), isTrue);
      expect(cursorLabel(c), 'Rattus rattus');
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
      expect(cursorLabel(c), 'Taxon_A');
      // Clades and the root have no tip name to edit.
      expect(c.setTipName(4, 'Apes'), isFalse);
      expect(c.setTipName(0, 'Root'), isFalse);
      c.dispose();
    });

    test('Saving over the file clears unsaved changes', () async {
      final MemoryTreeSource source = simpleTree();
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
      final TreeViewController c = TreeViewController(TimeTreeSource());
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
      final TreeViewController c = TreeViewController(simpleTree());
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
      final TreeSummary simple = simpleTree().summary;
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

      final TreeViewController c = TreeViewController(simpleTree());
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
      final TreeViewController c = TreeViewController(simpleTree());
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
      final TreeViewController c = TreeViewController(simpleTree());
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
      final TreeViewController c = TreeViewController(simpleTree());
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
      final TreeViewController c = TreeViewController(simpleTree());
      c.setLadder(TreeLadder.largerFirst);
      expect(c.source.nodeInfo(c.source.rowNode(0)!)!.label, 'Taxon_C');
      c.setLadder(TreeLadder.fileOrder);
      expect(c.source.nodeInfo(c.source.rowNode(0)!)!.label, 'Taxon_A');
      c.dispose();
    });

    test('Rotate flips clades and a ladder pick drops it', () {
      final TreeViewController c = TreeViewController(simpleTree());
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
      final TreeViewController c = TreeViewController(TimeTreeSource());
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
      final RootingSource source = RootingSource();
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
      final TreeViewController c = TreeViewController(simpleTree());
      c.select(c.cursor);
      expect(c.root(TreeRootAction.branch), 'Rooting needs the Rust tree');
      expect(c.rootVersion, 0);
      c.dispose();
    });
  });

  group('Collapsing', () {
    test('Collapses, keeps the cursor, and follows the symbols', () {
      final CollapsingSource source = CollapsingSource();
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
      final TreeViewController c = TreeViewController(simpleTree());
      expect(c.setCollapse(70), 'Collapsing needs the Rust tree');
      expect(c.collapseCutoff, isNull);
      c.dispose();
    });
  });

  group('TreeRowCache', () {
    test('Loads pages on request and drops them on reset', () async {
      final TreeRowCache cache = TreeRowCache(simpleTree());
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
      final List<TreeShapePoint> points = await simpleTree().shapeLayout(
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
    final TreeViewController c = TreeViewController(simpleTree());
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
    final MemoryTreeSource source = simpleTree();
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
}
