import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/summary.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('segui-file-summary-');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  List<File> write(int count, String ext, int bytes) => [
        for (int i = 0; i < count; i++)
          File(p.join(dir.path, 'locus_$i.$ext'))
            ..writeAsStringSync('A' * bytes),
      ];

  test('Small lists count files, bytes, and formats', () async {
    final List<File> files = [...write(3, 'nex', 10), ...write(1, 'fas', 5)];
    final FileSetSummary summary = await FileSetSummary.fromFiles(files);
    expect(summary.fileCount, 4);
    expect(summary.totalBytes, 35);
    expect(summary.formatCounts.first.format, FileIconType.nexus);
    expect(summary.formatCounts.first.count, 3);
  });

  test('Large lists are sized the same, with missing files as zero', () async {
    final List<File> files = [
      ...write(250, 'nex', 4),
      File(p.join(dir.path, 'gone.nex')),
    ];
    final FileSetSummary summary = await FileSetSummary.fromFiles(files);
    expect(summary.fileCount, 251);
    expect(summary.totalBytes, 1000);
    expect(summary.formatCounts.single.count, 251);
  });
}
