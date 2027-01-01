/// Saves the open tree over its file or to a new one, in a dialog on larger
/// screens and a bottom sheet on phones.
library;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/viewers/tree/tree_sheets.dart';
import 'package:segui/services/viewers/tree_save.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

/// Shows the [TreeSaveSheet]. Returns where and how to save, or null when
/// closed without saving.
Future<TreeSaveRequest?> showTreeSaveSheet(
  BuildContext context, {
  required String path,
  required TreeSaveFormat sourceFormat,
  required List<TreeSaveFormat> formats,
  required int? treeCount,
}) {
  return showResponsiveSheet<TreeSaveRequest>(
    context: context,
    builder: (context) => TreeSaveSheet(
      path: path,
      sourceFormat: sourceFormat,
      formats: formats,
      treeCount: treeCount,
    ),
  );
}

/// Overwrite the file or save to a new one. Save to offers only [formats],
/// which hold the tree without losing parts of it, and for files with
/// several trees, all of them or the open one.
class TreeSaveSheet extends StatefulWidget {
  const TreeSaveSheet({
    super.key,
    required this.path,
    required this.sourceFormat,
    required this.formats,
    required this.treeCount,
    this.pickLocation = pickTreeSaveLocation,
  });

  /// The file the tree came from.
  final String path;
  final TreeSaveFormat sourceFormat;

  /// Formats the tree fits, the file's own first.
  final List<TreeSaveFormat> formats;

  /// Trees in the file, or null while counting.
  final int? treeCount;

  /// Asks where to save; returns the path, or null.
  final Future<String?> Function({
    required String suggestedName,
    required TreeSaveFormat format,
    String? directory,
  }) pickLocation;

  @override
  State<TreeSaveSheet> createState() => _TreeSaveSheetState();
}

class _TreeSaveSheetState extends State<TreeSaveSheet> {
  late bool _isOverwrite = _canOverwrite;
  late TreeSaveFormat _format = widget.formats.first;
  bool _allTrees = true;

  // The file keeps its format, so it can only be saved over when the tree
  // still fits it.
  bool get _canOverwrite => widget.formats.contains(widget.sourceFormat);

  bool get _hasMany => (widget.treeCount ?? 1) > 1;

  @override
  Widget build(BuildContext context) {
    final String fileName = p.basename(widget.path);
    return SheetContent(
      title: 'Save tree',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          icon: Icon(
            _isOverwrite ? Icons.save_outlined : Icons.drive_file_move_outlined,
          ),
          label: Text(_isOverwrite ? 'Save' : 'Choose file…'),
          onPressed: _isOverwrite ? _overwrite : _saveTo,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: SeguiSpacing.xl,
        children: [
          // Cards share one height, the tallest card's.
          IntrinsicHeight(
            child: Row(
              spacing: SeguiSpacing.sm,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Opacity(
                    opacity: _canOverwrite ? 1 : 0.5,
                    child: TreeSizePresetCard(
                      icon: Icons.save_outlined,
                      label: 'Overwrite',
                      description: !_canOverwrite
                          ? 'The tree no longer fits '
                              '${treeSaveFormatNames[widget.sourceFormat]}'
                          : _hasMany
                              ? 'Replace $fileName, keeping its other trees'
                              : 'Replace $fileName',
                      isSelected: _isOverwrite,
                      onTap: _canOverwrite
                          ? () => setState(() => _isOverwrite = true)
                          : () {},
                    ),
                  ),
                ),
                Expanded(
                  child: TreeSizePresetCard(
                    icon: Icons.drive_file_move_outlined,
                    label: 'Save to',
                    description: 'A new file, in a format you select',
                    isSelected: !_isOverwrite,
                    onTap: () => setState(() => _isOverwrite = false),
                  ),
                ),
              ],
            ),
          ),
          if (!_isOverwrite) ...[
            DropdownButtonFormField<TreeSaveFormat>(
              key: const ValueKey('tree-save-format'),
              isExpanded: true,
              initialValue: _format,
              decoration: InputDecoration(
                labelText: 'Format',
                helperText: widget.formats.length < treeSaveFormatNames.length
                    ? 'Only formats that keep every part of this tree.'
                    : null,
              ),
              items: [
                for (final TreeSaveFormat format in widget.formats)
                  DropdownMenuItem(
                    value: format,
                    child: Text(treeSaveFormatNames[format]!),
                  ),
              ],
              onChanged: (format) {
                if (format != null) setState(() => _format = format);
              },
            ),
            if (_hasMany)
              SheetSection(
                label: 'Trees',
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: true,
                      label: Text('All ${widget.treeCount} trees'),
                    ),
                    const ButtonSegment(
                      value: false,
                      label: Text('This tree only'),
                    ),
                  ],
                  selected: {_allTrees},
                  onSelectionChanged: (value) =>
                      setState(() => _allTrees = value.first),
                ),
              ),
          ],
        ],
      ),
    );
  }

  void _overwrite() {
    Navigator.of(context).pop<TreeSaveRequest>((
      path: widget.path,
      format: widget.sourceFormat,
      allTrees: true,
      isOverwrite: true,
    ));
  }

  Future<void> _saveTo() async {
    final String? path = await widget.pickLocation(
      suggestedName: treeSaveFileName(widget.path, _format),
      format: _format,
      directory: p.dirname(widget.path),
    );
    if (path == null || !mounted) return;
    Navigator.of(context).pop<TreeSaveRequest>((
      path: path,
      format: _format,
      allTrees: _hasMany && _allTrees,
      isOverwrite: p.equals(path, widget.path),
    ));
  }
}
