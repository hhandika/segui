import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/io/file.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/run_report.dart';
import 'package:segui/services/workbench.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('segui-run-report-test-');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('ChecksumModeSetting & checksumModeProvider', () {
    test('round-trips wire values and persists to SharedPreferences', () async {
      for (final mode in ChecksumModeSetting.values) {
        expect(ChecksumModeSetting.fromWire(mode.wireValue), mode);
      }
      expect(ChecksumModeSetting.fromWire(null), ChecksumModeSetting.all);
      expect(ChecksumModeSetting.fromWire('invalid'), ChecksumModeSetting.all);

      SharedPreferences.setMockInitialValues(<String, Object>{
        ChecksumModeSettingNotifier.prefsKey: 'outputs',
      });
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final ProviderContainer container = ProviderContainer(
        overrides: [settingProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      expect(container.read(checksumModeProvider), ChecksumModeSetting.outputs);
      await container
          .read(checksumModeProvider.notifier)
          .setMode(ChecksumModeSetting.all);
      expect(container.read(checksumModeProvider), ChecksumModeSetting.all);
      expect(
        prefs.getString(ChecksumModeSettingNotifier.prefsKey),
        'all',
      );
    });
  });

  group('toolForTaskKind & PendingRerunNotifier', () {
    test('maps all 25 TaskKind values and rejects unknown kinds', () {
      const List<String> allKinds = [
        'align.summary',
        'align.distance',
        'align.concat',
        'align.convert',
        'align.filter',
        'align.split',
        'align.trim',
        'align.unalign',
        'partition.convert',
        'contig.summary',
        'read.summary',
        'maf.summary',
        'maf.convert',
        'sequence.add',
        'sequence.extract',
        'sequence.filter',
        'sequence.id',
        'sequence.remove',
        'sequence.rename',
        'sequence.translate',
        'sequence.transpose',
        'tree.convert',
        'tree.infer',
        'tree.rename',
        'tree.summary',
        'tree.distance',
      ];
      for (final kind in allKinds) {
        expect(toolForTaskKind(kind), isNotNull, reason: 'Missing $kind');
      }
      expect(primaryTypeGroupFor('tree.convert'), treeTypeGroup);
      expect(primaryTypeGroupFor('tree.rename'), treeTypeGroup);
      expect(primaryTypeGroupFor('tree.summary'), treeTypeGroup);
      expect(primaryTypeGroupFor('tree.distance'), treeTypeGroup);
      expect(primaryTypeGroupFor('tree.infer'), sequenceTypeGroup);
      expect(toolForTaskKind('unknown.task'), isNull);
      // Figures open in the composer instead of a tool.
      expect(toolForTaskKind(figureTaskKind), isNull);
      expect(titleForTaskKind(figureTaskKind), 'Figure Composer');
      expect(iconForTaskKind(figureTaskKind), isNotNull);
    });

    test('consumes matching taskKind only once', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      const PendingRerun rerun = PendingRerun(
        taskKind: 'align.summary',
        reportPath: 'report.json',
        inputFiles: <String>[],
        auxiliaryInputs: <String, List<String>>{},
        outputDir: '',
        prefix: 'out',
        parameters: <String, dynamic>{'interval': 10},
      );
      container.read(pendingRerunProvider.notifier).setRerun(rerun);

      expect(
        container
            .read(pendingRerunProvider.notifier)
            .consumeFor('align.concat'),
        isNull,
      );
      expect(
        container
            .read(pendingRerunProvider.notifier)
            .consumeFor('align.summary'),
        rerun,
      );
      expect(container.read(pendingRerunProvider), isNull);
    });
  });

  group('v2 run report & legacy detection', () {
    test('detects v2 summary kinds, non-summary runReport, and legacy reports',
        () async {
      final File alignV2 = File(p.join(tempDir.path, 'align_report.json'));
      await alignV2.writeAsString(jsonEncode({
        'schema_version': 2,
        'kind': 'align.summary',
        'run': {
          'frontend': {'name': 'segui', 'version': '1.0.0'},
          'checksum_mode': 'none',
        },
        'inputs': {'primary': <dynamic>[]},
        'outputs': {'files': <dynamic>[]},
        'parameters': {'interval': 5},
        'statistics': {'datatype': 'DNA'},
      }));
      expect(await contentKindOf(alignV2), FileContentKind.alignmentReport);
      expect(isRunReportFile(alignV2), isTrue);

      final File concatV2 = File(p.join(tempDir.path, 'concat_report.json'));
      await concatV2.writeAsString(jsonEncode({
        'schema_version': 2,
        'kind': 'align.concat',
        'run': {
          'frontend': {'name': 'segui', 'version': '1.0.0'},
          'checksum_mode': 'none',
        },
        'inputs': {'primary': <dynamic>[]},
        'outputs': {'files': <dynamic>[]},
        'parameters': {'prefix': 'concat'},
      }));
      expect(await contentKindOf(concatV2), FileContentKind.runReport);
      expect(isRunReportFile(concatV2), isTrue);

      final File legacyAlign =
          File(p.join(tempDir.path, 'legacy_alignment-report.json'));
      await legacyAlign.writeAsString(jsonEncode({
        'datatype': 'DNA',
        'summary': <String, dynamic>{},
      }));
      expect(await contentKindOf(legacyAlign), FileContentKind.alignmentReport);
      expect(isRunReportFile(legacyAlign), isFalse);

      final File plainJson = File(p.join(tempDir.path, 'other.json'));
      await plainJson.writeAsString(jsonEncode({'hello': 'world'}));
      expect(await contentKindOf(plainJson), FileContentKind.text);
      expect(isRunReportFile(plainJson), isFalse);
    });

    test('re-reads the header after the report changes', () async {
      final File report = File(p.join(tempDir.path, 'report.json'));
      final Map<String, dynamic> body = {
        'schema_version': 2,
        'kind': 'tree.infer',
        'run': {'checksum_mode': 'none'},
        'inputs': {
          'primary': [
            {'path': 'a.fas', 'size_bytes': 1},
          ],
        },
        'outputs': {'files': <dynamic>[]},
      };
      await report.writeAsString(jsonEncode(body));
      expect(readRunReportHeader(report)?.inputCount, 1);
      expect(readRunReportHeader(report)?.inputCount, 1);

      await report.writeAsString(jsonEncode({'hello': 'world'}));
      expect(readRunReportHeader(report), isNull);

      (body['inputs'] as Map<String, dynamic>)['primary'] = [
        {'path': 'a.fas', 'size_bytes': 1},
        {'path': 'b.fas', 'size_bytes': 2},
      ];
      await report.writeAsString(jsonEncode(body));
      expect(readRunReportHeader(report)?.inputCount, 2);

      await report.delete();
      expect(readRunReportHeader(report), isNull);
    });

    test('Header stops at the statistics, wherever they start', () async {
      final Directory dir =
          await Directory.systemTemp.createTemp('segui-report-head-');
      addTearDown(() => dir.delete(recursive: true));
      // Shifts the start of the statistics across the end of a 64 KiB read.
      for (int shift = 0; shift < 40; shift++) {
        final Map<String, dynamic> body = {
          'schema_version': 3,
          'kind': 'align.summary',
          'run': {'checksum_mode': 'none', 'note': ''},
          'inputs': {
            'primary': [
              {'path': 'é.fas', 'size_bytes': 1},
            ],
          },
          'outputs': {'files': <dynamic>[]},
          'statistics': {'loci': 1},
        };
        const JsonEncoder encoder = JsonEncoder.withIndent('  ');
        final int start =
            utf8.encode(encoder.convert(body).split(',\n  "stat').first).length;
        (body['run'] as Map<String, dynamic>)['note'] =
            'x' * (64 * 1024 - start - shift);
        final File report = File(p.join(dir.path, '$shift.json'));
        // Cut off after the statistics start, so reading on would fail.
        final String text = encoder.convert(body);
        await report.writeAsString(text.substring(0, text.length - 4));
        final RunReportHeader? header = readRunReportHeader(report);
        expect(header?.inputCount, 1, reason: 'shift $shift');
        expect(header?.hasStatistics, isTrue);
      }
    });
  });

  group('WorkbenchRunHistory', () {
    test('appends and deduplicates report paths', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      final File first = File(p.join(tempDir.path, 'step1_report.json'));
      final File dup = File(p.join(tempDir.path, '.', 'step1_report.json'));
      final File second = File(p.join(tempDir.path, 'step2_report.json'));

      final WorkbenchRunHistory history =
          container.read(workbenchRunHistoryProvider.notifier);
      history.add(first);
      history.add(dup);
      history.add(second);

      final List<File> list = container.read(workbenchRunHistoryProvider);
      expect(list.length, 2);
      expect(p.basename(list[0].path), 'step1_report.json');
      expect(p.basename(list[1].path), 'step2_report.json');

      history.clear();
      expect(container.read(workbenchRunHistoryProvider), isEmpty);
    });
  });
}
