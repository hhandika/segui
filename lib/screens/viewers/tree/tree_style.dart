/// The tree style panel and its fields.
library;

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/figure_background.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/tree/tree_support.dart';
import 'package:segui/screens/viewers/tree/tree_timescale.dart';
import 'package:segui/screens/viewers/tree/tree_toolbar.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';

/// Groups of tree style settings, each its own toolbar button on larger
/// screens.
enum TreeStyleSection { labels, branches, support, legend, axis }

/// Opens every [TreeStylePanel] section in one sheet on phones, or shows
/// [TreeStyleButtons] on larger screens.
class TreeStyleMenu extends StatelessWidget {
  const TreeStyleMenu({
    super.key,
    required this.hasBars,
    this.hasAges = false,
    this.checkTipFormat,
    this.supportInfo,
    this.controller,
  });

  /// Whether the tree has intervals to draw as node bars.
  final bool hasBars;

  /// Whether the tree has node ages, for the geologic timescale.
  final bool hasAges;

  /// Returns the error of an invalid tip format, or null.
  final String? Function(TreeTipFormat format)? checkTipFormat;

  /// Support cutoffs of the open tree, for node symbol settings.
  final TreeSupportInfo Function(TreeSupportPreset? preset, [int? part])?
      supportInfo;

  /// The open tree, for collapsing weak branches.
  final TreeViewController? controller;

  /// Style menu for the tree of [controller].
  factory TreeStyleMenu.of(TreeViewController controller, {Key? key}) {
    final TreeSummary summary = controller.summary;
    return TreeStyleMenu(
      key: key,
      hasBars: summary.barLayers.isNotEmpty,
      hasAges: summary.hasHeights,
      checkTipFormat: controller.source.tipFormatError,
      supportInfo: controller.supportInfo,
      controller: controller,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!isPhoneScreen(context)) {
      return TreeStyleButtons(
        hasBars: hasBars,
        hasAges: hasAges,
        checkTipFormat: checkTipFormat,
        supportInfo: supportInfo,
        controller: controller,
      );
    }
    return IconButton(
      tooltip: 'Style',
      icon: const Icon(Icons.palette_outlined),
      onPressed: () => showResponsiveSheet<void>(
        context: context,
        builder: (context) => SheetContent(
          title: 'Style',
          hasDone: true,
          child: TreeStylePanel(
            hasBars: hasBars,
            hasAges: hasAges,
            checkTipFormat: checkTipFormat,
            supportInfo: supportInfo,
            controller: controller,
            isSheet: true,
          ),
        ),
      ),
    );
  }
}

/// One button per [TreeStyleSection], each opening a short panel of its
/// settings.
class TreeStyleButtons extends StatelessWidget {
  const TreeStyleButtons({
    super.key,
    required this.hasBars,
    this.hasAges = false,
    this.checkTipFormat,
    this.supportInfo,
    this.controller,
  });

  /// Whether the tree has intervals to draw as node bars.
  final bool hasBars;

  /// Whether the tree has node ages, for the geologic timescale.
  final bool hasAges;

  /// Returns the error of an invalid tip format, or null.
  final String? Function(TreeTipFormat format)? checkTipFormat;

  /// Support cutoffs of the open tree, for node symbol settings.
  final TreeSupportInfo Function(TreeSupportPreset? preset, [int? part])?
      supportInfo;

  /// The open tree, for collapsing weak branches.
  final TreeViewController? controller;

  /// Style buttons for the tree of [controller].
  factory TreeStyleButtons.of(TreeViewController controller, {Key? key}) {
    final TreeSummary summary = controller.summary;
    return TreeStyleButtons(
      key: key,
      hasBars: summary.barLayers.isNotEmpty,
      hasAges: summary.hasHeights,
      checkTipFormat: controller.source.tipFormatError,
      supportInfo: controller.supportInfo,
      controller: controller,
    );
  }

