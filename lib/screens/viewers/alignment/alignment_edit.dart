/// Edit mode of the alignment viewer: the View | Edit switch, undo, redo,
/// and save, the edit actions, and the rename, save, and discard prompts.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/viewers/tree/tree_sheets.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/alignment_edit.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

final NumberFormat _countFormat = NumberFormat('#,###');

/// What the edit tools call back to.
class AlignmentEditActions {
  const AlignmentEditActions({
    required this.onDeleteRows,
    required this.onRename,
    required this.onMove,
    required this.onDeleteSites,
    required this.onTrimGaps,
    required this.onTrim,
    required this.onUndo,
    required this.onRedo,
    required this.onSave,
  });

  final VoidCallback onDeleteRows;
  final VoidCallback onRename;

  /// Moves the selected taxa up (-1) or down (+1).
  final ValueChanged<int> onMove;
  final VoidCallback onDeleteSites;
  final VoidCallback onTrimGaps;

  /// Opens or closes the trim panel.
  final VoidCallback onTrim;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onSave;
}

/// One button that switches between viewing and editing, showing the mode
/// it is in.
class AlignmentModeButton extends ConsumerWidget {
  const AlignmentModeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isEditing =
        ref.watch(alignmentViewSettingsProvider.select((s) => s.isEditing));
    return IconButton(
      tooltip:
          isEditing ? 'Editing · switch to view' : 'Viewing · switch to edit',
      isSelected: isEditing,
      visualDensity: controlDensity(context),
      icon: const Icon(Icons.visibility_outlined),
      selectedIcon: const Icon(Icons.edit_rounded),
      onPressed: () => ref
          .read(alignmentViewSettingsProvider.notifier)
          .setEditing(!isEditing),
    );
  }
}

/// Switches between looking at the alignment and editing it, as two
/// segments, for the phone settings sheet.
class AlignmentModeToggle extends ConsumerWidget {
  const AlignmentModeToggle({super.key, this.expand = false});

  /// Fills the width, as in the phone settings sheet.
  final bool expand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isEditing =
        ref.watch(alignmentViewSettingsProvider.select((s) => s.isEditing));
    final Widget toggle = SegmentedButton<bool>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(visualDensity: controlDensity(context)),
      segments: const [
        ButtonSegment(
          value: false,
          icon: Icon(Icons.visibility_outlined),
          label: Text('View'),
        ),
        ButtonSegment(
          value: true,
          icon: Icon(Icons.edit_outlined),
          label: Text('Edit'),
        ),
      ],
      selected: {isEditing},
      onSelectionChanged: (value) => ref
          .read(alignmentViewSettingsProvider.notifier)
          .setEditing(value.first),
    );
    return expand ? SizedBox(width: double.infinity, child: toggle) : toggle;
  }
}

/// Undo and redo.
class AlignmentEditHistoryButtons extends StatelessWidget {
  const AlignmentEditHistoryButtons({
    super.key,
    required this.data,
    required this.actions,
  });

  final AlignmentViewData data;
  final AlignmentEditActions actions;

  @override
  Widget build(BuildContext context) {
    final VisualDensity density = controlDensity(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Undo',
          visualDensity: density,
          icon: const Icon(Icons.undo_rounded),
          onPressed: data.canUndo ? actions.onUndo : null,
        ),
        IconButton(
          tooltip: 'Redo',
          visualDensity: density,
          icon: const Icon(Icons.redo_rounded),
          onPressed: data.canRedo ? actions.onRedo : null,
        ),
      ],
    );
  }
}

/// Saves the alignment, with a dot when there are unsaved edits.
class AlignmentSaveButton extends StatelessWidget {
  const AlignmentSaveButton({
    super.key,
    required this.isEdited,
    required this.onPressed,
  });

  final bool isEdited;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: isEdited ? 'Save alignment · unsaved changes' : 'Save alignment',
      visualDensity: controlDensity(context),
      icon: Badge(
        isLabelVisible: isEdited,
        smallSize: SeguiSpacing.sm,
        child: const Icon(Icons.save_outlined),
      ),
      onPressed: onPressed,
    );
  }
}

/// Delete, rename, and move the picked taxa.
class AlignmentTaxaEditButtons extends ConsumerWidget {
  const AlignmentTaxaEditButtons({super.key, required this.actions});

  final AlignmentEditActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int rows = ref.watch(
      alignmentRowSelectionProvider.select((s) => s.rows.length),
    );
    return _EditButtons(items: _taxaActions(actions, rows));
  }
}

/// Delete the picked sites, trim sites that are gaps in every taxon, or open
/// the trim panel.
class AlignmentSiteEditButtons extends ConsumerWidget {
  const AlignmentSiteEditButtons({super.key, required this.actions});

  final AlignmentEditActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int sites = ref.watch(
      alignmentSiteSelectionProvider.select((s) => s.count),
    );
    return _EditButtons(items: _siteActions(actions, sites));
  }
}

