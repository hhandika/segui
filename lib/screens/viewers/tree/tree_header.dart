/// Tree viewer headers: the file title, find, and tree navigation.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';
import 'package:segui/screens/viewers/tree/tree_density_view.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';

/// Tips, rooting, and lengths of [summary] in one line.
String treeSummaryText(TreeSummary summary) {
  final List<String> parts = ['${treeCountFormat.format(summary.tips)} tips'];
  if (summary.rootedness != 'unknown') parts.add(summary.rootedness);
  if (summary.isRerooted) parts.add('rerooted');
  if (!summary.hasLengths) parts.add('no lengths');
  if (summary.isNetwork) parts.add('network');
  return parts.join(' · ');
}

/// Which tree is open, such as `Tree 2 of 12`, with `…` while counting.
String treePosition(int treeIndex, int? treeCount) {
  final String total =
      treeCount == null ? '…' : treeCountFormat.format(treeCount);
  return 'Tree ${treeCountFormat.format(treeIndex + 1)} of $total';
}

/// Whether a file with [treeCount] trees, or null while counting, has more
/// than one tree to step between.
bool treeHasMany(int? treeCount) => treeCount == null || treeCount > 1;

/// Label of the button that adds the tree to the composer, or updates the
/// panel it was opened from.
String treeComposerLabel(bool isEditingPanel) =>
    isEditingPanel ? 'Update panel' : 'Add to composer';

/// Icon of the button of [treeComposerLabel].
IconData treeComposerIcon(bool isEditingPanel) =>
    isEditingPanel ? Icons.sync_rounded : SeguiIcons.composerAddOutlined;

/// App bar title of the tree viewer: the file name, with the open tree
/// under it when [position] is given.
class TreeFileTitle extends StatelessWidget {
  const TreeFileTitle({super.key, required this.name, this.position});

  final String name;

  /// Which tree is open, such as `Tree 2 of 12`.
  final String? position;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? position = this.position;
    if (position == null) return Text(name);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(
          position,
          style: theme.textTheme.labelSmall!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Top row of the tree panel: the tree name and summary, the tree
/// navigator, and the tree or density switch, then the find field, save,
/// export, the tree list toggle, and the button that shows or hides the
/// display settings. Stays visible when the settings are hidden.
class TreeHeaderBar extends ConsumerWidget {
  const TreeHeaderBar({
    super.key,
    required this.fileName,
    required this.controller,
    required this.treeIndex,
    required this.treeCount,
    required this.onOpenTree,
    required this.findController,
    required this.findFocus,
    required this.matchCount,
    required this.onFind,
    required this.onFindNext,
    required this.onFindPrevious,
    this.showSidebar,
    this.onToggleSidebar,
    this.onSave,
    this.onExportFigure,
    this.onAddToComposer,
    this.isEditingPanel = false,
    this.isDensity = false,
    this.onDensity,
  });

  final String fileName;
  final TreeViewController controller;
  final int treeIndex;

  /// Trees in the file, or null while counting.
  final int? treeCount;
  final ValueChanged<int> onOpenTree;
  final TextEditingController findController;
  final FocusNode findFocus;

  /// Tips matching the find text, or null before a search.
  final int? matchCount;
  final ValueChanged<String> onFind;
  final VoidCallback onFindNext;
  final VoidCallback onFindPrevious;
  final bool? showSidebar;
  final VoidCallback? onToggleSidebar;

  /// Opens the save dialog, or null when the tree cannot be saved.
  final VoidCallback? onSave;

  /// Opens the figure export dialog, or null when it is not offered.
  final VoidCallback? onExportFigure;

  /// Adds the tree as shown to the composer, or null when not offered.
  final VoidCallback? onAddToComposer;

  /// Whether the tree was opened from a composer panel, which adding
  /// updates.
  final bool isEditingPanel;

  /// Whether every tree of the file shows at once.
  final bool isDensity;

  /// Switches the density tree on or off, or null to hide the switch.
  final ValueChanged<bool>? onDensity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final TreeSummary summary = controller.summary;
    final bool showSettings =
        ref.watch(treeViewStyleProvider.select((s) => s.showSettings));
    final bool hasMatches = (matchCount ?? 0) > 0;
    final VisualDensity density = controlDensity(context);
    // Controls of different heights share one center line, and find sits on
    // the right, as in the alignment viewer.
    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: SeguiSpacing.md,
            runSpacing: SeguiSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                summary.name ?? fileName,
                style: theme.textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                treeSummaryText(summary),
                style: theme.textTheme.labelSmall!.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (treeHasMany(treeCount) && !isDensity)
                TreeNavigator(
                  treeIndex: treeIndex,
                  treeCount: treeCount,
                  onOpenTree: onOpenTree,
                ),
              if (onDensity case final ValueChanged<bool> onDensity
                  when (treeCount ?? 0) > 1)
                TreeDensitySwitch(
                  isDensity: isDensity,
                  onChanged: onDensity,
                ),
            ],
          ),
        ),
        const SizedBox(width: SeguiSpacing.md),
        // Finding acts on one tree.
        if (!isDensity)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: SeguiTreeLayout.findFieldMin,
                child: TreeFindField(
                  controller: findController,
                  focusNode: findFocus,
                  matchCount: matchCount,
                  onFind: onFind,
                  onFindNext: onFindNext,
                  expand: true,
                  canClear: true,
                ),
              ),
              IconButton(
                tooltip: 'Previous match',
                visualDensity: density,
                icon: const Icon(Icons.keyboard_arrow_up_rounded),
                onPressed: hasMatches ? onFindPrevious : null,
              ),
              IconButton(
                tooltip: 'Next match',
                visualDensity: density,
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                onPressed: hasMatches ? onFindNext : null,
              ),
            ],
          ),
        if (!isDensity) const SizedBox(width: SeguiSpacing.md),
        // Saving acts on one tree.
        if (!isDensity) ...[
          if (onSave case final VoidCallback onSave)
            TreeSaveButton(controller: controller, onPressed: onSave),
          if (onExportFigure case final VoidCallback onExportFigure)
            IconButton(
              tooltip: 'Export figure',
              visualDensity: density,
              icon: const Icon(Icons.save_alt_rounded),
              onPressed: onExportFigure,
            ),
          if (onAddToComposer case final VoidCallback onAddToComposer)
            IconButton(
              key: const ValueKey('tree-add-to-composer'),
              tooltip: treeComposerLabel(isEditingPanel),
              visualDensity: density,
              icon: Icon(treeComposerIcon(isEditingPanel)),
              onPressed: onAddToComposer,
            ),
        ],
        if (onToggleSidebar != null)
          IconButton(
            tooltip: showSidebar! ? 'Hide tree list' : 'Show tree list',
            isSelected: showSidebar,
            visualDensity: density,
            // The outlined glyph draws thin and blurry on Windows; the
            // selected state shows as the filled button background.
            icon: const Icon(Icons.view_sidebar_rounded),
            onPressed: onToggleSidebar,
          ),
        ViewerSettingsToggle(
          isShown: showSettings,
          onPressed: ref.read(treeViewStyleProvider.notifier).toggleSettings,
        ),
      ],
    );
  }
}

