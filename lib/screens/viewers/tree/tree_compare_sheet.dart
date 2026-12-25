/// Picks a second tree to compare and an optional tip link table, in a
/// dialog on larger screens and a bottom sheet on phones.
library;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/picker_widget.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/services/io/drop.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';

/// Shows the [TreeCompareSheet]. Returns the files to compare, or null when
/// closed without comparing. Trees in [viewerTrees] are listed to pick from,
/// after the file of the [open] tree when it has others.
Future<TreeCompareFiles?> showTreeCompareSheet(
  BuildContext context, {
  Future<List<String>>? viewerTrees,
  OpenTree? open,
}) {
  return showResponsiveSheet<TreeCompareFiles>(
    context: context,
    builder: (context) => TreeCompareSheet(
      viewerTrees: viewerTrees,
      open: open,
    ),
  );
}

/// A required tree file, which tree in it, and an optional tip link table,
/// then Compare.
class TreeCompareSheet extends StatefulWidget {
  const TreeCompareSheet({
    super.key,
    this.viewerTrees,
    this.open,
    this.pickTree = pickCompareTree,
    this.pickTable = pickTipLinks,
    this.countTrees = countCompareTrees,
  });

  /// Paths of the trees open in the file viewer, or null for none.
  final Future<List<String>>? viewerTrees;

  /// The tree to compare with, or null when it has no file.
  final OpenTree? open;

  /// Opens the picker of the tree; returns its path, or null.
  final Future<String?> Function() pickTree;

  /// Opens the picker of the tip link table; returns its path, or null.
  final Future<String?> Function() pickTable;

  /// Counts the trees in a file, or returns null when it cannot.
  final Future<int?> Function(String path) countTrees;

  @override
  State<TreeCompareSheet> createState() => _TreeCompareSheetState();
}

class _TreeCompareSheetState extends State<TreeCompareSheet> {
  String? _tree;
  String? _tipLinks;

  /// Trees in the chosen file, or null while counting or when unknown.
  int? _count;
  bool _isCounting = false;

