/// The panel between the toolbar and two compared trees: compare tools, and
/// the color and width of the lines between tips.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/color_picker.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_panels.dart';
import 'package:segui/services/colors.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Names of the ways lines are colored.
const Map<TreeLinkColorMode, String> treeLinkColorNames = {
  TreeLinkColorMode.plain: 'One color',
  TreeLinkColorMode.cladeMarks: 'Clade marks',
  TreeLinkColorMode.status: 'Moved tips',
};

/// Every compare tool, with the line settings in a second row, or beside
/// the tools where both fit. Phones open the line settings in a sheet.
class TreeCompareToolbar extends StatelessWidget {
  const TreeCompareToolbar({
    super.key,
    required this.compare,
    required this.onClose,
  });

  final TreeCompareController compare;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final bool isPhone = isPhoneScreen(context);
    return TapRegion(
      groupId: treeTapGroup,
      child: OutlinedPanel(
        padding: isPhone
            ? const EdgeInsets.fromLTRB(
                SeguiSpacing.sm,
                SeguiSpacing.xxs,
                SeguiSpacing.xxs,
                SeguiSpacing.xxs,
              )
            : const EdgeInsets.all(SeguiSpacing.lg),
        child: ListenableBuilder(
          listenable: compare,
          builder: (context, _) => LayoutBuilder(
            builder: (context, constraints) {
              // Conflicts draws no lines between tips.
              final bool hasLines =
                  compare.view == TreeCompareView.sideBySide && !isPhone;
              final bool isOneRow =
                  constraints.maxWidth >= SeguiTreeLayout.compareFull;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ViewerToolbar(
                          isSingleLine: true,
                          children: [
                            ..._tools(context, isPhone: isPhone),
                            if (hasLines && isOneRow) ..._lines(isFirst: false),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close comparison',
                        visualDensity: controlDensity(context),
                        icon: const Icon(Icons.close_rounded),
                        onPressed: onClose,
                      ),
                    ],
                  ),
                  if (hasLines && !isOneRow) ...[
                    const SizedBox(height: SeguiSpacing.md),
                    const Divider(height: SeguiStroke.thin),
                    const SizedBox(height: SeguiSpacing.md),
                    ViewerToolbar(
                      isSingleLine: true,
                      children: _lines(isFirst: true),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _tools(BuildContext context, {required bool isPhone}) {
    final bool isTangle = compare.view == TreeCompareView.sideBySide;
    final VisualDensity density = controlDensity(context);
    return [
      ViewerToolbarGroup(
        isFirst: true,
        child: SegmentedButton<TreeCompareView>(
          showSelectedIcon: false,
          style: ButtonStyle(visualDensity: density),
          segments: const [
            ButtonSegment(
              value: TreeCompareView.sideBySide,
              label: Text('Side by side'),
            ),
            ButtonSegment(
              value: TreeCompareView.conflicts,
              label: Text('Conflicts'),
            ),
          ],
          selected: {compare.view},
          onSelectionChanged: (value) => compare.setView(value.first),
        ),
      ),
      if (isTangle && isPhone)
        ViewerToolbarGroup(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.palette_outlined),
            label: const Text('Lines'),
            onPressed: compare.data == null
                ? null
                : () => showTreeLineSheet(context, compare),
          ),
        ),
      ViewerToolbarGroup(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: SeguiSpacing.sm,
          children: [
            if (isTangle)
              FilterChip(
                label: const Text('Untangle'),
                tooltip: 'Rotate clades to cross fewer lines',
                visualDensity: density,
                selected: compare.untangle,
                onSelected: compare.isBusy ? null : compare.setUntangle,
              ),
            if (isTangle)
              FilterChip(
                key: const ValueKey('tree-compare-scroll-together'),
                label: const Text('Scroll together'),
                tooltip: 'Scroll both trees as one',
                visualDensity: density,
                selected: compare.scrollTogether,
                onSelected: compare.setScrollTogether,
              ),
            FilterChip(
              key: const ValueKey('tree-compare-root-both'),
              label: const Text('Root both'),
              tooltip: 'Root both trees on the same branch',
              visualDensity: density,
              selected: compare.rootBoth,
              onSelected: compare.setRootBoth,
            ),
            if (isTangle)
              IconButton(
                tooltip: 'Swap sides',
                visualDensity: density,
                icon: const Icon(Icons.swap_horiz_rounded),
                onPressed: compare.isBusy ? null : compare.swapSides,
              ),
          ],
        ),
      ),
      ViewerToolbarGroup(child: TreeCompareSummary(compare: compare)),
    ];
  }

  // The line settings, after a divider unless [isFirst] in their row.
  List<Widget> _lines({required bool isFirst}) => [
        ViewerToolbarGroup(
          label: 'Lines',
          isFirst: isFirst,
          child: TreeLineTarget(compare: compare),
        ),
        ViewerToolbarGroup(
          label: 'Color',
          child: TreeLineColors(compare: compare),
        ),
        ViewerToolbarGroup(
          label: 'Width',
          child: TreeLineWidth(compare: compare),
        ),
        ViewerToolbarGroup(child: TreeLineReset(compare: compare)),
        ViewerToolbarGroup(
          label: 'Color all by',
          child: TreeLineColorBy(compare: compare),
        ),
      ];
}

/// Name of the second tree and how the trees differ, or why they could not
/// be compared.
class TreeCompareSummary extends StatelessWidget {
  const TreeCompareSummary({super.key, required this.compare});

  final TreeCompareController compare;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Text(
      '${compare.secondaryName} · ${compare.summary}',
      style: theme.textTheme.bodySmall?.copyWith(
        color: compare.error == null
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.error,
      ),
    );
  }
}

/// Opens the line settings of [compare] in a sheet, for phones.
Future<void> showTreeLineSheet(
  BuildContext context,
  TreeCompareController compare,
) {
  return showResponsiveSheet<void>(
    context: context,
    builder: (context) => SheetContent(
      title: 'Lines',
      hasDone: true,
      child: TreeLineSheet(compare: compare),
    ),
  );
}

/// The line settings, one above the other.
class TreeLineSheet extends StatelessWidget {
  const TreeLineSheet({super.key, required this.compare});

  final TreeCompareController compare;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: compare,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: SeguiSpacing.lg,
        children: [
          Row(
            children: [
              TreeLineTarget(compare: compare),
              const Spacer(),
              TreeLineReset(compare: compare),
            ],
          ),
          SheetSection(
            label: 'Width',
            child: TreeLineWidth(compare: compare),
          ),
          SheetSection(
            label: 'Color all by',
            child: TreeLineColorBy(compare: compare),
          ),
          SheetSection(
            label: 'Color',
            child: TreeLineColorPicker(compare: compare),
          ),
        ],
      ),
    );
  }
}

