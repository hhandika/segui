import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/compatibility.dart';
import 'package:segui/services/databases/rust_records.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/src/rust/api/download.dart' show FrbRecordPage;

void main() {
  group('Compatibility', () {
    const sequenceContents = [
      DownloadContent.nucleotide,
      DownloadContent.coding,
      DownloadContent.protein,
    ];
    // Every task is listed, so a new task fails until its rule is chosen.
    const Map<SupportedTask, Object?> expected = {
      SupportedTask.sequenceAddition: sequenceContents,
      SupportedTask.sequenceExtraction: sequenceContents,
      SupportedTask.sequenceFiltering: sequenceContents,
      SupportedTask.sequenceRemoval: sequenceContents,
      SupportedTask.sequenceRenaming: sequenceContents,
      SupportedTask.sequenceTransposition: sequenceContents,
      SupportedTask.sequenceUniqueId: sequenceContents,
      SupportedTask.alignmentConversion: sequenceContents,
      SupportedTask.sequenceTranslation: [DownloadContent.coding],
      SupportedTask.genomicRawReadSummary: [DownloadContent.reads],
      SupportedTask.genomicContigSummary: [DownloadContent.assembly],
      SupportedTask.alignmentConcatenation: null,
      SupportedTask.alignmentDistance: null,
      SupportedTask.alignmentFiltering: null,
      SupportedTask.alignmentSplitting: null,
      SupportedTask.alignmentSummary: null,
      SupportedTask.alignmentTrimming: null,
      SupportedTask.alignmentUnalignment: null,
      SupportedTask.partitionConversion: null,
      SupportedTask.genomicMafConversion: null,
      SupportedTask.genomicMafSummary: null,
      SupportedTask.treeConversion: null,
      SupportedTask.treeRenaming: null,
      SupportedTask.treeInference: null,
      SupportedTask.treeSummary: null,
      SupportedTask.treeDistance: null,
    };

    XTypeGroup mainGroup(SupportedTask task) => switch (task) {
          SupportedTask.genomicRawReadSummary => genomicRawReadTypeGroup,
          SupportedTask.genomicContigSummary => genomicContigTypeGroup,
          SupportedTask.genomicMafConversion ||
          SupportedTask.genomicMafSummary =>
            mafTypeGroup,
          SupportedTask.partitionConversion => partitionTypeGroup,
          SupportedTask.treeConversion ||
          SupportedTask.treeRenaming ||
          SupportedTask.treeSummary ||
          SupportedTask.treeDistance =>
            treeTypeGroup,
          _ => sequenceTypeGroup,
        };

    for (final task in SupportedTask.values) {
      test('$task', () {
        expect(expected.containsKey(task), isTrue);
        final support = databaseSupportFor(task, mainGroup(task));
        switch (expected[task]) {
          case final List<DownloadContent> contents:
            expect((support as DatabaseAvailable).contents, contents);
          default:
            expect(support, isA<DatabaseNotOffered>());
        }
      });
    }

    test('Secondary pickers get nothing', () {
      for (final task in SupportedTask.values) {
        for (final group in [
          plainTextTypeGroup,
          bedTypeGroup,
          sampleGroupTypeGroup,
        ]) {
          expect(databaseSupportFor(task, group), isA<DatabaseNotOffered>());
        }
      }
      expect(
        databaseSupportFor(
            SupportedTask.alignmentSplitting, partitionTypeGroup),
        isA<DatabaseNotOffered>(),
      );
    });

    test('Add sequences offers both of its pickers', () {
      expect(
        databaseSupportFor(
            SupportedTask.sequenceAddition, destinationSequenceTypeGroup),
        isA<DatabaseAvailable>(),
      );
    });

    test('Sources follow the content', () {
      DatabaseAvailable of(SupportedTask task) =>
          databaseSupportFor(task, mainGroup(task)) as DatabaseAvailable;
      expect(of(SupportedTask.genomicRawReadSummary).sources,
          [DatabaseSource.ena]);
      expect(
        of(SupportedTask.sequenceFiltering).contentsOf(DatabaseSource.ena),
        [DownloadContent.nucleotide, DownloadContent.coding],
      );
      expect(of(SupportedTask.sequenceTranslation).trimsToFrame, isTrue);
      expect(of(SupportedTask.sequenceFiltering).trimsToFrame, isFalse);
    });

    test('Downloaded names match the picker of their tool', () {
      expect(matchesTypeGroup(File('a.fasta'), sequenceTypeGroup), isTrue);
      expect(matchesTypeGroup(File('a.fna'), genomicContigTypeGroup), isTrue);
      expect(
        matchesTypeGroup(File('a_1.fastq.gz'), genomicRawReadTypeGroup),
        isTrue,
      );
    });
  });

  test('Only HTTPS addresses of the archives are used', () {
    expect(isArchiveUrl(Uri.parse('https://www.ebi.ac.uk/ena')), isTrue);
    expect(isArchiveUrl(Uri.parse('http://www.ebi.ac.uk/ena')), isFalse);
    expect(isArchiveUrl(Uri.parse('https://ebi.ac.uk.evil.test/')), isFalse);
    expect(isArchiveUrl(Uri.parse('https://evilncbi.nlm.nih.gov/')), isFalse);
  });

  group('Rust records', () {
    test('Keep every field of a record', () {
      final record = DatabaseRecord(
        source: DatabaseSource.ena,
        content: DownloadContent.reads,
        accession: 'SRR1',
        organism: 'Mus musculus',
        title: 'PAIRED',
        length: 5028,
        codonStart: 3,
        gene: 'CYTB',
        files: [
          RemoteFile(
            url: Uri.parse('https://ftp.sra.ebi.ac.uk/SRR1.fastq.gz'),
            bytes: 26930,
            md5: 'aa',
          ),
        ],
      );
      final page = FrbRecordPage(
        records: [record.toRust()],
        total: 120,
        missing: const ['ZZ999999'],
        next: const PageCursor(offset: 50, total: 120, webEnv: 'W').toRust(),
      ).toPage();
      final copy = page.records.single;
      expect(
        [
          copy.source,
          copy.content,
          copy.accession,
          copy.organism,
          copy.title,
          copy.length,
          copy.codonStart,
          copy.gene,
          copy.files.single.url,
          copy.files.single.md5,
        ],
        [
          record.source,
          record.content,
          record.accession,
          record.organism,
          record.title,
          record.length,
          record.codonStart,
          record.gene,
          record.files.single.url,
          record.files.single.md5,
        ],
      );
      expect(copy.key, record.key);
      expect(copy.estimatedBytes, 26930);
      expect(page.total, 120);
      expect(page.missing, ['ZZ999999']);
      expect(page.next!.offset, 50);
      expect(page.next!.webEnv, 'W');
    });

    test('Errors show their first line, and stops are not errors', () {
      final error = databaseError(AnyhowException('ENA is down.\n\nStack'));
      expect('$error', 'ENA is down.');
      expect(databaseError(AnyhowException('CANCELLED')),
          isA<DatabaseCancelled>());
      expect(databaseError(AnyhowException('Timed out'), isCancelled: true),
          isA<DatabaseCancelled>());
    });
  });
}
