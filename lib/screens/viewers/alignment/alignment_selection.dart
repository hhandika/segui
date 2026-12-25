import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/alignment/alignment_grid.dart';
import 'package:segui/services/keyboard.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

final NumberFormat alignmentSiteFormat = NumberFormat('#,###');

/// Count of selected sequences and what to do with them, as toolbar
/// controls, or, when compact, icon buttons for the bar under the grid.
class AlignmentSelectionControls extends ConsumerWidget {
  const AlignmentSelectionControls({
    super.key,
    required this.data,
    this.isCompact = false,
  });

  final AlignmentViewData data;

  /// Whether the filters are icon buttons, kept on one line.
  final bool isCompact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RowSelection selection = ref.watch(alignmentRowSelectionProvider);
    final AlignmentRowSelectionNotifier notifier =
        ref.read(alignmentRowSelectionProvider.notifier);
    final VisualDensity density = controlDensity(context);
    final int count = selection.rows.length;
    final List<Widget> children = [
      Text(
        '${alignmentSiteFormat.format(count)} '
        '${count == 1 ? 'sequence' : 'sequences'}',
        style: Theme.of(context).textTheme.labelMedium,
      ),
      IconButton(
        key: const ValueKey('alignment-selection-copy'),
        tooltip: 'Copy as FASTA',
        visualDensity: density,
        icon: const Icon(Icons.copy_rounded),
        onPressed: () => copyAlignmentSequences(context, data, selection),
      ),
      if (isCompact) ...[
        IconButton(
          tooltip: 'Only selected',
          visualDensity: density,
          isSelected: selection.showOnlySelected,
          icon: const Icon(Icons.filter_list_rounded),
          onPressed: () =>
              notifier.setShowOnlySelected(!selection.showOnlySelected),
        ),
        IconButton(
          tooltip: 'Pin to top',
          visualDensity: density,
          isSelected: selection.pinSelected,
          icon: const Icon(Icons.vertical_align_top_rounded),
          onPressed: () => notifier.setPinSelected(!selection.pinSelected),
        ),
      ] else ...[
        FilterChip(
          label: const Text('Only selected'),
          visualDensity: density,
          selected: selection.showOnlySelected,
          onSelected: notifier.setShowOnlySelected,
        ),
        FilterChip(
          label: const Text('Pin to top'),
          visualDensity: density,
          selected: selection.pinSelected,
          onSelected: notifier.setPinSelected,
        ),
      ],
      IconButton(
        key: const ValueKey('alignment-selection-clear'),
        tooltip: 'Clear selection',
        visualDensity: density,
        icon: const Icon(Icons.clear_rounded),
        onPressed: notifier.clear,
      ),
    ];
    if (isCompact) {
      return Row(mainAxisSize: MainAxisSize.min, children: children);
    }
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}

/// What to do with selected sequences, in a sheet on phones.
class AlignmentSelectionSheet extends ConsumerWidget {
  const AlignmentSelectionSheet({super.key, required this.onCopy});

  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RowSelection selection = ref.watch(alignmentRowSelectionProvider);
    final AlignmentRowSelectionNotifier notifier =
        ref.read(alignmentRowSelectionProvider.notifier);
    final int count = selection.rows.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.copy_rounded),
          title: Text(
            'Copy ${alignmentSiteFormat.format(count)} as FASTA',
          ),
          onTap: onCopy,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.filter_list_rounded),
          title: const Text('Only selected'),
          value: selection.showOnlySelected,
          onChanged: notifier.setShowOnlySelected,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.vertical_align_top_rounded),
          title: const Text('Pin to top'),
          value: selection.pinSelected,
          onChanged: notifier.setPinSelected,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.clear_rounded),
          title: const Text('Clear selection'),
          onTap: () {
            Navigator.of(context).pop();
            notifier.clear();
          },
        ),
      ],
    );
  }
}

/// Copies the [selection] of [data] as FASTA and confirms with a snack bar.
Future<void> copyAlignmentSequences(
  BuildContext context,
  AlignmentViewData data,
  RowSelection selection,
) async {
  final String fasta = await data.residues.fasta(selection.rows);
  await Clipboard.setData(ClipboardData(text: fasta));
  if (!context.mounted) return;
  final int count = selection.rows.length;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(
      'Copied ${alignmentSiteFormat.format(count)} '
      '${count == 1 ? 'sequence' : 'sequences'}',
    ),
  ));
}