  static const Map<TreeStyleSection, ({String label, IconData icon})>
      _sections = {
    TreeStyleSection.labels: (
      label: 'Labels',
      icon: Icons.label_outline_rounded,
    ),
    TreeStyleSection.branches: (
      label: 'Branches',
      icon: Icons.line_weight_rounded,
    ),
    TreeStyleSection.support: (
      label: 'Support',
      icon: SeguiIcons.treeSupportOutlined,
    ),
    TreeStyleSection.legend: (
      label: 'Legend',
      icon: Icons.legend_toggle_rounded,
    ),
    TreeStyleSection.axis: (label: 'Axis', icon: Icons.straighten_rounded),
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final MapEntry<TreeStyleSection,
            ({String label, IconData icon})> entry in _sections.entries)
          if (entry.key != TreeStyleSection.support || supportInfo != null)
            TreeStylePopover(
              tooltip: entry.value.label,
              icon: entry.value.icon,
              child: TreeStylePanel(
                sections: [entry.key],
                hasBars: hasBars,
                hasAges: hasAges,
                checkTipFormat: checkTipFormat,
                supportInfo: supportInfo,
                controller: controller,
              ),
            ),
      ],
    );
  }
}

/// An icon button that opens [child] as a menu panel. Taps in the panel
/// count as the tree's, so styling keeps the selection.
class TreeStylePopover extends StatelessWidget {
  const TreeStylePopover({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.child,
  });

  final String tooltip;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: [TapRegion(groupId: treeTapGroup, child: child)],
      builder: (context, menu, _) => IconButton(
        tooltip: tooltip,
        visualDensity: controlDensity(context),
        icon: Icon(icon),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// Tree style settings by [TreeStyleSection]: labels and tip names,
/// branches and node bars, node support, and the axis.
class TreeStylePanel extends ConsumerWidget {
  const TreeStylePanel({
    super.key,
    required this.hasBars,
    this.hasAges = false,
    this.checkTipFormat,
    this.supportInfo,
    this.controller,
    this.isSheet = false,
    this.sections = TreeStyleSection.values,
  });

  /// Whether the panel fills a sheet rather than a menu.
  final bool isSheet;

  /// Sections to show, in order.
  final List<TreeStyleSection> sections;

  /// Whether the tree has intervals to draw as node bars.
  final bool hasBars;

  /// Whether the tree has node ages, for the geologic timescale.
  final bool hasAges;

  /// Returns the error of an invalid tip format, or null.
  final String? Function(TreeTipFormat format)? checkTipFormat;

  /// Support cutoffs of the open tree, for node symbol settings.
  final TreeSupportInfo Function(TreeSupportPreset? preset, [int? part])?
      supportInfo;

  /// The open tree, for collapsing weak branches.
  final TreeViewController? controller;

  static const Map<TreeBarColor, String> _barColors = {
    TreeBarColor.primary: 'Primary',
    TreeBarColor.secondary: 'Secondary',
    TreeBarColor.tertiary: 'Tertiary',
    TreeBarColor.error: 'Red',
    TreeBarColor.branch: 'Branch colors',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style =
        ref.watch(treeViewStyleProvider).forDated(controller?.isDated ?? false);
    final TreeViewStyleNotifier notifier =
        ref.read(treeViewStyleProvider.notifier);
    final List<TreeStyleSection> shown = [
      for (final TreeStyleSection section in sections)
        if (section != TreeStyleSection.support || supportInfo != null) section,
    ];
    return SizedBox(
      width: isSheet ? double.infinity : SeguiTreeLayout.stylePanel,
      child: Padding(
        padding: isSheet
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(
                horizontal: SeguiSpacing.lg,
                vertical: SeguiSpacing.sm,
              ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < shown.length; i++)
              ...switch (shown[i]) {
                TreeStyleSection.labels =>
                  _labels(context, style, notifier, isFirst: i == 0),
                TreeStyleSection.branches =>
                  _branches(context, style, notifier, isFirst: i == 0),
                TreeStyleSection.support => [
                    TreeSupportSettings(
                      supportInfo: supportInfo!,
                      controller: controller,
                      isFirst: i == 0,
                    ),
                  ],
                TreeStyleSection.legend => [TreeLegendPanel(isFirst: i == 0)],
                TreeStyleSection.axis =>
                  _axis(context, style, notifier, isFirst: i == 0),
              },
          ],
        ),
      ),
    );
  }