/// The lines the settings apply to, and a button that selects none.
class TreeLineTarget extends StatelessWidget {
  const TreeLineTarget({super.key, required this.compare});

  final TreeCompareController compare;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String label = _label;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // One width, so the controls after it stay in place.
        SizedBox(
          width: SeguiTreeLayout.selectionLabel,
          child: Tooltip(
            message: label,
            child: Text(
              label,
              key: const ValueKey('tree-line-target'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Deselect lines',
          visualDensity: controlDensity(context),
          iconSize: SeguiControlSize.iconSmall,
          icon: const Icon(Icons.close_rounded),
          onPressed: compare.hasLinkTarget ? compare.clearSelection : null,
        ),
      ],
    );
  }

  String get _label {
    if (!compare.hasLinkTarget) return 'All lines';
    final List<int> links = compare.styledLinks;
    if (links.length == 1) return compare.linkName(links.single);
    final String count = '${treeCountFormat.format(links.length)} lines';
    return compare.selectedLinks.isEmpty ? 'Clade · $count' : count;
  }
}

/// Colors of the chart palette for the target lines, and a menu of more.
class TreeLineColors extends ConsumerWidget {
  const TreeLineColors({super.key, required this.compare});

  final TreeCompareController compare;

  /// Colors shown before the menu.
  static const int _shown = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorChoices choices =
        ref.watch(colorChoicesProvider(Theme.of(context).brightness));
    final String paletteName = ref.watch(chartPaletteProvider);
    final PaletteChoice palette = choices.palettes.firstWhere(
      (p) => p.name == paletteName,
      orElse: () => choices.palettes.first,
    );
    final int? current = treeLineColor(context, compare);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: SeguiSpacing.sm,
      children: [
        for (final (int i, Color color) in palette.fills.take(_shown).indexed)
          ColorSwatchButton(
            key: ValueKey('tree-line-color-$i'),
            color: NamedColor(label: '${palette.label} ${i + 1}', color: color),
            isSelected: color.toARGB32() == current,
            size: SeguiControlSize.icon,
            onTap: () => compare.styleLinks(color: color.toARGB32()),
          ),
        MenuAnchor(
          menuChildren: [
            // Taps in the menu count as the tree's, so they keep the
            // selection.
            TapRegion(
              groupId: treeTapGroup,
              child: Container(
                width: SeguiTreeLayout.sizePanel,
                padding: const EdgeInsets.all(SeguiSpacing.lg),
                child: ListenableBuilder(
                  listenable: compare,
                  builder: (context, _) =>
                      TreeLineColorPicker(compare: compare),
                ),
              ),
            ),
          ],
          builder: (context, menu, _) => IconButton(
            tooltip: 'More colors',
            visualDensity: controlDensity(context),
            icon: const Icon(Icons.palette_outlined),
            onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
      ],
    );
  }
}

