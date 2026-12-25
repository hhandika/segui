/// Reads silhouettes from SVG files of the user.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:segui/src/rust/api/silhouette.dart';

/// Largest SVG read; figures keep the whole drawing.
const int silhouetteFileBytes = 1024 * 1024;

/// Asks for an SVG file. Returns its path, or null when none is picked.
Future<String?> pickSilhouettePath() async {
  if (Platform.isAndroid) {
    final List<PlatformFile> picked =
        await FilePicker.pickFiles(type: FileType.any);
    return picked.isEmpty ? null : picked.first.path;
  }
  final XFile? file = await openFile(acceptedTypeGroups: const [
    XTypeGroup(
      label: 'SVG images',
      extensions: ['svg'],
      uniformTypeIdentifiers: ['public.svg-image'],
    ),
  ]);
  return file?.path;
}

/// The drawing at [path], named after the file and without a credit. Throws
/// a [FormatException] when it is too large or not text.
Future<FigureSilhouette> readSilhouetteFile(String path) async {
  final File file = File(path);
  if (await file.length() > silhouetteFileBytes) {
    throw const FormatException('The file is larger than 1 MB.');
  }
  final String svg;
  try {
    svg = await file.readAsString();
  } on FileSystemException {
    throw const FormatException('The file is not an SVG image.');
  }
  return FigureSilhouette(
    name: p.basenameWithoutExtension(path).replaceAll(RegExp(r'[_\s]+'), ' '),
    svg: svg,
  );
}