  // Tip names and branch labels, with tip name settings when shown.
  List<Widget> _labels(
    BuildContext context,
    TreeViewStyle style,
    TreeViewStyleNotifier notifier, {
    required bool isFirst,
  }) {
    final TextTheme text = Theme.of(context).textTheme;
    final TextStyle helper = text.bodySmall!.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return [
      ViewerSectionHeading('Labels', isFirst: isFirst),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text('Tip names', style: text.bodyMedium),
        value: style.showTipNames,
        onChanged: (v) => notifier.update(style.copyWith(showTipNames: v)),
      ),
      SwitchListTile(
        key: const ValueKey('tree-align-tips'),
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text('Align tips', style: text.bodyMedium),
        subtitle: Text('Dotted lines to names', style: helper),
        value: style.alignTips,
        onChanged: style.showTipNames
            ? (v) => notifier.update(style.copyWith(alignTips: v))
            : null,
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text('Branch labels', style: text.bodyMedium),
        subtitle: Text('Values on branches', style: helper),
        value: style.showBranchLabels,
        onChanged: (v) => notifier.update(style.copyWith(showBranchLabels: v)),
      ),
      TreeDecimalsField(
        label: 'Value decimals',
        value: style.labelDecimals,
        onChanged: (v) =>
            notifier.update(style.copyWith(labelDecimals: () => v)),
      ),
      if (controller case final TreeViewController tree)
        ListenableBuilder(
          listenable: tree,
          builder: (context, _) => tree.hasTipGroups
              ? SwitchListTile(
                  key: const ValueKey('tree-group-hide-switch'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('Hide shared text', style: text.bodyMedium),
                  subtitle:
                      Text('Grouped tips show only the rest', style: helper),
                  value: tree.tipGroupsHidden,
                  onChanged: (v) => tree.tipGroupsHidden = v,
                )
              : const SizedBox.shrink(),
        ),
      if (style.showTipNames)
        TreeTipNameSettings(
          style: style,
          notifier: notifier,
          check: checkTipFormat ?? (_) => null,
        ),
    ];
  }

