import 'dart:math' as math;
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/src/rust/api/maf_view.dart';

final NumberFormat _countFormat = NumberFormat('#,###');

/// Block summaries read from Rust at a time for the block list.
const int mafBlockPageSize = 200;

/// An open MAF file: its block index stays in Rust, and blocks are read
/// one at a time.
class MafViewFile {
  MafViewFile(this.path, this.handle) : summary = handle.summary();

  final String path;
  final MafHandle handle;
  final MafFileSummary summary;
  final Map<int, List<MafBlockSummary>> _pages = {};

  int get blockCount => summary.blockCount;

  final Map<int, MafOverview> _overviews = {};

  /// Blocks grouped into [bins] bars for the overview strip.
  MafOverview overview(int bins) =>
      _overviews.putIfAbsent(bins, () => handle.overview(bins: bins));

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

  /// Summary of block [index], read a page at a time.
  MafBlockSummary blockAt(int index) {
    final int page = index ~/ mafBlockPageSize;
    final List<MafBlockSummary> blocks = _pages.putIfAbsent(
      page,
      () => handle.blockSummaries(
        start: page * mafBlockPageSize,
        count: mafBlockPageSize,
      ),
    );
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

  /// The grid shows [block]'s rows, upper-cased so soft-masked bases take
  /// their colors. With [hideReferenceGaps], columns where the first
  /// sequence has a gap are left out.
  factory MafBlockView.of(MafBlock block, {bool hideReferenceGaps = false}) {
    final List<Uint8List> rows = [
      for (final MafRow row in block.rows) row.text
    ];
    final List<int> columns = [
      for (int c = 0; c < block.columns; c++)
        if (!hideReferenceGaps || rows.isEmpty || !_isGap(rows.first, c)) c,
    ];
    final List<Uint8List> shown = [
      for (final Uint8List row in rows)
        Uint8List.fromList([
          for (final int c in columns) c < row.length ? _upper(row[c]) : 0x2D,
        ]),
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
    int bases = 0;
    for (int c = 0; c < column; c++) {
      if (!_isGap(source.text, c)) bases++;
    }
    return source.start.toInt() + bases + 1;
  }

  void dispose() => data.dispose();

  static bool _isGap(Uint8List row, int column) =>
      column < row.length && (row[column] == 0x2D || row[column] == 0x2E);

  static int _upper(int code) =>
      code >= 0x61 && code <= 0x7A ? code - 0x20 : code;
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
/// inclusive, such as `hg38.chr22:16,050,113–16,050,231 (+)`. Without
/// [withReference], only the range, as in a list of blocks on one
/// reference.
String mafRangeLabel(MafBlockSummary block, {bool withReference = true}) {
  return '${withReference ? '${block.reference}:' : ''}'
      '${_countFormat.format(block.start.toInt() + 1)}–'
      '${_countFormat.format(block.end.toInt())} '
      '(${block.isReverse ? '−' : '+'})';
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
