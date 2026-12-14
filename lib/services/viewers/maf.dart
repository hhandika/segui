import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/src/rust/api/maf_view.dart';

final NumberFormat _countFormat = NumberFormat('#,###');

/// Block summaries read from Rust at a time for the block list.
const int mafBlockPageSize = 200;
const int _maxCachedPages = 32;

/// An open MAF file: its block index stays in Rust, and blocks are read
/// one at a time.
class MafViewFile {
  MafViewFile(this.path, this.handle) : summary = handle.summary();

  final String path;
  final MafHandle handle;
  final MafFileSummary summary;
  final LinkedHashMap<int, List<MafBlockSummary>> _pages = LinkedHashMap();

  int get blockCount => summary.blockCount;

  (int bins, MafOverview overview)? _overviewCache;

  /// Blocks grouped into [bins] bars for the overview strip.
  MafOverview overview(int bins) {
    final (int, MafOverview)? cached = _overviewCache;
    if (cached != null && cached.$1 == bins) return cached.$2;
    final MafOverview built = handle.overview(bins: bins);
    _overviewCache = (bins, built);
    return built;
  }

  /// Overview bar holding block [index] when the overview has [bins] bars.
  int binOf(int index, int bins) {
    final MafOverview shown = overview(bins);
    if (shown.isByPosition) {
      final int first = shown.start.toInt();
      final int length = math.max(1, shown.end.toInt() - first);
      final int offset =
          (blockAt(index).start.toInt() - first).clamp(0, length - 1);
      return (offset * bins ~/ length).clamp(0, bins - 1);
    }
    return (index * bins ~/ blockCount.clamp(1, 1 << 62)).clamp(0, bins - 1);
  }

  /// Summary of block [index], read a page at a time with bounded LRU cache.
  MafBlockSummary blockAt(int index) {
    final int page = index ~/ mafBlockPageSize;
    final List<MafBlockSummary>? cached = _pages.remove(page);
    if (cached != null) {
      _pages[page] = cached;
      return cached[index - page * mafBlockPageSize];
    }
    final List<MafBlockSummary> blocks = handle.blockSummaries(
      start: page * mafBlockPageSize,
      count: mafBlockPageSize,
    );
    _pages[page] = blocks;
    if (_pages.length > _maxCachedPages) {
      _pages.remove(_pages.keys.first);
    }
    return blocks[index - page * mafBlockPageSize];
  }

  void dispose() => handle.dispose();
}

Future<MafViewFile> openMafFile(String path) async {
  return MafViewFile(path, await MafHandle.open(path: path));
}

/// A block ready for the residue grid.
class MafBlockView {
  MafBlockView._(this.block, this.data, this._columns);

  /// The grid shows [block]'s rows, preserving soft-masked lowercase bases.
  /// With [hideReferenceGaps], columns where the first sequence has a gap are
  /// left out.
  factory MafBlockView.of(MafBlock block, {bool hideReferenceGaps = false}) {
    final List<Uint8List> rows = [
      for (final MafRow row in block.rows) row.text
    ];
    final List<int> columns = [
      for (int c = 0; c < block.columns; c++)
        if (!hideReferenceGaps || rows.isEmpty || !_isGap(rows.first, c)) c,
    ];
    Uint8List buildRow(Uint8List row) {
      if (!hideReferenceGaps && row.length == block.columns) return row;
      final Uint8List out = Uint8List(columns.length);
      for (int i = 0; i < columns.length; i++) {
        final int c = columns[i];
        out[i] = c < row.length ? row[c] : 0x2D;
      }
      return out;
    }

    final List<Uint8List> shown = [
      for (final Uint8List row in rows) buildRow(row),
    ];
    return MafBlockView._(
      block,
      AlignmentViewData.fromSequences(
        [for (final MafRow row in block.rows) row.source],
        shown,
      ),
      columns,
    );
  }

  final MafBlock block;
  final AlignmentViewData data;

  // Block column of each grid site.
  final List<int> _columns;
  final Map<int, Uint32List> _counts = {};

  /// Cached display order `0..rowCount`, so rebuilds do not relayout the grid.
  late final List<int> rowOrder = List<int>.generate(data.rowCount, (i) => i);

  /// Block column shown at grid [site].
  int columnOf(int site) => _columns[site];

  /// One-based position on [row]'s source sequence at grid [site], or null
  /// at a gap. Reverse-strand positions count on that strand, as MAF does.
  int? positionOf(int row, int site) {
    final MafRow source = block.rows[row];
    final int column = _columns[site];
    if (column >= source.text.length || _isGap(source.text, column)) {
      return null;
    }
    return source.start.toInt() + _countsOf(row)[column];
  }