  // Circular opening, branch thickness, selection, and node bars.
  List<Widget> _branches(
    BuildContext context,
    TreeViewStyle style,
    TreeViewStyleNotifier notifier, {
    required bool isFirst,
  }) {
    final TextTheme text = Theme.of(context).textTheme;
    return [
      ViewerSectionHeading('Branches', isFirst: isFirst),
      TreeStyleSlider(
        label: 'Thickness',
        value: style.branchWidth,
        min: 0.5,
        max: 4,
        divisions: 14,
        shown: style.branchWidth.toStringAsFixed(2),
        onChanged: (v) => notifier.update(style.copyWith(branchWidth: v)),
      ),
      if (style.shape == TreeViewShape.circular)
        TreeStyleSlider(
          label: 'Opening',
          value: style.openAngle,
          min: 30,
          max: 360,
          divisions: 11,
          shown: '${style.openAngle.round()}°',
          onChanged: (v) => notifier.update(style.copyWith(openAngle: v)),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text('Show selection', style: text.bodyMedium),
        subtitle: Text(
          'Off draws the selected node like the others.',
          style: text.bodySmall!.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        value: style.showSelection,
        onChanged: (v) => notifier.update(style.copyWith(showSelection: v)),
      ),
      FigureBackgroundSetting(
        keyPrefix: 'tree-background',
        background: style.background == null ? null : Color(style.background!),
        onChanged: (color) => notifier.update(
          style.copyWith(background: () => color?.toARGB32()),
        ),
      ),
      if (hasBars) ...[
        const ViewerSectionHeading('Node bars'),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            for (final MapEntry<TreeBarColor, String> color
                in _barColors.entries)
              ChoiceChip(
                label: Text(color.value),
                visualDensity: VisualDensity.compact,
                selected: style.barColor == color.key,
                onSelected: (_) =>
                    notifier.update(style.copyWith(barColor: color.key)),
              ),
          ],
        ),
        TreeStyleSlider(
          label: 'Opacity',
          value: style.barOpacity,
          min: 0.1,
          max: 1,
          divisions: 9,
          shown: '${(style.barOpacity * 100).round()}%',
          onChanged: (v) => notifier.update(style.copyWith(barOpacity: v)),
        ),
        TreeStyleSlider(
          label: 'Thickness',
          value: style.barThickness,
          min: 0.2,
          max: 1,
          divisions: 8,
          shown: '${(style.barThickness * 100).round()}%',
          onChanged: (v) => notifier.update(style.copyWith(barThickness: v)),
        ),
      ],
    ];
  }

  // Rulers, grid, scale bar, axis decimals, and the geologic timescale.
  List<Widget> _axis(
    BuildContext context,
    TreeViewStyle style,
    TreeViewStyleNotifier notifier, {
    required bool isFirst,
  }) {
    final TextTheme text = Theme.of(context).textTheme;
    return [
      ViewerSectionHeading('Axis', isFirst: isFirst),
      Wrap(
        spacing: SeguiSpacing.xs,
        runSpacing: SeguiSpacing.xs,
        children: [
          FilterChip(
            label: const Text('Top ruler'),
            visualDensity: VisualDensity.compact,
            selected: style.showTopRuler,
            onSelected: (v) => notifier.update(style.copyWith(showTopRuler: v)),
          ),
          FilterChip(
            label: const Text('Bottom ruler'),
            visualDensity: VisualDensity.compact,
            selected: style.showBottomRuler,
            onSelected: (v) =>
                notifier.update(style.copyWith(showBottomRuler: v)),
          ),
          FilterChip(
            label: const Text('Grid'),
            visualDensity: VisualDensity.compact,
            selected: style.showGrid,
            onSelected: (v) => notifier.update(style.copyWith(showGrid: v)),
          ),
          FilterChip(
            label: const Text('Scale bar'),
            visualDensity: VisualDensity.compact,
            selected: style.showScaleBar,
            onSelected: (v) => notifier.update(style.copyWith(showScaleBar: v)),
          ),
        ],
      ),
      TreeAxisUnitSetting(
        unit: style.axisUnit,
        onChanged: (v) => notifier.update(style.copyWith(axisUnit: v)),
      ),
      TreeDecimalsField(
        label: 'Axis decimals',
        value: style.axisDecimals,
        onChanged: (v) =>
            notifier.update(style.copyWith(axisDecimals: () => v)),
      ),
      if (style.showScaleBar) ...[
        const ViewerSectionHeading('Scale bar'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('End marks', style: text.bodyMedium),
          value: style.scaleBarEnds,
          onChanged: (v) => notifier.update(style.copyWith(scaleBarEnds: v)),
        ),
        TreeSegmentedSetting<TreeScaleBarLabel>(
          label: 'Length position',
          value: style.scaleBarLabel,
          choices: const {
            TreeScaleBarLabel.right: 'Right',
            TreeScaleBarLabel.above: 'Above',
            TreeScaleBarLabel.below: 'Below',
          },
          onSelected: (v) => notifier.update(style.copyWith(scaleBarLabel: v)),
        ),
        TreeSegmentedSetting<bool>(
          label: 'Place',
          value: style.scaleBarTop,
          choices: const {true: 'Top', false: 'Bottom'},
          onSelected: (v) => notifier.update(style.copyWith(scaleBarTop: v)),
        ),
        TreeSegmentedSetting<TreeScaleBarAlign>(
          label: 'Align',
          value: style.scaleBarAlign,
          choices: const {
            TreeScaleBarAlign.left: 'Left',
            TreeScaleBarAlign.center: 'Center',
            TreeScaleBarAlign.right: 'Right',
          },
          onSelected: (v) => notifier.update(style.copyWith(scaleBarAlign: v)),
        ),
        TreeScaleBarLengthField(
          value: style.scaleBarLength,
          onChanged: (v) =>
              notifier.update(style.copyWith(scaleBarLength: () => v)),
        ),
      ],
      if (hasAges) const TreeTimescaleSettings(),
    ];
  }
}

