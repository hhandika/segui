//! GenBank and ENA searches with `segul-core`.

import 'dart:math';

import 'package:segui/services/databases/archive.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/rust_records.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/src/rust/api/download.dart';

class RustArchive implements SequenceArchive {
  /// Archives that share a [finder] also share its request limits.
  const RustArchive(this.finder, this.source);

  final DatabaseFinder finder;
  final DatabaseSource source;

  /// Largest length that the bridge takes.
  static const int _maxLength = 0xFFFFFFFF;

  @override
  Future<DatabasePage> search(
    DatabaseQuery query, {
    PageCursor? after,
    CancelToken? cancel,
  }) async {
    final FrbRecordPage page = await _run(
      cancel,
      (token) => finder.search(
        source: source.toRust(),
        query: FrbRecordQuery(
          content: query.content.toRust(),
          organism: query.organism,
          gene: query.gene,
          keyword: query.keyword,
          minLength: _length(query.minLength),
          maxLength: _length(query.maxLength),
          refSeqOnly: query.refSeqOnly,
        ),
        after: after?.toRust(),
        token: token,
      ),
    );
    return page.toPage();
  }

  @override
  Future<DatabasePage> lookUp(
    String text,
    DownloadContent content, {
    CancelToken? cancel,
  }) async {
    final FrbRecordPage page = await _run(
      cancel,
      (token) => finder.lookUp(
        source: source.toRust(),
        content: content.toRust(),
        text: text,
        token: token,
      ),
    );
    return page.toPage();
  }

  @override
  Future<List<String>> suggestOrganisms(
    String text, {
    CancelToken? cancel,
  }) {
    return _run(
      cancel,
      (token) => finder.suggestOrganisms(
        source: source.toRust(),
        name: text,
        token: token,
      ),
    );
  }

  int? _length(int? value) => value == null ? null : min(value, _maxLength);

  Future<T> _run<T>(
    CancelToken? cancel,
    Future<T> Function(SearchToken token) request,
  ) async {
    cancel?.throwIfCancelled();
    final SearchToken token = SearchToken();
    final removeCancel = cancel?.onCancel(token.cancel);
    try {
      return await request(token);
    } on Exception catch (e) {
      throw databaseError(e, isCancelled: cancel?.isCancelled ?? false);
    } finally {
      removeCancel?.call();
    }
  }
}
