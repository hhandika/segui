import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/viewers/run_report.dart';
import 'package:segui/services/providers/run_report.dart';
import 'package:segui/src/rust/api/report.dart';
import 'package:segui/styles/themes.dart';

RunDetails _details({bool withHardware = false}) {
  return RunDetails(
    summary: RunReportSummary(
      schemaVersion: withHardware ? 3 : 2,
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
      osVersion: withHardware ? 'Linux (Ubuntu 26.04)' : null,
      target: withHardware ? 'x86_64-unknown-linux-gnu' : '',
      cpuModel: withHardware ? 'AMD Ryzen 9 5900X' : null,
      cpuCores: withHardware ? BigInt.from(12) : null,
      memoryBytes: withHardware ? BigInt.from(64) * BigInt.from(1 << 30) : null,
      gpuAccelerated: withHardware,
      gpuBackend: withHardware ? 'wgpu' : null,
      gpuModel: withHardware ? 'NVIDIA GeForce RTX 2060 SUPER' : null,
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

Future<void> _pump(WidgetTester tester, RunDetails details) async {
  final File report = File(p.join('out', 'report.json'));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        runDetailsProvider.overrideWith((ref, path) async => details),
      ],
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: RunReportView(file: report),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Run details show the run, files, and lineage', (tester) async {
    await _pump(tester, _details());
    expect(find.text('Not checked'), findsOneWidget);
    expect(find.text('Check files'), findsOneWidget);
    expect(find.text('Tree branch collapsing'), findsOneWidget);
    expect(find.text('1.5 s'), findsOneWidget);
    expect(find.text('linux x86_64, 8 threads'), findsOneWidget);
    // Schema v2 reports have no hardware rows.
    expect(find.text('CPU'), findsNothing);
    expect(find.text('GPU'), findsNothing);
    expect(find.text('Build'), findsNothing);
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

  testWidgets('Run details show the recorded hardware', (tester) async {
    await _pump(tester, _details(withHardware: true));
    expect(
      find.text('Linux (Ubuntu 26.04) x86_64, 8 threads'),
      findsOneWidget,
    );
    expect(find.text('AMD Ryzen 9 5900X, 12 cores'), findsOneWidget);
    expect(find.text('64.0 GB'), findsOneWidget);
    expect(find.text('NVIDIA GeForce RTX 2060 SUPER (wgpu)'), findsOneWidget);
    expect(find.text('x86_64-unknown-linux-gnu'), findsOneWidget);
    expect(find.text('v3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
