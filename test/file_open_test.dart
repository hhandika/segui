import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/screens/viewers/alignment/alignment_view.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/providers/viewer.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/file_open.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/src/rust/api/file_sort.dart';
import 'package:segui/styles/themes.dart';

/// Stand-in for the Rust file order, which needs the native library.
List<int> _order(
  List<String> paths,
  FileSortKey key, {
  required bool ascending,
  List<int?> sizes = const [],
}) {
  return List.generate(paths.length, (i) => i)
    ..sort((a, b) => paths[a].compareTo(paths[b]));
}

AlignmentViewData _data(String path) {
  return AlignmentViewData.fromSequences(const [
    'a',
    'b'
  ], [
    Uint8List.fromList(List.filled(100, 0x41)),
    Uint8List.fromList(List.filled(100, 0x43)),
  ]);
}

File _file(String name) => File(p.join('data', name));

/// An app with a button that runs [onOpen] from inside the navigator.
Widget _launcher(Future<void> Function(BuildContext context) onOpen) {
  return ProviderScope(
    overrides: [
      fileOrderProvider.overrideWithValue(_order),
      alignmentDataProvider.overrideWith((ref, path) async => _data(path)),
      alignmentFileSizesProvider.overrideWith((ref, files) async => {
            for (final File f in files.files) f.path: 1,
          }),
    ],
    child: MaterialApp(
      theme: SeguiTheme.lightTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => onOpen(context),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('File opening', () {
    test('Finds the viewer from the file name', () async {
      final FileOpening opening = await fileOpeningOf(_file('a.fas'));
      expect(opening.kind, FileContentKind.alignment);
      expect(opening.siblings, isNull);
    });

    test('Only alignments step through siblings', () async {
      final List<File> siblings = [_file('a.fas'), _file('b.txt')];
      expect(await siblingsFor(FileContentKind.text, siblings), isEmpty);
      final List<File> alignments =
          await siblingsFor(FileContentKind.alignment, siblings);
      expect(alignments.map((f) => p.basename(f.path)), ['a.fas']);
    });

    test('All sequences start with the first file', () async {
      final FileOpening? opening = await allSequencesOpening(
        [_file('c.fas'), _file('a.phy'), _file('notes.txt')],
        order: _order,
      );
      expect(p.basename(opening!.file.path), 'a.phy');
      expect(opening.siblings, hasLength(2));
      expect(
        await allSequencesOpening([_file('notes.txt')], order: _order),
        isNull,
      );
    });
  });

  group('Busy viewer', () {
    test('Clears the label when the task fails', () async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final ViewerBusy busy = container.read(viewerBusyProvider.notifier);
      final Completer<int> task = Completer();
      final Future<int> running = busy.run('Opening folder', () => task.future);
      expect(container.read(viewerBusyProvider), 'Opening folder');
      task.completeError(const FileSystemException('offline'));
      await expectLater(running, throwsA(isA<FileSystemException>()));
      expect(container.read(viewerBusyProvider), isNull);
    });
  });

  group('Loading indicator', () {
    testWidgets('Does not mention a download for a file on disk',
        (tester) async {
      final Directory dir =
          Directory.systemTemp.createTempSync('segui-loading-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final File file = File(p.join(dir.path, 'report.json'))
        ..writeAsStringSync('{}');
      await tester.pumpWidget(MaterialApp(
        home: FileLoadingIndicator(label: 'Opening report', file: file),
      ));
      // Opening, reading, and closing the file each need real time.
      for (int i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pump(fileLoadingHintDelay);
      expect(find.textContaining('Opening report ('), findsOneWidget);
      expect(find.text('The file may still be downloading'), findsNothing);
    });

    testWidgets('Does not mention a download without a file', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: FileLoadingIndicator(label: 'Opening folder')),
      );
      await tester.pump(fileLoadingHintDelay);
      expect(find.text('Opening folder (2 s)'), findsOneWidget);
      expect(find.text('The file may still be downloading'), findsNothing);
    });

    test('A missing file does not hold up the check', () async {
      await waitForFileContent(_file('missing.json'));
    });
  });

  group('Opening page', () {
    testWidgets('Opens at once and explains a slow file', (tester) async {
      final Completer<FileOpening?> pending = Completer();
      await tester.pumpWidget(_launcher((context) {
        return Navigator.of(context).push(MaterialPageRoute(
          builder: (context) => FileOpenPage(
            title: 'slow.fas',
            file: _file('slow.fas'),
            open: () => pending.future,
          ),
        ));
      }));
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('slow.fas'), findsOneWidget);
      expect(find.byType(FileLoadingIndicator), findsOneWidget);
      expect(find.textContaining('Still opening'), findsNothing);

      await tester.pump(fileLoadingHintDelay);
      expect(find.text('Still opening (2 s)'), findsOneWidget);
      expect(find.text('The file may still be downloading'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(FileOpenPage), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('Pops with false when nothing can be viewed', (tester) async {
      bool? isOpened;
      await tester.pumpWidget(_launcher((context) async {
        isOpened = await openAllSequences(
          context,
          [_file('notes.txt')],
          order: _order,
        );
      }));
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(isOpened, isFalse);
      expect(find.byType(FileOpenPage), findsNothing);
    });

    testWidgets('Shows the file first and adds siblings later', (tester) async {
      final Completer<List<File>> siblings = Completer();
      await tester.pumpWidget(_launcher((context) {
        return Navigator.of(context).push(MaterialPageRoute(
          builder: (context) => _DelayedSiblings(siblings: siblings.future),
        ));
      }));
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AlignmentFileView), findsOneWidget);
      expect(find.text('1 of 2'), findsNothing);

      siblings.complete([_file('a.fas'), _file('b.fas')]);
      await tester.pump();
      await tester.pump();
      expect(find.text('2 of 2'), findsOneWidget);
    });
  });
}

/// Alignment viewer whose siblings arrive after it opens, as from
/// [FileOpenPage].
class _DelayedSiblings extends StatefulWidget {
  const _DelayedSiblings({required this.siblings});

  final Future<List<File>> siblings;

  @override
  State<_DelayedSiblings> createState() => _DelayedSiblingsState();
}

class _DelayedSiblingsState extends State<_DelayedSiblings> {
  List<File> _siblings = const [];

  @override
  void initState() {
    super.initState();
    widget.siblings.then((files) => setState(() => _siblings = files));
  }

  @override
  Widget build(BuildContext context) {
    return FileView(
      file: _file('b.fas'),
      kind: FileContentKind.alignment,
      siblings: _siblings,
    );
  }
}