/// What is picked, or else what the last edit did, or how to pick.
class AlignmentEditNote extends ConsumerWidget {
  const AlignmentEditNote({super.key, this.note});

  /// What the last edit did, shown while nothing is picked.
  final ValueListenable<String?>? note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final int rows = ref.watch(alignmentRowSelectionProvider).rows.length;
    final int sites = ref.watch(alignmentSiteSelectionProvider).count;
    final String picked = [
      if (rows > 0) '${_countFormat.format(rows)} taxa',
      if (sites > 0) '${_countFormat.format(sites)} sites',
    ].join(' · ');
    final TextStyle style = theme.textTheme.labelMedium!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    const String hint = 'Select taxa by name, sites on the ruler';
    final ValueListenable<String?>? note = this.note;
    if (picked.isNotEmpty || note == null) {
      return Text(picked.isEmpty ? hint : picked, style: style);
    }
    return ValueListenableBuilder<String?>(
      valueListenable: note,
      builder: (context, note, _) => Text(note ?? hint, style: style),
    );
  }
}

/// Every edit action, one per line, for the phone edit sheet.
class AlignmentEditSheet extends ConsumerWidget {
  const AlignmentEditSheet({super.key, required this.actions, this.note});

  final AlignmentEditActions actions;
  final ValueListenable<String?>? note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int rows = ref.watch(alignmentRowSelectionProvider).rows.length;
    final int sites = ref.watch(alignmentSiteSelectionProvider).count;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AlignmentEditNote(note: note),
        for (final _EditAction item in [
          ..._taxaActions(actions, rows),
          ..._siteActions(actions, sites),
        ])
          ListTile(
            contentPadding: EdgeInsets.zero,
            enabled: item.onPressed != null,
            leading: Icon(item.icon),
            title: Text(item.label),
            onTap: item.onPressed == null
                ? null
                : () {
                    Navigator.of(context).pop();
                    item.onPressed!();
                  },
          ),
      ],
    );
  }
}

List<_EditAction> _taxaActions(AlignmentEditActions actions, int rows) => [
      _EditAction(
        icon: Icons.delete_outline_rounded,
        label: 'Delete taxa',
        onPressed: rows > 0 ? actions.onDeleteRows : null,
      ),
      _EditAction(
        icon: Icons.drive_file_rename_outline_rounded,
        label: 'Rename',
        onPressed: rows == 1 ? actions.onRename : null,
      ),
      _EditAction(
        icon: Icons.arrow_upward_rounded,
        label: 'Move up',
        onPressed: rows > 0 ? () => actions.onMove(-1) : null,
      ),
      _EditAction(
        icon: Icons.arrow_downward_rounded,
        label: 'Move down',
        onPressed: rows > 0 ? () => actions.onMove(1) : null,
      ),
    ];

List<_EditAction> _siteActions(AlignmentEditActions actions, int sites) => [
      _EditAction(
        icon: Icons.view_column_outlined,
        label: 'Delete sites',
        onPressed: sites > 0 ? actions.onDeleteSites : null,
      ),
      _EditAction(
        icon: Icons.compress_rounded,
        label: 'Trim gap-only sites',
        onPressed: actions.onTrimGaps,
      ),
      _EditAction(
        icon: Icons.content_cut_rounded,
        label: 'Trim by criteria',
        onPressed: actions.onTrim,
      ),
    ];

class _EditButtons extends StatelessWidget {
  const _EditButtons({required this.items});

  final List<_EditAction> items;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final _EditAction item in items)
          IconButton(
            tooltip: item.label,
            visualDensity: controlDensity(context),
            icon: Icon(item.icon),
            onPressed: item.onPressed,
          ),
      ],
    );
  }
}

class _EditAction {
  const _EditAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
}

/// Asks for a new name of a taxon. Pops the name, or null.
class AlignmentRenameSheet extends StatefulWidget {
  const AlignmentRenameSheet({super.key, required this.name});

  final String name;

  @override
  State<AlignmentRenameSheet> createState() => _AlignmentRenameSheetState();
}

class _AlignmentRenameSheetState extends State<AlignmentRenameSheet> {
  late final TextEditingController _text = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SheetContent(
      title: 'Rename taxon',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _text,
          builder: (context, value, _) => FilledButton(
            onPressed: value.text.trim().isEmpty ? null : _rename,
            child: const Text('Rename'),
          ),
        ),
      ],
      child: FieldWithHelper(
        helper: 'Save the alignment to keep it.',
        child: TextField(
          key: const ValueKey('alignment-rename'),
          controller: _text,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (_) => _rename(),
        ),
      ),
    );
  }

  void _rename() {
    final String name = _text.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(name);
  }
}

/// Shows the [AlignmentSaveSheet]. Returns where and how to save, or null
/// when closed without saving.
Future<AlignmentSaveRequest?> showAlignmentSaveSheet(
  BuildContext context, {
  required String path,
  required bool hasPartitions,
  required bool isEdited,
}) {
  return showResponsiveSheet<AlignmentSaveRequest>(
    context: context,
    builder: (context) => AlignmentSaveSheet(
      path: path,
      hasPartitions: hasPartitions,
      isEdited: isEdited,
    ),
  );
}

