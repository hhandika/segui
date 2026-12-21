import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/figures/source_files.dart';

void main() {
  late Directory root;
  late String documents;
  late String inbox;
  late FigureSourceFiles files;
  late int hashed;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('segui_source_files');
    documents = p.join(root.path, 'Documents');
    inbox = p.join(root.path, 'tmp', 'com.hhandika.segui-Inbox');
    await Directory(inbox).create(recursive: true);
    hashed = 0;
    files = FigureSourceFiles(
      keptRoot: documents,
      storeDir: p.join(documents, 'segui-data', 'figures', figureSourceFolder),
      sha256: (path) async {
        hashed++;
        return 'f' * 64;
      },
    );
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  Future<String> write(String dir, String name, String text) async {
    final File file = File(p.join(dir, name));
    await file.parent.create(recursive: true);
    await file.writeAsString(text);
    return file.path;
  }

  String treeSource(String path, {String? sha256}) => jsonEncode({
        'kind': 'tree',
        'path': path,
        if (sha256 != null) 'sha256': sha256,
        'settings': <String, dynamic>{},
      });

  test('copies a picked tree out of the temporary inbox', () async {
    final String picked = await write(inbox, 'crocidura.nwk', '(A,B);');
    final String json = treeSource(picked, sha256: 'a' * 64);

    final Map<String, dynamic> kept = jsonDecode(await files.keep(json));
    final String path = kept['path'] as String;

    expect(path, p.join(files.storeDir, 'a' * 16, 'crocidura.nwk'));
    expect(kept['sha256'], 'a' * 64);
    expect(hashed, 0);
    await Directory(inbox).delete(recursive: true);
    expect(await File(path).readAsString(), '(A,B);');
  });

  test('reuses the copy when the same file is added again', () async {
    final String picked = await write(inbox, 'crocidura.nwk', '(A,B);');
    final String first = await files.keepFile(picked);
    await File(picked).writeAsString('changed');

    expect(await files.keepFile(picked), first);
    expect(await File(first).readAsString(), '(A,B);');
    expect(hashed, 2);
  });

  test('leaves kept and missing files where they are', () async {
    final String input =
        await write(p.join(documents, 'inputs'), 'tree.nwk', '(A,B);');
    final String keptJson = treeSource(input);
    final String missingJson = treeSource(p.join(inbox, 'gone.nwk'));

    expect(await files.keep(keptJson), keptJson);
    expect(await files.keep(missingJson), missingJson);
    expect(Directory(files.storeDir).existsSync(), isFalse);
  });

  test('keeps both trees of a tanglegram next to each other', () async {
    final String left = await write(inbox, 'left.nwk', '(A,B);');
    await write(inbox, 'right.nwk', '(B,A);');
    final String json = jsonEncode({
      'kind': 'tanglegram',
      'path': left,
      'sha256': 'a' * 64,
      'settings': {'right_path': 'right.nwk', 'right_sha256': 'b' * 64},
    });

    final Map<String, dynamic> kept = jsonDecode(await files.keep(json));
    final String leftKept = kept['path'] as String;
    final String rightPath = kept['settings']['right_path'] as String;
    final String rightKept =
        p.normalize(p.join(p.dirname(leftKept), rightPath));

    expect(p.isRelative(rightPath), isTrue);
    expect(rightKept, p.join(files.storeDir, 'b' * 16, 'right.nwk'));
    await Directory(inbox).delete(recursive: true);
    expect(await File(leftKept).readAsString(), '(A,B);');
    expect(await File(rightKept).readAsString(), '(B,A);');
  });

  test('desktop sources stay as they are', () async {
    if (Platform.isAndroid || Platform.isIOS) return;
    final String json = treeSource(p.join(inbox, 'tree.nwk'));

    expect(await keepFigureSourceFiles(json), json);
  });

  test('keeps a file picked in the viewer, once', () async {
    final String picked = await write(inbox, 'loci.fas', '>A\nACGT\n');

    final String kept = await files.keepFile(picked);
    final String again = await files.keepFile(picked);

    expect(p.isWithin(files.storeDir, kept), isTrue);
    expect(again, kept);
    expect(await files.keepFile(kept), kept);
    await Directory(inbox).delete(recursive: true);
    expect(await File(kept).readAsString(), '>A\nACGT\n');
  });

  test('moves a saved path under the current documents folder', () {
    final String old =
        p.join(root.path, 'OLD', 'Documents', 'segui-data', 'a.nwk');
    final String current = p.join(root.path, 'NEW', 'Documents');

    expect(movedUnder(old, current), p.join(current, 'segui-data', 'a.nwk'));
    expect(movedUnder(p.join(current, 'a.nwk'), current), isNull);
    expect(movedUnder(p.join(root.path, 'tmp', 'a.nwk'), current), isNull);
  });
}
