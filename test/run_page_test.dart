import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/run/run_page.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  late ProviderContainer container;
  late String report;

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
    container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    container.read(recentReportsProvider.notifier).record(file.path);
    report = container.read(recentReportsProvider).first;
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
}