/// Previous and next tree, with the current one of the file's trees.
class TreeNavigator extends StatelessWidget {
  const TreeNavigator({
    super.key,
    required this.treeIndex,
    required this.treeCount,
    required this.onOpenTree,
  });

  final int treeIndex;

  /// Trees in the file, or null while counting.
  final int? treeCount;
  final ValueChanged<int> onOpenTree;

  @override
  Widget build(BuildContext context) {
    final VisualDensity density = controlDensity(context);
    final int? count = treeCount;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Previous tree',
          visualDensity: density,
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: treeIndex > 0 ? () => onOpenTree(treeIndex - 1) : null,
        ),
        Text(treePosition(treeIndex, count)),
        IconButton(
          tooltip: 'Next tree',
          visualDensity: density,
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: count == null || treeIndex + 1 < count
              ? () => onOpenTree(treeIndex + 1)
              : null,
        ),
      ],
    );
  }
}

/// Finds tips by name, with the number of matches.
class TreeFindField extends StatelessWidget {
  const TreeFindField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.matchCount,
    required this.onFind,
    required this.onFindNext,
    this.expand = false,
    this.canClear = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// Tips matching the find text, or null before a search.
  final int? matchCount;
  final ValueChanged<String> onFind;
  final VoidCallback onFindNext;

  /// Whether the field fills the width it is given.
  final bool expand;

  /// Whether a clear button shows while there is text.
  final bool canClear;

