import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/io/open_with.dart';
import 'package:segui/services/viewers/file_open.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/text.dart';
import 'package:segui/services/viewers/viewer_format.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/src/rust/api/csv.dart';

/// Validator with readers that need no native library. Alignments hold
/// [sequences], unless [alignmentError] is set.
ViewerFormatValidator _validator({
  int sequences = 2,
  Object? alignmentError,
  int trees = 1,
  int mafBlocks = 1,
  List<List<String>> rows = const [
    ['a', 'b'],
    ['1', '2'],
  ],
}) {
  return ViewerFormatValidator(
    countAlignment: (path, format) async {
      if (alignmentError != null) throw alignmentError;
      return sequences;
    },
    countTrees: (path) async => trees,
    readTable: (path, delimiter) async => rows,
    countMafBlocks: (path) async => mafBlocks,
  );
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('segui-format-');
  });

  tearDown(() => dir.delete(recursive: true));

  File write(String name, String content) {
    final File file = File(p.join(dir.path, name));
    file.writeAsStringSync(content);
    return file;
  }

  group('Sniffing', () {
    ViewerFormat? sniff(String text) => sniffViewerFormat(utf8.encode(text));

    test('Reads the formats SEGUI opens from their first lines', () {
      expect(sniff('>a\nACGT\n'), ViewerFormat.fasta);
      expect(sniff('﻿  >a\nACGT\n'), ViewerFormat.fasta);
      expect(
        sniff('#NEXUS\nbegin data;\nmatrix\na ACGT\n;\nend;\n'),
        ViewerFormat.nexus,
      );
      expect(sniff('#NEXUS\nbegin trees;\ntree t = (a,b);\nend;\n'),
          ViewerFormat.tree);
      expect(sniff('#NEXUS\nbegin sets;\ncharset a = 1-4;\nend;\n'),
          ViewerFormat.text);
      expect(sniff('2 4\na ACGT\nb ACGT\n'), ViewerFormat.phylip);
      expect(sniff('((a,b),c);\n'), ViewerFormat.tree);
      expect(sniff('<?xml version="1.0"?>\n<phyloxml>'), ViewerFormat.tree);
      expect(sniff('@r1\nACGT\n+\nIIII\n'), ViewerFormat.text);
      expect(sniff('##maf version=1\n'), ViewerFormat.maf);
    });

    test('Leaves binary and plain text for the user to pick', () {
      expect(sniffViewerFormat([0x50, 0x4B, 0x03, 0x04, 0x00]), isNull);
      expect(sniff('Just some notes\n'), isNull);
      expect(sniff('a,b\n1,2\n'), isNull);
      expect(sniff(''), isNull);
    });
  });

  group('Opening by content', () {
    test('An extensionless FASTA opens in the alignment viewer', () async {
      final File file = write('locus', '>a\nACGT\n');
      final FileOpening opening =
          await fileOpeningOf(file, validator: _validator());
      expect(opening.kind, FileContentKind.alignment);
      expect(opening.format, ViewerFormat.fasta);
      expect(opening.siblings, isEmpty);
    });

    test('Sequences that fail to read ask for a format with why', () async {
      final File file = write('locus.aln', '>a\nACGT\n');
      final FileOpening opening = await fileOpeningOf(
        file,
        validator: _validator(alignmentError: Exception('Bad record')),
      );
      expect(opening.kind, FileContentKind.other);
      expect(opening.failedCheck?.title, 'Not a FASTA file');
      expect(opening.failedCheck?.detail, 'Bad record');
    });

    test('A tree with an unknown extension opens in the tree viewer', () async {
      final FileOpening opening = await fileOpeningOf(
        write('species.out', '((a,b),c);\n'),
        validator: _validator(),
      );
      expect(opening.kind, FileContentKind.tree);
      expect(opening.format, ViewerFormat.tree);
    });

    test('Binary files ask for a format', () async {
      final File file = File(p.join(dir.path, 'image.bin'))
        ..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47, 0x00, 0x01]);
      final FileOpening opening =
          await fileOpeningOf(file, validator: _validator());
      expect(opening.kind, FileContentKind.other);
      expect(opening.format, isNull);
      expect(opening.failedCheck, isNull);
    });

    test('A format picked earlier opens the file again', () async {
      final FileOpening opening = await fileOpeningOf(
        write('counts.dat', 'a\tb\n'),
        chosen: ViewerFormat.tsv,
        validator: _validator(),
      );
      expect(opening.kind, FileContentKind.table);
      expect(opening.format, ViewerFormat.tsv);
    });

    test('Known extensions are not read for their content', () async {
      final FileOpening opening = await fileOpeningOf(
        write('notes.txt', '>a\nACGT\n'),
        validator: _validator(),
      );
      expect(opening.kind, FileContentKind.text);
      expect(opening.format, isNull);
    });
  });

  group('Validation', () {
    test('Accepts a file that reads as the picked format', () async {
      final ViewerFormatCheck check = await _validator()
          .validate(write('locus.aln', '>a\nACGT\n'), ViewerFormat.fasta);
      expect(check.isValid, isTrue);
    });

    test('Says why a file is not the picked format', () async {
      final ViewerFormatCheck check = await _validator(
        alignmentError: Exception('Failed to read locus.dat'),
      ).validate(write('reads.dat', '@r\nA\n+\nI\n'), ViewerFormat.phylip);
      expect(check.isValid, isFalse);
      expect(check.title, 'Not a PHYLIP file');
      expect(check.reason, 'Try another format.');
      expect(check.detail, 'Failed to read locus.dat');
    });

    test('Empty alignments and tree files are rejected', () async {
      final File file = write('x.dat', 'x');
      expect(
        (await _validator(sequences: 0).validate(file, ViewerFormat.nexus))
            .reason,
        'No sequences found.',
      );
      expect(
        (await _validator(trees: 0).validate(file, ViewerFormat.tree)).title,
        'Not a tree file',
      );
    });

    test('A MAF file needs alignment blocks', () async {
      final File file = write('genome.dat', '##maf version=1\n');
      expect((await _validator().validate(file, ViewerFormat.maf)).isValid,
          isTrue);
      final ViewerFormatCheck check =
          await _validator(mafBlocks: 0).validate(file, ViewerFormat.maf);
      expect(check.title, 'Not a MAF file');
      expect(check.reason, 'No alignment blocks found.');
      expect(ViewerFormat.maf.kind, FileContentKind.maf);
    });

    test('A table needs more than one column', () async {
      final ViewerFormatCheck check = await _validator(rows: const [
        ['a\tb'],
        ['1\t2'],
      ]).validate(write('t.dat', 'a\tb\n1\t2\n'), ViewerFormat.csv);
      expect(check.isValid, isFalse);
      expect(check.title, 'Not a comma-separated table');
      expect(check.reason, contains('No commas found'));
    });

    test('Binary content is not text', () async {
      final File file = File(p.join(dir.path, 'blob.dat'))
        ..writeAsBytesSync([0x00, 0x01, 0x02]);
      final ViewerFormatCheck check =
          await _validator().validate(file, ViewerFormat.text);
      expect(check.title, 'Not a text file');
    });

    test('Missing and empty files fail before reading', () async {
      final ViewerFormatCheck missing = await _validator()
          .validate(File(p.join(dir.path, 'gone')), ViewerFormat.fasta);
      expect(missing.title, 'File not found');
      final ViewerFormatCheck empty =
          await _validator().validate(write('empty', ''), ViewerFormat.text);
      expect(empty.title, 'File is empty');
    });

    test('Formats map to their viewer and reader', () {
      expect(ViewerFormat.nexus.alignmentFormat, AlignmentFileFormat.nexus);
      expect(ViewerFormat.tsv.tableDelimiter, TableDelimiter.tab);
      expect(ViewerFormat.tree.kind, FileContentKind.tree);
      expect(ViewerFormat.text.alignmentFormat, isNull);
    });
  });

  group('Text preview', () {
    test('Reads a small file whole', () async {
      final TextPreview preview =
          await readTextPreview(write('notes.txt', 'a\nb\n'));
      expect(preview.text, 'a\nb\n');
      expect(preview.isCut, isFalse);
    });

    test('Cuts a large file at the last whole line', () async {
      final TextPreview preview = await readTextPreview(
        write('reads.fq', 'line one\nline two\nline three\n'),
        limit: 20,
      );
      expect(preview.isCut, isTrue);
      expect(preview.text, 'line one\nline two\n');
    });

    test('Decompresses gzipped files', () async {
      final File file = File(p.join(dir.path, 'reads.fq.gz'))
        ..writeAsBytesSync(gzip.encode(utf8.encode('@r\nACGT\n+\nIIII\n')));
      final TextPreview preview = await readTextPreview(file);
      expect(preview.text, '@r\nACGT\n+\nIIII\n');
      expect(preview.isCut, isFalse);
    });
  });

  test('Launch arguments keep existing paths and drop flags', () {
    final File file = write('locus.fas', '>a\nA\n');
    expect(
      launchPaths([
        '-NSDocumentRevisionsDebugMode',
        file.path,
        p.join(dir.path, 'missing.fas'),
        dir.path,
      ]),
      [p.normalize(file.path), p.normalize(dir.path)],
    );
  });
}
