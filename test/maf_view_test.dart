import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:segui/screens/viewers/maf/maf_overview.dart';
import 'package:segui/screens/viewers/maf/maf_view.dart';
import 'package:segui/services/viewers/maf.dart';
import 'package:segui/src/rust/api/maf_view.dart';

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

MafBlock _block(List<MafRow> rows) {
  return MafBlock(
    index: 4,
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
    test('Upper-cases bases and finds positions past gaps', () {
      final MafBlockView view = MafBlockView.of(_block([
        _row('hg38.chr1', 100, 'acG-T'),
        _row('mm39.chr2', 50, 'A-GCT'),
      ]));
      expect(
        String.fromCharCodes(
            [for (int s = 0; s < 5; s++) view.data.residueAt(0, s)!]),
        'ACG-T',
      );
      expect(view.positionOf(0, 0), 101);
      expect(view.positionOf(0, 3), isNull);
      expect(view.positionOf(0, 4), 104);
      expect(view.positionOf(1, 3), 53);
      view.dispose();
    });

    test('Hides columns where the reference has a gap', () {
      final MafBlockView view = MafBlockView.of(
        _block([
          _row('hg38.chr1', 100, 'AC--GT'),
          _row('mm39.chr2', 50, 'ACTTGT'),
        ]),
        hideReferenceGaps: true,
      );
      expect(view.data.length, 4);
      expect(view.columnOf(2), 4);
      expect(view.positionOf(1, 2), 55);
      view.dispose();
    });
  });

  test('Labels say what the file and blocks hold', () {
    final MafFileSummary summary = MafFileSummary(
      blockCount: 1284,
      species: ['hg38', 'mm39'],
      reference: 'hg38.chr22',
      referenceLength: BigInt.zero,
      alignedBases: BigInt.zero,
    );
    expect(mafFileLabel(summary),
        '1,284 blocks · 2 species · reference hg38.chr22');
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
}
