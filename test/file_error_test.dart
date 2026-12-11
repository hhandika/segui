import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/file_error_view.dart';
import 'package:segui/services/viewers/file_error.dart';
import 'package:segui/styles/themes.dart';

void main() {
  group('Classify file errors', () {
    FileErrorKind classify(String message, {bool exists = true, int? size}) =>
        classifyFileError(message, exists: exists, size: size ?? 10);

    test('Missing files', () {
      expect(classify('anything', exists: false), FileErrorKind.missing);
      expect(
        classify(
            'Failed opening a.nwk: No such file or directory (os error 2)'),
        FileErrorKind.missing,
      );
    });

    test('No permission', () {
      expect(
        classify('Failed opening a.nwk: Permission denied (os error 13)'),
        FileErrorKind.noAccess,
      );
      expect(
        classify('OS Error: Operation not permitted, errno = 1'),
        FileErrorKind.noAccess,
      );
    });

    test('Cloud files that did not download', () {
      expect(
        classify('Operation timed out (os error 60)'),
        FileErrorKind.notDownloaded,
      );
      expect(
        classify('Resource deadlock avoided (os error 11)'),
        FileErrorKind.notDownloaded,
      );
    });

    test('Empty and unreadable files', () {
      expect(classify('Unexpected end', size: 0), FileErrorKind.empty);
      expect(classify('Expected ; at byte 40'), FileErrorKind.unreadable);
    });
  });

  test('Messages drop wrappers and backtraces', () {
    expect(
      fileErrorMessage(AnyhowException('Bad tree\nStack backtrace:\n  0: x')),
      'Bad tree',
    );
    expect(fileErrorMessage(Exception('Bad table')), 'Bad table');
  });

  group('Explain file errors', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('segui-file-error-');
    });

    tearDown(() => dir.delete(recursive: true));

    test('Names a file that is gone', () async {
      final FileErrorText text = await explainFileError(
        AnyhowException('Failed opening'),
        file: File(p.join(dir.path, 'gone.nwk')),
        content: 'a tree',
      );
      expect(text.title, 'File not found');
    });

    test('Names an empty file', () async {
      final File file = File(p.join(dir.path, 'empty.nwk'))..createSync();
      final FileErrorText text = await explainFileError(
        AnyhowException('Failed finding a tree'),
        file: file,
        content: 'a tree',
      );
      expect(text.title, 'File is empty');
    });

    test('Says what the viewer expected', () async {
      final File file = File(p.join(dir.path, 'notes.nwk'))
        ..writeAsStringSync('hello');
      final FileErrorText text = await explainFileError(
        AnyhowException('Expected ;'),
        file: file,
        content: 'a tree',
      );
      expect(text.title, 'Could not read this file as a tree');
      expect(text.reason, 'It may be in another format or damaged.');
      expect(text.detail, 'Expected ;');
    });
  });

  testWidgets('Error view explains, retries, and shows details',
      (tester) async {
    int retries = 0;
    await tester.pumpWidget(MaterialApp(
      theme: SeguiTheme.lightTheme(),
      home: Scaffold(
        body: FileErrorView(
          file: null,
          error: AnyhowException('Expected ; at byte 40'),
          content: 'an alignment',
          onRetry: () => retries++,
        ),
      ),
    ));
    await tester.pump();
    expect(
        find.text('Could not read this file as an alignment'), findsOneWidget);
    expect(
        find.text('It may be in another format or damaged.'), findsOneWidget);
    expect(find.text('Expected ; at byte 40'), findsNothing);

    await tester.tap(find.text('Try again'));
    expect(retries, 1);

    await tester.tap(find.text('Show details'));
    await tester.pump();
    expect(find.text('Expected ; at byte 40'), findsOneWidget);
    expect(find.byTooltip('Copy details'), findsOneWidget);
  });
}
