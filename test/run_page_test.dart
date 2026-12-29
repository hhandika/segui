import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/figure_list.dart';
import 'package:segui/screens/run/run_page.dart';
import 'package:segui/screens/settings/run_history.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/services/providers/history.dart';
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/tasks/history.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  late ProviderContainer container;
  late String report;
  late FakeHistory history;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('segui-run-page-test-');
    final File file = File(p.join(dir.path, 'report.json'))
      ..writeAsStringSync(jsonEncode({
        'schema_version': 2,
        'kind': 'align.concat',
        'run': {
          'frontend': {'name': 'segui', 'version': '1.0.0'},
          'checksum_mode': 'none',
          'timestamp_utc': '2026-12-01T10:30:00Z',
        },
        'inputs': {'primary': <dynamic>[]},
        'outputs': {'files': <dynamic>[]},
        'parameters': {'prefix': 'concat'},
      }));
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    history = FakeHistory();
    container = ProviderContainer(
      overrides: [
        settingProvider.overrideWithValue(preferences),
        runHistoryServicesProvider.overrideWithValue(history),
      ],
    );
    container.read(openedReportsProvider.notifier).record(file.path);
    report = container.read(openedReportsProvider).first;
  });

  tearDown(() {
    container.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> pump(WidgetTester tester, {required double width}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: SeguiTheme.lightTheme(), home: const RunPage()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('Wide pages list recent reports in the side panel',
      (tester) async {
    await pump(tester, width: 1280);
    expect(find.byType(PageHeader), findsOneWidget);
    expect(find.byType(ToolGuideButton), findsOneWidget);
    expect(find.byType(RecentReportsSection), findsNothing);
    // Opened before, but not in the run history.
    expect(find.byType(RecentReportTile), findsNothing);
    expect(find.text('No recent runs'), findsOneWidget);
    await tester.tap(find.text('Opened reports'));
    await tester.pumpAndSettle();
    expect(find.text('See all'), findsNothing);
    final Finder tile = find.descendant(
      of: find.byType(RecentReportsPanel),
      matching: find.byType(RecentReportTile),
    );
    expect(tile, findsOneWidget);
    expect(find.byType(ReportDropZone), findsOneWidget);
    expect(find.byType(RunFolderRow), findsNothing);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(container.read(runReportProvider), report);
    expect(find.byType(ReportDropZone), findsNothing);
    expect(find.byType(ReportSummaryCard), findsOneWidget);
    expect(find.byType(RunFolderRow), findsNWidgets(2));
    expect(find.text('Choose folder'), findsNWidgets(2));
    expect(find.text('Optional, if inputs moved'), findsOneWidget);
  });

  testWidgets('A file that is not a report shows no run options',
      (tester) async {
    final File other = File(p.join(dir.path, 'notes.json'))
      ..writeAsStringSync(jsonEncode({'hello': 'world'}));
    container.read(runReportProvider.notifier).select(other.path);
    await pump(tester, width: 1280);
    expect(find.text('Not a report'), findsOneWidget);
    expect(find.byType(RunFolderRow), findsNothing);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.byType(ReportDropZone), findsOneWidget);
  });

  testWidgets('Compact pages list recent reports below the form',
      (tester) async {
    await pump(tester, width: 390);
    expect(find.byType(RecentReportsPanel), findsNothing);
    expect(find.byType(RecentReportsSection), findsOneWidget);
    expect(find.byType(ToolGuideButton), findsOneWidget);
  });

  testWidgets('Recent runs come from the run history', (tester) async {
    history.runs = [
      // Also opened before, so it is listed once.
      pastRun(report),
      pastRun(p.join(dir.path, 'old', 'report.json'), isReplaced: true),
      pastRun(p.join(dir.path, 'gone', 'report.json'), hasReport: false),
      for (int i = 0; i < maxRecentRuns; i++)
        pastRun(p.join(dir.path, 'run$i', 'report.json')),
    ];
    await pump(tester, width: 1280);
    expect(
      find.byType(RecentRunTile, skipOffstage: false),
      findsNWidgets(maxRecentRuns),
    );
    expect(find.text('Workflows'), findsNothing);
    await tester.tap(find.text('Opened reports'));
    await tester.pumpAndSettle();
    expect(find.text('No opened reports'), findsOneWidget);
    await tester.tap(find.text('Recent runs'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(RecentRunTile).first);
    await tester.pumpAndSettle();
    expect(container.read(runReportProvider), report);
    expect(find.byType(ReportSummaryCard), findsOneWidget);
  });

  testWidgets('See all lists every run and Rerun comes back to the form',
      (tester) async {
    history.runs = [pastRun(report)];
    await pump(tester, width: 1280);
    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();
    expect(find.byType(RunHistoryScreen), findsOneWidget);
    await tester.tap(find.byType(FigureRowMenu<PastRunAction>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rerun'));
    await tester.pumpAndSettle();
    expect(find.byType(RunHistoryScreen), findsNothing);
    expect(find.byType(RunPage), findsOneWidget);
    expect(container.read(runReportProvider), report);
  });
}

PastRun pastRun(
  String reportPath, {
  bool hasReport = true,
  bool isReplaced = false,
}) {
  return PastRun(
    title: 'Concatenate alignments',
    kind: 'align.concat',
    source: 'SEGUI',
    finishedAt: DateTime.now(),
    time: const Duration(seconds: 12),
    inputFiles: 2,
    inputBytes: BigInt.from(1024),
    reportPath: reportPath,
    hasReport: hasReport,
    isReplaced: isReplaced,
  );
}

class FakeHistory extends RunHistoryServices {
  List<PastRun> runs = const [];

  @override
  Future<List<PastRun>> list({
    required String? Function(String kind) toolTitle,
  }) async {
    return runs;
  }
}
