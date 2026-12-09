import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/alignment/convert.dart';
import 'package:segui/screens/alignment/trim.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/services/providers/replay.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
  });

  PendingReplay replayFor(String kind, Map<String, dynamic> parameters) {
    return PendingReplay(
      taskKind: kind,
      reportPath: 'report.json',
      inputFiles: const <String>[],
      auxiliaryInputs: const <String, List<String>>{},
      outputDir: '',
      prefix: null,
      parameters: parameters,
    );
  }

  Future<ProviderContainer> pumpWithReplay(
    WidgetTester tester,
    Widget page,
    PendingReplay replay,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);
    container.read(pendingReplayProvider.notifier).setReplay(replay);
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

  testWidgets('align.convert replay restores output format and options',
      (tester) async {
    final container = await pumpWithReplay(
      tester,
      const ConvertPage(),
      replayFor('align.convert', {
        'input_format': 'fasta',
        'datatype': 'dna',
        'output_format': 'nexus-int',
        'sort': true,
      }),
    );

    expect(container.read(pendingReplayProvider), isNull);
    expect(dropdown(tester, 'Format').value, 'NEXUS');
    expect(switchForm(tester, 'Set interleaved format').value, isTrue);
    expect(switchForm(tester, 'Sort by sequence ID').value, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('align.convert ignores a replay for another tool',
      (tester) async {
    final container = await pumpWithReplay(
      tester,
      const ConvertPage(),
      replayFor('align.trim', {'output_format': 'phylip'}),
    );

    expect(container.read(pendingReplayProvider), isNotNull);
    expect(dropdown(tester, 'Format').value, isNot('PHYLIP'));
  });

  testWidgets('align.trim replay restores criterion and value', (tester) async {
    await pumpWithReplay(
      tester,
      const AlignmentTrimmingPage(),
      replayFor('align.trim', {
        'input_format': 'nexus',
        'datatype': 'dna',
        'output_format': 'phylip',
        'criterion': {'kind': 'pars_inf', 'min_pars_inf': 12},
      }),
    );

    expect(find.text('12'), findsOneWidget);
    expect(find.text('Parsimony informative sites'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
