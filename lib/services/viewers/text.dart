import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:segui/services/io/file.dart';

/// Most bytes the text viewer shows, so large reads or MAF files open
/// quickly.
const int textPreviewBytes = 2 * 1024 * 1024;

/// The start of a text file, and whether the file goes on past it.
class TextPreview {
  const TextPreview({required this.text, required this.isCut});

  final String text;

  /// Whether the file holds more than [text].
  final bool isCut;
}

/// Reads up to [limit] bytes of [file] as text, decompressing gzipped
/// files. A cut preview ends at the last whole line. Bytes that are not
/// UTF-8 show as replacement characters.
Future<TextPreview> readTextPreview(
  File file, {
  int limit = textPreviewBytes,
}) async {
  // One byte past the limit tells whether the file goes on.
  final Stream<List<int>> stream = isGzipPath(file.path)
      ? file.openRead().transform(gzip.decoder)
      : file.openRead(0, limit + 1);
  final BytesBuilder builder = BytesBuilder(copy: false);
  await for (final List<int> chunk in stream) {
    builder.add(chunk);
    if (builder.length > limit) break;
  }
  final Uint8List bytes = builder.takeBytes();
  final bool isCut = bytes.length > limit;
  if (!isCut) {
    return TextPreview(
      text: utf8.decode(bytes, allowMalformed: true),
      isCut: false,
    );
  }
  final Uint8List kept = Uint8List.sublistView(bytes, 0, limit);
  final int lastLine = kept.lastIndexOf(0x0A);
  final Uint8List whole =
      lastLine > 0 ? Uint8List.sublistView(kept, 0, lastLine + 1) : kept;
  return TextPreview(
    text: utf8.decode(whole, allowMalformed: true),
    isCut: true,
  );
}
