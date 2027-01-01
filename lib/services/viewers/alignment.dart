import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:segui/services/viewers/natural_sort.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/src/rust/api/sequence/alignment.dart';

/// Window sizes, in sites, offered in the alignment viewer.
const List<int> alignmentWindowSizes = [250, 500, 1000, 2000];

/// Smallest automatic window size, used for alignments up to 100,000 sites.
const int defaultAlignmentWindowSize = 1000;

/// Windows the automatic size aims for in long alignments.
const int _autoWindowCount = 100;

/// Window size for an alignment of [length] sites: the smallest 1, 2, or 5
/// times a power of ten that splits it into at most about 100 windows, and
/// never below [defaultAlignmentWindowSize].
int autoAlignmentWindowSize(int length) {
  final int target = (length + _autoWindowCount - 1) ~/ _autoWindowCount;
  if (target <= defaultAlignmentWindowSize) return defaultAlignmentWindowSize;
  int scale = 1;
  while (true) {
    for (final int step in const [1, 2, 5]) {
      if (step * scale >= target) return step * scale;
    }
    scale *= 10;
  }
}

/// Window size picked in the viewer: automatic for the file's length, a
/// preset, or a size the user typed.
class AlignmentWindowSize {
  /// Sized to the alignment by [autoAlignmentWindowSize].
  const AlignmentWindowSize.auto() : sites = null;

  /// A fixed number of [sites].
  const AlignmentWindowSize.fixed(int this.sites);

  /// Fixed sites, or null for automatic.
  final int? sites;

  bool get isAuto => sites == null;

  /// Whether the size is not one of [alignmentWindowSizes].
  bool get isCustom => sites != null && !alignmentWindowSizes.contains(sites);

  /// Sites per window in an alignment of [length] sites.
  int resolve(int length) {
    final int? sites = this.sites;
    return sites == null || sites < 1 ? autoAlignmentWindowSize(length) : sites;
  }

  @override
  bool operator ==(Object other) =>
      other is AlignmentWindowSize && other.sites == sites;

  @override
  int get hashCode => sites.hashCode;
}

const int _gap = 0x2D; // -
const int _missing = 0x3F; // ?

/// How residue cells are colored.
enum AlignmentColorMode {
  base('Base'),
  mono('Mono'),
  reference('Diff to first');

  const AlignmentColorMode(this.label);

  final String label;
}

/// How codons of a DNA alignment are shown.
enum AlignmentTranslation {
  off('Bases'),
  aminoAcids('Amino acids'),
  colorByAmino('Color by AA');

  const AlignmentTranslation(this.label);

  final String label;

  bool get isOn => this != off;
}

/// Amino acid code of a stop codon.
const int stopCodon = 0x2A; // *

/// Code of sites outside a whole codon.
const int noCodon = 0x7E; // ~

/// Phase of sites outside a whole codon.
const int noCodonPhase = 3;

/// What the overview above the grid shows.
enum AlignmentOverviewMode {
  residues('Residues'),
  occupancy('Site occupancy'),
  variable('Variable sites'),
  entropy('Shannon entropy'),
  gc('GC content'),
  ambiguous('Ambiguous residues'),
  missing('Missing data'),
  stops('Stop codons');

  const AlignmentOverviewMode(this.label);

  final String label;

  /// Whether the overview means nothing for amino acids.
  bool get needsDna => this == gc || this == stops;

  /// Whether the overview graphs statistics of the sites, which count the
  /// whole alignment.
  bool get isSiteGraph => switch (this) {
        occupancy || variable || entropy || gc || ambiguous => true,
        residues || missing || stops => false,
      };

  /// This overview, or residues when it needs DNA and there is none.
  AlignmentOverviewMode supported({required bool isDna}) =>
      needsDna && !isDna ? residues : this;

  /// What the site graph draws for [stat], or null when there is nothing,
  /// such as GC content where there are no bases.
  double? valueOf(AlignmentWindowStat stat) => switch (this) {
        occupancy => 1 - stat.gapFraction,
        variable => stat.variableFraction,
        entropy => stat.meanEntropy,
        gc => stat.gcFraction,
        ambiguous => stat.ambiguousFraction,
        residues || missing || stops => null,
      };
}

/// Opens the alignment at [path], in [format] or else the format its
/// extension names. Residues stay in Rust and load as the viewer needs
/// them. Call [AlignmentViewData.dispose] when done.
Future<AlignmentViewData> loadAlignmentView(
  String path, {
  AlignmentFileFormat? format,
}) async {
  final AlignmentHandle handle = format == null
      ? await AlignmentHandle.open(path: path)
      : await AlignmentHandle.openAs(path: path, format: format);
  final AlignmentSummary summary = handle.summary();
  final AlignmentPartitions? partitions = handle.partitions();
  return AlignmentViewData(
    names: summary.names,
    lengths: summary.lengths,
    length: summary.length,
    isAligned: summary.isAligned,
    isDna: summary.isDna,
    residues: RustResidues(handle, rows: summary.names.length),
    partitions: partitions?.partitions ?? const [],
    partitionSource: partitions?.source,
    partitionError: handle.partitionError(),
  );
}

/// Names and shape of an open alignment, and its residues.
class AlignmentViewData {
  AlignmentViewData({
    required this.names,
    required this.lengths,
    required this.length,
    required this.isAligned,
    required this.isDna,
    required this.residues,
    this.partitions = const [],
    this.partitionSource,
    this.partitionError,
    this.isEdited = false,
    this.canUndo = false,
    this.canRedo = false,
  });

