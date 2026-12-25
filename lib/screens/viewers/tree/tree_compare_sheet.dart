/// Picks a second tree to compare and an optional tip link table, in a
/// dialog on larger screens and a bottom sheet on phones.
library;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/services/io/drop.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';

/// Shows the [TreeCompareSheet]. Returns the files to compare, or null when
/// closed without comparing.
Future<TreeCompareFiles?> showTreeCompareSheet(BuildContext context) {
  return showResponsiveSheet<TreeCompareFiles>(
    context: context,
    builder: (context) => const TreeCompareSheet(),
  );
}

/// A required tree file and an optional tip link table, then Compare.
class TreeCompareSheet extends StatefulWidget {
  const TreeCompareSheet({
    super.key,
    this.pickTree = pickCompareTree,
    this.pickTable = pickTipLinks,
  });

  /// Opens the picker of the tree; returns its path, or null.
  final Future<String?> Function() pickTree;

  /// Opens the picker of the tip link table; returns its path, or null.
  final Future<String?> Function() pickTable;

  @override
  State<TreeCompareSheet> createState() => _TreeCompareSheetState();
}

class _TreeCompareSheetState extends State<TreeCompareSheet> {
  String? _tree;
  String? _tipLinks;

  @override
  Widget build(BuildContext context) {
    final String? tree = _tree;
    return SheetContent(
      title: 'Compare trees',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          icon: const Icon(SeguiIcons.treeCompareOutlined),
          label: const Text('Compare'),
          onPressed: tree == null
              ? null
              : () => Navigator.of(context).pop<TreeCompareFiles>(
                    (tree: tree, tipLinks: _tipLinks),
                  ),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: SeguiSpacing.xl,
        children: [
          SheetSection(
            label: 'Tree',
            child: TreeCompareFileField(
              path: tree,
              icon: SeguiIcons.treesOutlined,
              title: 'Choose a tree',
              hint: 'Newick or NEXUS tree to compare.',
              wrongType: 'Drop a tree file.',
              accepts: isCompareTreeFile,
              onPick: widget.pickTree,
              onChanged: (path) => setState(() => _tree = path),
            ),
          ),
          SheetSection(
            label: 'Tip links · optional',
            child: FieldWithHelper(
              helper: 'Leave empty to match tips by name.',
              child: TreeCompareFileField(
                path: _tipLinks,
                icon: Icons.table_chart_outlined,
                title: 'Choose a tip table',
                hint: 'CSV or TSV of matching tip names.',
                wrongType: 'Drop a CSV or TSV file.',
                accepts: isTipLinkFile,
                onPick: widget.pickTable,
                onChanged: (path) => setState(() => _tipLinks = path),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One file for a compare: a drop zone before it is chosen, then its name
/// with change and clear actions.
class TreeCompareFileField extends StatelessWidget {
  const TreeCompareFileField({
    super.key,
    required this.path,
    required this.icon,
    required this.title,
    required this.hint,
    required this.wrongType,
    required this.accepts,
    required this.onPick,
    required this.onChanged,
  });

  /// The chosen file, or null.
  final String? path;
  final IconData icon;
  final String title;
  final String hint;

  /// Note shown when a dropped file is not one [accepts] takes.
  final String wrongType;
  final bool Function(String path) accepts;

  /// Opens the file picker; returns the path, or null.
  final Future<String?> Function() onPick;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final String? path = this.path;
    return FileDropTarget(
      onDropped: (items) => _drop(context, items),
      builder: (context, isDragging, _) {
        if (path == null) {
          return PickerDropZone(
            compact: true,
            icon: icon,
            title: title,
            hint: isFileDropSupported ? '$hint Drop it here.' : hint,
            isDragging: isDragging,
            actions: [
              PickerAction(
                label: 'Choose file',
                icon: Icons.file_open_outlined,
                onSelected: _pick,
              ),
            ],
          );
        }
        return PickerSelectionCard(
          icon: icon,
          title: Text(p.basename(path)),
          subtitle: p.dirname(path),
          sheetTitle: title,
          isDragging: isDragging,
          actions: [
            PickerAction(
              label: 'Change file',
              icon: Icons.file_open_outlined,
              onSelected: _pick,
            ),
            PickerAction(
              label: 'Clear file',
              icon: Icons.clear_rounded,
              isDestructive: true,
              onSelected: () => onChanged(null),
            ),
          ],
        );
      },
    );
  }

  Future<void> _pick() async {
    final String? picked = await onPick();
    if (picked != null) onChanged(picked);
  }

  Future<void> _drop(BuildContext context, List<DropItem> items) async {
    final List<String> paths = await openDroppedItems(items);
    final String? match = paths.where(accepts).firstOrNull;
    if (match != null) {
      onChanged(match);
    } else if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        showSharedSnackBar(context, wrongType),
      );
    }
  }
}