  /// Zero-based tree in the file, or null while the number is not valid.
  int? _index = 0;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<String>>(
      future: widget.viewerTrees,
      builder: (context, snapshot) {
        final OpenTree? open = widget.open;
        final String? tree = _tree;
        final int? count = _count;
        final int? index = _index;
        final List<String> listed = [
          if (open != null && (open.count ?? 0) > 1) open.path,
          ...?snapshot.data,
        ];
        final bool isListed = listed.contains(tree);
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
              onPressed: tree == null || index == null
                  ? null
                  : () => Navigator.of(context).pop<TreeCompareFiles>(
                        (tree: tree, index: index, tipLinks: _tipLinks),
                      ),
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: SeguiSpacing.xl,
            children: [
              if (snapshot.connectionState == ConnectionState.waiting)
                const LinearProgressIndicator(),
              if (listed.isNotEmpty)
                SheetSection(
                  label: 'Open in the viewer',
                  child: TreeCompareViewerList(
                    paths: listed,
                    openPath: open?.path,
                    selected: isListed ? tree : null,
                    onSelected: _setTree,
                  ),
                ),
              SheetSection(
                label: listed.isEmpty ? 'Tree' : 'Another file',
                child: TreeCompareFileField(
                  // A tree picked in the list shows there.
                  path: isListed ? null : tree,
                  icon: SeguiIcons.treesOutlined,
                  title:
                      listed.isEmpty ? 'Choose a tree' : 'Choose another tree',
                  hint: 'Newick or NEXUS tree to compare.',
                  wrongType: 'Not a tree file',
                  accepts: isCompareTreeFile,
                  onPick: widget.pickTree,
                  onChanged: _setTree,
                ),
              ),
              if (_isCounting)
                const FieldHelperText(text: 'Counting trees…')
              else if (tree != null && count != null && count > 1)
                SheetSection(
                  label: 'Tree in the file',
                  child: TreeCompareNumberField(
                    key: ValueKey(tree),
                    count: count,
                    initialIndex: defaultCompareIndex(tree, count, open),
                    openIndex: _isOpenFile(tree) ? open?.index : null,
                    onChanged: (index) => setState(() => _index = index),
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
                    wrongType: 'Not a CSV or TSV file',
                    accepts: (path) async => isTipLinkFile(path),
                    onPick: widget.pickTable,
                    onChanged: (path) => setState(() => _tipLinks = path),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  bool _isOpenFile(String path) =>
      widget.open != null && p.equals(path, widget.open!.path);

  // Picks the file at [path], then counts its trees to choose among them.
  Future<void> _setTree(String? path) async {
    final int? known =
        path != null && _isOpenFile(path) ? widget.open?.count : null;
    setState(() {
      _tree = path;
      _count = known;
      _index = path == null ? 0 : defaultCompareIndex(path, known, widget.open);
      _isCounting = path != null && known == null;
    });
    if (path == null || known != null) return;
    final int? count = await widget.countTrees(path);
    // Another file may be picked meanwhile.
    if (!mounted || _tree != path) return;
    setState(() {
      _count = count;
      _index = defaultCompareIndex(path, count, widget.open);
      _isCounting = false;
    });
  }
}

/// Which tree of a file with [count] trees to compare: a number to type,
/// with buttons to step through them.
class TreeCompareNumberField extends StatefulWidget {
  const TreeCompareNumberField({
    super.key,
    required this.count,
    required this.initialIndex,
    required this.onChanged,
    this.openIndex,
  });

  final int count;

  /// Zero-based tree shown first.
  final int initialIndex;

  /// The tree already open from the same file, which cannot be picked.
  final int? openIndex;

  /// Called with the zero-based tree, or null while the text is not one.
  final ValueChanged<int?> onChanged;

  @override
  State<TreeCompareNumberField> createState() => _TreeCompareNumberFieldState();
}

class _TreeCompareNumberFieldState extends State<TreeCompareNumberField> {
  late final TextEditingController _text =
      TextEditingController(text: '${widget.initialIndex + 1}');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int? previous = _step(-1);
    final int? next = _step(1);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: SeguiSpacing.xs,
      children: [
        Expanded(
          child: TextField(
            controller: _text,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              isDense: true,
              suffixText: 'of ${treeCountFormat.format(widget.count)}',
              errorText: _error,
            ),
            onChanged: (_) => _changed(),
          ),
        ),
        IconButton(
          tooltip: 'Previous tree',
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: previous == null ? null : () => _set(previous),
        ),
        IconButton(
          tooltip: 'Next tree',
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: next == null ? null : () => _set(next),
        ),
      ],
    );
  }

  // The zero-based tree typed, or null when the file has no such tree.
  int? get _typed {
    final int? number = int.tryParse(_text.text);
    return number == null || number < 1 || number > widget.count
        ? null
        : number - 1;
  }

  String? get _error {
    final int? index = _typed;
    if (index == null) {
      return 'Enter 1 to ${treeCountFormat.format(widget.count)}';
    }
    return index == widget.openIndex ? 'Already open' : null;
  }

  // The nearest tree in [direction] that can be picked, or null.
  int? _step(int direction) {
    final int? typed = _typed;
    if (typed == null) return null;
    int index = typed + direction;
    if (index == widget.openIndex) index += direction;
    return index < 0 || index >= widget.count ? null : index;
  }

  void _set(int index) {
    _text.text = '${index + 1}';
    _changed();
  }

  void _changed() {
    setState(() {});
    widget.onChanged(_error == null ? _typed : null);
  }
}

/// Fewest trees that show a filter field above the list.
const int _filterMin = 8;

/// Tree files open in the viewer, by name, to pick one from.
class TreeCompareViewerList extends StatefulWidget {
  const TreeCompareViewerList({
    super.key,
    required this.paths,
    required this.selected,
    required this.onSelected,
    this.openPath,
  });

  final List<String> paths;

  /// The file of the open tree, marked as such in the list.
  final String? openPath;

  /// Path of the picked tree, or null.
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  State<TreeCompareViewerList> createState() => _TreeCompareViewerListState();
}

class _TreeCompareViewerListState extends State<TreeCompareViewerList> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final List<String> shown = [
      for (final String path in widget.paths)
        if (p.basename(path).toLowerCase().contains(_query)) path,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: SeguiSpacing.md,
      children: [
        if (widget.paths.length >= _filterMin)
          TextField(
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Filter by name',
            ),
            onChanged: (text) =>
                setState(() => _query = text.trim().toLowerCase()),
          ),
        if (shown.isEmpty)
          const Text('No matching files')
        else
          ConstrainedBox(
            constraints: const BoxConstraints(
              maxHeight: SeguiControlSize.compareListMax,
            ),
            // A Material, so the tiles' ink stays inside the list.
            child: Material(
              type: MaterialType.transparency,
              clipBehavior: Clip.hardEdge,
              child: RadioGroup<String>(
                groupValue: widget.selected,
                onChanged: widget.onSelected,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: shown.length,
                  itemBuilder: (context, index) => RadioListTile<String>(
                    value: shown[index],
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      p.basename(shown[index]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      shown[index] == widget.openPath
                          ? 'This file'
                          : p.dirname(shown[index]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// One file for a compare: a drop zone before it is chosen, then its name
/// with change and clear actions.
class TreeCompareFileField extends StatefulWidget {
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

  /// Error shown when a file is not one [accepts] takes.
  final String wrongType;
  final Future<bool> Function(String path) accepts;

  /// Opens the file picker; returns the path, or null.
  final Future<String?> Function() onPick;
  final ValueChanged<String?> onChanged;

  @override
  State<TreeCompareFileField> createState() => _TreeCompareFileFieldState();
}

class _TreeCompareFileFieldState extends State<TreeCompareFileField> {
  // Whether the last file picked or dropped was not taken.
  bool _isRefused = false;

  @override
  Widget build(BuildContext context) {
    final String? path = widget.path;
    final Widget field = FileDropTarget(
      onDropped: _drop,
      builder: (context, isDragging, _) {
        if (path == null) {
          return PickerDropZone(
            compact: true,
            icon: widget.icon,
            title: widget.title,
            hint: isFileDropSupported
                ? '${widget.hint} Drop it here.'
                : widget.hint,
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
          icon: widget.icon,
          title: Text(p.basename(path)),
          subtitle: p.dirname(path),
          sheetTitle: widget.title,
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
              onSelected: () => _change(null),
            ),
          ],
        );
      },
    );
    if (!_isRefused) return field;
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiFormLayout.helperGap,
      children: [
        field,
        Text(
          widget.wrongType,
          style: theme.textTheme.bodySmall!.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ],
    );
  }

  Future<void> _pick() async {
    final String? picked = await widget.onPick();
    if (picked != null) await _take([picked]);
  }

  Future<void> _drop(List<DropItem> items) async =>
      _take(await openDroppedItems(items));

  // Uses the first of [paths] the field accepts.
  Future<void> _take(List<String> paths) async {
    for (final String path in paths) {
      if (await widget.accepts(path)) {
        if (mounted) _change(path);
        return;
      }
    }
    if (mounted) setState(() => _isRefused = true);
  }

  void _change(String? path) {
    setState(() => _isRefused = false);
    widget.onChanged(path);
  }
}