  /// Alignment held in Dart, such as in tests.
  factory AlignmentViewData.fromSequences(
    List<String> names,
    List<Uint8List> sequences, {
    bool isDna = true,
    List<AlignmentPartition> partitions = const [],
  }) {
    final Uint32List lengths =
        Uint32List.fromList([for (final Uint8List s in sequences) s.length]);
    final int length = lengths.fold(0, (a, b) => a > b ? a : b);
    return AlignmentViewData(
      names: names,
      lengths: lengths,
      length: length,
      isAligned: lengths.every((l) => l == length),
      isDna: isDna,
      residues: MemoryResidues(names, sequences, isDna: isDna),
      partitions: partitions,
    );
  }

  final List<String> names;

  /// Residues in each row.
  final Uint32List lengths;

  /// Longest sequence length.
  final int length;

  /// Whether every sequence has the same length.
  final bool isAligned;

  /// Whether the sequences are DNA rather than amino acids.
  final bool isDna;
  final AlignmentResidues residues;

  /// Partitions of a concatenated alignment, in site order, or empty.
  final List<AlignmentPartition> partitions;

  /// File the partitions were read from.
  final String? partitionSource;

  /// Why a partition file next to the alignment could not be read.
  final String? partitionError;

  /// Whether the alignment differs from the file.
  final bool isEdited;
  final bool canUndo;
  final bool canRedo;

  /// Copy with [found] partitions, such as those read from a file the
  /// user picked. Shares the residues, so dispose only this or the original.
  AlignmentViewData withPartitions(AlignmentPartitions found) {
    return AlignmentViewData(
      names: names,
      lengths: lengths,
      length: length,
      isAligned: isAligned,
      isDna: isDna,
      residues: residues,
      partitions: found.partitions,
      partitionSource: found.source,
      isEdited: isEdited,
      canUndo: canUndo,
      canRedo: canRedo,
    );
  }

  /// Copy after an edit, undo, or save, as [state] describes it. Shares
  /// the residues, so dispose only this or the original.
  AlignmentViewData withEdit(AlignmentEditState state) {
    final AlignmentSummary summary = state.summary;
    return AlignmentViewData(
      names: summary.names,
      lengths: summary.lengths,
      length: summary.length,
      isAligned: summary.isAligned,
      isDna: isDna,
      residues: residues,
      partitions: state.partitions?.partitions ?? const [],
      partitionSource: state.partitions?.source,
      isEdited: state.isEdited,
      canUndo: state.canUndo,
      canRedo: state.canRedo,
    );
  }

  late final AlignmentPartitionIndex partitionIndex =
      AlignmentPartitionIndex(partitions);

  bool get hasPartitions => partitions.isNotEmpty;

  int get rowCount => names.length;

  /// Name of the partition at [site], naming the codon subset when several
  /// share a band.
  String? partitionNameAt(int site) {
    final int? index = partitionIndex.indexAt(site);
    if (index == null) return null;
    if (partitions[index].subsets.isEmpty) return partitions[index].name;
    return residues.partitionAt(site) ?? partitions[index].name;
  }

  /// Residue at [site] of [row], or null past its end or while it loads.
  int? residueAt(int row, int site) {
    if (row < 0 || row >= rowCount || site < 0 || site >= lengths[row]) {
      return null;
    }
    final ResidueBlock? block = residues.blockAt(row, site);
    return block?[site];
  }

  void dispose() => residues.dispose();
}

/// Residues of one row from [start], as stored by [AlignmentResidues].
class ResidueBlock {
  const ResidueBlock(this.residues, this.start);

  final Uint8List residues;
  final int start;

  /// Exclusive last site.
  int get end => start + residues.length;

  int operator [](int site) => residues[site - start];
}

/// Residues of an alignment, read in blocks as the viewer needs them.
/// Notifies listeners when a block that was missing arrives.
abstract class AlignmentResidues extends ChangeNotifier {
  /// Sites per block. Blocks start at multiples of it.
  int get blockSites;

  /// Block of [row] that holds [site], or null while it loads.
  ResidueBlock? blockAt(int row, int site);

  /// One-based position of [site] in [row] without gaps, or null on a gap.
  int? ungappedPosition(int row, int site);

  /// Gap and variable-site shares of up to [count] windows of [windowSize]
  /// sites from window [first], computed in Rust.
  Future<List<AlignmentWindowStat>> windowStats(
    int windowSize,
    int first,
    int count,
  );

  /// Gap and variable-site shares of sites [start] to [end] (exclusive),
  /// such as one partition, or null when not computed.
  Future<AlignmentWindowStat?> rangeStats(int start, int end);

  /// Statistics of the whole alignment split into [bins] even runs of
  /// sites, for the overview graphs, computed in Rust.
  Future<List<AlignmentWindowStat>> siteProfile(int bins);

  /// Statistics of the whole alignment, or null when not computed.
  Future<AlignmentTotals?> totals();

  /// Share of cells with data in each taxon bin and site bin, bin row after
  /// bin row. Bins are capped at the taxa and sites there are.
  Future<Float32List> occupancyGrid(int rowBins, int siteBins);

  /// Name of the partition subset holding [site], when known.
  String? partitionAt(int site);

  /// Reads partitions from the partition file at [path], replacing those
  /// found before. Returns null when none fall within the alignment.
  Future<AlignmentPartitions?> loadPartitions(String path);

  /// Gap and variable-site shares of every partition, in partition order,
  /// or empty when not computed.
  Future<List<AlignmentWindowStat>> partitionStats();

  /// Residues of [rows] at [width] evenly spaced sites, row after row.
  /// Cells past a row's end are zero.
  Future<Uint8List> sample(List<int> rows, int width);

  /// Selected sequences in FASTA format, in alignment order.
  Future<String> fasta(Set<int> rows);

  /// Translated block of [row] that holds [site] under [settings], or null
  /// while it loads or when residues cannot be translated here.
  CodonBlock? codonBlockAt(int row, int site, AlignmentCodonSettings settings);

  /// Stop codons per row and in each frame, or null when not computed.
  Future<AlignmentStopSummary?> stopSummary(AlignmentCodonSettings settings);

