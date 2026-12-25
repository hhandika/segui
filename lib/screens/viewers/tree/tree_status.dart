/// The tree list sidebar and the status bar under the tree.
library;

import 'package:material_ui/material_ui.dart';
import 'package:segui/services/keyboard.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/screens/viewers/tree/tree_timescale.dart';

/// Trees in the file and named clades.
class TreeSidebar extends StatefulWidget {
  const TreeSidebar({
    super.key,
    required this.controller,
    required this.treeIndex,
    required this.treeCount,
    required this.onOpenTree,
    this.width = SeguiTreeLayout.sidebar,
    this.onPicked,
  });

  final TreeViewController controller;
  final int treeIndex;
  final int? treeCount;
  final ValueChanged<int> onOpenTree;
  final double width;

  /// Called after a tree or clade is picked, such as to close a sheet.
  final VoidCallback? onPicked;

  @override
  State<TreeSidebar> createState() => _TreeSidebarState();
}

class _TreeSidebarState extends State<TreeSidebar> {
  late Future<List<TreeClade>> _clades = widget.controller.source.namedClades();
  late int _rootVersion = widget.controller.rootVersion;

  @override
  void didUpdateWidget(TreeSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Rooting renumbers nodes, so clades are read again.
    if (!identical(oldWidget.controller.source, widget.controller.source) ||
        widget.controller.rootVersion != _rootVersion) {
      _rootVersion = widget.controller.rootVersion;
      _clades = widget.controller.source.namedClades();
    }
  }

  @override
  Widget build(BuildContext context) {
    final int trees = widget.treeCount ?? widget.treeIndex + 1;
    return SizedBox(
      width: widget.width,
      child: DefaultTabController(
        length: 2,
        child: Column(
          children: [
            const TabBar(tabs: [Tab(text: 'Trees'), Tab(text: 'Clades')]),
            Expanded(
              child: TabBarView(
                children: [
                  ListView.builder(
                    itemCount: trees,
                    itemBuilder: (context, i) => ListTile(
                      dense: true,
                      selected: i == widget.treeIndex,
                      title: Text('Tree ${treeCountFormat.format(i + 1)}'),
                      onTap: () {
                        widget.onPicked?.call();
                        widget.onOpenTree(i);
                      },
                    ),
                  ),
                  FutureBuilder<List<TreeClade>>(
                    future: _clades,
                    builder: (context, snapshot) {
                      final List<TreeClade>? clades = snapshot.data;
                      if (clades == null) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (clades.isEmpty) {
                        return const Center(child: Text('No named clades'));
                      }
                      return ListView.builder(
                        itemCount: clades.length,
                        itemBuilder: (context, i) => ListTile(
                          dense: true,
                          selected: clades[i].node == widget.controller.cursor,
                          title: Text(
                            clades[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing:
                              Text(treeCountFormat.format(clades[i].tips)),
                          onTap: () {
                            widget.onPicked?.call();
                            widget.controller.goTo(clades[i].node);
                          },
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Details of the node at the cursor, with the selection actions and zoom
/// when the toolbar does not hold them.
class TreeStatusBar extends StatelessWidget {
  const TreeStatusBar({
    super.key,
    required this.controller,
    this.isTouch = false,
    this.showZoom = false,
    this.selection,
    this.actions,
    this.timescale,
  });

  /// The tree zoom acts on.
  final TreeViewController controller;

  /// Tree whose selection is described, such as the compared tree selected
  /// last; null uses [controller].
  final TreeViewController? selection;

  /// Actions on the selected branches, or null when the toolbar has them.
  final Widget? actions;

  final bool isTouch;

  /// Whether zoom sits here, as when the toolbar with it is hidden.
  final bool showZoom;

  /// The timescale drawn with the tree, to cite; null when none is.
  final TimescaleChart? timescale;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TreeViewController selection = this.selection ?? controller;
    final bool hasSelection =
        selection.isSelected && selection.cursorInfo != null;
    return Row(
      children: [
        Expanded(
          child: Text(
            // Without a selection, the hint shows how to select.
            selection.selectionCount > 1
                ? '${selection.selectionCount} selected · '
                    '${treeNodeStatus(selection.cursorInfo, isTouch: isTouch)}'
                : treeNodeStatus(
                    hasSelection ? selection.cursorInfo : null,
                    isTouch: isTouch,
                  ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // The selected node reads first; the hint stays muted.
            style: theme.textTheme.bodySmall!.copyWith(
              color: hasSelection
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        // Taps on the actions count as the tree's, so they keep the
        // selection.
        if (actions case final Widget actions when selection.isSelected)
          TapRegion(groupId: treeTapGroup, child: actions),
        // Without the toolbar, zoom sits under the tree, so it never
        // covers tip names. Phones fold it to one button, leaving the
        // status more room.
        if (showZoom && isTouch)
          TreeZoomToggle(controller: controller)
        else if (showZoom)
          TreeZoomControls(controller: controller),
        if (timescale case final TimescaleChart chart)
          TimescaleCitationButton(chart: chart),
      ],
    );
  }
}

/// Short name of the selected [info] for the toolbar: the tip's name, or
/// `Clade · 12 tips` or `Root · 40 tips`.
String treeSelectionLabel(TreeNodeInfo info) {
  if (info.isLeaf) {
    final String? label = info.label;
    return label == null || label.isEmpty ? 'Unnamed tip' : label;
  }
  final String kind = info.isRoot ? 'Root' : 'Clade';
  return '$kind · ${treeCountFormat.format(info.tips)} tips';
}

/// Name of the action that folds or unfolds the selection of [controller].
String treeFoldLabel(TreeViewController controller) {
  final String action = controller.isSelectionFolded ? 'Unfold' : 'Fold';
  return controller.selectionCount > 1
      ? '$action selected branches'
      : '$action selected branch';
}

/// Why the selection of [controller] cannot fold, or null when it can.
String? treeFoldReason(TreeViewController controller) {
  if (!controller.isSelected) return 'Select a branch first';
  return controller.canFoldSelection ? null : 'Tips have nothing to fold';
}

/// Status line for [info], such as `Clade · 12 tips · Support 98`.
String treeNodeStatus(TreeNodeInfo? info, {bool isTouch = false}) {
  final String hint = isTouch
      ? 'Tap to select · tap again to fold · hold for actions'
      : 'Click a node to select it, twice to fold a clade · '
          '${PlatformKeys.primaryLabel}+F finds tips';
  if (info == null) return hint;
  final List<String> parts = [];
  final String? label =
      info.label == null || info.label!.isEmpty ? null : info.label;
  if (info.isLeaf) {
    parts.add(label ?? 'Unnamed tip');
  } else {
    final String kind = info.isRoot ? 'Root' : 'Clade';
    // Numeric labels are support values, listed with the layers.
    parts.add(label != null && double.tryParse(label) == null
        ? '$kind $label'
        : kind);
    parts.add('${treeCountFormat.format(info.tips)} tips'
        '${info.isFolded ? ' (folded)' : ''}');
  }
  if (info.hybrid != null) parts.add('hybrid ${info.hybrid}');
  for (final TreeLayerValue value in info.values) {
    parts.add('${value.name} ${value.value}');
  }
  return parts.join(' · ');
}
