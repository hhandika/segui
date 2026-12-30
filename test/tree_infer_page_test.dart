import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/tree/infer.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('One tree file is offered only for several alignments',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const Scaffold(body: TreeInferencePage()),
      ),
    ));
    await tester.pumpAndSettle();

    final Finder oneFile =
        find.widgetWithText(SwitchForm, 'Write all trees in a single file');
    final String first = p.join('test', 'files', 'first.fas');
    final String second = p.join('test', 'files', 'second.fas');
    final FileInput input = container.read(fileInputProvider.notifier);
    // The rest of the output options are built.
    expect(find.widgetWithText(SwitchForm, 'Compress with gzip'), findsOne);
    expect(oneFile, findsNothing);

    await tester
        .runAsync(() => input.addFiles([XFile(first)], sequenceTypeGroup));
    await tester.pumpAndSettle();
    expect(oneFile, findsNothing);

    await tester
        .runAsync(() => input.addMoreFiles([XFile(second)], sequenceTypeGroup));
    await tester.pumpAndSettle();
    expect(oneFile, findsOne);

    await tester.runAsync(() => input.removeFiles({second}));
    await tester.pumpAndSettle();
    expect(oneFile, findsNothing);
  });
}
