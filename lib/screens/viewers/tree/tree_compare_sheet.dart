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
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';

/// Shows the [TreeCompareSheet]. Returns the files to compare, or null when
/// closed without comparing. Trees in [viewerTrees] are listed to pick from,
/// after the file of the [open] tree when it has others, and [recentTrees]
/// in a tab of their own.
Future<TreeCompareFiles?> showTreeCompareSheet(
  BuildContext context, {
  Future<List<String>>? viewerTrees,
  Future<List<String>>? recentTrees,
  OpenTree? open,
}) {
  return showResponsiveSheet<TreeCompareFiles>(
    context: context,
    builder: (context) => TreeCompareSheet(
      viewerTrees: viewerTrees,
      recentTrees: recentTrees,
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
    this.recentTrees,
    this.open,
    this.pickTree = pickCompareTree,
    this.pickTable = pickTipLinks,
    this.countTrees = countCompareTrees,
  });

  /// Paths of the trees open in the file viewer, or null for none.
  final Future<List<String>>? viewerTrees;

  /// Paths of the trees opened before, newest first, or null for none.
  final Future<List<String>>? recentTrees;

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

/// Where the second tree comes from.
enum TreeCompareTab {
  openFiles('Open files', 'Open', Icons.file_open_outlined),
  recent('Recent', 'Recent', Icons.history_rounded),
  disk('From disk', 'Disk', Icons.folder_outlined);

  const TreeCompareTab(this.label, this.shortLabel, this.icon);

  final String label;

  /// Label where all tabs share a phone's width.
  final String shortLabel;
  final IconData icon;
}

/// A file chosen in the compare sheet and which of its trees to compare.
@immutable
class TreeComparePick {
  const TreeComparePick({
    required this.path,
    required this.number,
    this.count,
    this.openIndex,
    this.isCounting = false,
  });

  final String path;

  /// One-based tree in the file, as typed.
  final String number;

  /// Trees in the file, or null while counting or when unknown.
  final int? count;

  /// The tree already open from the same file, which cannot be compared.
  final int? openIndex;
  final bool isCounting;

  /// Whether the file has several trees to choose among.
  bool get hasChoice => (count ?? 0) > 1;

  /// Zero-based tree typed, or null when the file has no such tree.
  int? get typedIndex {
    final int? typed = int.tryParse(number);
    if (typed == null || typed < 1) return null;
    return count != null && typed > count! ? null : typed - 1;
  }

  /// What is wrong with the number, or null.
  String? get error {
    if (!hasChoice) return null;
    final int? index = typedIndex;
    if (index == null) return 'Enter 1 to ${treeCountFormat.format(count)}';
    return index == openIndex ? 'Already open' : null;
  }

  /// Zero-based tree to compare, or null while the number is not valid.
  int? get index => error == null ? typedIndex : null;

  /// The nearest tree in [direction] that can be compared, or null.
  int? step(int direction) {
    final int? typed = typedIndex;
    if (typed == null) return null;
    int index = typed + direction;
    if (index == openIndex) index += direction;
    return index < 0 || index >= (count ?? 0) ? null : index;
  }

  TreeComparePick withNumber(String number) => TreeComparePick(
        path: path,
        number: number,
        count: count,
        openIndex: openIndex,
        isCounting: isCounting,
      );
}

class _TreeCompareSheetState extends State<TreeCompareSheet> {
  /// The tab chosen, or null for the default.
  TreeCompareTab? _source;

  /// The choice in each tab, kept when switching between them.
  final Map<TreeCompareTab, TreeComparePick> _picks = {};
  String? _tipLinks;
  bool _showsTipLinks = false;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<String>>(
      future: widget.viewerTrees,
      builder: (context, viewer) => FutureBuilder<List<String>>(
        future: widget.recentTrees,
        builder: (context, recent) => TreeCompareForm(
          open: widget.open,
          viewer: viewer,
          recent: recent,
          source: _source,
          picks: _picks,
          tipLinks: _tipLinks,
          showsTipLinks: _showsTipLinks,
          pickTree: widget.pickTree,
          pickTable: widget.pickTable,
          onSource: (source) => setState(() => _source = source),
          onTree: _setTree,
          onNumber: _setNumber,
          onTipLinks: (path) => setState(() => _tipLinks = path),
          onShowTipLinks: () => setState(() => _showsTipLinks = true),
        ),
      ),
    );
  }

  // Picks the file at [path], then counts its trees to choose among them.
  Future<void> _setTree(TreeCompareTab source, String? path) async {
    if (path == null) {
      setState(() => _picks.remove(source));
      return;
    }
    final OpenTree? open = widget.open;
    final bool isOpenFile = open != null && p.equals(path, open.path);
    final int? known = isOpenFile ? open.count : null;
    TreeComparePick pickOf(int? count, {bool isCounting = false}) =>
        TreeComparePick(
          path: path,
          number: '${defaultCompareIndex(path, count, open) + 1}',
          count: count,
          openIndex: isOpenFile ? open.index : null,
          isCounting: isCounting,
        );
    final TreeComparePick pick = pickOf(known, isCounting: known == null);
    setState(() => _picks[source] = pick);
    if (known != null) return;
    final int? count = await widget.countTrees(path);
    // Another file may be picked meanwhile.
    if (!mounted || !identical(_picks[source], pick)) return;
    setState(() => _picks[source] = pickOf(count));
  }

  void _setNumber(TreeCompareTab source, String number) {
    final TreeComparePick? pick = _picks[source];
    if (pick == null) return;
    setState(() => _picks[source] = pick.withNumber(number));
  }
}

