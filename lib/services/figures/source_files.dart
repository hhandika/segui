/// Keeps the files that figure sources draw from where phones do not
/// delete them.
///
/// iOS and Android hand SEGUI a temporary copy of a picked file, which the
/// system clears soon after. Files picked in the viewer, and sources added
/// to the composer from such a copy, are copied into the library's
/// `sources` folder and used from there instead.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as bridge;

/// Name of the library folder that holds kept source files.
const String figureSourceFolder = 'sources';

/// [json], a figure source, with its files kept in the library on phones.
/// Desktop sources are returned as they are.
Future<String> keepFigureSourceFiles(String json) async {
  if (!Platform.isAndroid && !Platform.isIOS) return json;
  final FigureSourceFiles files = await _phoneSourceFiles();
  return files.keep(json);
}

/// [picked], with files the phone may delete swapped for kept copies, so
/// viewer Recent entries and figures made from them still open later.
/// Desktop files are returned as they are.
Future<List<File>> keepPickedFiles(List<File> picked) async {
  if (!Platform.isAndroid && !Platform.isIOS) return picked;
  final FigureSourceFiles files = await _phoneSourceFiles();
  return [
    for (final File file in picked) File(await files.keepFile(file.path))
  ];
}

/// [path] moved under the current app documents folder, for paths saved
/// before iOS moved the app's data, as it does on updates and reinstalls.
/// Returns null when there is no such file or folder.
Future<String?> relocateToDocuments(String path) async {
  if (!Platform.isAndroid && !Platform.isIOS) return null;
  final Directory documents = await getApplicationDocumentsDirectory();
  final String? moved = movedUnder(path, documents.path);
  if (moved == null) return null;
  final bool exists =
      await FileSystemEntity.type(moved) != FileSystemEntityType.notFound;
  return exists ? moved : null;
}

/// [path] with everything up to its last folder named like [documents]
/// swapped for [documents]. Returns null when [path] has no such folder or
/// is already under [documents].
String? movedUnder(String path, String documents) {
  if (p.isWithin(documents, path)) return null;
  final List<String> parts = p.split(path);
  final int at = parts.lastIndexOf(p.basename(documents));
  if (at < 0 || at == parts.length - 1) return null;
  return p.joinAll([documents, ...parts.sublist(at + 1)]);
}

Future<FigureSourceFiles> _phoneSourceFiles() async {
  final Directory documents = await getApplicationDocumentsDirectory();
  final Directory library = await const FigureLibrary().directory();
  return FigureSourceFiles(
    keptRoot: documents.path,
    storeDir: p.join(library.path, figureSourceFolder),
    sha256: (path) => bridge.figureFileSha256(path: path),
  );
}

/// Copies source files from outside [keptRoot] into [storeDir].
class FigureSourceFiles {
  const FigureSourceFiles({
    required this.keptRoot,
    required this.storeDir,
    required this.sha256,
  });

  /// Folder whose files stay, such as the app documents folder.
  final String keptRoot;

  /// Folder the copies go in, inside the figure library so recipes there
  /// store them by relative path.
  final String storeDir;

  /// Hashes a file when the source has no hash for it.
  final Future<String> Function(String path) sha256;

  /// [json] pointing at kept copies of its files. Returns [json] unchanged
  /// when every file is already kept or missing.
  Future<String> keep(String json) async {
    final Object? decoded = jsonDecode(json);
    if (decoded is! Map<String, dynamic>) return json;
    final Object? path = decoded['path'];
    if (path is! String || path.isEmpty) return json;
    final String left = await keepFile(path, decoded['sha256'] as String?);
    bool changed = left != path;
    final Object? settings = decoded['settings'];
    if (decoded['kind'] == 'tanglegram' && settings is Map<String, dynamic>) {
      final Object? right = settings['right_path'];
      if (right is String && right.isNotEmpty) {
        // Stored relative to the left tree's folder when inside it.
        final String rightPath = p.normalize(p.join(p.dirname(path), right));
        final String kept = await keepFile(
          rightPath,
          settings['right_sha256'] as String?,
        );
        if (kept != rightPath || changed) {
          settings['right_path'] = _isStored(left) && _isStored(kept)
              ? p.relative(kept, from: p.dirname(left))
              : kept;
          changed = true;
        }
      }
    }
    if (!changed) return json;
    decoded['path'] = left;
    return jsonEncode(decoded);
  }

  /// Path of a kept copy of the file at [path], copied when needed. Files
  /// copied before are reused by their [hash]. A file already kept or
  /// missing keeps its path.
  Future<String> keepFile(String path, [String? hash]) async {
    if (_isKept(path)) return path;
    final File file = File(path);
    if (!await file.exists()) return path;
    final String digest =
        (hash != null && hash.isNotEmpty) ? hash : await sha256(path);
    // A short prefix of the hash is plenty to tell files apart.
    final String folder = digest.length > 16 ? digest.substring(0, 16) : digest;
    final String target = p.join(storeDir, folder, p.basename(path));
    if (await File(target).exists()) return target;
    await Directory(p.dirname(target)).create(recursive: true);
    // A copy cut short must not pass for a finished one.
    final String partial = '$target.partial';
    await file.copy(partial);
    await File(partial).rename(target);
    return target;
  }

  bool _isKept(String path) => _within(keptRoot, path);

  bool _isStored(String path) => _within(storeDir, path);

  // Compares resolved paths too, as iOS reports `/private/var` for files
  // under `/var`.
  bool _within(String dir, String path) {
    if (p.isWithin(dir, path)) return true;
    try {
      return p.isWithin(
        Directory(dir).resolveSymbolicLinksSync(),
        File(path).resolveSymbolicLinksSync(),
      );
    } on FileSystemException {
      return false;
    }
  }
}