  /// Stop codons in [bins] even runs of sites, or empty when not computed.
  Future<Uint32List> stopProfile(AlignmentCodonSettings settings, int bins);

  /// Nearest stop codon after (or, with [forward] false, before) [row] at
  /// [site], going site by site and then row by row. When [inclusive] is
  /// true, a codon starting at `(row, site)` counts.
  Future<AlignmentStop?> nextStop(
    AlignmentCodonSettings settings,
    int row,
    int site, {
    required bool forward,
    bool inclusive = false,
  });

  /// The alignment as it stands, with what can be undone and saved.
  AlignmentEditState editState();

  /// Deletes [rows]; at least one must stay.
  Future<AlignmentEditState> deleteRows(List<int> rows);

  /// Renames [row]; names must not be blank or already used.
  Future<AlignmentEditState> renameRow(int row, String name);

  /// Moves [rows] together by [delta] places, keeping their order.
  Future<AlignmentEditState> moveRows(List<int> rows, int delta);

  /// Deletes [spans] of sites from every row; at least one must stay.
  Future<AlignmentEditState> deleteSites(List<AlignmentSiteSpan> spans);

  /// Deletes sites that are gaps or missing data in every row.
  Future<AlignmentEditState> trimGapSites();

  /// Sites that [settings] would remove, and the alignment before and after.
  /// Throws when it cannot be trimmed, such as when sequences are unaligned.
  Future<AlignmentTrimPreview> trimPreview(TrimmingSettings settings);

  Future<AlignmentEditState> undo();

  Future<AlignmentEditState> redo();

  /// Saves the edits over the file, with its partitions.
  Future<AlignmentEditState> save();

  /// Writes the edited alignment to [path] as [format], with partitions in
  /// [partitionFormat] when given.
  Future<void> saveAs(String path, String format, String? partitionFormat);
}

/// Translated sites of one row from [start]: the amino acid of the codon
/// over each site, and each site's position in its codon.
class CodonBlock {
  const CodonBlock(this.codes, this.phases, this.start);

  final Uint8List codes;

  /// Shared by every row of a tile.
  final Uint8List phases;
  final int start;

  /// Exclusive last site.
  int get end => start + codes.length;

  int codeAt(int site) => codes[site - start];

  int phaseAt(int site) => phases[site - start];
}

/// Residues held in Dart.
class MemoryResidues extends AlignmentResidues {
  MemoryResidues(List<String> names, List<Uint8List> rows,
      {required this.isDna})
      : _current = (names: names, rows: rows) {
    _saved = _current;
    _index();
  }

  final bool isDna;
  _MemoryAlignment _current;
  late _MemoryAlignment _saved;
  final List<_MemoryAlignment> _past = [];
  final List<_MemoryAlignment> _future = [];
  late List<ResidueBlock> _blocks;
  late UngappedIndex _ungapped;

  /// Where [saveAs] last wrote, with its formats, for tests.
  ({String path, String format, String? partitionFormat})? lastSaveAs;

  List<String> get names => _current.names;
  List<Uint8List> get rows => _current.rows;

  // A whole row is one block.
  @override
  int get blockSites => 1 << 30;

  @override
  ResidueBlock? blockAt(int row, int site) => _blocks[row];

  @override
  int? ungappedPosition(int row, int site) => _ungapped.positionOf(row, site);

  // Window statistics are computed only in Rust; rows held in Dart have none.
  @override
  Future<List<AlignmentWindowStat>> windowStats(
    int windowSize,
    int first,
    int count,
  ) async =>
      const [];

  @override
  Future<AlignmentWindowStat?> rangeStats(int start, int end) async => null;

  @override
  Future<List<AlignmentWindowStat>> siteProfile(int bins) async => const [];

  @override
  Future<AlignmentTotals?> totals() async => null;

  @override
  Future<Float32List> occupancyGrid(int rowBins, int siteBins) async {
    final int length = rows.fold(0, (a, r) => r.length > a ? r.length : a);
    final int taxa = rows.length;
    rowBins = rowBins < taxa ? rowBins : taxa;
    siteBins = siteBins < length ? siteBins : length;
    final Float32List out = Float32List(rowBins * siteBins);
    for (int bin = 0; bin < rowBins; bin++) {
      final int first = bin * taxa ~/ rowBins;
      final int last = (bin + 1) * taxa ~/ rowBins;
      for (int i = 0; i < siteBins; i++) {
        final int start = i * length ~/ siteBins;
        final int end = (i + 1) * length ~/ siteBins;
        int filled = 0;
        for (int row = first; row < last; row++) {
          final Uint8List seq = rows[row];
          for (int site = start; site < end && site < seq.length; site++) {
            if (seq[site] != _gap && seq[site] != _missing) filled++;
          }
        }
        final int cells = (last - first) * (end - start);
        out[bin * siteBins + i] = cells == 0 ? 0 : filled / cells;
      }
    }
    return out;
  }

  @override
  String? partitionAt(int site) => null;

  // Partition files are read only in Rust.
  @override
  Future<AlignmentPartitions?> loadPartitions(String path) async => null;

  @override
  Future<List<AlignmentWindowStat>> partitionStats() async => const [];

  @override
  Future<Uint8List> sample(List<int> rows, int width) async {
    final int length = this.rows.fold(0, (a, r) => r.length > a ? r.length : a);
    final Uint8List out = Uint8List(rows.length * width);
    for (int y = 0; y < rows.length; y++) {
      final Uint8List seq = this.rows[rows[y]];
      for (int x = 0; x < width; x++) {
        final int site = x * length ~/ width;
        if (site < seq.length) out[y * width + x] = seq[site];
      }
    }
    return out;
  }

  @override
  Future<String> fasta(Set<int> rows) async => fastaOf(names, this.rows, rows);

  // Translation runs only in Rust; rows held in Dart show bases.
  @override
  CodonBlock? codonBlockAt(
    int row,
    int site,
    AlignmentCodonSettings settings,
  ) =>
      null;

