import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';

/// Trees and charts collected for composed figures, by source id. Kept
/// across launches.
final figureTrayProvider =
    NotifierProvider<FigureTray, Map<String, FigureSource>>(FigureTray.new);

class FigureTray extends Notifier<Map<String, FigureSource>> {
  FigureTray([this._library = const FigureLibrary()]);

  final FigureLibrary _library;

  // Items added before the saved tray loads are kept after its own.
  bool _isLoaded = false;

  @override
  Map<String, FigureSource> build() {
    _load();
    return const {};
  }

  /// Adds [source] unless the tray has the same one. Returns its id.
  String add(FigureSource source) {
    for (final MapEntry<String, FigureSource> e in state.entries) {
      if (e.value.sameAs(source)) return e.key;
    }
    final String id = newFigureSourceId(source.kind, state.keys);
    _save({...state, id: source});
    return id;
  }

  void remove(String id) {
    _save({
      for (final MapEntry<String, FigureSource> e in state.entries)
        if (e.key != id) e.key: e.value,
    });
  }

  /// Removes the items with [ids].
  void removeAll(Iterable<String> ids) {
    final Set<String> removed = ids.toSet();
    _save({
      for (final MapEntry<String, FigureSource> e in state.entries)
        if (!removed.contains(e.key)) e.key: e.value,
    });
  }

  void clear() => _save(const {});

  /// Shows the item with [id] as [name] in the tray and on new panels.
  void rename(String id, String name) {
    final FigureSource? source = state[id];
    if (source == null) return;
    replace(id, FigureSource({...source.json, 'name': name}));
  }

  /// Puts [source] in place of the item with [id], keeping its position.
  void replace(String id, FigureSource source) {
    if (!state.containsKey(id)) return;
    _save({
      for (final MapEntry<String, FigureSource> e in state.entries)
        e.key: e.key == id ? source : e.value,
    });
  }

  Future<void> _load() async {
    try {
      final Map<String, FigureSource> saved = await _library.readTray();
      if (!ref.mounted) return;
      final bool hasEdits = state.isNotEmpty;
      _isLoaded = true;
      if (hasEdits) {
        _save(mergeFigureTrays(saved, state));
      } else {
        state = saved;
      }
    } on Object {
      // No app folder, as in widget tests.
      _isLoaded = true;
    }
  }

  void _save(Map<String, FigureSource> sources) {
    state = sources;
    if (!_isLoaded) return;
    _library.writeTray(sources).catchError((_) {});
  }
}

/// [saved] followed by the items of [added] it does not have. Added items
/// whose id is taken get a new one, so no saved item is replaced.
Map<String, FigureSource> mergeFigureTrays(
  Map<String, FigureSource> saved,
  Map<String, FigureSource> added,
) {
  final Map<String, FigureSource> merged = {...saved};
  for (final MapEntry<String, FigureSource> e in added.entries) {
    if (merged.values.any((source) => source.sameAs(e.value))) continue;
    final String id = merged.containsKey(e.key)
        ? newFigureSourceId(e.value.kind, [...merged.keys, ...added.keys])
        : e.key;
    merged[id] = e.value;
  }
  return merged;
}

/// Ids of tray items whose file, or one of two trees, is not found.
final figureTrayMissingProvider =
    FutureProvider.autoDispose<Set<String>>((ref) async {
  final Map<String, FigureSource> tray = ref.watch(figureTrayProvider);
  final Set<String> missing = {};
  for (final MapEntry<String, FigureSource> e in tray.entries) {
    if (await isFigureSourceMissing(e.value)) missing.add(e.key);
  }
  return missing;
});

/// Whether a file [source] reads from is not found. Sources without a
/// file, such as some charts, are never missing.
Future<bool> isFigureSourceMissing(FigureSource source) async {
  final List<String> paths = [
    source.path,
    if (source.comparison != null) source.comparison!.rightPath,
  ];
  for (final String path in paths) {
    if (path.isNotEmpty && !await File(path).exists()) return true;
  }
  return false;
}

/// Tray lists longer than this get a search field.
const int figureListSearchMin = 20;

/// Whether [query] is found, ignoring case, in [name] or the file name of
/// [path]. An empty query matches all.
bool matchesFigureQuery(String query, String name, [String path = '']) {
  final String q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return name.toLowerCase().contains(q) ||
      p.basename(path).toLowerCase().contains(q);
}

/// Tray lists show their count only when longer than this.
const int figureListCountMin = 5;

/// Header of a tray list: the count of [plural] items when more than
/// [figureListCountMin], and how many are [missing]. Empty when neither.
String figureListTitle(int count, String plural, {int missing = 0}) {
  return [
    if (count > figureListCountMin) '$count $plural',
    if (missing > 0) '$missing missing',
  ].join(' · ');
}