/// Taxon, site, residue, and partition under the pointer or selection,
/// otherwise the sites in view.
class AlignmentStatusBar extends StatelessWidget {
  const AlignmentStatusBar({
    super.key,
    required this.data,
    required this.siteRange,
    required this.cellSize,
    required this.horizontalController,
    required this.hover,
    required this.selection,
    this.codonSettings,
    this.isTouch = false,
  });

  final AlignmentViewData data;

  /// Codon layout when translating, to name the codon under the pointer.
  final AlignmentCodonSettings? codonSettings;
  final AlignmentSiteRange siteRange;
  final double cellSize;
  final ScrollController horizontalController;
  final ValueNotifier<AlignmentCell?> hover;
  final ValueNotifier<AlignmentCell?> selection;

  /// Hints at pinching instead of scrolling with a key to zoom.
  final bool isTouch;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(
        [hover, selection, horizontalController, data.residues],
      ),
      // Codon tiles load through the same notifier as residues.
      builder: (context, _) => Text(
        _status(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  String _status() {
    final AlignmentCell? cell = hover.value ?? selection.value;
    if (cell != null && cell.row < data.rowCount) {
      final bool pastEnd = cell.site >= data.lengths[cell.row];
      final int? code = pastEnd ? null : data.residueAt(cell.row, cell.site);
      final String residue = code == null ? '' : String.fromCharCode(code);
      final int? position =
          pastEnd ? null : data.residues.ungappedPosition(cell.row, cell.site);
      return '${data.names[cell.row]} · site ${alignmentSiteFormat.format(cell.site + 1)}'
          ' · ${pastEnd ? 'past end' : position == null ? 'gap' : 'ungapped ${alignmentSiteFormat.format(position)}'}'
          '${residue.isEmpty ? '' : ' · $residue'}'
          '${pastEnd ? '' : _codonStatus(cell)}'
          '${_partitionStatus(cell.site)}';
    }
    final double offset =
        horizontalController.hasClients ? horizontalController.offset : 0;
    final double extent = horizontalController.hasClients &&
            horizontalController.position.hasViewportDimension
        ? horizontalController.position.viewportDimension
        : 0;
    final VisibleRange cols = VisibleRange.of(
      offset: offset,
      extent: extent,
      itemSize: cellSize,
      count: siteRange.length,
    );
    final String zoomHint = isTouch
        ? 'Pinch to zoom'
        : '${PlatformKeys.primaryLabel} + scroll to zoom';
    if (cols.length == 0) return zoomHint;
    if (data.partitionError != null) return data.partitionError!;
    return 'Showing sites ${alignmentSiteFormat.format(siteRange.start + cols.first + 1)}–'
        '${alignmentSiteFormat.format(siteRange.start + cols.last)} of '
        '${alignmentSiteFormat.format(data.length)} · $zoomHint';
  }

  // Codon under [cell] and its amino acid, such as ` · TAA → stop`.
  String _codonStatus(AlignmentCell cell) {
    final AlignmentCodonSettings? settings = codonSettings;
    if (settings == null || cell.site >= data.lengths[cell.row]) return '';
    final CodonBlock? block =
        data.residues.codonBlockAt(cell.row, cell.site, settings);
    if (block == null || cell.site >= block.end) return '';
    final int code = block.codeAt(cell.site);
    if (code == 0) return '';
    final int phase = block.phaseAt(cell.site);
    if (code == noCodon || phase >= noCodonPhase) return ' · no codon';
    final int start = cell.site - phase;
    final String bases = [
      for (int s = start; s < start + 3; s++)
        String.fromCharCode(data.residueAt(cell.row, s) ?? 0x20),
    ].join().trim();
    final String amino = switch (code) {
      stopCodon => 'stop',
      0x21 => 'broken codon',
      _ => String.fromCharCode(code),
    };
    return ' · $bases → $amino';
  }

  // Partition at [site] and the site within it, such as
  // ` · locus_08 (8/42) site 13 of 650`.
  String _partitionStatus(int site) {
    final int? index = data.partitionIndex.indexAt(site);
    if (index == null) return '';
    final AlignmentPartition partition = data.partitions[index];
    return ' · ${data.partitionNameAt(site)} '
        '(${alignmentSiteFormat.format(index + 1)}/${alignmentSiteFormat.format(data.partitions.length)})'
        ' site ${alignmentSiteFormat.format(site - partition.start + 1)} of '
        '${alignmentSiteFormat.format(partition.end - partition.start)}';
  }
}