  @override
  Future<AlignmentStopSummary?> stopSummary(
    AlignmentCodonSettings settings,
  ) async =>
      null;

  @override
  Future<Uint32List> stopProfile(
    AlignmentCodonSettings settings,
    int bins,
  ) async =>
      Uint32List(0);

  @override
  Future<AlignmentStop?> nextStop(
    AlignmentCodonSettings settings,
    int row,
    int site, {
    required bool forward,
    bool inclusive = false,
  }) async =>
      null;

  @override
  AlignmentEditState editState() => _state(0);

  @override
  Future<AlignmentEditState> deleteRows(List<int> rows) async {
    final Set<int> doomed = rows.where((r) => r < names.length).toSet();
    if (doomed.length == names.length) {
      throw StateError('Keep at least one sequence');
    }
    final List<int> kept = [
      for (int r = 0; r < names.length; r++)
        if (!doomed.contains(r)) r,
    ];
    return _edit(
      [for (final int r in kept) names[r]],
      [for (final int r in kept) this.rows[r]],
      doomed.length,
    );
  }

  @override
  Future<AlignmentEditState> renameRow(int row, String name) async {
    name = name.trim();
    if (name.isEmpty) throw StateError('The name is blank');
    if (name == names[row]) return _state(0);
    if (names.contains(name)) throw StateError('$name is already used');
    return _edit([...names]..[row] = name, rows, 1);
  }

  @override
  Future<AlignmentEditState> moveRows(List<int> rows, int delta) async {
    final List<int> moving =
        (rows.toSet().toList()..sort()).where((r) => r < names.length).toList();
    if (moving.isEmpty) return _state(0);
    final List<int> staying = [
      for (int r = 0; r < names.length; r++)
        if (!moving.contains(r)) r,
    ];
    final int at = (moving.first + delta).clamp(0, staying.length);
    final List<int> order = [
      ...staying.sublist(0, at),
      ...moving,
      ...staying.sublist(at),
    ];
    if (Iterable<int>.generate(order.length).every((i) => order[i] == i)) {
      return _state(0);
    }
    return _edit(
      [for (final int r in order) names[r]],
      [for (final int r in order) this.rows[r]],
      moving.length,
    );
  }

  @override
  Future<AlignmentEditState> deleteSites(List<AlignmentSiteSpan> spans) async {
    final int length = _length;
    final List<bool> doomed = List.filled(length, false);
    for (final AlignmentSiteSpan span in spans) {
      for (int s = span.start; s < span.end && s < length; s++) {
        doomed[s] = true;
      }
    }
    final int count = doomed.where((d) => d).length;
    if (count == 0) return _state(0);
    if (count >= length) throw StateError('Keep at least one site');
    return _withoutSites(doomed, count);
  }

  @override
  Future<AlignmentEditState> trimGapSites() async {
    final int length = _length;
    final List<bool> doomed = [
      for (int s = 0; s < length; s++)
        rows.every((r) => s >= r.length || isGapResidue(r[s])),
    ];
    final int count = doomed.where((d) => d).length;
    if (count == 0 || count >= length) return _state(0);
    return _withoutSites(doomed, count);
  }

  // Only missing data is checked here; Rust has every criterion.
  @override
  Future<AlignmentTrimPreview> trimPreview(TrimmingSettings settings) async {
    final int length = _length;
    final List<int> missing = [
      for (int s = 0; s < length; s++)
        rows.where((r) => s >= r.length || isGapResidue(r[s])).length,
    ];
    final List<int> removed = [
      for (int s = 0; s < length; s++)
        if (missing[s] > (settings.maxMissing ?? 1) * rows.length) s,
    ];
    AlignmentTrimTotals totals(Iterable<int> sites) => AlignmentTrimTotals(
          sites: sites.length,
          informative: 0,
          missing: sites.isEmpty
              ? 0
              : sites.fold(0, (sum, s) => sum + missing[s]) /
                  (sites.length * rows.length),
        );
    return AlignmentTrimPreview(
      removed: [
        for (final int s in removed) AlignmentSiteSpan(start: s, end: s + 1),
      ],
      before: totals(Iterable<int>.generate(length)),
      after: totals([
        for (int s = 0; s < length; s++)
          if (!removed.contains(s)) s,
      ]),
    );
  }

  @override
  Future<AlignmentEditState> undo() async {
    if (_past.isEmpty) return _state(0);
    _future.add(_current);
    _current = _past.removeLast();
    _index();
    notifyListeners();
    return _state(1);
  }

  @override
  Future<AlignmentEditState> redo() async {
    if (_future.isEmpty) return _state(0);
    _past.add(_current);
    _current = _future.removeLast();
    _index();
    notifyListeners();
    return _state(1);
  }

  @override
  Future<AlignmentEditState> save() async {
    _saved = _current;
    _past.clear();
    _future.clear();
    return _state(0);
  }

  @override
  Future<void> saveAs(
    String path,
    String format,
    String? partitionFormat,
  ) async {
    lastSaveAs = (
      path: path,
      format: format,
      partitionFormat: partitionFormat,
    );
  }

  int get _length => rows.fold(0, (a, r) => r.length > a ? r.length : a);

  AlignmentEditState _withoutSites(List<bool> doomed, int count) {
    return _edit(
      names,
      [
        for (final Uint8List row in rows)
          Uint8List.fromList([
            for (int s = 0; s < row.length; s++)
              if (!doomed[s]) row[s],
          ]),
      ],
      count,
    );
  }

  AlignmentEditState _edit(
    List<String> names,
    List<Uint8List> rows,
    int changed,
  ) {
    _past.add(_current);
    _future.clear();
    _current = (names: names, rows: rows);
    _index();
    notifyListeners();
    return _state(changed);
  }

