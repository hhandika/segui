import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/figure_background.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_compare_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_density_view.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/providers/viewer.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_density.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'tree_test_utils.dart';

void main() {
  group('TreeExplorer actions', () {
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
      await pumpExplorer(tester, size: const Size(1920, 1200));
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

    testWidgets('Compare lists the other trees in the file viewer',
        (tester) async {
      await pumpExplorer(tester, path: 'simple.nwk');
      ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)))
          .read(viewerFilesProvider.notifier)
          .state = [File('simple.nwk'), File('other.nwk'), File('links.csv')];
      await tester.tap(find.byTooltip('Compare with another tree'));
      await tester.pumpAndSettle();
      final Finder list = find.byType(TreeCompareViewerList);
      Finder listed(String name) =>
          find.descendant(of: list, matching: find.text(name));
      expect(listed('other.nwk'), findsOneWidget);
      expect(listed('simple.nwk'), findsNothing);
      expect(listed('links.csv'), findsNothing);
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
      await pumpExplorer(tester, size: const Size(1920, 1200));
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
      await pumpExplorer(tester, size: const Size(1920, 1200));
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      final Finder menu = find.byType(TreeOverviewMenu);
      expect(
        find.descendant(of: menu, matching: find.text('Root-to-tip')),
        findsOneWidget,
      );
      IconButton figureButton() => tester.widget<IconButton>(
            find.byKey(const ValueKey('tree-overview-figure')),
          );
      // Tip depth along rows only guides scrolling.
      expect(figureButton().onPressed, isNull);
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
      expect(figureButton().onPressed, isNotNull);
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

      final Finder multi = find.byKey(const ValueKey('tree-multi-select'));
      // Outlined when off, filled when on.
      expect(
        find.descendant(
          of: multi,
          matching: find.byIcon(Icons.library_add_check_outlined),
        ),
        findsOneWidget,
      );
      await tester.tap(multi);
      await tester.pump();
      expect(c.isMultiSelect, isTrue);
      expect(
        find.descendant(
          of: multi,
          matching: find.byIcon(Icons.library_add_check_rounded),
        ),
        findsOneWidget,
      );
      await tester.tapAt(origin + const Offset(1100, 20 + 10));
      await tester.pump();
      expect(c.selectionCount, 2);

      // Add box, in Highlight and label, boxes each selected clade.
      await tester.tap(find.byKey(const ValueKey('tree-mark-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tree-box-item')));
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
      // Labels set their text style, text size, and bar width.
      for (final String key in ['tree-mark-bold', 'tree-mark-italic']) {
        await tester.ensureVisible(find.byKey(ValueKey(key)));
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pump();
      }
      expect(find.byKey(const ValueKey('tree-mark-text-size')), findsOne);
      expect(find.byKey(const ValueKey('tree-mark-bar-width')), findsOne);
      await tester.tap(find.byKey(const ValueKey('tree-mark-apply')));
      await tester.pumpAndSettle();
      final TreeCladeMark edited =
          c.cladeMarks.singleWhere((m) => m.style == TreeMarkStyle.label);
      expect(edited.label, 'Clade Y');
      expect((edited.bold, edited.italic), (true, true));
      expect((edited.textSize, edited.barWidth), (100, 100));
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
      await pumpExplorer(tester, size: const Size(1920, 1200));
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      IconButton button(String tooltip) => tester.widget(find.widgetWithIcon(
          IconButton,
          switch (tooltip) {
            'copy' => Icons.copy_rounded,
            'edit' => Icons.edit_outlined,
            _ => Icons.close_rounded,
          }));
      // Selection actions only show while something is selected.
      expect(find.byIcon(Icons.copy_rounded), findsNothing);
      expect(find.byTooltip('Clear selection'), findsNothing);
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
      expect(find.byIcon(Icons.copy_rounded), findsNothing);
    });

    for (final Size size in const [Size(1280, 800), Size(1440, 900)]) {
      testWidgets('Laptop toolbars keep one line at ${size.width.toInt()} px',
          (tester) async {
        await pumpExplorer(tester, size: size);
        final TreeViewController c =
            tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
        final Finder toolbar = find.byType(TreeToolbar);
        final Finder status = find.byType(TreeStatusBar);
        Finder inToolbar(Finder matching) =>
            find.descendant(of: toolbar, matching: matching);
        Finder inStatus(Finder matching) =>
            find.descendant(of: status, matching: matching);
        expect(inToolbar(find.byType(TreeZoomControls)), findsNothing);
        expect(inStatus(find.byType(TreeZoomControls)), findsOneWidget);
        expect(inStatus(find.byType(TreeSelectionActions)), findsNothing);
        final double height = tester.getSize(toolbar).height;
        final Rect canvas = tester.getRect(find.byType(TreeCanvas));
        c.select(4, reveal: false);
        await tester.pump();
        // Selecting a branch moves neither the toolbar nor the tree.
        expect(tester.getSize(toolbar).height, height);
        expect(tester.getRect(find.byType(TreeCanvas)), canvas);
        expect(inToolbar(find.byType(TreeSelectionActions)), findsNothing);
        expect(inStatus(find.byType(TreeSelectionActions)), findsOneWidget);
        // The status text already names the clade.
        expect(find.text('Clade · 3 tips'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Actions under the tree keep the selection', (tester) async {
      await pumpExplorer(tester, size: const Size(1280, 800));
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      String? copied;
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      c.select(4, reveal: false);
      await tester.pump();
      await tester.tap(find.byTooltip('Fold selected branch'));
      await tester.pumpAndSettle();
      expect(c.selectedNodes, [4]);
      expect(shownCount(c), 3);
      await tester.tap(find.byTooltip('Unfold selected branch'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Copy subtree as Newick'));
      await tester.pumpAndSettle();
      expect(copied, isNotNull);
      // The note that it copied covers the bar for a moment.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(c.selectedNodes, [4]);
      // The actions stay while the settings are hidden.
      await tester.tap(find.byTooltip(RegExp(r'^Hide settings')));
      await tester.pumpAndSettle();
      c.select(2, reveal: false);
      await tester.pump();
      await tester.tap(find.byTooltip('Edit name'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tree-tip-name')), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Clear selection'));
      await tester.pump();
      expect(c.isSelected, isFalse);
    });

    testWidgets('The scale menu picks scales the tree has', (tester) async {
      await pumpExplorer(tester, size: const Size(1280, 800));
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(4, reveal: false);
      await tester.pump();
      final Finder menu = find.byKey(const ValueKey('tree-scale-menu'));
      await tester.tap(menu);
      await tester.pumpAndSettle();
      final MenuItemButton heights =
          tester.widget(find.widgetWithText(MenuItemButton, 'Heights'));
      expect(heights.onPressed, isNull);
      expect(find.text('No node heights'), findsOneWidget);
      await tester.tap(find.widgetWithText(MenuItemButton, 'Cladogram'));
      await tester.pumpAndSettle();
      expect(c.scale, TreeLayoutScale.cladogram);
      expect(c.selectedNodes, [4]);
      expect(find.descendant(of: menu, matching: find.text('Cladogram')),
          findsOneWidget);
    });

    testWidgets('Fold button folds the selected branch', (tester) async {
      await pumpExplorer(tester);
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      final Finder fold = find.byKey(const ValueKey('tree-fold-button'));
      // Boxes are in Highlight and label, not a button of their own.
      expect(find.byKey(const ValueKey('tree-box-button')), findsNothing);
      expect(fold, findsNothing);
      c.select(4, reveal: false);
      await tester.pump();
      await tester.tap(find.byTooltip('Fold selected branch'));
      await tester.pumpAndSettle();
      expect(shownCount(c), 3);
      expect(c.selectedNodes, [4]);
      await tester.tap(find.byTooltip('Unfold selected branch'));
      await tester.pumpAndSettle();
      expect(shownCount(c), 5);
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
      expect(cursorLabel(c), 'Rattus rattus');
      expect(find.text('Rattus rattus · Lengths 0.12'), findsOneWidget);
      expect(find.byTooltip('Save tree · unsaved changes'), findsNothing);
      // F2 opens it again, now with Reset to the file's name.
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(find.text('In the file: Taxon_A. Save the tree to keep it.'),
          findsOneWidget);
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(cursorLabel(c), 'Taxon_A');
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
      final MemoryTreeSource source = simpleTree();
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

    testWidgets('Selected actions come last, only with a selection',
        (tester) async {
      await pumpExplorer(tester, size: const Size(1920, 1200));
      List<String?> labels() => [
            for (final ViewerToolbarGroup group in tester.widgetList(
              find.descendant(
                of: find.byType(TreeToolbar),
                matching: find.byType(ViewerToolbarGroup),
              ),
            ))
              group.label,
          ];
      expect(labels().indexOf('Selection'), labels().indexOf('Layout') + 1);
      expect(labels(), isNot(contains('Selected')));
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      c.select(4, reveal: false);
      await tester.pump();
      expect(labels().last, 'Selected');
      c.clearSelection();
      await tester.pump();
      expect(labels(), isNot(contains('Selected')));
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
        densityLoader: (_) async => DensitySource(),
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
        densityLoader: (_) async => DensitySource(),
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
        densityLoader: (_) async => DensitySource(),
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
        densityLoader: (_) async => DensitySource(),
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
        densityLoader: (_) async => DensitySource(),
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
      await pumpExplorer(tester, size: const Size(1920, 1200));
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
      final SourcesSource source = SourcesSource();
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

    testWidgets('Legend has its own button, apart from Support',
        (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.byTooltip('Support'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tree-legend')), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Legend'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tree-legend')), findsOneWidget);
    });

    testWidgets('Legend settings show with the legend', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      await tester.tap(find.byTooltip('Legend'));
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
      // Custom shows a text size; bold and italic style the text.
      expect(find.byKey(const ValueKey('tree-legend-font-size')), findsNothing);
      final Finder custom = find.descendant(
        of: find.byKey(const ValueKey('tree-legend-size')),
        matching: find.text('Custom'),
      );
      await tester.ensureVisible(custom);
      await tester.tap(custom);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tree-legend-font-size')), findsOne);
      for (final String key in ['tree-legend-bold', 'tree-legend-italic']) {
        await tester.ensureVisible(find.byKey(ValueKey(key)));
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
      }
      final TreeViewStyle style = container.read(treeViewStyleProvider);
      expect(style.legendBackground, TreeLegendBackground.outline);
      expect(style.legendItems.contains(TreeLegendItem.bars), isFalse);
      expect(style.legendSize, TreeLegendSize.custom);
      expect((style.legendBold, style.legendItalic), (true, true));
      expect(tester.takeException(), isNull);
      container
          .read(treeViewStyleProvider.notifier)
          .update(const TreeViewStyle());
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
          timescaleChartProvider.overrideWith(NoTimescaleChart.new),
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

    tree.complete(TreeViewData(simpleTree()));
    await tester.pump();
    await tester.pump();
    expect(counts, 1);
    expect(find.byType(TreeExplorer), findsOneWidget);
  });
}
