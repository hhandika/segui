import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/viewers/maf.dart';

/// The open MAF file at a path, released when the viewer closes.
final mafFileProvider =
    FutureProvider.autoDispose.family<MafViewFile, String>((ref, path) async {
  bool isDisposed = false;
  MafViewFile? file;
  ref.onDispose(() {
    isDisposed = true;
    file?.dispose();
  });
  final MafViewFile opened = await openMafFile(path);
  if (isDisposed) {
    opened.dispose();
  } else {
    file = opened;
  }
  return opened;
});

/// Block of an open MAF file, read for the grid.
typedef MafBlockKey = ({MafViewFile file, int index, bool hideReferenceGaps});

final mafBlockProvider =
    FutureProvider.autoDispose.family<MafBlockView, MafBlockKey>(
  (ref, key) async {
    bool isDisposed = false;
    MafBlockView? view;
    ref.onDispose(() {
      isDisposed = true;
      view?.dispose();
    });
    final MafBlockView loaded = MafBlockView.of(
      await key.file.handle.block(index: key.index),
      hideReferenceGaps: key.hideReferenceGaps,
    );
    if (isDisposed) {
      loaded.dispose();
    } else {
      view = loaded;
    }
    return loaded;
  },
);

/// Display settings of the MAF viewer, kept while it is open. Colors and
/// zoom are shared with the alignment viewer.
class MafViewSettings {
  const MafViewSettings({
    this.hideReferenceGaps = false,
    this.overview = MafOverviewMeasure.score,
  });

  final bool hideReferenceGaps;
  final MafOverviewMeasure overview;

  MafViewSettings copyWith({
    bool? hideReferenceGaps,
    MafOverviewMeasure? overview,
  }) {
    return MafViewSettings(
      hideReferenceGaps: hideReferenceGaps ?? this.hideReferenceGaps,
      overview: overview ?? this.overview,
    );
  }
}

/// What the overview bars measure.
enum MafOverviewMeasure {
  score('Block score'),
  species('Sequences');

  const MafOverviewMeasure(this.label);

  final String label;
}

final mafViewSettingsProvider =
    NotifierProvider.autoDispose<MafViewSettingsNotifier, MafViewSettings>(
  MafViewSettingsNotifier.new,
);

class MafViewSettingsNotifier extends Notifier<MafViewSettings> {
  @override
  MafViewSettings build() => const MafViewSettings();

  void setHideReferenceGaps(bool hide) =>
      state = state.copyWith(hideReferenceGaps: hide);

  void setOverview(MafOverviewMeasure measure) =>
      state = state.copyWith(overview: measure);
}