/// Common axis units, then Custom for any other text.
const List<String> treeAxisUnits = ['subs/site', 'Ma', 'years'];

/// Unit after the scale bar length and at the end of the rulers: none, a
/// common one, or custom text.
class TreeAxisUnitSetting extends StatefulWidget {
  const TreeAxisUnitSetting({
    super.key,
    required this.unit,
    required this.onChanged,
  });

  /// The unit set, or empty for none.
  final String unit;
  final ValueChanged<String> onChanged;

  @override
  State<TreeAxisUnitSetting> createState() => _TreeAxisUnitSettingState();
}

class _TreeAxisUnitSettingState extends State<TreeAxisUnitSetting> {
  // Custom stays picked while its text is still empty.
  late bool _isCustom =
      widget.unit.isNotEmpty && !treeAxisUnits.contains(widget.unit);

  @override
  Widget build(BuildContext context) {
    final String unit = widget.unit;
    return Padding(
      padding: const EdgeInsets.only(top: SeguiSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SeguiSpacing.xxs,
        children: [
          const TreeControlLabel('Units'),
          Wrap(
            spacing: SeguiSpacing.xs,
            runSpacing: SeguiSpacing.xs,
            children: [
              ChoiceChip(
                label: const Text('None'),
                visualDensity: VisualDensity.compact,
                selected: !_isCustom && unit.isEmpty,
                onSelected: (_) => _pick(''),
              ),
              for (final String preset in treeAxisUnits)
                ChoiceChip(
                  label: Text(preset),
                  visualDensity: VisualDensity.compact,
                  selected: !_isCustom && unit == preset,
                  onSelected: (_) => _pick(preset),
                ),
              ChoiceChip(
                label: const Text('Custom'),
                visualDensity: VisualDensity.compact,
                selected: _isCustom,
                onSelected: (_) => setState(() => _isCustom = true),
              ),
            ],
          ),
          if (_isCustom)
            TreeTipTextField(
              fieldKey: const ValueKey('tree-axis-unit'),
              label: 'Unit',
              value: unit,
              hint: 'Such as My',
              onChanged: widget.onChanged,
            ),
        ],
      ),
    );
  }

  void _pick(String unit) {
    setState(() => _isCustom = false);
    widget.onChanged(unit);
  }
}

/// A setting's name with a segmented button of its choices below.
class TreeSegmentedSetting<T> extends StatelessWidget {
  const TreeSegmentedSetting({
    super.key,
    required this.label,
    required this.value,
    required this.choices,
    required this.onSelected,
  });

  final String label;
  final T value;

  /// Choices and their names, in order.
  final Map<T, String> choices;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SeguiSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: SeguiSpacing.xxs,
        children: [
          TreeControlLabel(label),
          SegmentedButton<T>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              for (final MapEntry<T, String> choice in choices.entries)
                ButtonSegment(value: choice.key, label: Text(choice.value)),
            ],
            selected: {value},
            onSelectionChanged: (picked) => onSelected(picked.first),
          ),
        ],
      ),
    );
  }
}

/// Tip name size, weight, alignment, renaming, and italics.
class TreeTipNameSettings extends StatelessWidget {
  const TreeTipNameSettings({
    super.key,
    required this.style,
    required this.notifier,
    required this.check,
  });

