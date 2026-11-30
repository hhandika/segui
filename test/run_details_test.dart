import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/viewers/run_report.dart';
import 'package:segui/services/providers/run_report.dart';
import 'package:segui/src/rust/api/report.dart';
import 'package:segui/styles/themes.dart';

RunDetails _details() {
  return RunDetails(
    summary: RunReportSummary(
      schemaVersion: 2,
      kind: 'tree.collapse',
      kindLabel: 'Tree branch collapsing',
      frontendName: 'segui',
      frontendVersion: '1.2.1',
      segulCoreVersion: '0.25.0',
      timestampUtc: '2026-11-30T01:29:43Z',
      elapsedMs: BigInt.from(1500),
      os: 'linux',
      arch: 'x86_64',
      threads: BigInt.from(8),
      checksumMode: 'none',
      sourceMode: 'files',
      baseDir: 'trees',
      outputDir: 'out',
      primaryInputs: [
        ReportFileDto(path: 'a.nwk', sizeBytes: BigInt.from(2048)),
      ],
      auxiliaryInputs: const [],
      outputs: [
        ReportOutputFileDto(
          role: 'tree',
          path: 'a.nwk',
          sizeBytes: BigInt.from(1024),
          sha256: 'abcdef0123456789abcdef',
        ),
      ],
      parentReports: const [
        ParentReportDto(
          path: 'old_report.json',
          kind: 'tree.infer',
          matchedFiles: ['a.nwk'],
        ),
      ],
      parametersJson: '{"min_support":70,"rooted":true}',
      hasStatistics: true,
      counts: TaskCountsDto(filesRead: BigInt.one, filesWritten: BigInt.one),
    ),
    parentFiles: const [null],
  );
}

void main() {
  testWidgets('Run details show the run, files, and lineage', (tester) async {
    final File report = File(p.join('out', 'report.json'));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          runDetailsProvider.overrideWith((ref, path) async => _details()),
        ],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: RunReportView(file: report),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Not checked'), findsOneWidget);
    expect(find.text('Check files'), findsOneWidget);
    expect(find.text('Tree branch collapsing'), findsOneWidget);
    expect(find.text('1.5 s'), findsOneWidget);
    expect(find.text('linux x86_64, 8 threads'), findsOneWidget);
    expect(find.text('Min support'), findsOneWidget);
    expect(find.text('Yes'), findsOneWidget);
    expect(find.text('Files written'), findsOneWidget);
    expect(find.text('Inputs (1)'), findsOneWidget);
    expect(find.text('2.0 KB'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Lineage'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Not found'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
