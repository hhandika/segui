import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/figure_list.dart';
import 'package:segui/screens/run/run_page.dart';
import 'package:segui/screens/settings/run_history.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/services/home_features.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/providers/history.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/tasks/history.dart';
import 'package:segui/services/tasks/progress.dart';
import 'package:segui/src/rust/api/history.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeHistory extends RunHistoryServices {
  bool? isEnabled;
  List<PastRun> runs = const [];
  String? taskKind;
  List<String> files = const [];

  @override
  Future<void> configure({required bool isEnabled}) async {
    this.isEnabled = isEnabled;
  }

  @override
  Future<int> clear() async {
    final int count = runs.length;
    runs = const [];
    return count;
  }

  @override
  Future<List<PastRun>> list({
    required String? Function(String kind) toolTitle,
  }) async {
    return runs;
  }

  @override
  Future<RunEstimate?> estimate({
    required String taskKind,
    required List<String> files,
  }) async {
    this.taskKind = taskKind;
    this.files = files;
    return const RunEstimate(
      low: Duration(minutes: 1),
      high: Duration(minutes: 3),
    );
  }
}

void main() {
  late FakeHistory history;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    history = FakeHistory();
    container = ProviderContainer(overrides: [
      settingProvider.overrideWithValue(preferences),
      runHistoryServicesProvider.overrideWithValue(history),
      currentToolProvider.overrideWithValue(readSummaryTool),
    ]);
  });

  tearDown(() => container.dispose());

  Future<void> pump(WidgetTester tester, Widget body) async {
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Scaffold(body: body)),
    ));
    await tester.pumpAndSettle();
  }

  test('labels a range of times', () {
    String label(int low, int high) => RunEstimate(
          low: Duration(seconds: low),
          high: Duration(seconds: high),
        ).label;
    expect(label(3, 8), '3–8 s');
    expect(label(5, 5), '5 s');
    expect(label(40, 120), '40 s–2 min');
    expect(label(70, 170), '1–3 min');
    expect(label(59, 60), '59 s–1 min');
    expect(label(3600, 7200), '1–2 h');
  });

  test('hides times that are too short or too far apart', () {
    RunEstimate? from(int low, int high) => RunEstimate.fromTimes(
          low: Duration(milliseconds: low),
          high: Duration(milliseconds: high),
        );
    expect(from(500, 1900), isNull);
    expect(from(1000, 11000), isNull);
    expect(from(1000, 10000), isNotNull);
  });

  test('every tool records a task kind', () {
    for (final HomeTool tool in homeTools) {
      final String? kind = taskKindForTool(tool);
      expect(kind, isNotNull, reason: tool.title);
      expect(toolForTaskKind(kind!), tool);
    }
  });

  testWidgets('run summary shows the estimate for the input files',
      (tester) async {
    await pump(tester, const RunSummary());
    expect(find.text('No input files'), findsOneWidget);
    expect(history.taskKind, isNull);

    final String path = p.join(Directory.systemTemp.path, 'reads.fastq');
    await container
        .read(fileInputProvider.notifier)
        .addFiles([XFile(path)], genomicRawReadTypeGroup);
    await tester.pumpAndSettle();
    expect(find.text('1 input file · about 1–3 min'), findsOneWidget);
    expect(history.taskKind, 'read.summary');
    expect(history.files, [path]);

    await container.read(runHistoryProvider.notifier).setEnabled(false);
    await tester.pumpAndSettle();
    expect(find.text('1 input file'), findsOneWidget);
  });

  testWidgets('progress shows elapsed time beside the estimate',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TaskProgressBar(
          progress: RunProgress(tool: null, startedAt: DateTime.now()),
          estimate: const RunEstimate(
            low: Duration(seconds: 5),
            high: Duration(seconds: 9),
          ),
        ),
      ),
    ));
    expect(find.text('0:00 of about 5–9 s'), findsOneWidget);
  });

  test('describes a run from its history entry', () {
    PastRun from(String kind, String frontend, int ms) => PastRun.fromEntry(
          RunHistoryEntry(
            timestampUtc: '2026-12-29T14:32:10.123456789+00:00',
            kind: kind,
            frontend: frontend,
            reportPath: p.join('data', 'bats', 'summary', 'report.json'),
            hasReport: true,
            totalMs: BigInt.from(ms),
            inputFiles: BigInt.from(4040),
            inputBytes: BigInt.from(1536),
          ),
          toolTitle: (kind) => toolForTaskKind(kind)?.title,
        );
    final PastRun run = from('read.summary', 'segul-cli', 134900);
    expect(run.title, readSummaryTool.title);
    expect(run.source, 'Command line');
    expect(run.finishedAt.isUtc, isFalse);
    expect(run.finishedAt.toUtc().hour, 14);
    expect(run.folder, p.join('bats', 'summary'));
    expect(run.inputLabel, '4,040 files · 1.5 KB');
    expect(run.timeLabel, '2 min 14 s');
    expect(from('tree.collapse', 'segui', 0).title, 'Tree collapse');
    expect(from('tree.collapse', 'segui', 999).timeLabel, '< 1 s');
    expect(from('tree.collapse', 'segui', 7260000).timeLabel, '2 h 1 min');
  });

  test('marks reports that a later run wrote over', () {
    RunHistoryEntry entry(String folder, {bool hasReport = true}) {
      return RunHistoryEntry(
        timestampUtc: '2026-12-29T14:32:10Z',
        kind: 'align.concat',
        frontend: 'segui',
        reportPath: p.join(folder, 'report.json'),
        hasReport: hasReport,
        totalMs: BigInt.one,
        inputFiles: BigInt.one,
        inputBytes: BigInt.one,
      );
    }

    final List<PastRun> runs = PastRun.fromEntries(
      [entry('a'), entry('b', hasReport: false), entry('a')],
      toolTitle: (_) => null,
    );
    expect([for (final run in runs) run.isReplaced], [false, false, true]);
    expect([for (final run in runs) run.canOpen], [true, false, false]);
  });

  testWidgets('a run menu sets up a rerun on the Run page', (tester) async {
    history.runs = [pastRun(), pastRun(isReplaced: true)];
    await pump(tester, const RunHistoryView());
    expect(find.textContaining('Report replaced'), findsOneWidget);
    // Only the run whose report is current has a menu.
    await tester.tap(find.byType(FigureRowMenu<PastRunAction>));
    await tester.pumpAndSettle();
    expect(find.text('Open report'), findsOneWidget);
    expect(find.text('Load into tool'), findsOneWidget);
    await tester.tap(find.text('Rerun'));
    await tester.pumpAndSettle();
    expect(find.byType(RunPage), findsOneWidget);
    expect(container.read(runReportProvider), history.runs.first.reportPath);
  });

  test('groups runs by day', () {
    final DateTime now = DateTime(2026, 1, 1, 9);
    final List<PastRunDay> days = PastRunDay.group([
      pastRun(finishedAt: DateTime(2026, 1, 1, 8)),
      pastRun(finishedAt: DateTime(2026, 1, 1, 0, 1)),
      pastRun(finishedAt: DateTime(2025, 12, 31, 23, 59)),
      pastRun(finishedAt: DateTime(2025, 12, 25)),
    ]);
    expect([for (final day in days) day.runs.length], [2, 1, 1]);
    expect(
      [for (final day in days) day.label(now)],
      ['Today', 'Yesterday', '25 December 2025'],
    );
    expect(days.last.label(DateTime(2025, 12, 30)), '25 December');
  });

  for (final Size size in const [Size(390, 844), Size(1200, 800)]) {
    testWidgets('lists, searches, and filters runs at ${size.width} px',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      history.runs = [
        pastRun(folder: 'bats'),
        pastRun(folder: 'frogs', source: 'Command line'),
        pastRun(folder: 'shrews', hasReport: false),
      ];
      await pump(tester, const RunHistoryView());
      expect(find.text('Today'), findsOneWidget);
      expect(find.byType(PastRunTile), findsNWidgets(3));
      expect(find.textContaining('Report not found'), findsOneWidget);
      expect(
        tester.widget<ListTile>(find.byType(ListTile).last).enabled,
        isFalse,
      );

      await tester.tap(find.widgetWithText(ChoiceChip, 'Command line'));
      await tester.pumpAndSettle();
      expect(find.byType(PastRunTile), findsOneWidget);
      expect(find.textContaining('frogs'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
      await tester.enterText(find.byType(TextField), 'trees BATS');
      await tester.pumpAndSettle();
      expect(find.byType(PastRunTile), findsNothing);
      expect(find.text('No matching runs'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'reads BATS');
      await tester.pumpAndSettle();
      expect(find.byType(PastRunTile), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the page turns off and clears the history', (tester) async {
    history.runs = [pastRun()];
    container.read(openedReportsProvider.notifier).record('other.json');
    await pump(tester, const RunHistoryView());
    // One source needs no filter.
    expect(find.byType(ChoiceChip), findsNothing);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(history.isEnabled, isFalse);
    expect(container.read(runHistoryProvider), isFalse);
    expect(
      container.read(settingProvider).getBool(RunHistorySetting.prefsKey),
      isFalse,
    );

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(history.runs, hasLength(1));
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
    await tester.pumpAndSettle();
    expect(history.runs, isEmpty);
    expect(container.read(openedReportsProvider), isEmpty);
    expect(find.text('Cleared 1 run'), findsOneWidget);
    expect(find.text('No runs yet'), findsOneWidget);
  });
}

PastRun pastRun({
  DateTime? finishedAt,
  String folder = 'bats',
  String source = 'SEGUI',
  bool hasReport = true,
  bool isReplaced = false,
}) {
  return PastRun(
    title: readSummaryTool.title,
    kind: 'read.summary',
    source: source,
    finishedAt: finishedAt ?? DateTime.now(),
    time: const Duration(seconds: 12),
    inputFiles: 2,
    inputBytes: BigInt.from(1024),
    reportPath: p.join(folder, 'summary', 'report.json'),
    hasReport: hasReport,
    isReplaced: isReplaced,
  );
}
