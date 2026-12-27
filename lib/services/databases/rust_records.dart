//! Converts database models to and from the Rust bridge.

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/src/rust/api/download.dart';

/// Explains [error] from the bridge.
Exception databaseError(Exception error, {bool isCancelled = false}) {
  if (isCancelled) return const DatabaseCancelled();
  if (error is! AnyhowException) return error;
  if (error.message.contains('CANCELLED')) return const DatabaseCancelled();
  final String reason = error.message.split('\n').first.trim();
  return DatabaseException(
    reason.isEmpty ? 'Something went wrong. Try again.' : reason,
  );
}

extension RustDatabaseSource on DatabaseSource {
  FrbDatabaseSource toRust() => switch (this) {
        DatabaseSource.genBank => FrbDatabaseSource.genBank,
        DatabaseSource.ena => FrbDatabaseSource.ena,
      };
}

extension RustDownloadContent on DownloadContent {
  FrbDownloadContent toRust() => switch (this) {
        DownloadContent.nucleotide => FrbDownloadContent.nucleotide,
        DownloadContent.coding => FrbDownloadContent.coding,
        DownloadContent.protein => FrbDownloadContent.protein,
        DownloadContent.reads => FrbDownloadContent.reads,
        DownloadContent.assembly => FrbDownloadContent.assembly,
      };
}

extension RustDatabaseRecord on DatabaseRecord {
  FrbDownloadRecord toRust() {
    return FrbDownloadRecord(
      source: source.toRust(),
      content: content.toRust(),
      accession: accession,
      organism: organism,
      title: title,
      length: length == null ? null : BigInt.from(length!),
      codonStart: codonStart,
      gene: gene,
      files: [
        for (final file in files)
          FrbRemoteFile(
            url: file.url.toString(),
            bytes: file.bytes == null ? null : BigInt.from(file.bytes!),
            md5: file.md5,
          ),
      ],
    );
  }
}

extension RustPageCursor on PageCursor {
  FrbPageCursor toRust() {
    return FrbPageCursor(
      offset: offset,
      total: total,
      webEnv: webEnv,
      queryKey: queryKey,
      taxId: taxId,
    );
  }
}

extension DatabasePageFromRust on FrbRecordPage {
  DatabasePage toPage() {
    return DatabasePage(
      records: [for (final record in records) record.toRecord()],
      total: total,
      missing: missing,
      next: switch (next) {
        final FrbPageCursor cursor => PageCursor(
            offset: cursor.offset,
            total: cursor.total,
            webEnv: cursor.webEnv,
            queryKey: cursor.queryKey,
            taxId: cursor.taxId,
          ),
        null => null,
      },
    );
  }
}

extension DatabaseRecordFromRust on FrbDownloadRecord {
  DatabaseRecord toRecord() {
    return DatabaseRecord(
      source: switch (source) {
        FrbDatabaseSource.genBank => DatabaseSource.genBank,
        FrbDatabaseSource.ena => DatabaseSource.ena,
      },
      content: switch (content) {
        FrbDownloadContent.nucleotide => DownloadContent.nucleotide,
        FrbDownloadContent.coding => DownloadContent.coding,
        FrbDownloadContent.protein => DownloadContent.protein,
        FrbDownloadContent.reads => DownloadContent.reads,
        FrbDownloadContent.assembly => DownloadContent.assembly,
      },
      accession: accession,
      organism: organism,
      title: title,
      length: length?.toInt(),
      codonStart: codonStart,
      gene: gene,
      files: [
        for (final file in files)
          RemoteFile(
            url: Uri.parse(file.url),
            bytes: file.bytes?.toInt(),
            md5: file.md5,
          ),
      ],
    );
  }
}
