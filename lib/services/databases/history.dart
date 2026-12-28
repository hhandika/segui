//! Past downloads, read from the folders they were saved to.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:segui/services/databases/download.dart';
import 'package:segui/services/io/file.dart';

/// One download folder with its files and where they came from.
class SavedDownload {
  const SavedDownload({
    required this.folder,
    required this.files,
    required this.databases,
    required this.accessions,
    required this.bytes,
    required this.downloadedAt,
  });

  final Directory folder;

  /// Downloaded files by name, without `sources.tsv`.
  final List<File> files;
  final List<String> databases;
  final List<String> accessions;
  final int bytes;
  final DateTime downloadedAt;

  /// The file name of a single file, and otherwise the folder name.
  String get name => p.basename(
        files.length == 1 ? files.single.path : folder.path,
      );
}

/// Reads the downloads in [root], newest first. Folders without
/// `sources.tsv`, and downloads whose files are gone, are left out.
Future<List<SavedDownload>> readSavedDownloads(Directory root) async {
  if (!await root.exists()) return const [];
  final List<SavedDownload> downloads = [];
  await for (final entity in root.list(followLinks: false)) {
    if (entity is! Directory) continue;
    try {
      final SavedDownload? download = await _readFolder(entity);
      if (download != null) downloads.add(download);
    } on FileSystemException {
      // One folder that cannot be read must not hide the others.
    }
  }
  return downloads..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
}

Future<SavedDownload?> _readFolder(Directory folder) async {
  final File sources = File(p.join(folder.path, sourcesFileName));
  if (!await sources.exists()) return null;
  final List<File> files = [];
  int bytes = 0;
  await for (final entity in folder.list(followLinks: false)) {
    if (entity is! File || p.equals(entity.path, sources.path)) continue;
    files.add(entity);
    bytes += await entity.length();
  }
  if (files.isEmpty) return null;
  files.sort((a, b) => a.path.compareTo(b.path));

  final List<String> lines = const LineSplitter().convert(
    utf8.decode(await sources.readAsBytes(), allowMalformed: true),
  );
  final List<String> columns =
      lines.isEmpty ? const [] : lines.first.split('\t');
  final int database = columns.indexOf('database');
  final int accession = columns.indexOf('accession');
  final int downloaded = columns.indexOf('downloaded');
  final Set<String> databases = {};
  final Set<String> accessions = {};
  DateTime? downloadedAt;
  for (final String line in lines.skip(1)) {
    final List<String> cells = line.split('\t');
    if (_cell(cells, database) case final String value) databases.add(value);
    if (_cell(cells, accession) case final String value) accessions.add(value);
    downloadedAt ??= DateTime.tryParse(_cell(cells, downloaded) ?? '');
  }
  return SavedDownload(
    folder: folder,
    files: files,
    databases: databases.toList(),
    accessions: accessions.toList(),
    bytes: bytes,
    downloadedAt: (downloadedAt ?? (await sources.stat()).modified).toLocal(),
  );
}

String? _cell(List<String> cells, int index) {
  if (index < 0 || index >= cells.length || cells[index].isEmpty) return null;
  return cells[index];
}

/// Bytes read to tell proteins from nucleotides.
const int _sampleBytes = 64 * 1024;

/// SEGUL data type of the sequences in [file], or null when it is not a
/// plain FASTA file.
Future<String?> sequenceDataType(File file) async {
  if (!matchesTypeGroup(file, sequenceTypeGroup) || isGzipPath(file.path)) {
    return null;
  }
  final String sample = await file
      .openRead(0, _sampleBytes)
      .transform(const Utf8Decoder(allowMalformed: true))
      .join();
  if (!sample.startsWith('>')) return null;
  final bool isProtein = const LineSplitter()
      .convert(sample)
      .where((line) => !line.startsWith('>'))
      .any((line) => line.contains(_aminoAcidOnly));
  return isProtein ? 'AA' : 'DNA';
}

/// Residues that are not nucleotide codes, ambiguous ones included.
final RegExp _aminoAcidOnly = RegExp('[EFILPQZ]', caseSensitive: false);
