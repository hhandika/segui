import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/viewer_format.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/alignment_edit.dart';
import 'package:segui/services/viewers/alignment_files.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/styles/design_tokens.dart';

/// The open alignment at a path. Its residues are read as they are shown
/// and released when the viewer closes.
final alignmentDataProvider =
    FutureProvider.autoDispose.family<AlignmentViewData, String>(
  (ref, path) async {
    bool isDisposed = false;
    AlignmentViewData? data;
    ref.onDispose(() {
      isDisposed = true;
      data?.dispose();
    });
    // Files with an extension SEGUI does not know open in the format read
    // from their content or picked by the user.
    final AlignmentFileFormat? format =
        ref.read(viewerFormatProvider)[path]?.alignmentFormat;
    final AlignmentViewData loaded =
        await loadAlignmentView(path, format: format);
    if (isDisposed) {
      loaded.dispose();
    } else {
      data = loaded;
    }
    return loaded;
  },
);

/// Partitions read from a file the user picked for the alignment at a
/// path, or null while it uses those found on opening.
final alignmentLoadedPartitionsProvider = NotifierProvider.autoDispose
    .family<AlignmentLoadedPartitionsNotifier, AlignmentPartitions?, String>(
  AlignmentLoadedPartitionsNotifier.new,
);

class AlignmentLoadedPartitionsNotifier extends Notifier<AlignmentPartitions?> {
  AlignmentLoadedPartitionsNotifier(this.path);

  /// Alignment the partitions belong to.
  final String path;

  @override
  AlignmentPartitions? build() => null;

  /// Reads the partition file at [file] for [data]. Returns why it failed,
  /// or null once the partitions are in use.
  Future<String?> load(AlignmentViewData data, String file) async {
    try {
      final AlignmentPartitions? found =
          await data.residues.loadPartitions(file);
      if (!ref.mounted) return null;
      if (found == null || found.partitions.isEmpty) {
        return 'No partitions fall within this alignment.';
      }
      state = found;
      // Edits carry partitions too; they follow the new ones.
      ref.read(alignmentEditProvider(path).notifier).refresh(data.residues);
      return null;
    } catch (e) {
      return 'Could not read partitions: $e';
    }
  }
}

/// Edits of the alignment at a path: the alignment after the last edit,
/// undo, or save, or null before any.
final alignmentEditProvider = NotifierProvider.autoDispose
    .family<AlignmentEditNotifier, AlignmentEditState?, String>(
  AlignmentEditNotifier.new,
);

class AlignmentEditNotifier extends Notifier<AlignmentEditState?> {
  AlignmentEditNotifier(this.path);

  /// Alignment the edits belong to.
  final String path;

  @override
  AlignmentEditState? build() => null;

  /// Runs [edit] and shows its result. Rows and sites move, so selections
  /// clear. Returns the rows or sites changed; throws when [edit] fails.
  Future<int> apply(Future<AlignmentEditState> Function() edit) async {
    final AlignmentEditState result = await edit();
    if (!ref.mounted) return result.changed;
    state = result;
    ref.read(alignmentRowSelectionProvider.notifier).clear();
    ref.read(alignmentSiteSelectionProvider.notifier).clear();
    return result.changed;
  }

  /// Reads the state again, such as after loading partitions.
  void refresh(AlignmentResidues residues) {
    if (state != null) state = residues.editState();
  }
}

/// The open alignment at a path with any edits and partitions loaded by
/// the user. Kept apart from [alignmentDataProvider], so neither reopens
/// the file.
final alignmentViewProvider =
    Provider.autoDispose.family<AsyncValue<AlignmentViewData>, String>(
  (ref, path) {
    final AsyncValue<AlignmentViewData> data =
        ref.watch(alignmentDataProvider(path));
    final AlignmentEditState? edit = ref.watch(alignmentEditProvider(path));
    final AlignmentPartitions? loaded =
        ref.watch(alignmentLoadedPartitionsProvider(path));
    if (edit != null) return data.whenData((data) => data.withEdit(edit));
    if (loaded == null) return data;
    return data.whenData((data) => data.withPartitions(loaded));
  },
);

/// Gap and variable-site shares of every partition, for sorting the list.
final alignmentAllPartitionStatsProvider = FutureProvider.autoDispose
    .family<List<AlignmentWindowStat>, AlignmentViewData>(
  (ref, data) => data.residues.partitionStats(),
);

/// Statistics of a whole alignment.
final alignmentTotalsProvider =
    FutureProvider.autoDispose.family<AlignmentTotals?, AlignmentViewData>(
  (ref, data) => data.residues.totals(),
);

/// Windows summarized per request to Rust.
const int windowPageSize = 64;

