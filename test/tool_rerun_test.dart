import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/alignment/convert.dart';
import 'package:segui/screens/alignment/trim.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/genomics/read_summary.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/sequence_list_field.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
  });

  PendingRerun rerunFor(
    String kind,
    Map<String, dynamic> parameters, {
    Map<String, List<String>> auxiliaryInputs = const {},
  }) {
    return PendingRerun(
      taskKind: kind,
      reportPath: 'report.json',
      inputFiles: const <String>[],
      auxiliaryInputs: auxiliaryInputs,
      outputDir: '',
      prefix: null,
      parameters: parameters,
    );
  }

  Future<ProviderContainer> pumpWithRerun(
    WidgetTester tester,
    Widget page,
    PendingRerun rerun,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);
    container.read(pendingRerunProvider.notifier).setRerun(rerun);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(body: page),
      ),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  /// The last dropdown with [label], which is the output card's field.
  SharedDropdownField dropdown(WidgetTester tester, String label) {
    return tester
        .widgetList<SharedDropdownField>(find.byType(SharedDropdownField))
        .lastWhere((field) => field.label == label);
  }

  SwitchForm switchForm(WidgetTester tester, String label) {
    return tester
        .widgetList<SwitchForm>(find.byType(SwitchForm))
        .firstWhere((field) => field.label == label);
  }

  testWidgets('align.convert rerun restores output format and options',
      (tester) async {
    final container = await pumpWithRerun(
      tester,
      const ConvertPage(),
      rerunFor('align.convert', {
        'input_format': 'fasta',
        'datatype': 'dna',
        'output_format': 'nexus-int',
        'sort': true,
      }),
    );

    expect(container.read(pendingRerunProvider), isNull);
    expect(dropdown(tester, 'Format').value, 'NEXUS');
    expect(switchForm(tester, 'Set interleaved format').value, isTrue);
    expect(switchForm(tester, 'Sort by sequence ID').value, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('align.convert ignores a rerun for another tool', (tester) async {
    final container = await pumpWithRerun(
      tester,
      const ConvertPage(),
      rerunFor('align.trim', {'output_format': 'phylip'}),
    );

    expect(container.read(pendingRerunProvider), isNotNull);
    expect(dropdown(tester, 'Format').value, isNot('PHYLIP'));
  });

  testWidgets('align.trim rerun restores criterion and value', (tester) async {
    await pumpWithRerun(
      tester,
      const AlignmentTrimmingPage(),
      rerunFor('align.trim', {
        'input_format': 'nexus',
        'datatype': 'dna',
        'output_format': 'phylip',
        'criterion': {'kind': 'pars_inf', 'min_pars_inf': 12},
      }),
    );

    expect(find.text('12'), findsOneWidget);
    expect(switchForm(tester, 'Parsimony informative sites').value, isTrue);
    expect(switchForm(tester, 'Missing data').value, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('align.trim rerun restores every option', (tester) async {
    await pumpWithRerun(
      tester,
      const AlignmentTrimmingPage(),
      rerunFor('align.trim', {
        'datatype': 'dna',
        'output_format': 'nexus',
        'criteria': [
          {'kind': 'missing_data', 'max_missing': 0.3},
          {'kind': 'auto_gap'},
          {'kind': 'entropy', 'max_entropy': 0.7, 'window': 7},
        ],
        'codon': true,
        'min_block': 15,
        'save_removed': true,
      }),
    );

    for (final String value in ['0.3', '0.7', '7', '15']) {
      expect(find.text(value), findsOneWidget);
    }
    for (final String label in [
      'Automatic gap cutoff',
      'Whole codons',
      'Remove short blocks',
      'Save removed sites',
    ]) {
      expect(switchForm(tester, label).value, isTrue, reason: label);
    }
    expect(switchForm(tester, 'Singletons').value, isFalse);
    expect(switchForm(tester, 'Ends only').value, isFalse);
  });

  group('read.summary lists', () {
    final String adapters = p.join('lists', 'kit.fasta');
    final String contaminants = p.join('lists', 'primers.fasta');

    Future<void> pumpLists(WidgetTester tester, String mode) async {
      await pumpWithRerun(
        tester,
        const ReadSummaryPage(),
        rerunFor(
          'read.summary',
          {'mode': mode},
          auxiliaryInputs: {
            'adapters': [adapters],
            'contaminants': [contaminants],
          },
        ),
      );
    }

    testWidgets('are restored and can be removed', (tester) async {
      await pumpLists(tester, 'complete');
      expect(find.text('kit.fasta'), findsOneWidget);
      expect(find.text('primers.fasta'), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Remove custom adapters'));
      await tester.tap(find.byTooltip('Remove custom adapters'));
      await tester.pumpAndSettle();
      expect(find.text('kit.fasta'), findsNothing);
      expect(find.text('Custom adapters'), findsOneWidget);
      expect(find.text('primers.fasta'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('are cleared by a new run', (tester) async {
      await pumpLists(tester, 'complete');
      tester.widget<ExecutionButton>(find.byType(ExecutionButton)).onNewRun();
      await tester.pumpAndSettle();
      final fields =
          tester.widgetList<SequenceListField>(find.byType(SequenceListField));
      expect(fields.map((field) => field.path), [null, null]);
    });

    testWidgets('are hidden outside complete mode', (tester) async {
      await pumpLists(tester, 'basic');
      expect(find.byType(SequenceListField), findsNothing);
    });
  });

  test('Rerun warns about files that are gone', () {
    expect(rerunWarning(isInputMissing: false, missingFiles: const []), isNull);
    expect(
      rerunWarning(
        isInputMissing: false,
        missingFiles: [p.join('lists', 'kit.fasta')],
      ),
      contains('kit.fasta'),
    );
    expect(
      rerunWarning(isInputMissing: true, missingFiles: const []),
      contains('input files'),
    );
  });
}
