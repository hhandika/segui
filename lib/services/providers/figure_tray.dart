import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';

/// Trees and charts collected for composed figures, by source id. Kept
/// across launches.
final figureTrayProvider =
    NotifierProvider<FigureTray, Map<String, FigureSource>>(FigureTray.new);

class FigureTray extends Notifier<Map<String, FigureSource>> {
  // Edits before the saved tray loads are kept on top of it.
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

  void clear() => _save(const {});

  Future<void> _load() async {
    try {
      final Map<String, FigureSource> saved =
          await const FigureLibrary().readTray();
      if (!ref.mounted) return;
      final bool hasEdits = state.isNotEmpty;
      _isLoaded = true;
      if (hasEdits) {
        _save({...saved, ...state});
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
    const FigureLibrary().writeTray(sources).catchError((_) {});
  }
}
