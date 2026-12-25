/// Details of a tray item or saved figure, in a dialog, or a bottom sheet on
/// phones.
library;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/figure_composer/source_location.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/services/figures/library.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/styles/design_tokens.dart';

/// Shows what tray item [source] is and where its files are.
Future<void> showFigureSourceInfo(
  BuildContext context,
  FigureSource source, {
  bool isMissing = false,
}) =>
    showResponsiveSheet<void>(
      context: context,
      builder: (context) =>
          FigureSourceInfoSheet(source: source, isMissing: isMissing),
    );

/// Shows the size, date, and place of a saved [figure].
Future<void> showSavedFigureInfo(BuildContext context, SavedFigure figure) =>
    showResponsiveSheet<void>(
      context: context,
      builder: (context) => SavedFigureInfoSheet(figure: figure),
    );

class FigureSourceInfoSheet extends StatelessWidget {
  const FigureSourceInfoSheet({
    super.key,
    required this.source,
    this.isMissing = false,
  });

  final FigureSource source;

  /// Whether a file of the source is not found.
  final bool isMissing;

  @override
  Widget build(BuildContext context) {
    return SheetContent(
      title: 'Info',
      hasDone: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SeguiFormLayout.fieldGap,
        children: [
          FigureInfoRow(label: 'Name', value: source.name),
          FigureInfoRow(
            label: 'Type',
            value: switch (source.kind) {
              'tree' => source.clade == null ? 'Tree' : 'Clade',
              'tanglegram' => 'Tree comparison',
              'image' => 'Image',
              _ => 'Chart',
            },
          ),
          if (isMissing)
            Text(
              'File not found',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (source.filePaths.isNotEmpty)
            FigureSourceLocations(source: source),
        ],
      ),
    );
  }
}

class SavedFigureInfoSheet extends StatelessWidget {
  const SavedFigureInfoSheet({super.key, required this.figure});

  final SavedFigure figure;

  @override
  Widget build(BuildContext context) {
    return SheetContent(
      title: 'Info',
      hasDone: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SeguiFormLayout.fieldGap,
        children: [
          FigureInfoRow(label: 'Name', value: figure.name),
          FigureInfoRow(label: 'Pages', value: '${figure.pages}'),
          FigureInfoRow(label: 'Panels', value: '${figure.panels}'),
          FigureInfoRow(
            label: 'Modified',
            value: MaterialLocalizations.of(context)
                .formatMediumDate(figure.modified.toLocal()),
          ),
          FigureFileLocation(path: figure.path),
        ],
      ),
    );
  }
}

/// A muted label with its value below.
class FigureInfoRow extends StatelessWidget {
  const FigureInfoRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.xxs,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(value, style: theme.textTheme.bodyMedium),
      ],
    );
  }
}