/// Gap and variable-site shares of one page of [windowPageSize] windows.
/// Rust keeps the counts behind them, so a page scrolled back into view or
/// another window size over the same sites is quick.
final alignmentWindowPageProvider = FutureProvider.autoDispose.family<
    List<AlignmentWindowStat>,
    ({AlignmentViewData data, int windowSize, int page})>(
  (ref, args) => args.data.residues.windowStats(
    args.windowSize,
    args.page * windowPageSize,
    windowPageSize,
  ),
);

/// Gap and variable-site shares of one partition of an alignment.
final alignmentPartitionStatsProvider = FutureProvider.autoDispose
    .family<AlignmentWindowStat?, ({AlignmentViewData data, int index})>(
  (ref, args) {
    final AlignmentPartition partition = args.data.partitions[args.index];
    return args.data.residues.rangeStats(partition.start, partition.end);
  },
);

/// Stop codons per row and frame for an alignment and codon layout.
final alignmentStopSummaryProvider = FutureProvider.autoDispose.family<
    AlignmentStopSummary?,
    ({AlignmentViewData data, AlignmentCodonSettings settings})>(
  (ref, args) => args.data.residues.stopSummary(args.settings),
);

/// What the side list of the alignment viewer shows.
enum AlignmentSideListKind { windows, partitions }

/// Asks for a partition file for an alignment path; overridden in tests.
final partitionFilePickerProvider =
    Provider<Future<String?> Function(String alignmentPath)>(
  (ref) => pickPartitionFile,
);

/// How the viewer orders its file list: in Rust, unless overridden.
final fileOrderProvider = Provider<FileOrder>((ref) => rustFileOrder);

/// Sizes in bytes of the files the viewer can switch between.
final alignmentFileSizesProvider =
    FutureProvider.autoDispose.family<Map<String, int>, AlignmentFileList>(
  (ref, files) => alignmentFileSizes(files),
);

/// Display settings of the open alignment viewer. They carry over when
/// the viewer switches files.
class AlignmentViewSettings {
  const AlignmentViewSettings({
    this.cellSize = SeguiAlignmentLayout.cellDefault,
    this.colorMode = AlignmentColorMode.base,
    this.translation = AlignmentTranslation.off,
    this.readingFrame = 0,
    this.geneticCode = '1',
    this.frameFromPartitions = true,
    this.stopsOnly = false,
    this.stopsInNames = true,
    this.overviewMode = AlignmentOverviewMode.residues,
    this.showLetters = true,
    this.windowSize = const AlignmentWindowSize.auto(),
    this.window = 0,
    this.showWindowList = true,
    this.sideList = AlignmentSideListKind.partitions,
    this.partitionSort = PartitionSort.position,
    this.partitionSortAscending = true,
    this.showSettings = true,
    this.nameWidth,
    this.showFileList = false,
    this.fileSort = AlignmentFileSort.name,
    this.fileSortAscending = true,
    this.isEditing = false,
  });

  final double cellSize;
  final AlignmentColorMode colorMode;

  /// How codons of DNA are shown.
  final AlignmentTranslation translation;

  /// Reading frame: 0, 1, or 2 sites after each start.
  final int readingFrame;

  /// NCBI genetic code number, such as `1`.
  final String geneticCode;

  /// Whether frames start again at each partition.
  final bool frameFromPartitions;

  /// Dims every codon but stops.
  final bool stopsOnly;

  /// Shows stop codon counts beside sequence names.
  final bool stopsInNames;
  final AlignmentOverviewMode overviewMode;
  final bool showLetters;

  /// Window size picked; see [windowSizeFor] for the sites per window.
  final AlignmentWindowSize windowSize;

  /// Current window, zero-based.
  final int window;
  final bool showWindowList;

  /// List shown beside the grid when the alignment has partitions.
  /// Alignments without partitions always list windows.
  final AlignmentSideListKind sideList;

  /// Order of the partition list.
  final PartitionSort partitionSort;
  final bool partitionSortAscending;

  /// Shows the display settings, overview, and legend above the grid.
  /// Hiding them leaves more room for the grid.
  final bool showSettings;

  /// Width of the name panel set by dragging, or null for the default.
  final double? nameWidth;

  /// Shows the list of files to switch between beside the viewer.
  final bool showFileList;
  final AlignmentFileSort fileSort;
  final bool fileSortAscending;

  /// Shows the edit tools. Edits stay when this is off.
  final bool isEditing;

  /// Codon layout for translating, sent to Rust.
  AlignmentCodonSettings get codonSettings => AlignmentCodonSettings(
        table: geneticCode,
        frame: readingFrame,
        usePartitions: frameFromPartitions,
      );

  /// Whether the reading frame and genetic code matter: while translating,
  /// or when the overview counts stop codons.
  bool get readsCodons =>
      translation.isOn || overviewMode == AlignmentOverviewMode.stops;