  void _index() {
    _blocks = [for (final Uint8List row in rows) ResidueBlock(row, 0)];
    _ungapped = UngappedIndex(rows);
  }

  AlignmentEditState _state(int changed) {
    final Uint32List lengths =
        Uint32List.fromList([for (final Uint8List r in rows) r.length]);
    final int length = _length;
    return AlignmentEditState(
      summary: AlignmentSummary(
        names: names,
        lengths: lengths,
        length: length,
        isAligned: lengths.every((l) => l == length),
        isDna: isDna,
      ),
      canUndo: _past.isNotEmpty,
      canRedo: _future.isNotEmpty,
      isEdited: !identical(_current, _saved),
      changed: changed,
    );
  }
}

/// Names and residues of an alignment held in Dart, kept whole for undo.
typedef _MemoryAlignment = ({List<String> names, List<Uint8List> rows});

/// Residues read from Rust in tiles of [tileRows] rows by [tileSites]
/// sites, keeping the most recently used tiles. Translated tiles are kept
/// apart, for one codon layout at a time.
class RustResidues extends AlignmentResidues {
  RustResidues(this._handle, {required this.rows}) {
    _residues = _newResidueCache();
  }

  TileCache<ResidueBlock> _newResidueCache() {
    return TileCache<ResidueBlock>(
      rows: rows,
      tileRows: tileRows,
      tileSites: tileSites,
      maxTiles: maxTiles,
      fetch: _fetchResidues,
      onLoaded: notifyListeners,
    );
  }

  static const int tileRows = 32;
  static const int tileSites = 4096;

  /// Tiles kept, about 32 MiB at most.
  static const int maxTiles = 256;

  /// Translated tiles kept, about 16 MiB at most.
  static const int maxCodonTiles = 128;

  final AlignmentHandle _handle;

  /// Rows after edits.
  int rows;
  late TileCache<ResidueBlock> _residues;
  TileCache<CodonBlock>? _codons;
  AlignmentCodonSettings? _codonSettings;
  bool _isDisposed = false;

  @override
  int get blockSites => tileSites;

  @override
  ResidueBlock? blockAt(int row, int site) => _residues.blockAt(row, site);

  @override
  CodonBlock? codonBlockAt(
    int row,
    int site,
    AlignmentCodonSettings settings,
  ) {
    if (_isDisposed) return null;
    if (settings != _codonSettings) {
      // Tiles of another frame or code are dropped; loads still running
      // for them land in the old cache and are ignored.
      _codons?.dispose();
      _codonSettings = settings;
      _codons = TileCache<CodonBlock>(
        rows: rows,
        tileRows: tileRows,
        tileSites: tileSites,
        maxTiles: maxCodonTiles,
        fetch: (rowStart, rowCount, siteStart) =>
            _fetchCodons(settings, rowStart, rowCount, siteStart),
        onLoaded: notifyListeners,
      );
    }
    return _codons!.blockAt(row, site);
  }

  @override
  Future<AlignmentStopSummary?> stopSummary(AlignmentCodonSettings settings) {
    return _handle.stopSummary(settings: settings);
  }

  @override
  Future<Uint32List> stopProfile(AlignmentCodonSettings settings, int bins) {
    return _handle.stopProfile(settings: settings, bins: bins);
  }

  @override
  Future<AlignmentStop?> nextStop(
    AlignmentCodonSettings settings,
    int row,
    int site, {
    required bool forward,
    bool inclusive = false,
  }) {
    return _handle.nextStop(
      settings: settings,
      row: row,
      site: site,
      forward: forward,
      inclusive: inclusive,
    );
  }

  @override
  int? ungappedPosition(int row, int site) {
    if (_isDisposed) return null;
    return _handle.ungappedPosition(row: row, site: site);
  }

  @override
  Future<List<AlignmentWindowStat>> windowStats(
    int windowSize,
    int first,
    int count,
  ) {
    return _handle.windowStats(
      windowSize: windowSize,
      first: first,
      count: count,
    );
  }

  @override
  Future<AlignmentWindowStat?> rangeStats(int start, int end) {
    return _handle.rangeStats(start: start, end: end);
  }

  @override
  Future<List<AlignmentWindowStat>> siteProfile(int bins) {
    return _handle.siteProfile(bins: bins);
  }

  @override
  Future<AlignmentTotals?> totals() => _handle.totals();

  @override
  Future<Float32List> occupancyGrid(int rowBins, int siteBins) {
    return _handle.occupancyGrid(rowBins: rowBins, siteBins: siteBins);
  }

  @override
  String? partitionAt(int site) {
    if (_isDisposed) return null;
    return _handle.partitionAt(site: site);
  }

  @override
  Future<AlignmentPartitions?> loadPartitions(String path) async {
    final AlignmentPartitions? found = await _handle.loadPartitions(path: path);
    if (found != null) {
      // Frames may start at the new partitions; translate again.
      _codons?.dispose();
      _codons = null;
      _codonSettings = null;
    }
    return found;
  }

  @override
  Future<List<AlignmentWindowStat>> partitionStats() {
    return _handle.partitionStats();
  }

  @override
  Future<Uint8List> sample(List<int> rows, int width) {
    return _handle.sample(rows: rows, width: width);
  }

  @override
  Future<String> fasta(Set<int> rows) => _handle.fasta(rows: rows.toList());

  @override
  AlignmentEditState editState() => _handle.editState();

  @override
  Future<AlignmentEditState> deleteRows(List<int> rows) =>
      _edited(_handle.deleteRows(rows: rows));

  @override
  Future<AlignmentEditState> renameRow(int row, String name) =>
      _edited(_handle.renameRow(row: row, name: name));

  @override
  Future<AlignmentEditState> moveRows(List<int> rows, int delta) =>
      _edited(_handle.moveRows(rows: rows, delta: delta));

