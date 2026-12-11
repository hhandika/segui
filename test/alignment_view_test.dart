import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:segui/screens/viewers/alignment/alignment_axes.dart';
import 'package:segui/screens/viewers/alignment/alignment_grid.dart';
import 'package:segui/screens/viewers/alignment/alignment_overview.dart';
import 'package:segui/screens/viewers/alignment/alignment_partitions.dart';
import 'package:segui/screens/viewers/alignment/alignment_toolbar.dart';
import 'package:segui/screens/viewers/alignment/alignment_view.dart';
import 'package:segui/screens/viewers/alignment/window_sidebar.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

Uint8List _seq(String residues) => Uint8List.fromList(residues.codeUnits);

AlignmentViewData _data(List<String> rows, {bool isDna = true}) {
  return AlignmentViewData.fromSequences(
    [for (int i = 0; i < rows.length; i++) 'taxon_$i'],
    rows.map(_seq).toList(),
    isDna: isDna,
  );
}

List<Uint8List> _rows(AlignmentViewData data) {
  return (data.residues as MemoryResidues).rows;
}

void main() {
  group('VisibleRange', () {
    test('Covers partly visible items at both edges', () {
      final VisibleRange range = VisibleRange.of(
        offset: 15,
        extent: 30,
        itemSize: 10,
        count: 100,
      );
      expect(range, const VisibleRange(1, 5));
    });

    test('Stops at the item count', () {
      final VisibleRange range = VisibleRange.of(
        offset: 0,
        extent: 500,
        itemSize: 10,
        count: 12,
      );
      expect(range, const VisibleRange(0, 12));
    });

    test('Is empty without a viewport', () {
      final VisibleRange range = VisibleRange.of(
        offset: 0,
        extent: 0,
        itemSize: 10,
        count: 12,
      );
      expect(range.length, 0);
    });
  });

  group('AlignmentWindows', () {
    const AlignmentWindows windows = AlignmentWindows(length: 2500, size: 1000);

    test('Counts a shorter last window', () {
      expect(windows.count, 3);
      expect(windows.startOf(2), 2000);
      expect(windows.endOf(2), 2500);
    });

    test('Maps sites to windows and clamps', () {
      expect(windows.windowOf(0), 0);
      expect(windows.windowOf(999), 0);
      expect(windows.windowOf(1000), 1);
      expect(windows.windowOf(9999), 2);
      expect(windows.clamp(-1), 0);
      expect(windows.clamp(5), 2);
    });

    test('Handles an empty alignment', () {
      const AlignmentWindows empty = AlignmentWindows(length: 0, size: 500);
      expect(empty.count, 0);
      expect(empty.windowOf(10), 0);
      expect(empty.clamp(3), 0);
    });
  });

  group('UngappedIndex', () {
    test('Skips gaps and missing data', () {
      final UngappedIndex index = UngappedIndex([_seq('A--C?G')]);
      expect(index.positionOf(0, 0), 1);
      expect(index.positionOf(0, 1), isNull);
      expect(index.positionOf(0, 3), 2);
      expect(index.positionOf(0, 4), isNull);
      expect(index.positionOf(0, 5), 3);
      expect(index.positionOf(0, 6), isNull);
    });
  });

  group('isAlignmentViewable', () {
    test('Accepts FASTA, NEXUS, and PHYLIP only', () {
      expect(isAlignmentViewable(File(p.join('data', 'locus.FAS'))), isTrue);
      expect(isAlignmentViewable(File(p.join('data', 'locus.nex'))), isTrue);
      expect(isAlignmentViewable(File(p.join('data', 'locus.phy'))), isTrue);
      expect(isAlignmentViewable(File(p.join('data', 'reads.fq'))), isFalse);
      expect(isAlignmentViewable(File(p.join('data', 'reads.gz'))), isFalse);
    });
  });

  group('ResiduePalette', () {
    test('Colors bases apart and gaps alike', () {
      final ResiduePalette palette =
          ResiduePalette.nucleotide(Brightness.light);
      final Set<Color> bases = {
        for (final int code in 'ACGT'.codeUnits) palette.colorOf(code),
      };
      expect(bases, hasLength(4));
      expect(palette.colorOf(0x2D), palette.gap);
      expect(palette.colorOf(0x3F), palette.gap);
      expect(palette.colorOf(0x55), palette.colorOf(0x54));
    });

    test('Compares by colors so a new scheme rebuilds the grid', () {
      expect(
        ResiduePalette.nucleotide(Brightness.light),
        ResiduePalette.nucleotide(Brightness.light),
      );
      expect(
        ResiduePalette.nucleotide(Brightness.light),
        isNot(ResiduePalette.nucleotide(Brightness.dark)),
      );
      expect(
        ResiduePalette.nucleotide(Brightness.light).groups,
        isNotEmpty,
      );
    });
  });

  group('AlignmentViewSettings', () {
    test('Zoom stays within the cell range', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final AlignmentViewSettingsNotifier notifier =
          container.read(alignmentViewSettingsProvider.notifier);
      notifier.setCellSize(1000);
      expect(container.read(alignmentViewSettingsProvider).cellSize,
          SeguiAlignmentLayout.cellMax);
      notifier.setCellSize(0);
      expect(container.read(alignmentViewSettingsProvider).cellSize,
          SeguiAlignmentLayout.cellMin);
      expect(container.read(alignmentViewSettingsProvider).rowHeight,
          SeguiAlignmentLayout.rowMin);
    });

    test('Overview mode is kept when set', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(alignmentViewSettingsProvider).overviewMode,
          AlignmentOverviewMode.residues);
      container
          .read(alignmentViewSettingsProvider.notifier)
          .setOverviewMode(AlignmentOverviewMode.missing);
      expect(container.read(alignmentViewSettingsProvider).overviewMode,
          AlignmentOverviewMode.missing);
    });

    test('Missing data is shared out by taxon and site bins', () async {
      final AlignmentViewData data = _data(['ACGT', 'A-?-', 'AC', 'ACGT']);
      final List<double> grid = await data.residues.occupancyGrid(2, 2);
      expect(grid, [0.75, 0.5, 1.0, 0.5]);
      // Bins are capped at the taxa and sites there are.
      expect((await data.residues.occupancyGrid(10, 10)).length, 16);
    });

    test('Changing window size keeps the first site in view', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final AlignmentViewSettingsNotifier notifier =
          container.read(alignmentViewSettingsProvider.notifier);
      notifier.setWindow(3); // Sites 3,001-4,000.
      notifier.setWindowSize(500);
      expect(container.read(alignmentViewSettingsProvider).window, 6);
    });
  });

  group('RowSelection', () {
    final List<int> order = [0, 1, 2, 3, 4];

    test('A plain tap selects one row, and again clears it', () {
      final RowSelection one = const RowSelection().tap(2, order);
      expect(one.rows, {2});
      expect(one.tap(2, order).rows, isEmpty);
      expect(one.tap(3, order).rows, {3});
    });

    test('Shift extends over the display order', () {
      final RowSelection range =
          const RowSelection().tap(1, order).tap(3, order, extend: true);
      expect(range.rows, {1, 2, 3});
      final RowSelection pinned = range.tap(0, [3, 1, 0, 2], extend: true);
      expect(pinned.rows, {0, 1, 2, 3});
    });

    test('Ctrl or Cmd toggles rows', () {
      final RowSelection rows = const RowSelection()
          .tap(0, order, toggle: true)
          .tap(4, order, toggle: true)
          .tap(0, order, toggle: true);
      expect(rows.rows, {4});
    });

    test('Orders pinned and hidden rows', () {
      final RowSelection rows =
          const RowSelection().tap(3, order).tap(1, order, toggle: true);
      expect(rows.orderOf(5), order);
      expect(rows.copyWith(pinSelected: true).orderOf(5), [1, 3, 0, 2, 4]);
      expect(rows.copyWith(showOnlySelected: true).orderOf(5), [1, 3]);
    });

    test('Clearing turns off pinning and filtering', () {
      final RowSelection rows = const RowSelection()
          .tap(3, order)
          .copyWith(showOnlySelected: true, pinSelected: true)
          .tap(3, order);
      expect(rows.isEmpty, isTrue);
      expect(rows.showOnlySelected, isFalse);
      expect(rows.pinSelected, isFalse);
      expect(rows.orderOf(5), order);
    });
  });

  test('fastaOf writes selected sequences in alignment order', () {
    final AlignmentViewData data = _data(['AC-T', 'GGCC', 'TTAA']);
    expect(
      fastaOf(data.names, _rows(data), {2, 0}),
      '>taxon_0\nAC-T\n>taxon_2\nTTAA\n',
    );
  });

  group('AlignmentPartitionIndex', () {
    const AlignmentPartition a =
        AlignmentPartition(name: 'a', start: 0, end: 5, subsets: []);
    const AlignmentPartition b =
        AlignmentPartition(name: 'b', start: 5, end: 10, subsets: []);
    const AlignmentPartition c =
        AlignmentPartition(name: 'c', start: 20, end: 30, subsets: []);
    final AlignmentPartitionIndex index = AlignmentPartitionIndex([a, b, c]);

    test('Finds the partition holding a site', () {
      expect(index.indexAt(0), 0);
      expect(index.indexAt(4), 0);
      expect(index.indexAt(5), 1);
      expect(index.indexAt(15), isNull);
      expect(index.indexAt(29), 2);
      expect(index.indexAt(30), isNull);
    });

    test('Steps to neighbors', () {
      expect(index.nextAfter(0), 1);
      expect(index.nextAfter(15), 2);
      expect(index.nextAfter(20), isNull);
      expect(index.previousBefore(7), 1);
      expect(index.previousBefore(5), 0);
      expect(index.previousBefore(0), isNull);
      expect(index.nearest(15), 1);
    });
  });

  group('parseGoTo', () {
    final AlignmentViewData data = AlignmentViewData.fromSequences(
      ['alpha', 'locus_beta'],
      [_seq('ACGT' * 5), _seq('ACGT' * 5)],
      partitions: const [
        AlignmentPartition(name: 'locus_1', start: 0, end: 10, subsets: []),
        AlignmentPartition(name: 'locus_2', start: 10, end: 20, subsets: []),
      ],
    );

    test('Reads sites, partitions, and taxa', () {
      expect(parseGoTo(data, '1,2').site, 11);
      expect(parseGoTo(data, 'LOCUS_2').partition, 1);
      expect(parseGoTo(data, 'locus_2:3').site, 12);
      expect(parseGoTo(data, 'alpha').row, 0);
      expect(parseGoTo(data, 'alpha:4').site, 3);
      // A taxon wins over part of a partition name.
      expect(parseGoTo(data, 'beta').row, 1);
      expect(parseGoTo(data, 'cus_1').partition, 0);
    });

    test('Explains what it cannot read', () {
      expect(parseGoTo(data, '').error, 'Enter a site, partition, or taxon.');
      expect(parseGoTo(data, '21').error, 'Enter a site from 1 to 20.');
      expect(parseGoTo(data, 'locus_1:11').error,
          'Enter a site from 1 to 10 in locus_1.');
      expect(
          parseGoTo(data, 'zzz').error, 'No taxon or partition matches "zzz".');
    });

    test('Suggests exact and prefix matches first', () {
      expect(goToMatches(data, 'locus_2'), [1]);
      expect(goToMatches(data, 'cus'), [0, 1]);
      expect(goToMatches(data, '12'), isEmpty);
    });
  });

  group('AlignmentExplorer with partitions', () {
    final AlignmentViewData data = AlignmentViewData.fromSequences(
      [for (int i = 0; i < 4; i++) 'taxon_$i'],
      [for (int i = 0; i < 4; i++) _seq('ACGT' * 500)],
      partitions: const [
        AlignmentPartition(name: 'locus_1', start: 0, end: 800, subsets: []),
        AlignmentPartition(
            name: 'locus_2',
            start: 800,
            end: 1400,
            subsets: [],
            model: 'GTR+G'),
        AlignmentPartition(
            name: 'locus_3', start: 1400, end: 2000, subsets: []),
      ],
    );

    Future<void> pumpExplorer(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: AlignmentExplorer(fileName: 'concat.fas', data: data),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('Shows the track, list, and current partition', (tester) async {
      await pumpExplorer(tester);
      expect(find.byType(AlignmentPartitionTrack), findsOneWidget);
      expect(find.text('locus_1 · 1 of 3'), findsOneWidget);
      expect(find.byType(PartitionSidebar), findsOneWidget);
      expect(
          find.textContaining('801–1,400 · 600 sites · GTR+G'), findsOneWidget);
    });

    testWidgets('Next partition scrolls to its first site', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.byTooltip('Next partition'));
      await tester.pump();
      await tester.pump();
      expect(find.text('locus_2 · 2 of 3'), findsOneWidget);
      expect(find.textContaining('Showing sites 801–'), findsOneWidget);
    });

    testWidgets('Tapping a partition in the list goes to it', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.text('locus_3'));
      await tester.pump();
      await tester.pump();
      expect(find.text('locus_3 · 3 of 3'), findsOneWidget);
    });

    testWidgets('Go to takes a partition or a site within it', (tester) async {
      await pumpExplorer(tester);
      final Finder field = find.widgetWithText(TextField, 'Go to');
      await tester.enterText(field, 'cus_3');
      await tester.pump();
      // Suggestions list matching partitions.
      expect(find.widgetWithText(ListTile, 'locus_3'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();
      await tester.pump();
      expect(find.text('locus_3 · 3 of 3'), findsOneWidget);

      await tester.enterText(field, 'locus_2:5');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('site 805'), findsOneWidget);
      expect(
          find.textContaining('locus_2 (2/3) site 5 of 600'), findsOneWidget);

      await tester.enterText(field, 'locus_2:900');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();
      expect(
          find.text('Enter a site from 1 to 600 in locus_2.'), findsOneWidget);
    });

    testWidgets('The side list switches to windows', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.text('Windows'));
      await tester.pump();
      expect(find.byType(PartitionSidebar), findsNothing);
      expect(find.byType(WindowSidebar), findsOneWidget);
    });

    testWidgets('The overview switches modes with a legend key',
        (tester) async {
      await pumpExplorer(tester);
      for (final (AlignmentOverviewMode mode, String key) in const [
        (AlignmentOverviewMode.occupancy, 'Taxa with data'),
        (AlignmentOverviewMode.variable, 'Informative'),
        (AlignmentOverviewMode.missing, 'No data'),
        (AlignmentOverviewMode.residues, 'Gap'),
      ]) {
        await tester.tap(find.byType(DropdownButton<AlignmentOverviewMode>));
        await tester.pumpAndSettle();
        await tester.tap(find.text(mode.label).last);
        await tester.pumpAndSettle();
        final AlignmentOverview overview =
            tester.widget(find.byType(AlignmentOverview));
        expect(overview.mode, mode);
        expect(
          find.descendant(
            of: find.byType(AlignmentLegend),
            matching: find.text(key),
          ),
          findsOneWidget,
        );
      }
    });
  });

  group('AlignmentExplorer', () {
    final AlignmentViewData data = _data([
      for (int i = 0; i < 20; i++) ('ACGT-' * 600).substring(i),
    ]);

    Future<void> pumpExplorer(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: AlignmentExplorer(fileName: 'locus.fas', data: data),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('Shows the summary and first window', (tester) async {
      await pumpExplorer(tester);
      expect(find.textContaining('20 taxa'), findsOneWidget);
      expect(find.textContaining('3,000 sites'), findsOneWidget);
      expect(find.textContaining('unaligned'), findsOneWidget);
      expect(find.text('1–1,000 (1 of 3)'), findsOneWidget);
    });

    testWidgets('Next window pages forward', (tester) async {
      await pumpExplorer(tester);
      await tester.tap(find.byTooltip('Next window'));
      await tester.pump();
      await tester.pump();
      expect(find.text('1,001–2,000 (2 of 3)'), findsOneWidget);
    });

    testWidgets('Zoom buttons change the cell size', (tester) async {
      await pumpExplorer(tester);
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(AlignmentExplorer)),
      );
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      expect(
        container.read(alignmentViewSettingsProvider).cellSize,
        SeguiAlignmentLayout.cellDefault + SeguiAlignmentLayout.cellStep,
      );
      await tester.tap(find.byTooltip('Zoom out'));
      await tester.tap(find.byTooltip('Zoom out'));
      await tester.pump();
      expect(
        container.read(alignmentViewSettingsProvider).cellSize,
        SeguiAlignmentLayout.cellDefault - SeguiAlignmentLayout.cellStep,
      );
    });

    testWidgets('Repeated zoom keeps the middle site', (tester) async {
      await pumpExplorer(tester);
      final List<ScrollableState> grid = tester
          .stateList<ScrollableState>(find.descendant(
            of: find.byType(AlignmentGrid),
            matching: find.byWidgetPredicate((w) => w is Scrollable),
          ))
          .toList();
      final ScrollPosition horizontal =
          grid.firstWhere((s) => s.position.axis == Axis.horizontal).position;
      horizontal.jumpTo(5000);
      await tester.pump();
      final double half = horizontal.viewportDimension / 2;
      final double site =
          (horizontal.pixels + half) / SeguiAlignmentLayout.cellDefault;
      await tester.tap(find.byTooltip('Zoom out'));
      await tester.tap(find.byTooltip('Zoom out'));
      await tester.pump();
      await tester.pump();
      const double cell =
          SeguiAlignmentLayout.cellDefault - 2 * SeguiAlignmentLayout.cellStep;
      expect((horizontal.pixels + half) / cell, closeTo(site, 1));
    });

    testWidgets('Tapping names selects sequences', (tester) async {
      await pumpExplorer(tester);
      final Finder names = find.byType(AlignmentNames);
      final Offset topLeft = tester.getTopLeft(names);
      const double row = SeguiAlignmentLayout.cellDefault;
      await tester.tapAt(topLeft + const Offset(20, row * 2.5));
      await tester.pump();
      expect(find.text('1 selected'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.tapAt(topLeft + const Offset(20, row * 5.5));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pump();
      expect(find.text('4 selected'), findsOneWidget);
      await tester.tap(find.text('Only selected'));
      await tester.pump();
      final AlignmentGrid grid = tester.widget(find.byType(AlignmentGrid));
      expect(grid.rowOrder, [2, 3, 4, 5]);
      await tester.tap(find.text('Clear'));
      await tester.pump();
      expect(find.textContaining('selected'), findsNothing);
      expect(
        tester.widget<AlignmentGrid>(find.byType(AlignmentGrid)).rowOrder,
        hasLength(20),
      );
    });

    testWidgets('Copy as FASTA copies the selected sequences', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await pumpExplorer(tester);
      await tester.tapAt(
        tester.getTopLeft(find.byType(AlignmentNames)) + const Offset(20, 4),
      );
      await tester.pump();
      await tester.tap(find.text('Copy as FASTA'));
      await tester.pump();
      expect(copied, startsWith('>taxon_0\nACGT-'));
      expect(find.text('Copied 1 sequence'), findsOneWidget);
    });

    testWidgets('Dragging the divider resizes the names', (tester) async {
      await pumpExplorer(tester);
      double width() => tester.getSize(find.byType(AlignmentNames)).width;
      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(AlignmentNameDivider)),
      );
      // Past the drag threshold, so later moves resize one to one.
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      final double start = width();
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(width(), start + 60);
      await gesture.moveBy(const Offset(-1000, 0));
      await tester.pump();
      expect(width(), SeguiAlignmentLayout.nameColumnMin);
      await gesture.up();
      // Let the divider's double-tap timer expire.
      await tester.pump(kDoubleTapTimeout);
    });

    testWidgets('Go to matches tool form fields and fits its text',
        (tester) async {
      await pumpExplorer(tester);
      final Finder field = find.widgetWithText(TextField, 'Go to');
      final InputDecorator decorator = tester.widget(
        find.descendant(of: field, matching: find.byType(InputDecorator)),
      );
      final InputBorder border = decorator.decoration.enabledBorder!;
      expect(
        (border as OutlineInputBorder).borderRadius,
        BorderRadius.circular(SeguiFormLayout.fieldRadius),
      );
      final double width = tester.getSize(field).width;
      final double label = tester.getSize(find.text('Go to')).width;
      expect(width, greaterThan(label));
      expect(width, lessThanOrEqualTo(SeguiAlignmentLayout.siteFieldMax));
    });

    testWidgets('Hiding the settings gives the grid more room', (tester) async {
      await pumpExplorer(tester);
      double gridHeight() => tester.getSize(find.byType(AlignmentGrid)).height;
      final double start = gridHeight();
      expect(find.byType(AlignmentToolbar), findsOneWidget);

      await tester.tap(find.byTooltip(RegExp('^Hide settings')));
      await tester.pumpAndSettle();
      expect(find.byType(AlignmentToolbar), findsNothing);
      expect(find.byType(AlignmentOverview), findsNothing);
      // The summary and go to stay in view.
      expect(find.textContaining('20 taxa'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Go to'), findsOneWidget);
      expect(gridHeight(), greaterThan(start));

      await tester.tap(find.byTooltip(RegExp('^Show settings')));
      await tester.pumpAndSettle();
      expect(find.byType(AlignmentToolbar), findsOneWidget);
      expect(gridHeight(), start);
    });

    testWidgets('The last sequence clears the panel border', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Taller than the grid, so it scrolls.
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: AlignmentExplorer(
              fileName: 'tall.fas',
              data: _data([for (int i = 0; i < 100; i++) 'ACGT' * 50]),
            ),
          ),
        ),
      ));
      await tester.pump();
      final ScrollPosition vertical = tester
          .stateList<ScrollableState>(find.descendant(
            of: find.byType(AlignmentGrid),
            matching: find.byWidgetPredicate((w) => w is Scrollable),
          ))
          .firstWhere((s) => s.position.axis == Axis.vertical)
          .position;
      const double rows = 100 * SeguiAlignmentLayout.cellDefault;
      expect(
        vertical.maxScrollExtent + vertical.viewportDimension,
        rows + SeguiAlignmentLayout.gridBottomPadding,
      );
    });

    testWidgets('Selection toggles with the platform key', (tester) async {
      Future<void> tapName(int row) => tester.tapAt(
            tester.getTopLeft(find.byType(AlignmentNames)) +
                Offset(20, SeguiAlignmentLayout.cellDefault * (row + 0.5)),
          );
      for (final (
            TargetPlatform platform,
            LogicalKeyboardKey key,
            LogicalKeyboardKey other
          ) in [
        (
          TargetPlatform.macOS,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.controlLeft
        ),
        (
          TargetPlatform.linux,
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.metaLeft
        ),
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        await pumpExplorer(tester);
        await tapName(0);
        await tester.pump();
        // The other platform's key starts a new selection.
        await tester.sendKeyDownEvent(other);
        await tapName(1);
        await tester.sendKeyUpEvent(other);
        await tester.pump();
        expect(find.text('1 selected'), findsOneWidget, reason: '$platform');
        await tester.sendKeyDownEvent(key);
        await tapName(2);
        await tester.sendKeyUpEvent(key);
        await tester.pump();
        expect(find.text('2 selected'), findsOneWidget, reason: '$platform');
        await tester.pumpWidget(const SizedBox());
      }
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Rejects a site outside the alignment', (tester) async {
      await pumpExplorer(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Go to'), '99999');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();
      expect(find.text('Enter a site from 1 to 3,000.'), findsOneWidget);
    });
  });

  group('AlignmentExplorer on phones', () {
    final AlignmentViewData data = _data([
      for (int i = 0; i < 20; i++) ('ACGT-' * 600).substring(i),
    ]);

    Future<void> pumpPhone(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: AlignmentExplorer(fileName: 'locus.fas', data: data),
          ),
        ),
      ));
      await tester.pump();
    }

    // Sheets have nothing that animates forever, but window stats load
    // asynchronously, so pump past the sheet animation instead of settling.
    Future<void> pumpSheet(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    AlignmentViewSettings settingsOf(WidgetTester tester) {
      return ProviderScope.containerOf(
        tester.element(find.byType(AlignmentGrid)),
      ).read(alignmentViewSettingsProvider);
    }

    testWidgets('Keeps zoom and overview, and only the grid scrolls',
        (tester) async {
      await pumpPhone(tester);
      expect(find.byType(CustomScrollView), findsNothing);
      expect(find.byType(AlignmentToolbar), findsNothing);
      expect(find.byType(AlignmentZoomControls), findsOneWidget);
      expect(find.byType(AlignmentOverview), findsOneWidget);
      expect(find.textContaining('Pinch to zoom'), findsOneWidget);
      // The grid reaches down to the detail line at the bottom.
      expect(
        tester.getBottomLeft(find.byType(AlignmentGrid)).dy,
        greaterThan(800 - SeguiControlSize.touchTarget * 2),
      );
    });

    testWidgets('The overview folds away for a taller grid', (tester) async {
      await pumpPhone(tester);
      final double top = tester.getTopLeft(find.byType(AlignmentGrid)).dy;
      await tester.tap(find.byTooltip('Hide overview'));
      await pumpSheet(tester);
      expect(find.byType(AlignmentOverview), findsNothing);
      expect(settingsOf(tester).showSettings, isFalse);
      expect(tester.getTopLeft(find.byType(AlignmentGrid)).dy, lessThan(top));
      await tester.tap(find.byTooltip('Show overview'));
      await pumpSheet(tester);
      expect(find.byType(AlignmentOverview), findsOneWidget);
    });

    testWidgets('Settings open in a sheet', (tester) async {
      await pumpPhone(tester);
      await tester.tap(find.byTooltip('View settings'));
      await pumpSheet(tester);
      expect(find.byType(AlignmentSettingsSheet), findsOneWidget);
      expect(
        find.byType(SheetRadioChoice<AlignmentOverviewMode>),
        findsOneWidget,
      );
      expect(find.byType(SheetRadioChoice<int>), findsOneWidget);
      // Bottom sheets close with a swipe, so they have no Done.
      expect(find.text('Done'), findsNothing);
      // Color modes are saved, which needs preferences; letters are not.
      await tester.tap(find.text('Letters'));
      await tester.pump();
      expect(settingsOf(tester).showLetters, isFalse);
      await tester.tap(find.byTooltip('Next window'));
      await tester.pump();
      expect(find.text('1,001–2,000 (2 of 3)'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Go to'), '2500');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await pumpSheet(tester);
      expect(find.byType(AlignmentSettingsSheet), findsNothing);
      expect(find.textContaining('site 2,500'), findsOneWidget);
    });

    testWidgets('The window list opens in a sheet', (tester) async {
      await pumpPhone(tester);
      expect(find.byType(WindowSidebar), findsNothing);
      await tester.tap(find.byTooltip('Windows'));
      await pumpSheet(tester);
      expect(find.byType(WindowSidebar), findsOneWidget);
      await tester.tap(find.text('2,001–3,000'));
      await pumpSheet(tester);
      expect(find.byType(WindowSidebar), findsNothing);
      expect(settingsOf(tester).window, 2);
    });

    testWidgets('Tapping a cell shows its details', (tester) async {
      await pumpPhone(tester);
      const double cell = SeguiAlignmentLayout.cellDefault;
      await tester.tapAt(
        tester.getTopLeft(find.byType(AlignmentGrid)) +
            const Offset(cell * 2.5, cell * 0.5),
      );
      await tester.pump();
      expect(find.textContaining('taxon_0 · site 3'), findsOneWidget);
    });

    testWidgets('Selected sequences have actions in a sheet', (tester) async {
      await pumpPhone(tester);
      final Offset topLeft = tester.getTopLeft(find.byType(AlignmentNames));
      await tester.tapAt(
        topLeft + const Offset(20, SeguiAlignmentLayout.cellDefault * 1.5),
      );
      await tester.pump();
      // Taps add names without holding a key.
      await tester.tapAt(
        topLeft + const Offset(20, SeguiAlignmentLayout.cellDefault * 3.5),
      );
      await tester.pump();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tapAt(
        topLeft + const Offset(20, SeguiAlignmentLayout.cellDefault * 3.5),
      );
      await tester.pump();
      await tester.tap(find.text('1 selected'));
      await pumpSheet(tester);
      expect(find.byType(AlignmentSelectionSheet), findsOneWidget);
      await tester.tap(find.text('Pin to top'));
      await tester.pump();
      await tester.tap(find.text('Clear selection'));
      await pumpSheet(tester);
      expect(find.byType(AlignmentSelectionSheet), findsNothing);
      expect(find.text('1 selected'), findsNothing);
    });

    testWidgets('Pinching zooms the grid', (tester) async {
      await pumpPhone(tester);
      final double start = settingsOf(tester).cellSize;
      final Offset center = tester.getCenter(find.byType(AlignmentGrid));
      final TestGesture a = await tester.startGesture(
        center - const Offset(20, 0),
        pointer: 1,
      );
      final TestGesture b = await tester.startGesture(
        center + const Offset(20, 0),
        pointer: 2,
      );
      for (int i = 0; i < 4; i++) {
        await a.moveBy(const Offset(-10, 0));
        await b.moveBy(const Offset(10, 0));
        await tester.pump();
      }
      await a.up();
      await b.up();
      await tester.pump();
      expect(settingsOf(tester).cellSize, greaterThan(start));
    });
  });
}