  final TreeViewStyle style;
  final TreeViewStyleNotifier notifier;

  /// Error of a tip format, or null when it is valid.
  final String? Function(TreeTipFormat format) check;

  static const Map<TreeItalicRule, String> _italicRules = {
    TreeItalicRule.off: 'Off',
    TreeItalicRule.genusSpecies: 'Genus species',
    TreeItalicRule.withSubspecies: 'With subspecies',
    TreeItalicRule.firstWords: 'First words',
    TreeItalicRule.pattern: 'Custom',
  };

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double themeSize = text.bodySmall?.fontSize ?? 12;
    // Error of the italic pattern; renames fall back to plain text.
    final String? italicError = style.italicRule == TreeItalicRule.pattern
        ? check(style.copyWith(tipFind: '').tipFormat)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const ViewerSectionHeading('Tip names'),
        TreeStyleSlider(
          label: 'Size',
          value: style.tipFontSize ?? themeSize,
          min: treeTipFontMin,
          max: treeTipFontMax,
          divisions: (treeTipFontMax - treeTipFontMin).round(),
          shown: '${(style.tipFontSize ?? themeSize).round()}',
          // Rows grow to fit larger names.
          onChanged: (v) => notifier.update(style.copyWith(
            tipFontSize: () => v,
            rowHeight: math.max(style.rowHeight, v + SeguiSpacing.sm),
          )),
        ),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            FilterChip(
              label: const Text('Bold'),
              visualDensity: VisualDensity.compact,
              selected: style.boldTips,
              onSelected: (v) => notifier.update(style.copyWith(boldTips: v)),
            ),
            FilterChip(
              label: const Text('_ as space'),
              visualDensity: VisualDensity.compact,
              selected: style.tipSpaces,
              onSelected: (v) => notifier.update(style.copyWith(tipSpaces: v)),
            ),
          ],
        ),
        const SizedBox(height: SeguiSpacing.sm),
        TreeControlLabel('Italic'),
        const SizedBox(height: SeguiSpacing.xxs),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            for (final MapEntry<TreeItalicRule, String> rule
                in _italicRules.entries)
              ChoiceChip(
                label: Text(rule.value),
                visualDensity: VisualDensity.compact,
                selected: style.italicRule == rule.key,
                onSelected: (_) =>
                    notifier.update(style.copyWith(italicRule: rule.key)),
              ),
          ],
        ),
        if (style.italicRule == TreeItalicRule.firstWords)
          Row(
            children: [
              const Expanded(child: TreeControlLabel('Words')),
              IconButton(
                tooltip: 'Fewer words',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_rounded),
                onPressed: style.italicWords > 1
                    ? () => notifier.update(
                        style.copyWith(italicWords: style.italicWords - 1))
                    : null,
              ),
              SizedBox(
                width: SeguiSpacing.xxxl,
                child: Text(
                  '${style.italicWords}',
                  textAlign: TextAlign.center,
                  style: TreeStyleSlider.valueStyle(context),
                ),
              ),
              IconButton(
                tooltip: 'More words',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_rounded),
                onPressed: () => notifier
                    .update(style.copyWith(italicWords: style.italicWords + 1)),
              ),
            ],
          ),
        if (style.italicRule == TreeItalicRule.pattern)
          TreeTipTextField(
            fieldKey: const ValueKey('tree-italic-pattern'),
            label: 'Italic regex',
            value: style.italicPattern,
            errorText: italicError == null ? null : 'Invalid regex',
            onChanged: (v) => notifier.update(style.copyWith(italicPattern: v)),
          ),
        const ViewerSectionHeading(
          'Rename tips',
          description: 'Support plain text and Rust regex.',
          link: 'Rust regex',
          onLink: launchTreeRenameGuide,
        ),
        TreeTipRenameForm(style: style, notifier: notifier, check: check),
      ],
    );
  }
}

