import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/alignment/alignment_grid.dart';
import 'package:segui/screens/viewers/alignment/alignment_toolbar.dart';
import 'package:segui/screens/viewers/maf/maf_block_list.dart';
import 'package:segui/screens/viewers/maf/maf_overview.dart';
import 'package:segui/screens/viewers/maf/maf_view.dart';
import 'package:segui/services/providers/maf_view.dart';
import 'package:segui/services/viewers/maf.dart';
import 'package:segui/src/rust/api/maf_view.dart';
import 'package:segui/styles/themes.dart';

class _FakeMafHandle implements MafHandle {
  _FakeMafHandle(this._summary, this._overview, this._blocks);

  final MafFileSummary _summary;
  final MafOverview _overview;
  final List<MafBlockSummary> _blocks;

  @override
  MafFileSummary summary() => _summary;

  @override
  MafOverview overview({required int bins}) => _overview;

  @override
  Future<Float32List> speciesGrid({
    required int speciesBins,
    required int siteBins,
  }) async {
    return Float32List(speciesBins * siteBins)
      ..fillRange(0, speciesBins * siteBins, 0.5);
  }

  @override
  List<MafBlockSummary> blockSummaries(
          {required int start, required int count}) =>
      _blocks.skip(start).take(count).toList();

  @override
  Future<MafBlock> block({required int index}) async => _block([
        _row('mm39.chr19', index * 100, 'AC-GTA'),
        _row('rn7.chr1', index * 100, 'ACTGTA'),
      ], index: index);

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MafRow _row(String source, int start, String text, {bool reverse = false}) {
  return MafRow(
    source: source,
    species: source.split('.').first,
    start: BigInt.from(start),
    size: BigInt.from(text.replaceAll('-', '').length),
    isReverse: reverse,
    sourceSize: BigInt.from(1000000),
    text: Uint8List.fromList(ascii.encode(text)),
  );
}

MafBlock _block(List<MafRow> rows, {int index = 4}) {
  return MafBlock(
    index: index,
    score: 12.5,
    columns: rows.first.text.length,
    rows: rows,
    contexts: const [],
    emptyRows: const [],
  );
}

void main() {
  group('Go to', () {
    test('Reads blocks and positions', () {
      expect((parseMafGoTo('#12') as MafGoToBlock).index, 11);
      expect((parseMafGoTo('Block 1,204') as MafGoToBlock).index, 1203);
      final MafGoToPosition position =
          parseMafGoTo('chr22:16,050,000') as MafGoToPosition;
      expect(position.position, 16049999);
      expect(position.sequence, 'chr22');
      expect((parseMafGoTo(' 1500 ') as MafGoToPosition).sequence, isNull);
    });

    test('Rejects other text and position zero', () {
      expect(parseMafGoTo('chr22'), isNull);
      expect(parseMafGoTo('#0'), isNull);
      expect(parseMafGoTo('0'), isNull);
      expect(parseMafGoTo(''), isNull);
    });

    test('Short sequence names match the reference', () {
      expect(resolveMafSequence('chr22', 'hg38.chr22'), 'hg38.chr22');
      expect(resolveMafSequence('hg38.chr22', 'hg38.chr22'), 'hg38.chr22');
      expect(resolveMafSequence('chr2', 'hg38.chr22'), 'chr2');
      expect(resolveMafSequence('chr2', null), 'chr2');
    });
  });

  group('Block view', () {
    test('Preserves soft-masked lowercase bases and finds positions past gaps',
        () {
      final MafBlockView view = MafBlockView.of(_block([
        _row('hg38.chr1', 100, 'acG-T'),
        _row('mm39.chr2', 50, 'A.GCT'),
      ]));
      expect(
        String.fromCharCodes(
            [for (int s = 0; s < 5; s++) view.data.residueAt(0, s)!]),
        'acG-T',
      );
      final ResiduePalette palette =
          ResiduePalette.nucleotide(Brightness.light);
      expect(
        palette.colorOf('a'.codeUnitAt(0)),
        palette.colorOf('A'.codeUnitAt(0)),
      );
      expect(view.positionOf(0, 0), 101);
      expect(view.positionOf(0, 3), isNull);
      expect(view.positionOf(0, 4), 104);
      expect(view.positionOf(1, 1), isNull);
      expect(view.positionOf(1, 3), 53);
      expect(view.siteOfPosition(101), 0);
      expect(view.siteOfPosition(104), 4);
      expect(view.siteOfPosition(99), isNull);
      view.dispose();
    });

    test('Hides columns where the reference has a gap', () {
      final MafBlockView view = MafBlockView.of(
        _block([
          _row('hg38.chr1', 100, 'AC-.GT'),
          _row('mm39.chr2', 50, 'ACTTGT'),
        ]),
        hideReferenceGaps: true,
      );
      expect(view.data.length, 4);
      expect(view.columnOf(2), 4);
      expect(view.positionOf(1, 2), 55);
      expect(view.siteOfPosition(103), 2);
      view.dispose();
    });
  });

  test('Labels say what the file and blocks hold', () {
    final MafFileSummary summary = MafFileSummary(
      blockCount: 1284,
      species: ['hg38', 'mm39'],
      reference: 'hg38.chr22',
      references: const ['hg38.chr22'],
      referenceLength: BigInt.zero,
      alignedBases: BigInt.zero,
      maxSequences: 2,
    );
    expect(mafFileLabel(summary),
        '1,284 blocks · 2 species · reference hg38.chr22');
    final MafFileSummary covered = MafFileSummary(
      blockCount: 1284,
      species: ['hg38', 'mm39'],
      reference: 'hg38.chr22',
      references: const ['hg38.chr22'],
      referenceLength: BigInt.from(100000000),
      alignedBases: BigInt.from(25400000),
      maxSequences: 2,
    );
    expect(
      mafFileLabel(covered),
      '1,284 blocks · 2 species · 25.4 Mb aligned (25.4%) · reference hg38.chr22',
    );
    final MafBlockSummary block = MafBlockSummary(
      index: 0,
      score: 23262,
      reference: 'hg38.chr22',
      start: BigInt.from(16050112),
      end: BigInt.from(16050231),
      isReverse: false,
      sequenceCount: 6,
      columns: 120,
    );
    expect(mafRangeLabel(block), 'hg38.chr22:16,050,113–16,050,231 (+)');
    final MafBlockSummary empty = MafBlockSummary(
      index: 1,
      score: null,
      reference: 'hg38.chr22',
      start: BigInt.from(16050112),
      end: BigInt.from(16050112),
      isReverse: true,
      sequenceCount: 1,
      columns: 0,
    );
    expect(mafRangeLabel(empty), 'hg38.chr22:16,050,112 (0 bp) (−)');
    expect(mafScoreLabel(23262), '23,262');
    expect(mafScoreLabel(-4.25), '-4.25');
    expect(mafScoreLabel(null), 'no score');
    expect(formatBases(25400000), '25.4 Mb');
    expect(formatBases(812), '812 bp');
    expect(
      mafEmptyRowLabel(MafEmptyRow(
        source: 'mm39.chr10',
        species: 'mm39',
        start: BigInt.zero,
        size: BigInt.from(1204),
        isReverse: false,
        sourceSize: BigInt.from(10),
        status: 'I',
      )),
      'mm39.chr10 · not in this block · bases between blocks, 1,204 bp',
    );
  });

  testWidgets('Overview strip paints all measures and jumps on tap',
      (tester) async {
    final MafFileSummary summary = MafFileSummary(
      blockCount: 2,
      species: const ['hg38', 'mm39'],
      reference: 'hg38.chr22',
      references: const ['hg38.chr22'],
      referenceLength: BigInt.from(1000),
      alignedBases: BigInt.from(400),
      maxSequences: 3,
    );
    final MafOverview overview = MafOverview(
      isByPosition: true,
      start: BigInt.zero,
      end: BigInt.from(1000),
      minScore: -10,
      maxScore: 20,
      bins: [
        MafOverviewBin(
          firstBlock: 0,
          blockCount: 1,
          minScore: -10,
          maxScore: -2,
          maxSequences: 3,
          alignedBases: BigInt.from(200),
          gapFraction: 0.25,
          reverseBlocks: 1,
        ),
        MafOverviewBin(
          firstBlock: 1,
          blockCount: 2,
          minScore: 5,
          maxScore: 20,
          maxSequences: 2,
          alignedBases: BigInt.from(200),
          gapFraction: 0.0,
          reverseBlocks: 0,
        ),
      ],
    );
    final List<MafBlockSummary> blocks = [
      MafBlockSummary(
        index: 0,
        score: -2,
        reference: 'hg38.chr22',
        start: BigInt.zero,
        end: BigInt.from(200),
        isReverse: true,
        sequenceCount: 3,
        columns: 200,
      ),
      MafBlockSummary(
        index: 1,
        score: 20,
        reference: 'hg38.chr22',
        start: BigInt.from(500),
        end: BigInt.from(700),
        isReverse: false,
        sequenceCount: 2,
        columns: 200,
      ),
    ];
    final MafViewFile file = MafViewFile(
      'test.maf',
      _FakeMafHandle(summary, overview, blocks),
    );
    addTearDown(file.dispose);
    int? jumped;
    for (final MafOverviewMeasure measure in MafOverviewMeasure.values) {
      await tester.pumpWidget(MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: MafOverviewStrip(
              file: file,
              current: 0,
              measure: measure,
              onJump: (block) => jumped = block,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.tap(
      find.descendant(
        of: find.byType(MafOverviewStrip),
        matching: find.byType(GestureDetector),
      ),
    );
    await tester.pump();
    expect(jumped, isNotNull);
  });

  group('MafExplorer', () {
    const int blockCount = 60;

    MafViewFile openFile() {
      final MafViewFile file = MafViewFile(
        'rodents.maf',
        _FakeMafHandle(
          MafFileSummary(
            blockCount: blockCount,
            species: const ['mm39', 'rn7'],
            reference: 'mm39.chr19',
            references: const ['mm39.chr19'],
            referenceLength: BigInt.from(6000),
            alignedBases: BigInt.from(400),
            maxSequences: 2,
          ),
          MafOverview(
            isByPosition: true,
            start: BigInt.zero,
            end: BigInt.from(6000),
            minScore: 0,
            maxScore: 0,
            bins: [
              for (int i = 0; i < blockCount; i++)
                MafOverviewBin(
                  firstBlock: i,
                  blockCount: 1,
                  minScore: 10,
                  maxScore: 10,
                  maxSequences: 2,
                  alignedBases: BigInt.from(5),
                  gapFraction: 0,
                  reverseBlocks: 0,
                ),
            ],
          ),
          [
            for (int i = 0; i < blockCount; i++)
              MafBlockSummary(
                index: i,
                score: 10,
                reference: 'mm39.chr19',
                start: BigInt.from(i * 100),
                end: BigInt.from(i * 100 + 5),
                isReverse: false,
                sequenceCount: 2,
                columns: 6,
              ),
          ],
        ),
      );
      addTearDown(file.dispose);
      return file;
    }

    Future<void> pumpExplorer(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(body: MafExplorer(file: openFile())),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    Future<void> pumpPhone(WidgetTester tester) =>
        pumpExplorer(tester, const Size(390, 800));

    MafViewSettings settingsOf(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(MafExplorer)))
            .read(mafViewSettingsProvider);

    IconButton buttonOf(WidgetTester tester, String tooltip) =>
        tester.widget<IconButton>(find.ancestor(
          of: find.byTooltip(tooltip),
          matching: find.byType(IconButton),
        ));

    testWidgets('Phones keep zoom and overview above the grid', (tester) async {
      await pumpPhone(tester);
      expect(find.byType(AlignmentPhoneHeader), findsOneWidget);
      expect(find.byType(AlignmentZoomControls), findsOneWidget);
      expect(find.byType(MafOverviewStrip), findsOneWidget);
      expect(find.byType(MafToolbar), findsNothing);
      expect(find.byType(MafHeaderBar), findsNothing);
      expect(find.byType(MafBlockList), findsNothing);
      expect(find.text('Block 1 of 60 · Pinch to zoom'), findsOneWidget);
    });

    testWidgets('The overview folds away for a taller grid', (tester) async {
      await pumpPhone(tester);
      final double height = tester.getSize(find.byType(AlignmentGrid)).height;
      await tester.tap(find.byTooltip('Hide overview'));
      await tester.pumpAndSettle();
      expect(find.byType(MafOverviewStrip), findsNothing);
      expect(
        tester.getSize(find.byType(AlignmentGrid)).height,
        greaterThan(height),
      );
    });

    testWidgets('Settings open in a sheet on phones', (tester) async {
      await pumpPhone(tester);
      await tester.tap(find.byTooltip('View settings'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(MafSettingsSheet), findsOneWidget);
      await tester.tap(find.text('Hide'));
      await tester.pumpAndSettle();
      expect(settingsOf(tester).hideReferenceGaps, isTrue);
      final Finder measure = find.text(MafOverviewMeasure.gaps.label);
      await tester.ensureVisible(measure);
      await tester.pumpAndSettle();
      await tester.tap(measure);
      await tester.pumpAndSettle();
      expect(settingsOf(tester).overview, MafOverviewMeasure.gaps);

      await tester.enterText(find.byType(TextField), '#12');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(find.byType(MafSettingsSheet), findsNothing);
      expect(find.textContaining('Block 12 of 60'), findsOneWidget);
    });

    testWidgets('The block list opens in a sheet at the block shown',
        (tester) async {
      await pumpPhone(tester);
      await tester.tap(find.byTooltip('Blocks'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(MafBlockList), const Offset(0, -3000));
      await tester.pumpAndSettle();
      final Finder picked = find.descendant(
        of: find.byType(MafBlockTile),
        matching: find.text('Block 38'),
      );
      await tester.ensureVisible(picked);
      await tester.pumpAndSettle();
      await tester.tap(picked);
      await tester.pumpAndSettle();
      expect(find.byType(MafBlockList), findsNothing);
      expect(find.textContaining('Block 38 of 60'), findsOneWidget);

      await tester.tap(find.byTooltip('Blocks'));
      await tester.pumpAndSettle();
      expect(picked.hitTestable(), findsOneWidget);
    });

    testWidgets('Phones step through blocks at the bottom', (tester) async {
      await pumpPhone(tester);
      expect(buttonOf(tester, 'Previous block (↑)').onPressed, isNull);
      expect(
        tester.getTopLeft(find.byType(MafBlockStepButtons)).dy,
        greaterThanOrEqualTo(
          tester.getBottomLeft(find.byType(AlignmentGrid)).dy,
        ),
      );
      await tester.tap(find.byTooltip('Next block (↓)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Block 2 of 60'), findsOneWidget);
      expect(buttonOf(tester, 'Previous block (↑)').onPressed, isNotNull);

      await tester.tap(find.byTooltip('Blocks'));
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(MafBlockList),
        const Offset(0, -6000),
        9000,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block 60'));
      await tester.pumpAndSettle();
      expect(buttonOf(tester, 'Next block (↓)').onPressed, isNull);
    });

    testWidgets('Laptop toolbars use menus, with zoom under the grid',
        (tester) async {
      await pumpExplorer(tester, const Size(1140, 760));
      final Finder zoom = find.byType(AlignmentZoomControls);
      expect(
        find.descendant(of: find.byType(MafToolbar), matching: zoom),
        findsNothing,
      );
      expect(zoom, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('maf-reference-gaps')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Hide'));
      await tester.pumpAndSettle();
      expect(settingsOf(tester).hideReferenceGaps, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Large screens keep the toolbar and block list',
        (tester) async {
      await pumpExplorer(tester, const Size(1280, 800));
      expect(find.byType(AlignmentPhoneHeader), findsNothing);
      expect(find.byType(MafHeaderBar), findsOneWidget);
      expect(find.byType(MafToolbar), findsOneWidget);
      expect(find.byType(MafBlockList), findsOneWidget);
      expect(find.textContaining('step through blocks'), findsOneWidget);
    });
  });
}