/// Overwrite the file or save to a new one in a picked format, with or
/// without partitions.
class AlignmentSaveSheet extends StatefulWidget {
  const AlignmentSaveSheet({
    super.key,
    required this.path,
    required this.hasPartitions,
    required this.isEdited,
    this.pickLocation = pickAlignmentSaveLocation,
  });

  /// The file the alignment came from.
  final String path;
  final bool hasPartitions;

  /// Whether there are edits to save over the file.
  final bool isEdited;

  /// Asks where to save; returns the path, or null.
  final Future<String?> Function({
    required String suggestedName,
    required AlignmentSaveFormat format,
    String? directory,
  }) pickLocation;

  @override
  State<AlignmentSaveSheet> createState() => _AlignmentSaveSheetState();
}

class _AlignmentSaveSheetState extends State<AlignmentSaveSheet> {
  late final AlignmentSaveFormat? _sourceFormat =
      alignmentSaveFormatOf(widget.path);
  late bool _isOverwrite = _canOverwrite;
  late AlignmentSaveFormat _format = _sourceFormat ?? AlignmentSaveFormat.fasta;
  bool _interleaved = false;
  late AlignmentSavePartitions _partitions = _defaultPartitions;

  bool get _canOverwrite => widget.isEdited && _sourceFormat != null;

  AlignmentSavePartitions get _defaultPartitions => !widget.hasPartitions
      ? AlignmentSavePartitions.none
      : _format == AlignmentSaveFormat.nexus
          ? AlignmentSavePartitions.embedded
          : AlignmentSavePartitions.raxml;

  @override
  Widget build(BuildContext context) {
    final String fileName = p.basename(widget.path);
    return SheetContent(
      title: 'Save alignment',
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
                      description: widget.isEdited
                          ? 'Replace $fileName'
                          : 'No changes to save',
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
            DropdownButtonFormField<AlignmentSaveFormat>(
              key: const ValueKey('alignment-save-format'),
              isExpanded: true,
              initialValue: _format,
              decoration: const InputDecoration(labelText: 'Format'),
              items: [
                for (final AlignmentSaveFormat format
                    in AlignmentSaveFormat.values)
                  DropdownMenuItem(value: format, child: Text(format.label)),
              ],
              onChanged: (format) {
                if (format == null) return;
                setState(() {
                  _format = format;
                  _partitions = _defaultPartitions;
                });
              },
            ),
            if (_format != AlignmentSaveFormat.fasta)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Interleaved'),
                value: _interleaved,
                onChanged: (value) => setState(() => _interleaved = value),
              ),
            if (widget.hasPartitions)
              DropdownButtonFormField<AlignmentSavePartitions>(
                key: const ValueKey('alignment-save-partitions'),
                isExpanded: true,
                initialValue: _partitions,
                decoration: const InputDecoration(labelText: 'Partitions'),
                items: [
                  for (final AlignmentSavePartitions option
                      in AlignmentSavePartitions.values)
                    if (option.fits(_format))
                      DropdownMenuItem(
                        value: option,
                        child: Text(option.label),
                      ),
                ],
                onChanged: (option) {
                  if (option != null) setState(() => _partitions = option);
                },
              ),
          ],
        ],
      ),
    );
  }

  void _overwrite() {
    Navigator.of(context).pop<AlignmentSaveRequest>((
      path: widget.path,
      format: _sourceFormat!,
      interleaved: false,
      partitions: AlignmentSavePartitions.none,
      isOverwrite: true,
    ));
  }

  Future<void> _saveTo() async {
    final String? path = await widget.pickLocation(
      suggestedName: alignmentSaveFileName(widget.path, _format),
      format: _format,
      directory: p.dirname(widget.path),
    );
    if (path == null || !mounted) return;
    final bool isOverwrite = p.equals(path, widget.path);
    if (isOverwrite && _format != _sourceFormat) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose another file name.')),
      );
      return;
    }
    Navigator.of(context).pop<AlignmentSaveRequest>((
      path: path,
      format: _format,
      interleaved: _interleaved && _format != AlignmentSaveFormat.fasta,
      partitions:
          widget.hasPartitions ? _partitions : AlignmentSavePartitions.none,
      isOverwrite: isOverwrite,
    ));
  }
}

/// What to do with unsaved edits before leaving them.
enum AlignmentDiscardChoice { save, discard }

/// Asks whether to save or discard unsaved edits. Pops a choice, or null to
/// keep editing.
class AlignmentDiscardDialog extends StatelessWidget {
  const AlignmentDiscardDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save changes?'),
      content: const Text('This alignment has unsaved edits.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.of(context).pop(AlignmentDiscardChoice.discard),
          child: const Text('Discard'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(AlignmentDiscardChoice.save),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
