import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/screens/viewers/tree/tree_scroll_view.dart';
import 'package:segui/screens/viewers/tree/tree_shape.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';
import 'package:segui/styles/segui_icons.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'tree_test_utils.dart';

void main() {
  group('TreeExplorer', () {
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
            timescaleChartProvider.overrideWith(NoTimescaleChart.new),
            treeDataProvider.overrideWith(
              (ref, args) => args.index == 0
                  ? Future.value(TreeViewData(simpleTree()))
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

      second.complete(TreeViewData(simpleTree()));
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
      await pumpExplorer(tester, size: const Size(1920, 1200));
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
      await pumpExplorer(tester,
          size: const Size(1920, 1200), source: TimeTreeSource());
      final SegmentedButton<TreeLayoutScale> scales =
          tester.widget(find.byType(SegmentedButton<TreeLayoutScale>));
      expect(scales.selected, {TreeLayoutScale.heights});
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)));
      container.read(treeViewStyleProvider.notifier).update(
            container.read(treeViewStyleProvider).copyWith(showTopRuler: true),
          );
      await tester.pumpAndSettle();
      // The bottom ruler is on from the start.
      expect(find.byType(TreeRuler), findsNWidgets(2));
      expect(find.text('Node bars'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tree-node-bars')),
          matching: find.text('height_95%_HPD'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Values past five are listed under More', (tester) async {
      await pumpExplorer(tester,
          size: const Size(1920, 1200), source: ManyValuesSource());
      final Finder chips = find.descendant(
        of: find.byType(TreeValueChips),
        matching: find.byType(FilterChip),
      );
      // Five values and More.
      expect(chips, findsNWidgets(6));
      expect(find.widgetWithText(FilterChip, 'value 5'), findsNothing);
      final TreeViewController controller =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      final Set<int> before = {...controller.visibleLayers};
      await tester.tap(find.byKey(const ValueKey('tree-more-values')));
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxMenuButton), findsNWidgets(2));
      // The list stays open to pick several.
      await tester.tap(find.widgetWithText(CheckboxMenuButton, 'value 5'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxMenuButton, 'value 6'));
      await tester.pumpAndSettle();
      expect(controller.visibleLayers, {...before, 5, 6});
      expect(find.text('More (2)'), findsOneWidget);
    });

    testWidgets('Laptops fit the value groups on one line', (tester) async {
      await pumpExplorer(
        tester,
        source: ManyValuesSource(),
        size: const Size(1280, 800),
      );
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      // Two values and More, which lists the other five.
      expect(
        find.descendant(
          of: find.byType(TreeValueChips),
          matching: find.byType(FilterChip),
        ),
        findsNWidgets(3),
      );
      await tester.tap(find.byKey(const ValueKey('tree-more-values')));
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxMenuButton), findsNWidgets(5));
      await tester.tap(find.widgetWithText(CheckboxMenuButton, 'value 5'));
      await tester.pumpAndSettle();
      expect(c.visibleLayers, contains(5));
      await tester.tap(find.byKey(const ValueKey('tree-more-values')));
      await tester.pumpAndSettle();
      // Color by opens a menu of every value.
      await tester.tap(find.byKey(const ValueKey('tree-color-by')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'value 1'));
      await tester.pumpAndSettle();
      expect(c.colorBy?.layer, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Laptops pick node bars and the overview from menus',
        (tester) async {
      await pumpExplorer(
        tester,
        source: TimeTreeSource(),
        size: const Size(1280, 800),
      );
      await tester.pumpAndSettle();
      final TreeViewController c =
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
      final Iterable<double> middles = tester
          .widgetList(
            find.descendant(
              of: find.byType(TreeLayerBar),
              matching: find.byType(ViewerToolbarGroup),
            ),
          )
          .map((group) => tester.getCenter(find.byWidget(group)).dy);
      expect(middles, hasLength(4));
      expect(middles.toSet(), hasLength(1));
      expect(c.barLayer, 3);
      // Test fonts are wide, so the last group may need a scroll.
      await tester.ensureVisible(find.byKey(const ValueKey('tree-node-bars')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tree-node-bars')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'None'));
      await tester.pumpAndSettle();
      expect(c.barLayer, isNull);
      await tester.ensureVisible(find.byType(TreeOverviewMenu));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TreeOverviewMenu));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Node age density'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(TreeOverviewMenu),
          matching: find.text('Node age density'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Cite sits outside the tree while a timescale shows',
        (tester) async {
      await pumpExplorer(
        tester,
        source: TimeTreeSource(),
        timescale: EmptyTimescaleChart.new,
      );
      await tester.pumpAndSettle();
      final Finder cite = find.widgetWithText(TextButton, 'Cite');
      expect(
        find.descendant(of: find.byType(TreeStatusBar), matching: cite),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(cite).dy,
        greaterThanOrEqualTo(
          tester.getBottomLeft(find.byType(TreeScrollView)).dy,
        ),
      );
      tester
          .widget<TreeCanvas>(find.byType(TreeCanvas))
          .controller
          .setScale(TreeLayoutScale.lengths);
      await tester.pumpAndSettle();
      expect(cite, findsNothing);
    });

    testWidgets('Dated trees start with the bottom ruler', (tester) async {
      await pumpExplorer(tester, source: TimeTreeSource());
      TreeViewStyle shown() =>
          tester.widget<TreeCanvas>(find.byType(TreeCanvas)).viewStyle;
      expect(
        tester.widget<TreeRuler>(find.byType(TreeRuler)).edge,
        TreeRulerEdge.bottom,
      );
      expect(shown().showScaleBar, isFalse);
      final TreeViewStyleNotifier styles =
          ProviderScope.containerOf(tester.element(find.byType(TreeExplorer)))
              .read(treeViewStyleProvider.notifier);
      styles.update(shown().copyWith(showScaleBar: true));
      await tester.pumpAndSettle();
      expect(shown().showScaleBar, isTrue);
      expect(shown().showBottomRuler, isTrue);
      // On lengths, the ruler goes and the chosen bar stays.
      tester
          .widget<TreeCanvas>(find.byType(TreeCanvas))
          .controller
          .setScale(TreeLayoutScale.lengths);
      await tester.pumpAndSettle();
      expect(find.byType(TreeRuler), findsNothing);
      expect(shown().showScaleBar, isTrue);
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
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Legend'));
      await tester.pumpAndSettle();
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
      await pumpExplorer(tester, source: IqtreeSource());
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
      await pumpExplorer(tester, source: TimeTreeSource());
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
      await pumpExplorer(tester, source: HugeSource());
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
      expect(shownCount(c), 3);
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

    testWidgets('The shape button and menu draw each shape', (tester) async {
      await pumpExplorer(tester, size: const Size(1400, 900));
      await tester.pumpAndSettle();
      final Finder button = find.byTooltip('Shape: Rectangular');
      Finder iconOf(Finder parent, IconData icon) =>
          find.descendant(of: parent, matching: find.byIcon(icon));
      expect(
        iconOf(button, SeguiIcons.treeRectangularOutlined),
        findsOneWidget,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      for (final TreeViewShape shape in TreeViewShape.values) {
        expect(
          iconOf(
            find.widgetWithText(
              PopupMenuItem<TreeViewShape>,
              treeShapeNames[shape]!,
            ),
            treeShapeIcon(shape),
          ),
          findsOneWidget,
        );
      }
      await tester.tap(find.text('Circular'));
      await tester.pumpAndSettle();
      expect(
        iconOf(
          find.byTooltip('Shape: Circular'),
          SeguiIcons.treeCircularOutlined,
        ),
        findsOneWidget,
      );
    });

    test('Opening the composer and adding to it have their own icons', () {
      expect(ViewerAction.figures.icon, SeguiIcons.composerOutlined);
      expect(treeComposerIcon(false), SeguiIcons.composerAddOutlined);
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
          matching: find.byIcon(SeguiIcons.treeCircularOutlined),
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
  });
}