/// Every color for the target lines.
class TreeLineColorPicker extends StatelessWidget {
  const TreeLineColorPicker({super.key, required this.compare});

  final TreeCompareController compare;

  @override
  Widget build(BuildContext context) {
    final int? current = treeLineColor(context, compare);
    return SeguiColorPicker(
      keyPrefix: 'tree-line-picker',
      // Lines of several colors have none selected.
      selected: current == null ? Colors.transparent : Color(current),
      onChanged: (color) => compare.styleLinks(color: color.toARGB32()),
    );
  }
}

/// Width of the target lines, in whole pixels.
class TreeLineWidth extends StatelessWidget {
  const TreeLineWidth({super.key, required this.compare});

  final TreeCompareController compare;

  @override
  Widget build(BuildContext context) {
    final List<double> all = compare.linkWidths;
    final Set<double> widths = {
      if (compare.hasLinkTarget)
        for (final int i in compare.styledLinks) all[i]
      else
        compare.linkWidth,
    };
    final double? widest =
        widths.isEmpty ? null : widths.reduce((a, b) => a > b ? a : b);
    final VisualDensity density = controlDensity(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Thinner lines',
          visualDensity: density,
          icon: const Icon(Icons.remove_rounded),
          onPressed: widest == null || widest <= treeLinkWidthMin
              ? null
              : () => compare.styleLinks(width: widest - 1),
        ),
        SizedBox(
          width: SeguiControlSize.control,
          child: Text(
            widths.length == 1 ? '${widest!.toStringAsFixed(0)} px' : 'Mixed',
            key: const ValueKey('tree-line-width'),
            textAlign: TextAlign.center,
            maxLines: 1,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        IconButton(
          tooltip: 'Thicker lines',
          visualDensity: density,
          icon: const Icon(Icons.add_rounded),
          onPressed: widest == null || widest >= treeLinkWidthMax
              ? null
              : () => compare.styleLinks(width: widest + 1),
        ),
      ],
    );
  }
}

/// Gives the target lines the settings for all lines again, or resets every
/// line.
class TreeLineReset extends StatelessWidget {
  const TreeLineReset({super.key, required this.compare});

  final TreeCompareController compare;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      style: TextButton.styleFrom(visualDensity: controlDensity(context)),
      icon: const Icon(Icons.restart_alt_rounded),
      label: const Text('Reset'),
      onPressed: compare.canResetLinks ? compare.resetLinks : null,
    );
  }
}

/// How lines without their own color are colored.
class TreeLineColorBy extends StatelessWidget {
  const TreeLineColorBy({super.key, required this.compare});

  final TreeCompareController compare;

  @override
  Widget build(BuildContext context) {
    return TreeChoiceMenu<TreeLinkColorMode>(
      key: const ValueKey('tree-line-color-by'),
      value: compare.linkColorMode,
      choices: [
        for (final MapEntry<TreeLinkColorMode, String> mode
            in treeLinkColorNames.entries)
          (value: mode.key, label: mode.value, reason: null),
      ],
      onSelected: compare.setLinkColorMode,
    );
  }
}

/// Color the target lines of [compare] share, or null when they differ.
int? treeLineColor(BuildContext context, TreeCompareController compare) {
  final ThemeData theme = Theme.of(context);
  final int plain = theme.colorScheme.outline.toARGB32();
  if (!compare.hasLinkTarget) return compare.linkColor ?? plain;
  final List<int> all = compare.linkColors(
    plain: plain,
    moved: TreeCanvasStyle.of(theme).conflict.toARGB32(),
  );
  final Set<int> colors = {for (final int i in compare.styledLinks) all[i]};
  return colors.length == 1 ? colors.single : null;
}