/// Contents of the [TreeCompareSheet] once its lists are known: the tabs that
/// have trees, the list or file field of the chosen one, and the tip links.
class TreeCompareForm extends StatelessWidget {
  const TreeCompareForm({
    super.key,
    required this.open,
    required this.viewer,
    required this.recent,
    required this.source,
    required this.picks,
    required this.tipLinks,
    required this.showsTipLinks,
    required this.pickTree,
    required this.pickTable,
    required this.onSource,
    required this.onTree,
    required this.onNumber,
    required this.onTipLinks,
    required this.onShowTipLinks,
  });

  final OpenTree? open;

  /// Trees open in the file viewer, and those opened before.
  final AsyncSnapshot<List<String>> viewer;
  final AsyncSnapshot<List<String>> recent;

  /// The tab chosen, or null for the first.
  final TreeCompareTab? source;
  final Map<TreeCompareTab, TreeComparePick> picks;
  final String? tipLinks;
  final bool showsTipLinks;
  final Future<String?> Function() pickTree;
  final Future<String?> Function() pickTable;
  final ValueChanged<TreeCompareTab> onSource;
  final void Function(TreeCompareTab source, String? path) onTree;
  final void Function(TreeCompareTab source, String number) onNumber;
  final ValueChanged<String?> onTipLinks;
  final VoidCallback onShowTipLinks;

  @override
  Widget build(BuildContext context) {
    final OpenTree? open = this.open;
    final Map<TreeCompareTab, List<String>> lists = {
      TreeCompareTab.openFiles: [
        if (open != null && (open.count ?? 0) > 1) open.path,
        ...?viewer.data,
      ],
      TreeCompareTab.recent: recent.data ?? const [],
    };
    // Tabs without trees are left out, so the file field may be alone.
    final List<TreeCompareTab> tabs = [
      for (final TreeCompareTab tab in TreeCompareTab.values)
        if (tab == TreeCompareTab.disk ||
            _isListing(tab) ||
            lists[tab]!.isNotEmpty)
          tab,
    ];
    final TreeCompareTab source =
        tabs.contains(this.source) ? this.source! : tabs.first;
    final TreeComparePick? pick = picks[source];
    final int? index = pick?.index;
    final bool isPhone = isPhoneScreen(context);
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
          onPressed: pick == null || index == null
              ? null
              : () => Navigator.of(context).pop<TreeCompareFiles>(
                    (tree: pick.path, index: index, tipLinks: tipLinks),
                  ),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: SeguiSpacing.xl,
        children: [
          if (tabs.length > 1)
            SegmentedButton<TreeCompareTab>(
              showSelectedIcon: false,
              segments: [
                for (final TreeCompareTab tab in tabs)
                  ButtonSegment(
                    value: tab,
                    icon: Icon(tab.icon),
                    label: Text(
                      isPhone ? tab.shortLabel : tab.label,
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
              ],
              selected: {source},
              onSelectionChanged: (sources) => onSource(sources.first),
            ),
          if (source != TreeCompareTab.disk) ...[
            if (_isListing(source)) const LinearProgressIndicator(),
            if (lists[source]!.isNotEmpty)
              TreeCompareViewerList(
                key: ValueKey(source),
                paths: lists[source]!,
                open: open,
                pick: pick,
                onSelected: (path) => onTree(source, path),
                onNumber: (number) => onNumber(source, number),
              ),
          ] else ...[
            TreeCompareFileField(
              path: pick?.path,
              icon: SeguiIcons.treesOutlined,
              title: 'Choose a tree',
              hint: 'Newick or NEXUS tree to compare.',
              wrongType: 'Not a tree file',
              isCompact: false,
              accepts: isCompareTreeFile,
              onPick: pickTree,
              onChanged: (path) => onTree(source, path),
            ),
            if (pick != null && pick.isCounting)
              const FieldHelperText(text: 'Counting trees…')
            else if (pick != null && pick.hasChoice)
              SheetSection(
                label: 'Tree in the file',
                child: TreeCompareNumberField(
                  key: ValueKey(pick.path),
                  pick: pick,
                  onChanged: (number) => onNumber(source, number),
                ),
              ),
          ],
          if (showsTipLinks)
            SheetSection(
              label: 'Tip links · optional',
              child: FieldWithHelper(
                helper: 'Leave empty to match tips by name.',
                child: TreeCompareFileField(
                  path: tipLinks,
                  icon: Icons.table_chart_outlined,
                  title: 'Choose a tip table',
                  hint: 'CSV or TSV of matching tip names.',
                  wrongType: 'Not a CSV or TSV file',
                  accepts: (path) async => isTipLinkFile(path),
                  onPick: pickTable,
                  onChanged: onTipLinks,
                ),
              ),
            )
          else
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add tip links'),
                onPressed: onShowTipLinks,
              ),
            ),
        ],
      ),
    );
  }

  // Whether the trees of [tab] are still being listed.
  bool _isListing(TreeCompareTab tab) {
    return switch (tab) {
          TreeCompareTab.openFiles => viewer,
          TreeCompareTab.recent => recent,
          TreeCompareTab.disk => null,
        }
            ?.connectionState ==
        ConnectionState.waiting;
  }
}