  @override
  Future<AlignmentEditState> deleteSites(List<AlignmentSiteSpan> spans) =>
      _edited(_handle.deleteSites(ranges: spans));

  @override
  Future<AlignmentEditState> trimGapSites() => _edited(_handle.trimGapSites());

  @override
  Future<AlignmentTrimPreview> trimPreview(TrimmingSettings settings) =>
      _handle.trimPreview(settings: settings);

  @override
  Future<AlignmentEditState> undo() => _edited(_handle.undo());

  @override
  Future<AlignmentEditState> redo() => _edited(_handle.redo());

  @override
  Future<AlignmentEditState> save() => _edited(_handle.save());

  @override
  Future<void> saveAs(String path, String format, String? partitionFormat) {
    return _handle.saveAs(
      path: path,
      format: format,
      partitionFormat: partitionFormat,
    );
  }

  // Residues moved, so tiles read before an edit are dropped.
  Future<AlignmentEditState> _edited(Future<AlignmentEditState> edit) async {
    final AlignmentEditState state = await edit;
    if (_isDisposed) return state;
    rows = state.summary.names.length;
    _residues.dispose();
    _residues = _newResidueCache();
    _codons?.dispose();
    _codons = null;
    _codonSettings = null;
    notifyListeners();
    return state;
  }

  @override
  void dispose() {
    _isDisposed = true;
    _residues.dispose();
    _codons?.dispose();
    _handle.dispose();
    super.dispose();
  }

  Future<List<ResidueBlock>> _fetchResidues(
    int rowStart,
    int rowCount,
    int siteStart,
  ) async {
    final Uint8List cells = await _handle.tile(
      rowStart: rowStart,
      rowCount: rowCount,
      siteStart: siteStart,
      siteCount: tileSites,
    );
    return [
      for (int r = 0; r < rowCount; r++)
        ResidueBlock(
          Uint8List.sublistView(cells, r * tileSites, (r + 1) * tileSites),
          siteStart,
        ),
    ];
  }

  Future<List<CodonBlock>> _fetchCodons(
    AlignmentCodonSettings settings,
    int rowStart,
    int rowCount,
    int siteStart,
  ) async {
    final AlignmentCodonTile tile = await _handle.codonTile(
      rowStart: rowStart,
      rowCount: rowCount,
      siteStart: siteStart,
      siteCount: tileSites,
      settings: settings,
    );
    return [
      for (int r = 0; r < rowCount; r++)
        CodonBlock(
          Uint8List.sublistView(tile.codes, r * tileSites, (r + 1) * tileSites),
          tile.phases,
          siteStart,
        ),
    ];
  }
}

/// Blocks of [T] read in tiles of [tileRows] rows by [tileSites] sites,
/// keeping the [maxTiles] most recently used. Calls [onLoaded] when a
/// missing tile arrives.
class TileCache<T> {
  TileCache({
    required this.rows,
    required this.tileRows,
    required this.tileSites,
    required this.maxTiles,
    required this.fetch,
    required this.onLoaded,
  });

  final int rows;
  final int tileRows;
  final int tileSites;
  final int maxTiles;

  /// Reads one block per row of the tile at [rowStart] and [siteStart].
  final Future<List<T>> Function(int rowStart, int rowCount, int siteStart)
      fetch;
  final VoidCallback onLoaded;

  // Each tile split into one block per row, most recently used last.
  final LinkedHashMap<int, List<T>> _tiles = LinkedHashMap();
  final Set<int> _loading = {};
  final Set<int> _failed = {};
  bool _isDisposed = false;

  /// Block of [row] that holds [site], or null while it loads.
  T? blockAt(int row, int site) {
    final int tileRow = row ~/ tileRows;
    final int tileSite = site ~/ tileSites;
    // Lengths fit in 32 bits, so tile columns fit in the low 20.
    final int key = (tileRow << 20) | tileSite;
    final List<T>? tile = _tiles.remove(key);
    if (tile != null) {
      _tiles[key] = tile;
      return tile[row - tileRow * tileRows];
    }
    _load(key, tileRow, tileSite);
    return null;
  }

  void dispose() {
    _isDisposed = true;
    _tiles.clear();
  }

  Future<void> _load(int key, int tileRow, int tileSite) async {
    if (_isDisposed || _loading.contains(key) || _failed.contains(key)) return;
    _loading.add(key);
    final int rowStart = tileRow * tileRows;
    final int rowCount = (rows - rowStart).clamp(0, tileRows);
    try {
      final List<T> blocks =
          await fetch(rowStart, rowCount, tileSite * tileSites);
      if (_isDisposed) return;
      _tiles[key] = blocks;
      while (_tiles.length > maxTiles) {
        _tiles.remove(_tiles.keys.first);
      }
      onLoaded();
    } catch (_) {
      // Keep painting the rest; a tile that cannot be read stays blank.
      _failed.add(key);
    } finally {
      _loading.remove(key);
    }
  }
}

/// Whether [code] is a gap or missing data.
bool isGapResidue(int code) => code == _gap || code == _missing;

/// First and last (exclusive) visible index of equally sized items.
class VisibleRange {
  const VisibleRange(this.first, this.last);

  /// Items in a viewport of [extent] scrolled to [offset].
  factory VisibleRange.of({
    required double offset,
    required double extent,
    required double itemSize,
    required int count,
  }) {
    if (count <= 0 || itemSize <= 0 || extent <= 0) {
      return const VisibleRange(0, 0);
    }
    final int first = (offset / itemSize).floor().clamp(0, count);
    final int last = ((offset + extent) / itemSize).ceil().clamp(first, count);
    return VisibleRange(first, last);
  }

  final int first;
  final int last;

  int get length => last - first;

  @override
  bool operator ==(Object other) =>
      other is VisibleRange && other.first == first && other.last == last;

  @override
  int get hashCode => Object.hash(first, last);
}