  @override
  Widget build(BuildContext context) {
    final int? count = matchCount;
    final ThemeData theme = Theme.of(context);
    // On larger screens, as tall as the icon buttons beside it.
    final double? height = isPhoneScreen(context)
        ? null
        : SeguiControlSize.control + theme.visualDensity.baseSizeAdjustment.dy;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: expand ? double.infinity : SeguiTreeLayout.findFieldMax,
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        textAlignVertical: TextAlignVertical.center,
        style: theme.textTheme.bodyMedium,
        // The cursor spans the letters, not the whole line.
        cursorHeight: theme.textTheme.bodyLarge?.fontSize,
        decoration: InputDecoration(
          isDense: true,
          hintStyle: theme.textTheme.bodyMedium!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          constraints:
              height == null ? null : BoxConstraints.tightFor(height: height),
          hintText: 'Find tip',
          // Slim on phones, so it fits the header row beside icon buttons.
          contentPadding: const EdgeInsets.symmetric(
            horizontal: SeguiSpacing.sm,
            vertical: SeguiSpacing.xs,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: SeguiControlSize.iconSmall,
          ),
          // As tall as the field, so empty text centers like typed text.
          prefixIconConstraints: BoxConstraints(
            minWidth: SeguiControlSize.iconSmall + SeguiSpacing.xl,
            minHeight: height ?? SeguiControlSize.iconSmall,
          ),
          suffixText: count == null
              ? null
              : count == 0
                  ? 'None'
                  : treeCountFormat.format(count),
          suffixIcon: !canClear || controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  visualDensity: VisualDensity.compact,
                  iconSize: SeguiControlSize.iconSmall,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    controller.clear();
                    onFind('');
                    focusNode.requestFocus();
                  },
                ),
        ),
        onChanged: onFind,
        onSubmitted: (_) {
          onFindNext();
          focusNode.requestFocus();
        },
      ),
    );
  }
}

/// Phone header, like the alignment viewer's: find tips, then buttons
/// that open the tree list, selection, tree size, style, and display
/// settings as sheets,
/// and fold the overview away. Zoom sits in the status bar under the tree. While finding, the row holds the find field,
/// so the tree stays in view. The app bar names the file and tree.
class TreePhoneHeader extends ConsumerWidget {
  const TreePhoneHeader({
    super.key,
    required this.controller,
    required this.onShowTrees,
    required this.onShowSettings,
    required this.onShowSize,
    required this.onShowSelection,
    required this.isFinding,
    required this.onStartFind,
    required this.findController,
    required this.findFocus,
    required this.matchCount,
    required this.onFind,
    required this.onFindNext,
    required this.onFindPrevious,
    required this.onCloseFind,
    this.onSave,
    this.onExportFigure,
    this.onAddToComposer,
    this.isEditingPanel = false,
    this.isDensity = false,
    this.onDensity,
    this.onShowDensitySettings,
  });

  final TreeViewController controller;
  final VoidCallback onShowTrees;
  final VoidCallback onShowSettings;
  final VoidCallback onShowSize;
  final VoidCallback onShowSelection;

  /// Whether the row holds the find field in place of the controls.
  final bool isFinding;
  final VoidCallback onStartFind;
  final TextEditingController findController;
  final FocusNode findFocus;

  /// Tips matching the find text, or null before a search.
  final int? matchCount;
  final ValueChanged<String> onFind;
  final VoidCallback onFindNext;
  final VoidCallback onFindPrevious;
  final VoidCallback onCloseFind;

  /// Opens the save dialog, or null when the tree cannot be saved.
  final VoidCallback? onSave;

  /// Opens the figure export dialog, or null when it is not offered.
  final VoidCallback? onExportFigure;

  /// Adds the tree as shown to the composer, or null when not offered.
  final VoidCallback? onAddToComposer;

  /// Whether the tree was opened from a composer panel, which adding
  /// updates.
  final bool isEditingPanel;

  /// Whether every tree of the file shows at once.
  final bool isDensity;

  /// Switches the density tree on or off, or null to hide the switch.
  final ValueChanged<bool>? onDensity;