/// Which tree of the picked file to compare: a number to type, with buttons
/// to step through the trees.
class TreeCompareNumberField extends StatefulWidget {
  const TreeCompareNumberField({
    super.key,
    required this.pick,
    required this.onChanged,
  });

  final TreeComparePick pick;

  /// Called with the number typed, valid or not.
  final ValueChanged<String> onChanged;

  @override
  State<TreeCompareNumberField> createState() => _TreeCompareNumberFieldState();
}

class _TreeCompareNumberFieldState extends State<TreeCompareNumberField> {
  late final TextEditingController _text =
      TextEditingController(text: widget.pick.number);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int? previous = widget.pick.step(-1);
    final int? next = widget.pick.step(1);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: _text,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              isDense: true,
              suffixText: 'of ${treeCountFormat.format(widget.pick.count)}',
              errorText: widget.pick.error,
            ),
            onChanged: widget.onChanged,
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

  void _set(int index) {
    _text.text = '${index + 1}';
    widget.onChanged(_text.text);
  }
}

/// Fewest trees that show a filter field above the list.
const int _filterMin = 8;

/// Tree files open in the viewer or opened before, by name, to pick one
/// from.
class TreeCompareViewerList extends StatefulWidget {
  const TreeCompareViewerList({
    super.key,
    required this.paths,
    required this.pick,
    required this.onSelected,
    required this.onNumber,
    this.open,
  });

  final List<String> paths;

  /// The open tree, whose file is marked as such in the list.
  final OpenTree? open;

  /// The picked file, or null.
  final TreeComparePick? pick;
  final ValueChanged<String?> onSelected;

  /// Called with the tree number typed for the picked file.
  final ValueChanged<String> onNumber;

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
                groupValue: widget.pick?.path,
                onChanged: widget.onSelected,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: shown.length,
                  itemBuilder: (context, index) {
                    final String path = shown[index];
                    return TreeCompareViewerTile(
                      key: ValueKey(path),
                      path: path,
                      detail: path == widget.open?.path
                          ? 'This file · '
                              '${treeCountFormat.format(widget.open?.count)} '
                              'trees'
                          : p.dirname(path),
                      pick: path == widget.pick?.path ? widget.pick : null,
                      onNumber: widget.onNumber,
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A file of the [TreeCompareViewerList]. Once picked, it also asks which
/// tree to compare when the file has several.
class TreeCompareViewerTile extends StatelessWidget {
  const TreeCompareViewerTile({
    super.key,
    required this.path,
    required this.detail,
    required this.pick,
    required this.onNumber,
  });

  final String path;

  /// Second line, such as the folder.
  final String detail;

  /// The choice in this file, or null when it is not picked.
  final TreeComparePick? pick;
  final ValueChanged<String> onNumber;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TreeComparePick? pick = this.pick;
    final Widget tile = RadioListTile<String>(
      value: path,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: SeguiSpacing.xs),
      title: Text(
        p.basename(path),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        pick != null && pick.isCounting ? 'Counting trees…' : detail,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final Widget? number = pick != null && pick.hasChoice
        ? TreeCompareNumberField(pick: pick, onChanged: onNumber)
        : null;
    return Material(
      color: pick == null ? Colors.transparent : colors.secondaryContainer,
      borderRadius: BorderRadius.circular(SeguiRadius.md),
      clipBehavior: Clip.antiAlias,
      child: number == null
          ? tile
          : isPhoneScreen(context)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    tile,
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                          SeguiSpacing.lg, 0, SeguiSpacing.xs, SeguiSpacing.md),
                      child: number,
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: tile),
                    SizedBox(
                      width: SeguiControlSize.compareNumber,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: SeguiSpacing.xs,
                        ),
                        child: number,
                      ),
                    ),
                  ],
                ),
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
    this.isCompact = true,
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

  /// Whether the drop zone is one row, as it always is on phones.
  final bool isCompact;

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
            compact: widget.isCompact,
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
