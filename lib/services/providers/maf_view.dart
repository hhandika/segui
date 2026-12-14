import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/viewers/maf.dart';
import 'package:segui/src/rust/api/maf_view.dart';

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

/// Raw MAF block read from Rust once per `(file, index)`.
typedef MafRawBlockKey = ({MafViewFile file, int index});

final mafRawBlockProvider =
    FutureProvider.autoDispose.family<MafBlock, MafRawBlockKey>(
  (ref, key) => key.file.handle.block(index: key.index),
);

/// Block of an open MAF file, prepared for the grid. Derived synchronously
/// from [mafRawBlockProvider] so toggling [hideReferenceGaps] never re-reads
/// or re-decompresses the file.
typedef MafBlockKey = ({MafViewFile file, int index, bool hideReferenceGaps});

final mafBlockProvider =
    Provider.autoDispose.family<AsyncValue<MafBlockView>, MafBlockKey>(
  (ref, key) {
    final AsyncValue<MafBlock> raw = ref.watch(
      mafRawBlockProvider((file: key.file, index: key.index)),
    );
    MafBlockView? built;
    ref.onDispose(() => built?.dispose());
    return raw.whenData((block) {
      built = MafBlockView.of(
        block,
        hideReferenceGaps: key.hideReferenceGaps,
      );
      return built!;
    });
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

/// What the overview bars or heatmap measure.
enum MafOverviewMeasure {
  score('Block score'),
  species('Sequences'),
  coverage('Aligned bases'),
  density('Block density'),
  gaps('Insertion ratio'),
  inversions('Reverse strand'),
  presence('Species presence');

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