  /// Sites per window in an alignment of [length] sites.
  int windowSizeFor(int length) => windowSize.resolve(length);

  /// Height of a row, which stays readable when cells are narrow.
  double get rowHeight => cellSize < SeguiAlignmentLayout.rowMin
      ? SeguiAlignmentLayout.rowMin
      : cellSize;

  AlignmentViewSettings copyWith({
    double? cellSize,
    AlignmentColorMode? colorMode,
    AlignmentTranslation? translation,
    int? readingFrame,
    String? geneticCode,
    bool? frameFromPartitions,
    bool? stopsOnly,
    bool? stopsInNames,
    AlignmentOverviewMode? overviewMode,
    bool? showLetters,
    AlignmentWindowSize? windowSize,
    int? window,
    bool? showWindowList,
    AlignmentSideListKind? sideList,
    PartitionSort? partitionSort,
    bool? partitionSortAscending,
    bool? showSettings,
    double? Function()? nameWidth,
    bool? showFileList,
    AlignmentFileSort? fileSort,
    bool? fileSortAscending,
    bool? isEditing,
  }) {
    return AlignmentViewSettings(
      cellSize: cellSize ?? this.cellSize,
      colorMode: colorMode ?? this.colorMode,
      translation: translation ?? this.translation,
      readingFrame: readingFrame ?? this.readingFrame,
      geneticCode: geneticCode ?? this.geneticCode,
      frameFromPartitions: frameFromPartitions ?? this.frameFromPartitions,
      stopsOnly: stopsOnly ?? this.stopsOnly,
      stopsInNames: stopsInNames ?? this.stopsInNames,
      overviewMode: overviewMode ?? this.overviewMode,
      showLetters: showLetters ?? this.showLetters,
      windowSize: windowSize ?? this.windowSize,
      window: window ?? this.window,
      showWindowList: showWindowList ?? this.showWindowList,
      sideList: sideList ?? this.sideList,
      partitionSort: partitionSort ?? this.partitionSort,
      partitionSortAscending:
          partitionSortAscending ?? this.partitionSortAscending,
      showSettings: showSettings ?? this.showSettings,
      nameWidth: nameWidth == null ? this.nameWidth : nameWidth(),
      showFileList: showFileList ?? this.showFileList,
      fileSort: fileSort ?? this.fileSort,
      fileSortAscending: fileSortAscending ?? this.fileSortAscending,
      isEditing: isEditing ?? this.isEditing,
    );
  }
}

final alignmentViewSettingsProvider = NotifierProvider.autoDispose<
    AlignmentViewSettingsNotifier,
    AlignmentViewSettings>(AlignmentViewSettingsNotifier.new);

class AlignmentViewSettingsNotifier extends Notifier<AlignmentViewSettings> {
  /// Opens with the saved color and overview modes; the other settings
  /// start fresh.
  @override
  AlignmentViewSettings build() {
    return AlignmentViewSettings(
      colorMode: _savedColorMode(),
      overviewMode: _savedOverviewMode(),
      translation:
          _saved(alignmentTranslationProvider, AlignmentTranslation.off),
      geneticCode: _saved(alignmentGeneticCodeProvider, '1'),
      stopsInNames: _saved(alignmentStopsInNamesProvider, true),
    );
  }

  // A saved setting, or [fallback] without saved preferences, as in tests.
  T _saved<T>(NotifierProvider<Notifier<T>, T> provider, T fallback) {
    try {
      return ref.read(provider);
    } catch (_) {
      return fallback;
    }
  }

  void setTranslation(AlignmentTranslation mode) {
    state = state.copyWith(translation: mode);
    _save(() => ref.read(alignmentTranslationProvider.notifier).set(mode));
  }

  void setReadingFrame(int frame) {
    state = state.copyWith(readingFrame: frame % 3);
  }

  void setGeneticCode(String table) {
    state = state.copyWith(geneticCode: table);
    _save(() => ref.read(alignmentGeneticCodeProvider.notifier).set(table));
  }

  void toggleFrameFromPartitions() {
    state = state.copyWith(frameFromPartitions: !state.frameFromPartitions);
  }

  void toggleStopsOnly() {
    state = state.copyWith(stopsOnly: !state.stopsOnly);
  }

  void toggleStopsInNames() {
    final bool isShown = !state.stopsInNames;
    state = state.copyWith(stopsInNames: isShown);
    _save(
      () => ref.read(alignmentStopsInNamesProvider.notifier).set(isShown),
    );
  }

  // Saving fails without saved preferences, as in widget tests.
  void _save(Future<void> Function() save) {
    try {
      save().catchError((Object _) {});
    } catch (_) {}
  }

  void setCellSize(double size) {
    state = state.copyWith(
      cellSize: size.clamp(
        SeguiAlignmentLayout.cellMin,
        SeguiAlignmentLayout.cellMax,
      ),
    );
  }

