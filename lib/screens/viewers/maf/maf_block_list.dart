import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/alignment/selected_row_mark.dart';
import 'package:segui/services/viewers/maf.dart';
import 'package:segui/src/rust/api/maf_view.dart';
import 'package:segui/styles/design_tokens.dart';

final NumberFormat _countFormat = NumberFormat('#,###');

/// Blocks of a MAF file with their reference range, score, and how many of
/// the file's species they hold. Summaries load a page at a time, only for
/// the blocks scrolled into view.
class MafBlockList extends StatelessWidget {
  const MafBlockList({
    super.key,
    required this.file,
    required this.current,
    required this.controller,
    required this.onSelected,
    this.width = SeguiAlignmentLayout.mafBlockList,
  });

  final MafViewFile file;
  final int current;
  final ScrollController controller;
  final ValueChanged<int> onSelected;

  /// Width of the list; [double.infinity] fills a sheet.
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: ListView.builder(
        controller: controller,
        primary: false,
        itemExtent: SeguiAlignmentLayout.mafBlockTile,
        itemCount: file.blockCount,
        itemBuilder: (context, index) => MafBlockTile(
          block: file.blockAt(index),
          speciesCount: file.summary.species.length,
          maxSequences: file.summary.maxSequences,
          showReference: file.summary.reference == null,
          isSelected: index == current,
          onTap: () => onSelected(index),
        ),
      ),
    );
  }
}

class MafBlockTile extends StatelessWidget {
  const MafBlockTile({
    super.key,
    required this.block,
    required this.speciesCount,
    this.maxSequences = 0,
    this.showReference = true,
    required this.isSelected,
    required this.onTap,
  });

  final MafBlockSummary block;
  final int speciesCount;

  /// Highest sequence count across the file, for scaling bars when blocks
  /// hold paralogs (`sequenceCount > speciesCount`).
  final int maxSequences;

  /// Whether the range names its reference, for files whose blocks sit on
  /// several.
  final bool showReference;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final TextStyle detail = theme.textTheme.labelSmall!.copyWith(
      color: colors.onSurfaceVariant,
    );
    final int number = block.index + 1;
    final int denom = maxSequences > speciesCount ? maxSequences : speciesCount;
    final String seqLabel = block.sequenceCount <= speciesCount
        ? '${block.sequenceCount} of $speciesCount species'
        : '${block.sequenceCount} sequences';
    // Inset row marked on its left when selected, matching the window list.
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SeguiSpacing.sm,
        vertical: SeguiSpacing.xxs,
      ),
      child: SelectedRowMark(
        isSelected: isSelected,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(SeguiRadius.md),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SeguiSpacing.sm,
                vertical: SeguiSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Block ${_countFormat.format(number)}',
                    style: theme.textTheme.labelLarge,
                  ),
                  Text(
                    mafRangeLabel(block, withReference: showReference),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: detail,
                  ),
                  Text(
                    'Score ${mafScoreLabel(block.score)} · $seqLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: detail,
                  ),
                  const SizedBox(height: SeguiSpacing.xs),
                  LinearProgressIndicator(
                    value: denom == 0
                        ? 0
                        : (block.sequenceCount / denom).clamp(0.0, 1.0),
                    minHeight: SeguiStroke.thick,
                    borderRadius: BorderRadius.circular(SeguiRadius.xs),
                    color: colors.tertiary,
                    backgroundColor: colors.surfaceContainerHighest,
                    semanticsLabel: 'Block $number sequences',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