/// Splits an alignment of [length] sites into windows of [size] sites.
class AlignmentWindows {
  const AlignmentWindows({required this.length, required this.size});

  final int length;
  final int size;

  int get count => length <= 0 ? 0 : (length + size - 1) ~/ size;

  /// Window that holds [site], a zero-based column.
  int windowOf(int site) => length <= 0 ? 0 : site.clamp(0, length - 1) ~/ size;

  int startOf(int window) => (window * size).clamp(0, length);

  int endOf(int window) => ((window + 1) * size).clamp(0, length);

  /// Keeps [window] inside the alignment.
  int clamp(int window) => count == 0 ? 0 : window.clamp(0, count - 1);
}

/// Index of the first item of [sorted] that is at least [value].
int lowerBoundOf(List<int> sorted, int value) {
  int low = 0;
  int high = sorted.length;
  while (low < high) {
    final int mid = (low + high) >> 1;
    if (sorted[mid] < value) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low;
}

/// Finds partitions by site. [partitions] are in site order without overlaps.
class AlignmentPartitionIndex {
  AlignmentPartitionIndex(this.partitions)
      : starts = [for (final AlignmentPartition p in partitions) p.start];

  final List<AlignmentPartition> partitions;

  /// First site of each partition.
  final List<int> starts;

  int get length => partitions.length;

  /// Partition holding [site], or null between partitions.
  int? indexAt(int site) {
    final int index = lowerBoundOf(starts, site + 1) - 1;
    if (index < 0 || site >= partitions[index].end) return null;
    return index;
  }

  /// First partition starting after [site].
  int? nextAfter(int site) {
    final int index = lowerBoundOf(starts, site + 1);
    return index < length ? index : null;
  }

  /// Last partition starting before [site].
  int? previousBefore(int site) {
    final int index = lowerBoundOf(starts, site) - 1;
    return index >= 0 ? index : null;
  }

  /// Partition at [site], or the last one before it.
  int? nearest(int site) => indexAt(site) ?? previousBefore(site);
}

/// How the partition list beside the grid is ordered.
enum PartitionSort {
  position('Position'),
  name('Name'),
  length('Length'),
  gaps('Gaps'),
  variable('Variable'),
  informative('Informative');

  const PartitionSort(this.label);

  final String label;

  /// Whether sorting needs the statistics of every partition.
  bool get needsStats =>
      this == gaps || this == variable || this == informative;
}

/// Indexes of [partitions] whose name holds [query], ignoring case, in
/// [sort] order. Ties keep site order. Sorting by a statistic keeps site
/// order until [stats], one per partition, are given.
List<int> partitionOrder(
  List<AlignmentPartition> partitions, {
  String query = '',
  PartitionSort sort = PartitionSort.position,
  bool ascending = true,
  List<AlignmentWindowStat>? stats,
}) {
  final String text = query.trim().toLowerCase();
  final List<int> order = [
    for (int i = 0; i < partitions.length; i++)
      if (text.isEmpty || partitions[i].name.toLowerCase().contains(text)) i,
  ];
  final bool hasStats = stats != null && stats.length == partitions.length;
  if (sort == PartitionSort.position || (sort.needsStats && !hasStats)) {
    return ascending ? order : order.reversed.toList();
  }
  int compare(int a, int b) {
    final AlignmentPartition pa = partitions[a];
    final AlignmentPartition pb = partitions[b];
    return switch (sort) {
      PartitionSort.position => 0,
      PartitionSort.name => compareNatural(pa.name, pb.name),
      PartitionSort.length => (pa.end - pa.start).compareTo(pb.end - pb.start),
      PartitionSort.gaps =>
        stats![a].gapFraction.compareTo(stats[b].gapFraction),
      PartitionSort.variable =>
        stats![a].variableFraction.compareTo(stats[b].variableFraction),
      PartitionSort.informative =>
        stats![a].informativeFraction.compareTo(stats[b].informativeFraction),
    };
  }

  order.sort((a, b) {
    final int byKey = ascending ? compare(a, b) : compare(b, a);
    return byKey != 0 ? byKey : a - b;
  });
  return order;
}

/// Where go-to text points: a site, a taxon row, or a partition, or why
/// it points nowhere.
class GoToTarget {
  const GoToTarget({this.site, this.row, this.partition, this.error});

  /// Zero-based site.
  final int? site;

  /// Loaded sequence index.
  final int? row;

  /// Partition to show from its first site.
  final int? partition;
  final String? error;
}

/// Partitions suggested for go-to [text]: those whose name holds the text
/// before any `:`, exact and prefix matches first.
List<int> goToMatches(AlignmentViewData data, String text) {
  final String name = text.split(':').first.trim().toLowerCase();
  if (name.isEmpty || int.tryParse(name.replaceAll(',', '')) != null) {
    return const [];
  }
  final List<(int, int)> ranked = [];
  for (int i = 0; i < data.partitions.length; i++) {
    final String partition = data.partitions[i].name.toLowerCase();
    if (partition == name) {
      ranked.add((0, i));
    } else if (partition.startsWith(name)) {
      ranked.add((1, i));
    } else if (partition.contains(name)) {
      ranked.add((2, i));
    }
  }
  ranked.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return [for (final (int, int) r in ranked) r.$2];
}

/// Reads go-to [text]: `123` (a site), a partition, `partition:12` (a site
/// within it), a taxon, or `taxon:123`. Partitions win over taxa of the same
/// name; part of a partition name goes to the first match when no taxon
/// matches.
GoToTarget parseGoTo(AlignmentViewData data, String text) {
  final NumberFormat format = NumberFormat('#,###');
  final String input = text.trim();
  if (input.isEmpty) {
    return const GoToTarget(error: 'Enter a site, partition, or taxon.');
  }
  final int colon = input.lastIndexOf(':');
  final String name = (colon < 0 ? input : input.substring(0, colon)).trim();
  final String? siteText =
      colon < 0 ? null : input.substring(colon + 1).replaceAll(',', '').trim();
  final int? partition = _partitionNamed(data, name);
  if (partition != null) {
    if (siteText == null) return GoToTarget(partition: partition);
    final AlignmentPartition p = data.partitions[partition];
    final int sites = p.end - p.start;
    final int? site = int.tryParse(siteText);
    if (site == null || site < 1 || site > sites) {
      return GoToTarget(
        error: 'Enter a site from 1 to ${format.format(sites)} in ${p.name}.',
      );
    }
    return GoToTarget(site: p.start + site - 1);
  }
  final String siteError =
      'Enter a site from 1 to ${format.format(data.length)}.';
  final int? number = int.tryParse(input.replaceAll(',', ''));
  if (colon < 0 && number != null) {
    if (number < 1 || number > data.length) {
      return GoToTarget(error: siteError);
    }
    return GoToTarget(site: number - 1);
  }
  int? row;
  if (name.isNotEmpty) {
    final String lower = name.toLowerCase();
    final int index =
        data.names.indexWhere((n) => n.toLowerCase().contains(lower));
    if (index < 0) {
      final List<int> matches = goToMatches(data, name);
      if (siteText == null && matches.isNotEmpty) {
        return GoToTarget(partition: matches.first);
      }
      return GoToTarget(error: 'No taxon or partition matches "$name".');
    }
    row = index;
  }
  if (siteText == null) return GoToTarget(row: row);
  final int? site = int.tryParse(siteText);
  if (site == null || site < 1 || site > data.length) {
    return GoToTarget(error: siteError);
  }
  return GoToTarget(site: site - 1, row: row);
}

int? _partitionNamed(AlignmentViewData data, String name) {
  final String lower = name.toLowerCase();
  final int index =
      data.partitions.indexWhere((p) => p.name.toLowerCase() == lower);
  return index < 0 ? null : index;
}

/// Maps alignment columns to ungapped positions, one row at a time.
class UngappedIndex {
  UngappedIndex(this.rows);

  final List<Uint8List> rows;
  final Map<int, Uint32List> _counts = {};

  /// One-based position of [site] in [row] without gaps, or null on a gap.
  int? positionOf(int row, int site) {
    final Uint8List seq = rows[row];
    if (site < 0 || site >= seq.length || isGapResidue(seq[site])) {
      return null;
    }
    return _countsOf(row)[site];
  }

  // Running residue count through each site.
  Uint32List _countsOf(int row) {
    return _counts.putIfAbsent(row, () {
      final Uint8List seq = rows[row];
      final Uint32List counts = Uint32List(seq.length);
      int count = 0;
      for (int i = 0; i < seq.length; i++) {
        if (!isGapResidue(seq[i])) count++;
        counts[i] = count;
      }
      return counts;
    });
  }
}

/// Sequences picked in the name panel, and how the grid shows them.
class RowSelection {
  const RowSelection({
    this.rows = const {},
    this.anchor,
    this.showOnlySelected = false,
    this.pinSelected = false,
  });

  /// Selected rows, as indexes into the loaded sequences.
  final Set<int> rows;

  /// Row a Shift selection extends from.
  final int? anchor;

  /// Hides unselected sequences.
  final bool showOnlySelected;

  /// Moves selected sequences to the top.
  final bool pinSelected;

  bool get isEmpty => rows.isEmpty;

  /// Selection after tapping [row]. Shift extends from the anchor over the
  /// rows in display [order]; [toggle] (Ctrl, or Cmd on Apple platforms)
  /// adds or removes [row];
  /// a plain tap selects [row] alone, or clears it when it is the only one.
  RowSelection tap(
    int row,
    List<int> order, {
    bool extend = false,
    bool toggle = false,
  }) {
    final int? anchor = this.anchor;
    if (extend && anchor != null) {
      final int from = order.indexOf(anchor);
      final int to = order.indexOf(row);
      if (from >= 0 && to >= 0) {
        final int start = from < to ? from : to;
        final int end = from < to ? to : from;
        return _withRows(
          {...rows, ...order.sublist(start, end + 1)},
          anchor,
        );
      }
    }
    if (toggle) {
      final Set<int> next = {...rows};
      if (!next.remove(row)) next.add(row);
      return _withRows(next, row);
    }
    if (rows.length == 1 && rows.contains(row)) return _withRows({}, null);
    return _withRows({row}, row);
  }

  RowSelection copyWith({bool? showOnlySelected, bool? pinSelected}) {
    return RowSelection(
      rows: rows,
      anchor: anchor,
      showOnlySelected: showOnlySelected ?? this.showOnlySelected,
      pinSelected: pinSelected ?? this.pinSelected,
    );
  }

  /// Display order of [count] sequences: indexes into the loaded sequences.
  List<int> orderOf(int count) {
    final List<int> all = List<int>.generate(count, (i) => i);
    if (rows.isEmpty) return all;
    final List<int> selected = all.where(rows.contains).toList();
    if (showOnlySelected) return selected;
    if (!pinSelected) return all;
    return [...selected, ...all.where((i) => !rows.contains(i))];
  }

  // Clearing the selection also turns off the views that depend on it.
  RowSelection _withRows(Set<int> next, int? anchor) {
    return RowSelection(
      rows: next,
      anchor: anchor,
      showOnlySelected: next.isEmpty ? false : showOnlySelected,
      pinSelected: next.isEmpty ? false : pinSelected,
    );
  }
}

/// Selected sequences in FASTA format, in alignment order.
String fastaOf(List<String> names, List<Uint8List> sequences, Set<int> rows) {
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < names.length; i++) {
    if (!rows.contains(i)) continue;
    buffer
      ..write('>')
      ..writeln(names[i])
      ..writeln(String.fromCharCodes(sequences[i]));
  }
  return buffer.toString();
}
