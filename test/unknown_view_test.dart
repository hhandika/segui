import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/home/components/shared_files.dart';
import 'package:segui/screens/viewers/text.dart';
import 'package:segui/screens/viewers/unknown.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/viewer_format.dart';
import 'package:segui/services/viewers/viewer_format.dart';
import 'package:segui/styles/themes.dart';

/// Validator whose alignments fail to read, with no native library.
ViewerFormatValidator _validator() {
  return ViewerFormatValidator(
    countAlignment: (path, format) async =>
        throw Exception('Failed to read $path'),
    countTrees: (path) async => 0,
    readTable: (path, delimiter) async => const [],
  );
}

/// Shares [count] files with SEGUI.
class _SharedFiles extends SharedInput {
  _SharedFiles(this.count);

  final int count;

  @override
  int build() => count;
}

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('segui-unknown-');
    file = File(p.join(dir.path, 'notes.dat'));
    await file.writeAsString('Plain notes\n');
  });

  tearDown(() => dir.delete(recursive: true));

  Future<ProviderContainer> pump(WidgetTester tester, Widget home) async {
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: SeguiTheme.lightTheme(), home: home),
    ));
    await tester.pump();
    return container;
  }

  // Lets file reads and checks that run outside the fake clock finish.
  // Each read resumes on the fake clock, so the two take turns.
  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  testWidgets('Asks for a format and shows why a content guess failed',
      (tester) async {
    await pump(
      tester,
      UnknownFileView(
        file: file,
        failedCheck: const ViewerFormatCheck.invalid(
          title: 'Not a FASTA file',
          reason: 'Try another format.',
          detail: 'Failed to read notes.dat',
        ),
      ),
    );
    expect(find.text('Unknown file format'), findsOneWidget);
    expect(find.text('Not a FASTA file'), findsOneWidget);
    expect(find.byKey(const ValueKey('open-as')), findsOneWidget);
    expect(find.text('Failed to read notes.dat'), findsNothing);
    await tester.tap(find.text('Show details'));
    await tester.pump();
    expect(find.text('Failed to read notes.dat'), findsOneWidget);
  });

  testWidgets('Open as keeps the sheet open with the error on failure',
      (tester) async {
    await pump(tester, UnknownFileView(file: file, validator: _validator()));
    await tester.tap(find.byKey(const ValueKey('open-as')));
    await tester.pumpAndSettle();
    expect(find.byType(OpenAsSheet), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('open-as-fasta')));
    await settle(tester);
    expect(find.byType(OpenAsSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(OpenAsSheet),
        matching: find.text('Not a FASTA file'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Open as opens the viewer once the file checks out',
      (tester) async {
    final ProviderContainer container = await pump(
        tester, UnknownFileView(file: file, validator: _validator()));
    await tester.tap(find.byKey(const ValueKey('open-as')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-as-text')));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.byType(OpenAsSheet), findsNothing);
    expect(find.byType(PlainTextView), findsOneWidget);
    expect(container.read(viewerFormatProvider)[file.path], ViewerFormat.text);
    await settle(tester);
    expect(find.text('Plain notes\n'), findsOneWidget);
  });

  testWidgets('Shared files offer View beside the tool hint', (tester) async {
    final ProviderContainer container = ProviderContainer(
      overrides: [sharedInputProvider.overrideWith(() => _SharedFiles(2))],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const Scaffold(body: SharedFilesBanner()),
      ),
    ));
    expect(find.text('2 shared files ready'), findsOneWidget);
    expect(find.byKey(const ValueKey('shared-files-view')), findsOneWidget);
  });
}