  void zoomIn() => setCellSize(state.cellSize + SeguiAlignmentLayout.cellStep);

  void zoomOut() => setCellSize(state.cellSize - SeguiAlignmentLayout.cellStep);

  void setColorMode(AlignmentColorMode mode) {
    state = state.copyWith(colorMode: mode);
    try {
      ref.read(alignmentColorModeProvider.notifier).set(mode);
    } catch (_) {
      // No saved preferences, as in widget tests.
    }
  }

  AlignmentColorMode _savedColorMode() {
    try {
      return ref.read(alignmentColorModeProvider);
    } catch (_) {
      // No saved preferences, as in widget tests.
      return AlignmentColorMode.base;
    }
  }

  void setOverviewMode(AlignmentOverviewMode mode) {
    state = state.copyWith(overviewMode: mode);
    try {
      ref
          .read(alignmentOverviewModeProvider.notifier)
          .set(mode)
          // Saving fails later without saved preferences, as in tests.
          .catchError((Object _) {});
    } catch (_) {
      // No saved preferences, as in widget tests.
    }
  }

  AlignmentOverviewMode _savedOverviewMode() {
    try {
      return ref.read(alignmentOverviewModeProvider);
    } catch (_) {
      // No saved preferences, as in widget tests.
      return AlignmentOverviewMode.residues;
    }
  }

  void toggleLetters() {
    state = state.copyWith(showLetters: !state.showLetters);
  }

  void toggleWindowList() {
    state = state.copyWith(showWindowList: !state.showWindowList);
  }

  void setSideList(AlignmentSideListKind list) {
    state = state.copyWith(sideList: list);
  }

  void setPartitionSort(PartitionSort sort) {
    state = state.copyWith(partitionSort: sort);
  }

  void togglePartitionSortDirection() {
    state = state.copyWith(
      partitionSortAscending: !state.partitionSortAscending,
    );
  }

  /// Shows the partition list beside the grid, such as after loading a
  /// partition file.
  void showPartitionList() {
    state = state.copyWith(
      showWindowList: true,
      sideList: AlignmentSideListKind.partitions,
    );
  }

  void toggleSettings() {
    state = state.copyWith(showSettings: !state.showSettings);
  }

  /// Changes the window size of an alignment of [length] sites, keeping
  /// the first site of the current window.
  void setWindowSize(AlignmentWindowSize size, {required int length}) {
    final int site = state.window * state.windowSizeFor(length);
    state = state.copyWith(
      windowSize: size,
      window: site ~/ size.resolve(length),
    );
  }

  void setWindow(int window) {
    state = state.copyWith(window: window < 0 ? 0 : window);
  }

  void setNameWidth(double width) {
    final double clamped = width.clamp(
      SeguiAlignmentLayout.nameColumnMin,
      SeguiAlignmentLayout.nameColumnMax,
    );
    state = state.copyWith(nameWidth: () => clamped);
  }

  void resetNameWidth() {
    state = state.copyWith(nameWidth: () => null);
  }

  void toggleFileList() {
    state = state.copyWith(showFileList: !state.showFileList);
  }

  void setEditing(bool value) {
    state = state.copyWith(isEditing: value);
  }

  void setFileSort(AlignmentFileSort sort) {
    state = state.copyWith(fileSort: sort);
  }

  void setFileSortAscending(bool ascending) {
    state = state.copyWith(fileSortAscending: ascending);
  }
}

final alignmentRowSelectionProvider =
    NotifierProvider.autoDispose<AlignmentRowSelectionNotifier, RowSelection>(
  AlignmentRowSelectionNotifier.new,
);

class AlignmentRowSelectionNotifier extends Notifier<RowSelection> {
  @override
  RowSelection build() => const RowSelection();

  void tap(
    int row,
    List<int> order, {
    bool extend = false,
    bool toggle = false,
  }) {
    state = state.tap(row, order, extend: extend, toggle: toggle);
  }

  void clear() => state = const RowSelection();

  void setShowOnlySelected(bool value) {
    if (state.isEmpty) return;
    state = state.copyWith(showOnlySelected: value);
  }

  void setPinSelected(bool value) {
    if (state.isEmpty) return;
    state = state.copyWith(pinSelected: value);
  }
}

/// Sites picked in edit mode.
final alignmentSiteSelectionProvider =
    NotifierProvider.autoDispose<AlignmentSiteSelectionNotifier, SiteSelection>(
  AlignmentSiteSelectionNotifier.new,
);

class AlignmentSiteSelectionNotifier extends Notifier<SiteSelection> {
  @override
  SiteSelection build() => const SiteSelection();

  void tap(int site, {bool extend = false, bool toggle = false}) {
    state = state.tap(site, extend: extend, toggle: toggle);
  }

  void clear() => state = const SiteSelection();
}
