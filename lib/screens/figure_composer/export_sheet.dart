/// Format and quality of a composed figure export.
library;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/src/rust/api/figure_compose.dart';
import 'package:segui/styles/design_tokens.dart';

/// Shows the [ComposerExportSheet]. Returns the options, or null.
Future<FigureExportOptions?> showComposerExportSheet(BuildContext context) {
  return showResponsiveSheet<FigureExportOptions>(
    context: context,
    builder: (context) => const ComposerExportSheet(),
  );
}

/// Picks the file format, PNG resolution, and archival PDF.
class ComposerExportSheet extends StatefulWidget {
  const ComposerExportSheet({super.key});

  @override
  State<ComposerExportSheet> createState() => _ComposerExportSheetState();
}

class _ComposerExportSheetState extends State<ComposerExportSheet> {
  FigureFormat _format = FigureFormat.pdf;
  FigureResolution _resolution = FigureResolution.print;
  bool _isArchival = false;

  @override
  Widget build(BuildContext context) {
    return SheetContent(
      title: 'Export figure',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.ios_share_outlined),
          label: const Text('Export'),
          onPressed: () => Navigator.of(context).pop(FigureExportOptions(
            format: _format,
            isArchival: _format == FigureFormat.pdf && _isArchival,
            pngScale: _resolution.scale,
          )),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: SeguiSpacing.xl,
        children: [
          DropdownButtonFormField<FigureFormat>(
            key: const ValueKey('composer-format'),
            isExpanded: true,
            initialValue: _format,
            decoration: InputDecoration(
              labelText: 'Format',
              helperText: switch (_format) {
                FigureFormat.pdf => 'One page per figure page.',
                FigureFormat.typst => 'Source to edit and compile with Typst.',
                _ => 'One file per page.',
              },
            ),
            items: [
              for (final FigureFormat format in FigureFormat.values)
                DropdownMenuItem(
                  value: format,
                  child: Text(figureFormatNames[format]!),
                ),
            ],
            onChanged: (format) {
              if (format != null) setState(() => _format = format);
            },
          ),
          if (_format == FigureFormat.png)
            SheetSection(
              label: 'Resolution',
              child: SegmentedButton<FigureResolution>(
                showSelectedIcon: false,
                segments: [
                  for (final FigureResolution resolution
                      in FigureResolution.values)
                    ButtonSegment(
                      value: resolution,
                      label: Text(resolution.label),
                    ),
                ],
                selected: {_resolution},
                onSelectionChanged: (value) =>
                    setState(() => _resolution = value.first),
              ),
            ),
          if (_format == FigureFormat.pdf)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Archival PDF'),
              subtitle: const Text('For long-term storage.'),
              value: _isArchival,
              onChanged: (value) => setState(() => _isArchival = value),
            ),
        ],
      ),
    );
  }
}
