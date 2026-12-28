import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/io/database/result_list.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/styles/design_tokens.dart';

/// Column titles of the record table.
class DatabaseTableHeader extends StatelessWidget {
  const DatabaseTableHeader({
    super.key,
    required this.content,
    required this.hasTitles,
  });

  final DownloadContent content;
  final bool hasTitles;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: DefaultTextStyle.merge(
        style: theme.textTheme.labelLarge?.copyWith(
          color: colors.onSurfaceVariant,
        ),
        child: DatabaseTableCells(
          leading: const SizedBox.shrink(),
          accession: const Text('Accession'),
          organism: const Text('Organism'),
          title: hasTitles ? const Text('Title') : null,
          size: Text(content == DownloadContent.reads ? 'Files' : 'Length'),
        ),
      ),
    );
  }
}

/// A record in the table. A tap anywhere on the row selects it.
class DatabaseRecordRow extends StatelessWidget {
  const DatabaseRecordRow({
    super.key,
    required this.record,
    required this.isSelected,
    required this.hasTitles,
    required this.onToggle,
  });

  final DatabaseRecord record;
  final bool isSelected;
  final bool hasTitles;

  /// Null when the record has nothing to download.
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Material(
      color: isSelected
          ? colors.secondaryContainer.withValues(alpha: 0.4)
          : Colors.transparent,
      shape: Border(bottom: BorderSide(color: colors.outlineVariant)),
      child: InkWell(
        onTap: onToggle,
        child: DatabaseTableCells(
          leading: Checkbox(
            value: isSelected,
            semanticLabel: 'Select ${record.accession}',
            onChanged: onToggle == null ? null : (_) => onToggle!(),
          ),
          accession: DatabaseCellText(record.accession),
          organism: DatabaseCellText(record.organism, isItalic: true),
          title: hasTitles ? DatabaseCellText(record.title) : null,
          size: DatabaseCellText(
            recordSizeLabel(record, canSelect: onToggle != null),
          ),
        ),
      ),
    );
  }
}

/// One line of a table cell. Longer text shows in a tooltip.
class DatabaseCellText extends StatelessWidget {
  const DatabaseCellText(this.text, {super.key, this.isItalic = false});

  final String text;
  final bool isItalic;

  @override
  Widget build(BuildContext context) {
    final Widget label = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontStyle: isItalic ? FontStyle.italic : null,
          ),
    );
    return text.isEmpty ? label : Tooltip(message: text, child: label);
  }
}

/// Lays out the header and the rows in the same columns.
class DatabaseTableCells extends StatelessWidget {
  const DatabaseTableCells({
    super.key,
    required this.leading,
    required this.accession,
    required this.organism,
    required this.title,
    required this.size,
  });

  final Widget leading;
  final Widget accession;
  final Widget organism;

  /// Null in tables without room for titles.
  final Widget? title;
  final Widget size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: SeguiControlSize.touchTarget,
      child: Row(
        spacing: SeguiSpacing.md,
        children: [
          SizedBox(width: SeguiControlSize.control, child: leading),
          Expanded(flex: 3, child: accession),
          Expanded(flex: 4, child: organism),
          if (title != null) Expanded(flex: 6, child: title!),
          Expanded(
            flex: 3,
            child: Align(alignment: Alignment.centerRight, child: size),
          ),
          const SizedBox(width: SeguiSpacing.xs),
        ],
      ),
    );
  }
}
