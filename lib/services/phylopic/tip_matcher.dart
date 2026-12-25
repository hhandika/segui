/// Finds a PhyloPic silhouette for each tip name of a clade.
library;

import 'dart:async';

import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/phylopic/phylopic.dart';
import 'package:segui/src/rust/api/tree_view.dart';

/// Most names looked up at once.
const int tipMatchMost = 200;

/// Searches and downloads that run at the same time.
const int tipMatchParallel = 4;

/// Tips that look for the same silhouette.
class TipNameGroup {
  const TipNameGroup({required this.names, required this.nodes});

  /// Names to search, the species before its genus.
  final List<String> names;
  final List<int> nodes;

  /// The name as written.
  String get name {
    final String first = names.first;
    return '${first[0].toUpperCase()}${first.substring(1)}';
  }
}

/// [tips] grouped by the names their labels give, in tree order. Tips whose
/// labels hold no name are left out.
List<TipNameGroup> groupTipNames(List<TreeTipName> tips) {
  final Map<String, TipNameGroup> groups = {};
  for (final TreeTipName tip in tips) {
    final List<String> names = phyloPicNames(tip.name);
    if (names.isEmpty) continue;
    groups
        .putIfAbsent(names.first, () => TipNameGroup(names: names, nodes: []))
        .nodes
        .add(tip.node);
  }
  return groups.values.toList();
}

/// Looks up name groups, asking PhyloPic for each name once.
class TipMatcher {
  TipMatcher(this._service, {this.license = PhyloPicLicense.any});

  final PhyloPicService _service;
  final PhyloPicLicense license;

  /// Answers by name; many species share a genus.
  final Map<String, Future<PhyloPicImage?>> _found = {};

  /// Looks up [groups], a few at a time, and gives [onMatch] the first
  /// silhouette of each, or null without any. Throws when PhyloPic cannot
  /// answer or [cancel] stops it; groups already given stay.
  Future<void> match(
    Iterable<TipNameGroup> groups, {
    required void Function(TipNameGroup group, PhyloPicImage? image) onMatch,
    CancelToken? cancel,
  }) =>
      runParallel(groups, (group) async {
        PhyloPicImage? image;
        for (final String name in group.names) {
          image = await _first(name, cancel);
          if (image != null) break;
        }
        cancel?.throwIfCancelled();
        onMatch(group, image);
      });

  Future<PhyloPicImage?> _first(String name, CancelToken? cancel) async {
    final Future<PhyloPicImage?> answer = _found.putIfAbsent(
      name,
      () async {
        final PhyloPicResults results =
            await _service.search([name], license: license, cancel: cancel);
        return results.images.firstOrNull;
      },
    );
    try {
      return await answer;
    } on Object {
      // Asked again next time.
      _found.remove(name);
      rethrow;
    }
  }
}

/// Runs [action] on [items], a few at a time. After a failure no more start,
/// and it is thrown once those running end.
Future<void> runParallel<T>(
  Iterable<T> items,
  Future<void> Function(T item) action,
) async {
  final Iterator<T> next = items.iterator;
  Object? error;
  StackTrace? trace;
  Future<void> work() async {
    while (error == null && next.moveNext()) {
      try {
        await action(next.current);
      } on Object catch (e, s) {
        // Cancelling explains the failures after it.
        if (error == null || e is DatabaseCancelled) {
          error = e;
          trace = s;
        }
      }
    }
  }

  await Future.wait([for (int i = 0; i < tipMatchParallel; i++) work()]);
  final Object? failure = error;
  if (failure != null) Error.throwWithStackTrace(failure, trace!);
}