/// Find and Replace for tip names, applied with Rename. Find takes plain
/// text or a regex, as [withTipRename] reads it; Reset shows the names
/// from the file again.
class TreeTipRenameForm extends StatefulWidget {
  const TreeTipRenameForm({
    super.key,
    required this.style,
    required this.notifier,
    required this.check,
  });

  final TreeViewStyle style;
  final TreeViewStyleNotifier notifier;

  /// Error of a tip format, or null when it is valid.
  final String? Function(TreeTipFormat format) check;

  @override
  State<TreeTipRenameForm> createState() => _TreeTipRenameFormState();
}

class _TreeTipRenameFormState extends State<TreeTipRenameForm> {
  late final TextEditingController _find =
      TextEditingController(text: widget.style.tipFind);
  late final TextEditingController _replace =
      TextEditingController(text: widget.style.tipReplace);

  @override
  void didUpdateWidget(TreeTipRenameForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follows a rename set elsewhere, such as a reset of the style.
    final TreeViewStyle old = oldWidget.style;
    final TreeViewStyle now = widget.style;
    if (old.tipFind != now.tipFind) _find.text = now.tipFind;
    if (old.tipReplace != now.tipReplace) _replace.text = now.tipReplace;
  }

  @override
  void dispose() {
    _find.dispose();
    _replace.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle field = Theme.of(context).textTheme.bodySmall!;
    final bool isApplied = widget.style.tipFind.isNotEmpty;
    return ListenableBuilder(
      listenable: Listenable.merge([_find, _replace]),
      builder: (context, _) {
        final bool isChanged = _find.text != widget.style.tipFind ||
            _replace.text != widget.style.tipReplace;
        final bool canRename = _find.text.isNotEmpty && isChanged;
        return Padding(
          padding: const EdgeInsets.only(top: SeguiSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: SeguiSpacing.sm,
            children: [
              TextField(
                key: const ValueKey('tree-tip-find'),
                controller: _find,
                style: field,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Find',
                ),
                onSubmitted: (_) => canRename ? _rename() : null,
              ),
              TextField(
                key: const ValueKey('tree-tip-replace'),
                controller: _replace,
                style: field,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Replace',
                ),
                onSubmitted: (_) => canRename ? _rename() : null,
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: SeguiSpacing.sm,
                runSpacing: SeguiSpacing.xs,
                children: [
                  if (isApplied)
                    TextButton(
                      key: const ValueKey('tree-tip-reset'),
                      onPressed: _reset,
                      child: const Text('Reset'),
                    ),
                  FilledButton.tonal(
                    key: const ValueKey('tree-tip-rename'),
                    onPressed: canRename ? _rename : null,
                    child: const Text('Rename'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _rename() {
    widget.notifier.update(withTipRename(
      widget.style,
      _find.text,
      _replace.text,
      isValid: (format) => widget.check(format) == null,
    ));
  }

  void _reset() {
    _find.clear();
    _replace.clear();
    widget.notifier.update(widget.style.copyWith(tipFind: '', tipReplace: ''));
  }
}

/// A setting's name above or beside its control, a step below section
/// headings.
class TreeControlLabel extends StatelessWidget {
  const TreeControlLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(label, style: Theme.of(context).textTheme.bodyMedium);
  }
}

/// A named slider with its value after it, for style settings.
class TreeStyleSlider extends StatelessWidget {
  const TreeStyleSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.shown,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;

  /// The value as shown, such as `24°` or `50%`.
  final String shown;
  final ValueChanged<double> onChanged;

  /// Muted figures that line up, for setting values.
  static TextStyle valueStyle(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.textTheme.labelMedium!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: SeguiTreeLayout.styleLabel,
          child: TreeControlLabel(label),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: shown,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: SeguiSpacing.xxxl,
          child: Text(shown, style: valueStyle(context)),
        ),
      ],
    );
  }
}

/// A labeled text field for tip name settings, following changes made
/// elsewhere without fighting typing.
class TreeTipTextField extends StatefulWidget {
  const TreeTipTextField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.fieldKey,
    this.hint,
    this.errorText,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final Key? fieldKey;
  final String? hint;
  final String? errorText;

  @override
  State<TreeTipTextField> createState() => _TreeTipTextFieldState();
}

class _TreeTipTextFieldState extends State<TreeTipTextField> {
  late final TextEditingController _text =
      TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(TreeTipTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _text.text) _text.text = widget.value;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: SeguiSpacing.sm),
      child: TextField(
        key: widget.fieldKey,
        controller: _text,
        style: Theme.of(context).textTheme.bodySmall,
        decoration: InputDecoration(
          isDense: true,
          labelText: widget.label,
          hintText: widget.hint,
          errorText: widget.errorText,
          suffixIcon: widget.value.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    _text.clear();
                    widget.onChanged('');
                  },
                ),
        ),
        onChanged: widget.onChanged,
      ),
    );
  }
}