  /// Grid site holding one-based reference [oneBasedPosition], or null when
  /// outside the reference row.
  int? siteOfPosition(int oneBasedPosition) {
    if (block.rows.isEmpty || _columns.isEmpty) return null;
    final MafRow ref = block.rows.first;
    final int rel = oneBasedPosition - ref.start.toInt();
    if (rel < 1 || rel > ref.size.toInt()) return null;
    final Uint32List counts = _countsOf(0);
    final int col = lowerBoundOf(counts, rel);
    if (col >= ref.text.length || counts[col] != rel || _isGap(ref.text, col)) {
      return null;
    }
    final int site = lowerBoundOf(_columns, col);
    if (site < _columns.length) return site;
    return _columns.length - 1;
  }

  Uint32List _countsOf(int row) {
    return _counts.putIfAbsent(row, () {
      final Uint8List seq = block.rows[row].text;
      final Uint32List counts = Uint32List(seq.length);
      int seen = 0;
      for (int i = 0; i < seq.length; i++) {
        if (!_isGap(seq, i)) seen++;
        counts[i] = seen;
      }
      return counts;
    });
  }

  void dispose() => data.dispose();

  static bool _isGap(Uint8List row, int column) =>
      column < row.length && (row[column] == 0x2D || row[column] == 0x2E);
}

/// Where the go-to field sends the viewer.
sealed class MafGoTo {
  const MafGoTo();
}

/// A block number, zero-based.
class MafGoToBlock extends MafGoTo {
  const MafGoToBlock(this.index);

  final int index;
}

/// A zero-based position, on a named sequence or on any reference.
class MafGoToPosition extends MafGoTo {
  const MafGoToPosition(this.position, {this.sequence});

  final int position;
  final String? sequence;
}

/// Reads go-to text: `block 12` or `#12` for a block, and `chr22:16050000`
/// or `16,050,000` for a one-based reference position. Null when it is
/// neither.
MafGoTo? parseMafGoTo(String text) {
  final String trimmed = text.trim();
  final RegExpMatch? block =
      RegExp(r'^(?:block\s*|#)(\d[\d,]*)$', caseSensitive: false)
          .firstMatch(trimmed);
  if (block != null) {
    final int? number = _number(block.group(1)!);
    return number == null || number < 1 ? null : MafGoToBlock(number - 1);
  }
  final RegExpMatch? position =
      RegExp(r'^(?:(\S+):)?(\d[\d,]*)$').firstMatch(trimmed);
  if (position == null) return null;
  final int? number = _number(position.group(2)!);
  if (number == null || number < 1) return null;
  return MafGoToPosition(number - 1, sequence: position.group(1));
}

int? _number(String text) => int.tryParse(text.replaceAll(',', ''));

/// The reference sequence the user means by [name]: the file's reference
/// when [name] is it or its part after the species, such as `chr22` for
/// `hg38.chr22`. Other names are kept as typed.
String resolveMafSequence(String name, String? reference) {
  if (reference == null) return name;
  if (reference == name || reference.endsWith('.$name')) return reference;
  return name;
}

/// Short description of a block's reference range, one-based and
/// inclusive, such as `hg38.chr22:16,050,113–16,050,231 (+)`, or
/// `hg38.chr22:16,050,112 (0 bp) (+)` when empty. Without [withReference],
/// only the range, as in a list of blocks on one reference.
String mafRangeLabel(MafBlockSummary block, {bool withReference = true}) {
  final String prefix = withReference ? '${block.reference}:' : '';
  final String strand = block.isReverse ? '−' : '+';
  if (block.start >= block.end) {
    return '$prefix${_countFormat.format(block.start.toInt())} (0 bp) ($strand)';
  }
  return '$prefix'
      '${_countFormat.format(block.start.toInt() + 1)}–'
      '${_countFormat.format(block.end.toInt())} '
      '($strand)';
}

/// A block score as written for people, such as `23,262` or `-4.5`.
String mafScoreLabel(double? score) {
  if (score == null) return 'no score';
  if (score == score.roundToDouble() && score.abs() < 1e15) {
    return _countFormat.format(score.round());
  }
  return NumberFormat('#,##0.##').format(score);
}

/// How a sequence joins the blocks around it, from `i` and `e` lines.
String mafStatusLabel(String status) {
  return switch (status) {
    'C' => 'contiguous',
    'I' => 'bases between blocks',
    'N' => 'first block of the sequence',
    'n' => 'first block, bridging a gap',
    'M' => 'missing data',
    'T' => 'tandem duplication',
    _ => 'status $status',
  };
}

/// One line for an `e` line: why a species has no bases in the block.
String mafEmptyRowLabel(MafEmptyRow row) {
  return '${row.source} · not in this block · ${mafStatusLabel(row.status)}'
      '${row.size > BigInt.zero ? ', ${_countFormat.format(row.size.toInt())} bp' : ''}';
}

/// One line for an `i` line: how the sequence joins the blocks before and
/// after this one.
String mafContextLabel(MafContext context) {
  String side(String status, BigInt count) => '${mafStatusLabel(status)}'
      '${count > BigInt.zero ? ' (${_countFormat.format(count.toInt())} bp)' : ''}';
  return '${context.source}: before ${side(context.leftStatus, context.leftCount)}'
      ' · after ${side(context.rightStatus, context.rightCount)}';
}
