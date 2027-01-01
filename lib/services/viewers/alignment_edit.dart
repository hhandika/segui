/// Saving edited alignments, and the sites picked for editing.
library;

import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;
import 'package:path/path.dart' as p;
import 'package:segui/src/rust/api/alignment_view.dart';

/// Why an edit or save failed, in a short sentence.
String alignmentEditError(Object error) {
  final String message = switch (error) {
    AnyhowException(:final String message) => message,
    StateError(:final String message) => message,
    _ => error.toString(),
  };
  // SEGUL messages start with "Failed to ..."; keep the reason.
  return message.split('\n').first;
}

/// Formats an edited alignment is saved in.
enum AlignmentSaveFormat {
  fasta('FASTA', ['fas', 'fasta', 'fa', 'fna', 'fsa']),
  nexus('NEXUS', ['nex', 'nexus', 'nxs']),
  phylip('PHYLIP', ['phy', 'phylip', 'ph']);

  const AlignmentSaveFormat(this.label, this.extensions);

  final String label;

  /// Extensions without the dot; the first is the usual one.
  final List<String> extensions;

  /// Name SEGUL reads, interleaved or not.
  String bridgeName({required bool interleaved}) =>
      interleaved ? '$name-int' : name;
}

/// Where partitions go when saving to a new file.
enum AlignmentSavePartitions {
  embedded('In the alignment', 'charset'),
  nexus('NEXUS file', 'nexus'),
  raxml('RAxML file', 'raxml'),
  none('Leave out', null);

  const AlignmentSavePartitions(this.label, this.bridgeName);

  final String label;

  /// Partition format SEGUL reads, or null to leave them out.
  final String? bridgeName;

  /// Whether this works for [format]: only NEXUS holds partitions inside.
  bool fits(AlignmentSaveFormat format) =>
      this != embedded || format == AlignmentSaveFormat.nexus;
}

/// Where and how to save the edited alignment.
typedef AlignmentSaveRequest = ({
  String path,
  AlignmentSaveFormat format,
  bool interleaved,
  AlignmentSavePartitions partitions,
  bool isOverwrite,
});

/// Format of the file at [path], from its extension, or null.
AlignmentSaveFormat? alignmentSaveFormatOf(String path) {
  final String ext = p.extension(path).replaceFirst('.', '').toLowerCase();
  for (final AlignmentSaveFormat format in AlignmentSaveFormat.values) {
    if (format.extensions.contains(ext)) return format;
  }
  return null;
}

/// [path] with an extension that fits [format], adding the usual one when
/// it does not.
String alignmentSavePath(String path, AlignmentSaveFormat format) =>
    alignmentSaveFormatOf(path) == format
        ? path
        : '$path.${format.extensions.first}';

/// A name for an edited copy of [source] in [format], such as
/// `locus-edited.nex`.
String alignmentSaveFileName(String source, AlignmentSaveFormat format) =>
    '${p.basenameWithoutExtension(source)}-edited.${format.extensions.first}';

/// Asks where to save an alignment in [format], starting from
/// [suggestedName] in [directory]. Returns the path with a fitting
/// extension, or null.
Future<String?> pickAlignmentSaveLocation({
  required String suggestedName,
  required AlignmentSaveFormat format,
  String? directory,
}) async {
  final FileSaveLocation? location = await getSaveLocation(
    suggestedName: suggestedName,
    initialDirectory: directory,
    acceptedTypeGroups: [
      XTypeGroup(label: format.label, extensions: format.extensions),
    ],
  );
  if (location == null) return null;
  return alignmentSavePath(location.path, format);
}

/// Sites picked for deleting, as sorted, separate runs.
class SiteSelection {
  const SiteSelection({this.spans = const [], this.anchor});

  /// Runs of sites `start..end`, sorted and not touching.
  final List<AlignmentSiteSpan> spans;

  /// Site a Shift selection extends from.
  final int? anchor;

  bool get isEmpty => spans.isEmpty;

  /// Sites picked.
  int get count => spans.fold(0, (sum, span) => sum + span.end - span.start);

  bool contains(int site) {
    int low = 0;
    int high = spans.length;
    while (low < high) {
      final int mid = (low + high) ~/ 2;
      if (spans[mid].end <= site) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low < spans.length && spans[low].start <= site;
  }

  /// Share of sites picked in each of [bins] even runs of [length] sites.
  List<double> sharesOf(int length, int bins) {
    final List<double> shares = List.filled(math.max(bins, 0), 0);
    if (length <= 0) return shares;
    for (final AlignmentSiteSpan span in spans) {
      final double start = span.start * bins / length;
      final double end = math.min(span.end, length) * bins / length;
      for (int bin = start.floor(); bin < bins && bin < end; bin++) {
        final double overlap =
            math.min(end, bin + 1.0) - math.max(start, bin.toDouble());
        shares[bin] = math.min(1, shares[bin] + overlap);
      }
    }
    return shares;
  }

  /// Selection after tapping [site]. Shift ([extend]) picks the sites from
  /// the anchor; [toggle] (Ctrl or Cmd) adds or removes [site]; a plain tap
  /// picks [site] alone, or clears it when it is the only one.
  SiteSelection tap(int site, {bool extend = false, bool toggle = false}) {
    final int? anchor = this.anchor;
    if (extend && anchor != null) {
      final int start = anchor < site ? anchor : site;
      final int end = (anchor < site ? site : anchor) + 1;
      // Earlier runs stay, apart from the one grown from the anchor.
      final List<AlignmentSiteSpan> others = [
        for (final AlignmentSiteSpan span in spans)
          if (anchor < span.start || anchor >= span.end) span,
      ];
      return SiteSelection(
        spans: _merge([...others, AlignmentSiteSpan(start: start, end: end)]),
        anchor: anchor,
      );
    }
    if (toggle) {
      if (!contains(site)) {
        return SiteSelection(
          spans:
              _merge([...spans, AlignmentSiteSpan(start: site, end: site + 1)]),
          anchor: site,
        );
      }
      return SiteSelection(
        spans: [
          for (final AlignmentSiteSpan span in spans)
            if (site < span.start || site >= span.end)
              span
            else ...[
              if (span.start < site)
                AlignmentSiteSpan(start: span.start, end: site),
              if (site + 1 < span.end)
                AlignmentSiteSpan(start: site + 1, end: span.end),
            ],
        ],
        anchor: site,
      );
    }
    if (spans.length == 1 && spans.first.start == site && count == 1) {
      return const SiteSelection();
    }
    return SiteSelection(
      spans: [AlignmentSiteSpan(start: site, end: site + 1)],
      anchor: site,
    );
  }

  static List<AlignmentSiteSpan> _merge(List<AlignmentSiteSpan> spans) {
    final List<AlignmentSiteSpan> sorted = [...spans]
      ..sort((a, b) => a.start.compareTo(b.start));
    final List<AlignmentSiteSpan> merged = [];
    for (final AlignmentSiteSpan span in sorted) {
      if (merged.isNotEmpty && span.start <= merged.last.end) {
        final AlignmentSiteSpan last = merged.removeLast();
        merged.add(AlignmentSiteSpan(
          start: last.start,
          end: span.end > last.end ? span.end : last.end,
        ));
      } else {
        merged.add(span);
      }
    }
    return merged;
  }
}