/// Steps decimals from Auto through 0 to [treeDecimalsMax].
class TreeDecimalsField extends StatelessWidget {
  const TreeDecimalsField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;

  /// Decimals, or null for Auto.
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final int? current = value;
    return Row(
      children: [
        Expanded(child: Text(label, style: text.bodySmall)),
        IconButton(
          tooltip: 'Fewer $label',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove_rounded),
          // Below 0 is Auto.
          onPressed: current == null
              ? null
              : () => onChanged(current == 0 ? null : current - 1),
        ),
        SizedBox(
          width: SeguiSpacing.xxxl,
          child: Text(
            current == null ? 'Auto' : '$current',
            textAlign: TextAlign.center,
            style: text.labelMedium,
          ),
        ),
        IconButton(
          tooltip: 'More $label',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add_rounded),
          onPressed: current != null && current >= treeDecimalsMax
              ? null
              : () => onChanged(current == null ? 0 : current + 1),
        ),
      ],
    );
  }
}

/// Scale bar length in tree units, or empty for a round one picked from the
/// zoom.
class TreeScaleBarLengthField extends StatefulWidget {
  const TreeScaleBarLengthField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  /// The length set, or null for Auto.
  final double? value;
  final ValueChanged<double?> onChanged;

  @override
  State<TreeScaleBarLengthField> createState() =>
      _TreeScaleBarLengthFieldState();
}

class _TreeScaleBarLengthFieldState extends State<TreeScaleBarLengthField> {
  late final TextEditingController _text =
      TextEditingController(text: _format(widget.value));

  static String _format(double? value) => value == null ? '' : '$value';

  @override
  void didUpdateWidget(TreeScaleBarLengthField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follow changes made elsewhere, such as Auto, without fighting typing.
    if (widget.value != double.tryParse(_text.text.trim())) {
      _text.text = _format(widget.value);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double? parsed = double.tryParse(_text.text.trim());
    final bool isInvalid =
        _text.text.trim().isNotEmpty && (parsed == null || parsed <= 0);
    return Padding(
      padding: const EdgeInsets.only(top: SeguiSpacing.sm),
      child: Row(
        children: [
          Expanded(child: Text('Length', style: text.bodySmall)),
          SizedBox(
            width: SeguiTreeLayout.styleLengthField,
            child: TextField(
              key: const ValueKey('tree-scale-bar-length'),
              controller: _text,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Auto',
                errorText: isInvalid ? 'Above 0' : null,
              ),
              onChanged: (value) {
                setState(() {});
                final double? length = double.tryParse(value.trim());
                if (value.trim().isEmpty) {
                  widget.onChanged(null);
                } else if (length != null && length > 0) {
                  widget.onChanged(length);
                }
              },
            ),
          ),
          IconButton(
            tooltip: 'Auto length',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.restart_alt_rounded),
            onPressed: widget.value == null
                ? null
                : () {
                    _text.clear();
                    widget.onChanged(null);
                  },
          ),
        ],
      ),
    );
  }
}