  /// Opens the density tree settings.
  final VoidCallback? onShowDensitySettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isFinding && !isDensity) {
      final bool hasMatches = (matchCount ?? 0) > 0;
      return Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: SeguiSpacing.sm),
              child: TreeFindField(
                controller: findController,
                focusNode: findFocus,
                matchCount: matchCount,
                onFind: onFind,
                onFindNext: onFindNext,
                expand: true,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Previous match',
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
            onPressed: hasMatches ? onFindPrevious : null,
          ),
          IconButton(
            tooltip: 'Next match',
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: hasMatches ? onFindNext : null,
          ),
          IconButton(
            tooltip: 'Close find',
            icon: const Icon(Icons.close_rounded),
            onPressed: onCloseFind,
          ),
        ],
      );
    }
    final bool showOverview =
        ref.watch(treeViewStyleProvider.select((s) => s.showSettings));
    final Widget? densitySwitch = onDensity == null
        ? null
        : TreeDensitySwitch(isDensity: isDensity, onChanged: onDensity!);
    if (isDensity) {
      return Row(
        children: [
          if (densitySwitch case final Widget densitySwitch) densitySwitch,
          const Spacer(),
          IconButton(
            tooltip: 'Trees and clades',
            icon: const Icon(Icons.view_agenda_outlined),
            onPressed: onShowTrees,
          ),
          IconButton(
            tooltip: 'Density settings',
            icon: const Icon(Icons.tune_rounded),
            onPressed: onShowDensitySettings,
          ),
        ],
      );
    }
    return Row(
      children: [
        IconButton(
          tooltip: 'Find tip',
          icon: const Icon(Icons.search_rounded),
          onPressed: onStartFind,
        ),
        // Narrow phones cannot fit every button at full size, so the group
        // shrinks a little instead of overflowing.
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Phones have room for one button, so save and export
                  // share it.
                  if ((onSave, onExportFigure)
                      case (
                        final VoidCallback onSave,
                        final VoidCallback onExport
                      ))
                    TreeSaveMenu(
                      controller: controller,
                      onSave: onSave,
                      onExportFigure: onExport,
                      onAddToComposer: onAddToComposer,
                      isEditingPanel: isEditingPanel,
                    )
                  else if (onSave case final VoidCallback onSave)
                    TreeSaveButton(controller: controller, onPressed: onSave),
                  IconButton(
                    tooltip: 'Trees and clades',
                    icon: const Icon(Icons.view_agenda_outlined),
                    onPressed: onShowTrees,
                  ),
                  IconButton(
                    tooltip: 'Selection',
                    icon: const Icon(Icons.ads_click_rounded),
                    onPressed: onShowSelection,
                  ),
                  IconButton(
                    tooltip: 'Tree size',
                    icon: const Icon(SeguiIcons.treeSizeOutlined),
                    onPressed: onShowSize,
                  ),
                  TreeStyleMenu.of(controller),
                  ReportSettingsButton(onPressed: onShowSettings),
                  ViewerFoldToggle(
                    isShown: showOverview,
                    onPressed:
                        ref.read(treeViewStyleProvider.notifier).toggleSettings,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Menu to save the tree or export it as a figure, with a dot while the
/// tree has unsaved changes.
class TreeSaveMenu extends StatelessWidget {
  const TreeSaveMenu({
    super.key,
    required this.controller,
    required this.onSave,
    required this.onExportFigure,
    this.onAddToComposer,
    this.isEditingPanel = false,
  });

  final TreeViewController controller;
  final VoidCallback onSave;
  final VoidCallback onExportFigure;
  final VoidCallback? onAddToComposer;
  final bool isEditingPanel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final bool hasChanges = controller.hasUnsavedChanges;
        return PopupMenuButton<VoidCallback>(
          tooltip: hasChanges
              ? 'Save or export · unsaved changes'
              : 'Save or export',
          icon: Badge(
            isLabelVisible: hasChanges,
            smallSize: SeguiSpacing.sm,
            child: const Icon(Icons.save_outlined),
          ),
          onSelected: (action) => action(),
          itemBuilder: (context) => [
            PopupMenuItem(
              value: onSave,
              child: const ListTile(
                leading: Icon(Icons.save_outlined),
                title: Text('Save tree'),
              ),
            ),
            PopupMenuItem(
              value: onExportFigure,
              child: const ListTile(
                leading: Icon(Icons.save_alt_rounded),
                title: Text('Export figure'),
              ),
            ),
            if (onAddToComposer case final VoidCallback onAddToComposer)
              PopupMenuItem(
                value: onAddToComposer,
                child: ListTile(
                  leading: Icon(treeComposerIcon(isEditingPanel)),
                  title: Text(treeComposerLabel(isEditingPanel)),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Saves the tree, with a dot while it has unsaved changes.
class TreeSaveButton extends StatelessWidget {
  const TreeSaveButton({
    super.key,
    required this.controller,
    required this.onPressed,
  });

  final TreeViewController controller;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final bool hasChanges = controller.hasUnsavedChanges;
        return IconButton(
          tooltip: hasChanges ? 'Save tree · unsaved changes' : 'Save tree',
          visualDensity: controlDensity(context),
          icon: Badge(
            isLabelVisible: hasChanges,
            smallSize: SeguiSpacing.sm,
            child: const Icon(Icons.save_outlined),
          ),
          onPressed: onPressed,
        );
      },
    );
  }
}
