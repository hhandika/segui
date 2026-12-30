/// Saved figures: recipes kept in SEGUI's `figures` folder, plus the tray.
library;

import 'dart:io';
import 'dart:ui' show Size;

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:path/path.dart' as p;
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/src/rust/api/figure_compose.dart' as bridge;

/// A recipe in the library.
class SavedFigure {
  const SavedFigure({
    required this.path,
    required this.name,
    required this.modified,
    required this.pages,
    required this.panels,
  });

  final String path;
  final String name;
  final DateTime modified;
  final int pages;
  final int panels;
}

/// Reads and writes figure recipes.
class FigureLibrary {
  const FigureLibrary();

  /// File name of the tray, hidden from the library list.
  static const String trayFileName = '.tray.$figureRecipeExtension';

  /// SEGUI's folder of saved figures, created when missing.
  Future<Directory> directory() async {
    final Directory root = await getSeguiDirectory();
    final Directory dir = Directory(p.join(root.path, 'figures'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Saved figures, newest first. Unreadable files are skipped.
  Future<List<SavedFigure>> list() async {
    final Directory dir = await directory();
    final List<SavedFigure> figures = [];
    await for (final FileSystemEntity entity in dir.list()) {
      if (entity is! File || !isFigureRecipePath(entity.path)) continue;
      if (p.basename(entity.path).startsWith('.')) continue;
      try {
        final FigureRecipe recipe = await read(entity.path);
        figures.add(SavedFigure(
          path: entity.path,
          name: figureRecipeName(entity.path),
          modified: await entity.lastModified(),
          pages: recipe.pages.length,
          panels: recipe.panelCount,
        ));
      } on Object {
        continue;
      }
    }
    figures.sort((a, b) => b.modified.compareTo(a.modified));
    return figures;
  }

  /// Library path for a figure named [name] that no other file uses unless
  /// [replace] is set.
  Future<String> pathFor(String name, {bool replace = false}) async {
    final Directory dir = await directory();
    final String stem = safeFigureName(name);
    String path = p.join(dir.path, '$stem.$figureRecipeExtension');
    int index = 1;
    while (!replace && await File(path).exists()) {
      path = p.join(dir.path, '$stem-$index.$figureRecipeExtension');
      index++;
    }
    return path;
  }

  /// Reads the figure saved at [path] or recorded in a report, with source
  /// paths made absolute.
  Future<FigureRecipe> read(String path) async {
    return FigureRecipe.parse(await bridge.readFigureRecipe(path: path));
  }

  /// [recipe] with the looks of the figure at [path], a saved figure or a
  /// report.
  Future<FigureRecipe> importStyles(FigureRecipe recipe, String path) async {
    return FigureRecipe.parse(
      await bridge.importFigureStyles(recipe: recipe.encode(), path: path),
    );
  }

  /// Whether [path] is a report, which saving must not replace.
  Future<bool> isReport(String path) => bridge.isFigureReport(path: path);

  /// Writes [recipe] to [path]. Returns the error message, or null.
  Future<String?> write(String path, FigureRecipe recipe) async {
    try {
      await bridge.writeFigureRecipe(path: path, recipe: recipe.encode());
      return null;
    } on AnyhowException catch (e) {
      return e.message;
    }
  }

  Future<void> delete(String path) async {
    final File file = File(path);
    if (await file.exists()) await file.delete();
  }

  /// Whether [path] is a figure saved in the library folder.
  Future<bool> contains(String path) async {
    final Directory dir = await directory();
    return p.equals(p.dirname(path), dir.path);
  }

  /// Renames the figure at [path] to [name]. Returns the new path.
  Future<String> rename(String path, String name) async {
    final String target = await pathFor(name);
    await File(path).rename(target);
    return target;
  }

  /// Copies the figure at [path] beside it. Returns the copy's path.
  Future<String> duplicate(String path) async {
    final String target = await pathFor('${figureRecipeName(path)} copy');
    await File(path).copy(target);
    return target;
  }

  /// The tray's sources, or none.
  Future<Map<String, FigureSource>> readTray() async {
    final File file = File(p.join((await directory()).path, trayFileName));
    if (!await file.exists()) return const {};
    try {
      return (await read(file.path)).sources;
    } on Object {
      return const {};
    }
  }

  Future<void> writeTray(Map<String, FigureSource> sources) async {
    final String path = p.join((await directory()).path, trayFileName);
    await write(path, FigureRecipe(pages: const [], sources: sources));
  }
}

/// Whether [path] names a figure recipe.
bool isFigureRecipePath(String path) =>
    p.basename(path).toLowerCase().endsWith('.$figureRecipeExtension');

/// The name of the recipe at [path], such as `Figure 1` for
/// `Figure 1.segul-figure.json`.
String figureRecipeName(String path) {
  final String base = p.basename(path);
  final String suffix = '.$figureRecipeExtension';
  return base.toLowerCase().endsWith(suffix)
      ? base.substring(0, base.length - suffix.length)
      : p.basenameWithoutExtension(base);
}

/// The name of the figure in the report at [path], such as `Figure 1` for
/// `Figure 1_report.json`.
String figureReportName(String path) {
  final String stem = p.basenameWithoutExtension(path);
  const String suffix = '_report';
  return stem.toLowerCase().endsWith(suffix) && stem.length > suffix.length
      ? stem.substring(0, stem.length - suffix.length)
      : 'Figure';
}

/// [name] without characters file systems reject, or `Figure` when empty.
String safeFigureName(String name) {
  final String safe = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '-')
      .trim()
      .replaceAll(RegExp(r'^\.+'), '');
  return safe.isEmpty ? 'Figure' : safe;
}

/// Image files a figure can hold.
const List<String> figureImageExtensions = [
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'svg',
];

/// Asks for an image to place on a page. Returns its source and size in
/// pixels, or null when none is picked. Throws when the file is no image.
Future<({FigureSource source, Size size})?> pickFigureImage() async {
  final String? picked = await _pickImagePath();
  if (picked == null) return null;
  final bridge.FigureImageSource image = await bridge.imageFigureSource(
    path: Platform.isAndroid || Platform.isIOS
        ? await _keepImage(picked)
        : picked,
  );
  return (
    source: FigureSource.parse(image.source),
    size: Size(image.widthPx, image.heightPx),
  );
}

Future<String?> _pickImagePath() async {
  if (Platform.isAndroid) {
    final List<PlatformFile> picked =
        await FilePicker.pickFiles(type: FileType.any);
    return picked.isEmpty ? null : picked.first.path;
  }
  final XFile? file = await openFile(acceptedTypeGroups: const [
    XTypeGroup(
      label: 'Images',
      extensions: figureImageExtensions,
      uniformTypeIdentifiers: ['public.image'],
    ),
  ]);
  return file?.path;
}

// Copies a picked image beside the saved figures, as phones delete picked
// files later. Returns the path of the copy.
Future<String> _keepImage(String path) async {
  final Directory root = await const FigureLibrary().directory();
  final Directory dir = Directory(p.join(root.path, 'images'));
  await dir.create(recursive: true);
  final String stem = p.basenameWithoutExtension(path);
  final String extension = p.extension(path);
  String target = p.join(dir.path, p.basename(path));
  for (int i = 1; await File(target).exists(); i++) {
    target = p.join(dir.path, '$stem-$i$extension');
  }
  await File(path).copy(target);
  return target;
}

/// Asks for a saved figure or report. Returns its path, or null.
Future<String?> pickFigureFile() async {
  final XFile? file = await openFile(acceptedTypeGroups: const [
    XTypeGroup(
      label: 'SEGUL figure or report',
      extensions: ['json'],
      uniformTypeIdentifiers: ['public.json'],
    ),
  ]);
  return file?.path;
}

/// Asks where to save a recipe named [name]. Phones save into the library
/// instead. Returns the path, or null.
Future<String?> pickFigureRecipeSaveLocation(String name) async {
  if (Platform.isAndroid || Platform.isIOS) {
    return const FigureLibrary().pathFor(name);
  }
  final FileSaveLocation? location = await getSaveLocation(
    suggestedName: '${safeFigureName(name)}.$figureRecipeExtension',
    acceptedTypeGroups: const [
      XTypeGroup(label: 'SEGUL figure', extensions: ['json']),
    ],
  );
  if (location == null) return null;
  return isFigureRecipePath(location.path)
      ? location.path
      : '${p.withoutExtension(location.path)}.$figureRecipeExtension';
}

/// [source] pointed at a file the user picks, such as after it moved. Of
/// two trees, the one that changed or went missing is replaced.
/// Returns null when none is picked.
Future<FigureSource?> relinkFigureSource(FigureSource source) async {
  final FigureTreeComparison? comparison = source.comparison;
  final bool isRight = comparison != null &&
      await _isFileAsRecorded(source.path, source.sha256) &&
      !await _isFileAsRecorded(comparison.rightPath, comparison.rightSha256);
  final String current = isRight ? comparison.rightPath : source.path;
  final XFile? file = await openFile(
    initialDirectory: current.isEmpty ? null : p.dirname(current),
  );
  if (file == null) return null;
  final String sha = await bridge.figureFileSha256(path: file.path);
  if (isRight) return source.withRightTree(file.path, sha256: sha);
  final FigureSource relinked =
      FigureSource({...source.json, 'path': file.path, 'sha256': sha});
  // The right tree is found from the left one's folder, so it stays where
  // it was unless it moved along.
  if (comparison == null ||
      await File(relinked.comparison!.rightPath).exists()) {
    return relinked;
  }
  return relinked.withRightTree(
    comparison.rightPath,
    sha256: comparison.rightSha256,
  );
}

// Whether the file at [path] exists with the checksum recorded, if any.
Future<bool> _isFileAsRecorded(String path, String? sha256) async {
  if (!await File(path).exists()) return false;
  if (sha256 == null) return true;
  final String found = await bridge.figureFileSha256(path: path);
  return found.toLowerCase() == sha256.toLowerCase();
}
