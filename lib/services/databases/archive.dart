//! What GenBank and ENA have in common.

import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/types.dart';

/// Finds records in one archive.
abstract interface class SequenceArchive {
  Future<DatabasePage> search(
    DatabaseQuery query, {
    PageCursor? after,
    CancelToken? cancel,
  });

  /// Finds the accessions in pasted [text].
  Future<DatabasePage> lookUp(
    String text,
    DownloadContent content, {
    CancelToken? cancel,
  });

  /// Scientific names that start like [text].
  Future<List<String>> suggestOrganisms(String text, {CancelToken? cancel});
}
