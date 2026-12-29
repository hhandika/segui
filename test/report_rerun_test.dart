import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/tasks/rerun.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/services/workflow/files.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('segui-rerun-test-');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<File> writeReport(String name) async {
    final File file = File(p.join(tempDir.path, name));
    await file.writeAsString(jsonEncode({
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
    return file;
  }

  Future<File> writeWorkflow(String name) async {
    final File file = File(p.join(tempDir.path, name));
    await file.writeAsString(jsonEncode({
      'schema_version': 1,
      'name': 'Filter then concat',
      'created_utc': '2026-12-01T10:30:00Z',
      'segul_core_version': '0.24.0',
      'steps': [
        {'id': 'step1', 'kind': 'align.filter'},
        {'id': 'step2', 'kind': 'align.concat'},
      ],
    }));
    return file;
  }

  group('OpenedReports', () {
    late ProviderContainer container;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      container = ProviderContainer(
        overrides: [settingProvider.overrideWithValue(prefs)],
      );
    });

    tearDown(() => container.dispose());

    String path(String name) => p.normalize(p.join(tempDir.path, name));

    test('keeps newest first without duplicates and persists', () {
      final OpenedReports recents =
          container.read(openedReportsProvider.notifier);
      recents.record(path('a.json'));
      recents.record(path('b.json'));
      recents.record(path('a.json'));
      expect(container.read(openedReportsProvider), [
        path('a.json'),
        path('b.json'),
      ]);
      expect(prefs.getStringList('recentReports'), [
        path('a.json'),
        path('b.json'),
      ]);
    });

    test('drops the oldest past the limit', () {
      final OpenedReports recents =
          container.read(openedReportsProvider.notifier);
      for (int i = 0; i < maxOpenedReports + 3; i++) {
        recents.record(path('$i.json'));
      }
      final List<String> state = container.read(openedReportsProvider);
      expect(state.length, maxOpenedReports);
      expect(state.first, path('${maxOpenedReports + 2}.json'));
      expect(state, isNot(contains(path('0.json'))));
    });

    test('removes one and clears all', () {
      final OpenedReports recents =
          container.read(openedReportsProvider.notifier);
      recents.record(path('a.json'));
      recents.record(path('b.json'));
      recents.remove(path('a.json'));
      expect(container.read(openedReportsProvider), [path('b.json')]);
      recents.clear();
      expect(container.read(openedReportsProvider), isEmpty);
      expect(prefs.getStringList('recentReports'), isEmpty);
    });

    test('keeps workflows in their own list', () async {
      final String workflow = (await writeWorkflow('flow.json')).path;
      final OpenedReports recents =
          container.read(openedReportsProvider.notifier);
      recents.record(workflow);
      for (int i = 0; i < maxOpenedReports + 3; i++) {
        recents.record(path('$i.json'));
      }
      recents.clear();
      expect(container.read(openedReportsProvider), isEmpty);
      expect(container.read(savedWorkflowPathsProvider), [workflow]);
      final saved = await container.read(savedWorkflowsProvider.future);
      expect(saved.single.header.name, 'Filter then concat');
    });

    test('moves workflows out of the list of earlier versions', () async {
      final String workflow = (await writeWorkflow('flow.json')).path;
      final String report = (await writeReport('report.json')).path;
      await prefs.setStringList(
        'recentReports',
        [report, workflow, path('gone.json')],
      );
      expect(container.read(savedWorkflowPathsProvider), [workflow]);
      expect(
        container.read(openedReportsProvider),
        [report, path('gone.json')],
      );
      expect(prefs.getStringList('savedWorkflows'), [workflow]);
    });

    test('leaves out reports while the run history is off', () async {
      await prefs.setBool('runHistory', false);
      final OpenedReports recents =
          container.read(openedReportsProvider.notifier);
      recents.record(path('a.json'));
      expect(container.read(openedReportsProvider), isEmpty);
      final String workflow = (await writeWorkflow('flow.json')).path;
      recents.record(workflow);
      expect(container.read(savedWorkflowPathsProvider), [workflow]);
    });
  });

  group('Workflow detection', () {
    test('reads a workflow and rejects reports and other JSON', () async {
      final File workflow = await writeWorkflow('segul-workflow.json');
      final WorkflowHeader? header = readWorkflowHeader(workflow);
      expect(header?.name, 'Filter then concat');
      expect(header?.stepCount, 2);
      expect(isWorkflowFile(await writeReport('report.json')), isFalse);

      final File other = File(p.join(tempDir.path, 'other.json'));
      await other.writeAsString(jsonEncode({'steps': <dynamic>[]}));
      expect(isWorkflowFile(other), isFalse);
      expect(
          isWorkflowFile(File(p.join(tempDir.path, 'missing.json'))), isFalse);
    });
  });

  group('ReportRunner.validate', () {
    test('accepts reports and workflows', () async {
      for (final File file in [
        await writeReport('report.json'),
        await writeWorkflow('segul-workflow.json'),
      ]) {
        expect(ReportRunner(file: file, outputDir: tempDir).validate(), isNull);
      }
    });

    test('rejects missing files, other files, and missing input folders',
        () async {
      expect(
        ReportRunner(
          file: File(p.join(tempDir.path, 'missing.json')),
          outputDir: tempDir,
        ).validate(),
        'File not found',
      );
      final File other = File(p.join(tempDir.path, 'other.json'));
      await other.writeAsString(jsonEncode({'hello': 'world'}));
      expect(
        ReportRunner(file: other, outputDir: tempDir).validate(),
        'Not a report or workflow file',
      );
      expect(
        ReportRunner(
          file: await writeReport('report.json'),
          outputDir: tempDir,
          inputDir: Directory(p.join(tempDir.path, 'gone')),
        ).validate(),
        'Input folder not found',
      );
    });
  });

  group('describeReportFile', () {
    String? title(String kind) => kind == 'align.concat' ? 'Concat' : null;

    test('names reports by tool and run time', () async {
      final ReportFileInfo info = describeReportFile(
        await writeReport('report.json'),
        toolTitle: title,
      );
      expect(info.title, 'Concat');
      expect(info.isValid, isTrue);
      expect(info.isWorkflow, isFalse);
      expect(info.time, DateTime.utc(2026, 12, 1, 10, 30).toLocal());
      expect(info.summary, endsWith(' · report.json'));
    });

    test('names workflows by recipe and step count', () async {
      final ReportFileInfo info = describeReportFile(
        await writeWorkflow('segul-workflow.json'),
        toolTitle: title,
      );
      expect(info.title, 'Filter then concat');
      expect(info.isWorkflow, isTrue);
      expect(info.summary, '2 steps · segul-workflow.json');
    });

    test('marks missing files', () {
      final ReportFileInfo info = describeReportFile(
        File(p.join(tempDir.path, 'missing.json')),
        toolTitle: title,
      );
      expect(info.exists, isFalse);
      expect(info.isValid, isFalse);
      expect(info.title, 'missing.json');
    });
  });
}
