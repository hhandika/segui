/// Exports a tree or chart as a figure, in a dialog on larger screens and a
/// bottom sheet on phones.
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/styles/design_tokens.dart';

/// Where to write a figure and how it looks.
typedef FigureRequest = ({
  String path,
  FigureOptions options,
  String? title,
  String? axisLabel,
});

/// Adds a figure to the tray with its title and axis title.
typedef FigureAddCallback = void Function(String title, String? axisLabel);

/// Shows the [FigureSheet]. Returns the export request, or null when closed
/// without exporting.
Future<FigureRequest?> showFigureSheet(
  BuildContext context, {
  required String name,
  String? directory,
  required bool isDark,
  String initialTitle = '',
  bool showAxisLabel = false,
  String? note,
  FigureAddCallback? onAddToFigure,
}) {
  return showResponsiveSheet<FigureRequest>(
    context: context,
    builder: (context) => FigureSheet(
      name: name,
      directory: directory,
      isDark: isDark,
      initialTitle: initialTitle,
      showAxisLabel: showAxisLabel,
      note: note,
      onAddToFigure: onAddToFigure,
    ),
  );
}

/// Reports how a figure export went. Phones save without asking where, so a
/// saved figure can be shared from the message.
void showFigureExportResult(
  ScaffoldMessengerState? messenger,
  String path,
  String? error,
) {
  if (messenger == null) return;
  final bool canShare =
      error == null && runningPlatform == PlatformType.isMobile;
  messenger.showSnackBar(SnackBar(
    content: Text(error == null
        ? 'Exported ${p.basename(path)}'
        : 'Failed exporting: $error'),
    action: canShare
        ? SnackBarAction(
            label: 'Share',
            onPressed: () =>
                IOServices().shareFiles(messenger.context, [File(path)]),
          )
        : null,
  ));
}

/// Picks the figure format, width, colors, and titles, then where to save.
class FigureSheet extends StatefulWidget {
  const FigureSheet({
    super.key,
    required this.name,
    this.directory,
    this.isDark = false,
    this.initialTitle = '',
    this.showAxisLabel = false,
    this.note,
    this.pickLocation = pickFigureSaveLocation,
    this.onAddToFigure,
  });

  /// File name to suggest, without an extension.
  final String name;

  /// Folder to start saving in.
  final String? directory;

  /// Starts with dark colors, as the app shows.
  final bool isDark;

  final String initialTitle;

  /// Offers an axis title, for figures that draw their own axis.
  final bool showAxisLabel;

  /// Shown under the format, such as how the figure differs from the view.
  final String? note;

  /// Asks where to save; returns the path, or null.
  final Future<String?> Function({
    required String suggestedName,
    required FigureFormat format,
    String? directory,
  }) pickLocation;

  /// Adds the figure to the tray for composed figures; none hides the
  /// button.
  final FigureAddCallback? onAddToFigure;

  @override
  State<FigureSheet> createState() => _FigureSheetState();
}

class _FigureSheetState extends State<FigureSheet> {
  FigureFormat _format = FigureFormat.pdf;
  FigureWidth _width = FigureWidth.single;
  late FigureTheme _theme =
      widget.isDark ? FigureTheme.dark : FigureTheme.light;
  FigureResolution _resolution = FigureResolution.print;
  bool _isArchival = false;
  late final TextEditingController _title =
      TextEditingController(text: widget.initialTitle);
  final TextEditingController _axisLabel = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _axisLabel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SheetContent(
      title: 'Export figure',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (widget.onAddToFigure != null)
          OutlinedButton.icon(
            key: const ValueKey('figure-add'),
            icon: const Icon(Icons.dashboard_customize_outlined),
            label: const Text('Add to figure'),
            onPressed: _addToFigure,
          ),
        FilledButton.icon(
          icon: const Icon(Icons.ios_share_outlined),
          // Phones save beside the source without asking where.
          label: Text(
            runningPlatform == PlatformType.isMobile
                ? 'Export'
                : 'Choose file…',
          ),
          onPressed: _export,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: SeguiSpacing.xl,
        children: [
          DropdownButtonFormField<FigureFormat>(
            key: const ValueKey('figure-format'),
            isExpanded: true,
            initialValue: _format,
            decoration: InputDecoration(
              labelText: 'Format',
              helperText: _format == FigureFormat.typst
                  ? 'Source to edit and compile with Typst.'
                  : widget.note,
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
          DropdownButtonFormField<FigureWidth>(
            key: const ValueKey('figure-width'),
            isExpanded: true,
            initialValue: _width,
            decoration: const InputDecoration(labelText: 'Width'),
            items: [
              for (final FigureWidth width in FigureWidth.values)
                DropdownMenuItem(value: width, child: Text(width.label)),
            ],
            onChanged: (width) {
              if (width != null) setState(() => _width = width);
            },
          ),
          SheetSection(
            label: 'Colors',
            child: SegmentedButton<FigureTheme>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: FigureTheme.light, label: Text('Light')),
                ButtonSegment(value: FigureTheme.dark, label: Text('Dark')),
              ],
              selected: {_theme},
              onSelectionChanged: (value) =>
                  setState(() => _theme = value.first),
            ),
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
              key: const ValueKey('figure-archival'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Archival PDF'),
              subtitle: const Text('For long-term storage.'),
              value: _isArchival,
              onChanged: (value) => setState(() => _isArchival = value),
            ),
          TextField(
            key: const ValueKey('figure-title'),
            controller: _title,
            decoration: const InputDecoration(
              labelText: 'Title',
              helperText: 'Optional.',
            ),
          ),
          if (widget.showAxisLabel)
            TextField(
              key: const ValueKey('figure-axis-label'),
              controller: _axisLabel,
              decoration: const InputDecoration(
                labelText: 'Axis title',
                helperText: 'Optional. Shown under the axis.',
              ),
            ),
        ],
      ),
    );
  }

  void _addToFigure() {
    final FigureAddCallback? add = widget.onAddToFigure;
    Navigator.of(context).pop();
    add?.call(_title.text, widget.showAxisLabel ? _axisLabel.text : null);
  }

  Future<void> _export() async {
    final String? path = await widget.pickLocation(
      suggestedName: '${widget.name}.${figureFormatExtensions[_format]!}',
      format: _format,
      directory: widget.directory,
    );
    if (path == null || !mounted) return;
    Navigator.of(context).pop<FigureRequest>((
      path: path,
      options: FigureOptions(
        format: _format,
        theme: _theme,
        widthMm: _width.millimeters?.toDouble(),
        isArchival: _format == FigureFormat.pdf && _isArchival,
        pngScale: _resolution.scale,
      ),
      title: _title.text,
      axisLabel: widget.showAxisLabel ? _axisLabel.text : null,
    ));
  }
}
