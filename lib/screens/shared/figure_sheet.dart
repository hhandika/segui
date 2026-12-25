/// Exports a tree or chart as a figure, in a dialog on larger screens and a
/// bottom sheet on phones.
library;

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/figure_background.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/phylopic/silhouette_image.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';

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
  Color? background,
  String initialTitle = '',
  bool showAxisLabel = false,
  String? note,
  FigureSize? size,
  String? credits,
  FigureAddCallback? onAddToFigure,
}) {
  return showResponsiveSheet<FigureRequest>(
    context: context,
    builder: (context) => FigureSheet(
      name: name,
      directory: directory,
      isDark: isDark,
      background: background,
      initialTitle: initialTitle,
      showAxisLabel: showAxisLabel,
      note: note,
      size: size,
      credits: credits,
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

/// Wait before an export shows its progress with a way to cancel it.
const Duration figureExportNoticeDelay = Duration(seconds: 1);

/// Runs [export], which returns the file written and its error. Shows the
/// export with Cancel when it takes long, then how it went.
Future<void> runFigureExport(
  ScaffoldMessengerState? messenger,
  String path,
  Future<({String path, String? error})> Function(int exportId) export, {
  FigureExportJob? job,
}) async {
  final FigureExportJob running = job ?? FigureExportJob();
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? notice;
  final Timer timer = Timer(figureExportNoticeDelay, () {
    notice = messenger?.showSnackBar(SnackBar(
      content: Text('Exporting ${p.basename(path)}…'),
      duration: const Duration(days: 1),
      action: SnackBarAction(label: 'Cancel', onPressed: running.cancel),
    ));
  });
  final ({String path, String? error})? result = await running.run(export);
  timer.cancel();
  notice?.close();
  if (result == null) {
    messenger?.showSnackBar(
      const SnackBar(content: Text(figureExportCancelled)),
    );
    return;
  }
  showFigureExportResult(messenger, result.path, result.error);
}

/// Picks the figure format, width, colors, and titles, then where to save.
class FigureSheet extends StatefulWidget {
  const FigureSheet({
    super.key,
    required this.name,
    this.directory,
    this.isDark = false,
    this.background,
    this.initialTitle = '',
    this.showAxisLabel = false,
    this.note,
    this.size,
    this.credits,
    this.pickLocation = pickFigureSaveLocation,
    this.onAddToFigure,
  });

  /// File name to suggest, without an extension.
  final String name;

  /// Folder to start saving in.
  final String? directory;

  /// Starts with dark colors, as the app shows.
  final bool isDark;

  /// Starts with this background, as the viewer shows; null starts with
  /// the light or dark one.
  final Color? background;

  final String initialTitle;

  /// Offers an axis title, for figures that draw their own axis.
  final bool showAxisLabel;

  /// Shown under the format, such as how the figure differs from the view.
  final String? note;

  /// Size of the figure fitted to its content, to keep PNGs within the size
  /// limits; null allows every resolution.
  final FigureSize? size;

  /// Credits of the silhouettes in the figure, to copy; null without any.
  final String? credits;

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
  FigureWidth _width = FigureWidth.fit;
  late FigureTheme _theme =
      widget.isDark ? FigureTheme.dark : FigureTheme.light;
  late Color? _background = widget.background;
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
    final _PngChoice png = _pngChoice();
    final String? limitError = widget.size?.limitError;
    final bool canExport =
        limitError == null && (_format != FigureFormat.png || png.canExport);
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
            icon: const Icon(SeguiIcons.composerAddOutlined),
            label: const Text('Add to composer'),
            onPressed: _addToFigure,
          ),
        FilledButton.icon(
          icon: const Icon(Icons.save_alt_rounded),
          // Phones save beside the source without asking where.
          label: Text(
            runningPlatform == PlatformType.isMobile
                ? 'Export'
                : 'Choose file…',
          ),
          onPressed: canExport ? _export : null,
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
              helperText: limitError ??
                  switch (_format) {
                    FigureFormat.typst =>
                      'Source to edit and compile with Typst.',
                    FigureFormat.png => png.helper ?? widget.note,
                    _ => widget.note,
                  },
              helperMaxLines: 3,
              helperStyle: limitError == null
                  ? null
                  : TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            items: [
              for (final FigureFormat format in FigureFormat.values)
                DropdownMenuItem(
                  value: format,
                  enabled: format != FigureFormat.png ||
                      png.canExport ||
                      _format == FigureFormat.png,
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // A custom background sets the colors itself.
                if (_background == null)
                  SegmentedButton<FigureTheme>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: FigureTheme.light,
                        label: Text('Light'),
                      ),
                      ButtonSegment(
                        value: FigureTheme.dark,
                        label: Text('Dark'),
                      ),
                    ],
                    selected: {_theme},
                    onSelectionChanged: (value) =>
                        setState(() => _theme = value.first),
                  ),
                FigureBackgroundSetting(
                  background: _background,
                  onChanged: (color) => setState(() => _background = color),
                ),
              ],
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
                      enabled: png.allowed.contains(resolution),
                    ),
                ],
                selected: {png.resolution},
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
          if (widget.credits case final String credits)
            FieldWithHelper(
              helper: credits,
              child: OutlinedButton.icon(
                key: const ValueKey('figure-copy-credits'),
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copy silhouette credits'),
                onPressed: () => copySilhouetteCredits(
                  ScaffoldMessenger.maybeOf(context),
                  credits,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // Resolutions that fit the size limits at the chosen width, and the one
  // to use: the chosen one, or the highest that fits.
  _PngChoice _pngChoice() {
    final FigureSize? size = widget.size;
    if (size == null) {
      return (
        allowed: FigureResolution.values,
        resolution: _resolution,
        canExport: true,
        helper: null,
      );
    }
    final ({double width, double height}) pt = figureSizeAt(
      _width,
      fitWidthPt: size.widthPt,
      heightPt: size.heightPt,
    );
    final List<FigureResolution> allowed =
        pngResolutionsFor(pt.width, pt.height);
    if (allowed.isEmpty) {
      return (
        allowed: allowed,
        resolution: _resolution,
        canExport: false,
        helper: 'Too large for PNG. Use PDF or SVG.',
      );
    }
    final FigureResolution resolution =
        allowed.contains(_resolution) ? _resolution : allowed.last;
    final PngSize px = pngSize(pt.width, pt.height, resolution);
    return (
      allowed: allowed,
      resolution: resolution,
      canExport: true,
      helper: '${formatCount(px.width)} × ${formatCount(px.height)} px',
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
        background: _background?.toARGB32(),
        widthMm: _width.millimeters?.toDouble(),
        isArchival: _format == FigureFormat.pdf && _isArchival,
        pngScale: _pngChoice().resolution.scale,
      ),
      title: _title.text,
      axisLabel: widget.showAxisLabel ? _axisLabel.text : null,
    ));
  }
}

typedef _PngChoice = ({
  List<FigureResolution> allowed,
  FigureResolution resolution,
  bool canExport,
  String? helper,
});
