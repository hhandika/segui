import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/settings/color_previews.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_style.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Names of the support cutoff presets, in menu order.
const Map<TreeSupportPreset, String> treeSupportPresets = {
  TreeSupportPreset.bootstrap: 'Bootstrap',
  TreeSupportPreset.ufBoot: 'UFboot',
  TreeSupportPreset.posterior: 'Posterior',
  TreeSupportPreset.alrtUfBoot: 'SH-aLRT + UFboot',
  TreeSupportPreset.custom: 'Custom',
};

const Map<TreeNodeShape, String> _shapes = {
  TreeNodeShape.circle: 'Circle',
  TreeNodeShape.square: 'Square',
  TreeNodeShape.diamond: 'Diamond',
  TreeNodeShape.triangle: 'Triangle',
};

const Map<TreeLegendCorner, String> _corners = {
  TreeLegendCorner.bottomLeft: 'Bottom left',
  TreeLegendCorner.bottomRight: 'Bottom right',
  TreeLegendCorner.topLeft: 'Top left',
  TreeLegendCorner.topRight: 'Top right',
};

/// Name of a support source from [TreeSource.supportSources]: `Auto`,
/// `Node label`, or a value key such as IQ-TREE `label` as written.
String treeSupportSourceName(String source) => switch (source) {
      'auto' => 'Auto',
      'node-label' => 'Node label',
      _ => source,
    };

/// Node support symbols in the tree style panel.
class TreeSupportSettings extends ConsumerWidget {
  const TreeSupportSettings({
    super.key,
    required this.supportInfo,
    this.controller,
    this.isFirst = false,
  });

  /// Cutoffs and legend text for a preset, with custom cutoffs on value
  /// `part`, from the open tree.
  final TreeSupportInfo Function(TreeSupportPreset? preset, [int? part])
      supportInfo;

  /// The open tree, for collapsing weak branches.
  final TreeViewController? controller;

  /// Whether the heading tops its panel, without a divider above.
  final bool isFirst;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final TreeViewStyleNotifier notifier =
        ref.read(treeViewStyleProvider.notifier);
    final TextTheme text = Theme.of(context).textTheme;
    final TreeSupportInfo info = supportInfo(style.supportPreset);
    final TreeSupportPreset? preset = style.supportPreset;
    // Steps that suit percentages or values from 0 to 1.
    final double step = info.isFraction ? 0.05 : 5;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ViewerSectionHeading('Node support', isFirst: isFirst),
        if (controller case final TreeViewController tree
            when tree.supportSources.length > 1)
          Row(
            children: [
              Expanded(child: Text('Support from', style: text.bodyMedium)),
              DropdownButton<String>(
                key: const ValueKey('tree-support-source'),
                isDense: true,
                underline: const SizedBox.shrink(),
                padding: dropdownPadding,
                value: tree.supportSources.contains(tree.supportSource)
                    ? tree.supportSource
                    : 'auto',
                items: [
                  for (final String source in tree.supportSources)
                    DropdownMenuItem(
                      value: source,
                      child: Text(treeSupportSourceName(source)),
                    ),
                ],
                onChanged: (source) {
                  if (source == null) return;
                  notifier.update(
                    style.copyWith(
                      supportSource: () => source == 'auto' ? null : source,
                      // Cutoffs and the value read start over on new values.
                      supportPart: () => null,
                    ),
                  );
                },
              ),
            ],
          ),
        if (info.hasSupport) ...[
          SwitchListTile(
            key: const ValueKey('tree-support-symbols'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text('Show symbols', style: text.bodyMedium),
            subtitle: Text(
              'Filled for strong, open for weak support.',
              style: text.bodySmall!.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            value: preset != null,
            onChanged: (v) => notifier.update(
              style.copyWith(
                supportPreset: () => v ? TreeSupportPreset.bootstrap : null,
              ),
            ),
          ),
          if (preset != null) ...[
            Wrap(
              spacing: SeguiSpacing.xs,
              runSpacing: SeguiSpacing.xs,
              children: [
                for (final MapEntry<TreeSupportPreset, String> entry
                    in treeSupportPresets.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    visualDensity: VisualDensity.compact,
                    selected: preset == entry.key,
                    onSelected: (_) {
                      // Custom cutoffs start from the ones in use.
                      final bool isCustom =
                          entry.key == TreeSupportPreset.custom;
                      notifier.update(
                        style.copyWith(
                          supportPreset: () => entry.key,
                          supportWeak: isCustom ? info.weak : null,
                          supportStrong: isCustom ? info.strong : null,
                          supportPart: isCustom ? () => info.partIndex : null,
                        ),
                      );
                    },
                  ),
              ],
            ),
            if (preset == TreeSupportPreset.custom) ...[
              if (info.parts.length > 1)
                Row(
                  children: [
                    Expanded(child: Text('Value', style: text.bodyMedium)),
                    DropdownButton<int>(
                      key: const ValueKey('tree-support-part'),
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      padding: dropdownPadding,
                      value: info.partIndex,
                      items: [
                        for (int i = 0; i < info.parts.length; i++)
                          DropdownMenuItem(
                              value: i, child: Text(info.parts[i])),
                      ],
                      onChanged: (part) {
                        if (part == null) return;
                        // Cutoffs move to the new value's scale, such as
                        // aBayes from 0 to 1.
                        final bool isFraction =
                            supportInfo(TreeSupportPreset.custom, part)
                                .isFraction;
                        final double factor = isFraction == info.isFraction
                            ? 1
                            : (isFraction ? 0.01 : 100);
                        notifier.update(
                          style.copyWith(
                            supportPart: () => part,
                            supportWeak: style.supportWeak * factor,
                            supportStrong: style.supportStrong * factor,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              TreeSymbolCutoffs(controller: controller, step: step),
            ],
            const SizedBox(height: SeguiSpacing.xs),
            SegmentedButton<TreeNodeShape>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                for (final MapEntry<TreeNodeShape, String> entry
                    in _shapes.entries)
                  ButtonSegment(
                    value: entry.key,
                    tooltip: entry.value,
                    icon: TreeNodeSymbol(shape: entry.key, isStrong: true),
                  ),
              ],
              selected: {style.nodeShape},
              onSelectionChanged: (shapes) =>
                  notifier.update(style.copyWith(nodeShape: shapes.first)),
            ),
          ],
          if (controller case final TreeViewController controller)
            TreeCollapseSettings(
              controller: controller,
              defaultCutoff: info.weak,
              step: step,
            ),
          if (info.parts.length > 1)
            TreeSupportNames(
              key: ValueKey(info.parts.length),
              names: info.parts,
              isRenamed: style.supportNames.isNotEmpty,
              onChanged: (names) =>
                  notifier.update(style.copyWith(supportNames: names)),
            ),
        ] else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: SeguiSpacing.xs),
            child: Text('No support values in this tree.',
                style: text.bodySmall!.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                )),
          ),
      ],
    );
  }
}

const Map<TreeLegendBackground, String> _backgrounds = {
  TreeLegendBackground.card: 'Card',
  TreeLegendBackground.outline: 'Outline',
  TreeLegendBackground.none: 'None',
};

const Map<TreeLegendSize, String> _legendSizes = {
  TreeLegendSize.small: 'S',
  TreeLegendSize.medium: 'M',
  TreeLegendSize.large: 'L',
  TreeLegendSize.custom: 'Custom',
};

const Map<TreeLegendLayout, String> _legendLayouts = {
  TreeLegendLayout.stacked: 'Stacked',
  TreeLegendLayout.row: 'Row',
};

const Map<TreeLegendNames, String> _legendNames = {
  TreeLegendNames.first: 'First',
  TreeLegendNames.last: 'Last',
  TreeLegendNames.none: 'None',
};

const Map<TreeLegendTitle, String> _legendTitles = {
  TreeLegendTitle.none: 'None',
  TreeLegendTitle.fileName: 'File name',
  TreeLegendTitle.custom: 'Custom',
};

const Map<TreeLegendItem, String> _legendItems = {
  TreeLegendItem.symbols: 'Symbols',
  TreeLegendItem.colors: 'Colors',
  TreeLegendItem.bars: 'Bars',
  TreeLegendItem.collapse: 'Collapse',
  TreeLegendItem.compare: 'Compare',
};

/// Custom cutoffs of the symbols. While weak branches are collapsed, open
/// symbols start at the collapse cutoff, so only the strong one is set.
class TreeSymbolCutoffs extends ConsumerWidget {
  const TreeSymbolCutoffs({super.key, this.controller, required this.step});

  final TreeViewController? controller;
  final double step;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final TreeViewStyleNotifier notifier =
        ref.read(treeViewStyleProvider.notifier);
    return ListenableBuilder(
      listenable: Listenable.merge([controller]),
      builder: (context, _) {
        final double? collapse = controller?.collapseCutoff;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (collapse == null)
              TreeCutoffStepper(
                label: 'Weak from',
                value: style.supportWeak,
                step: step,
                onChanged: (v) => notifier.update(
                  style.copyWith(
                    supportWeak: v,
                    supportStrong: v > style.supportStrong ? v : null,
                  ),
                ),
              ),
            TreeCutoffStepper(
              label: 'Strong from',
              value: math.max(style.supportStrong, collapse ?? 0),
              step: step,
              onChanged: (v) {
                final double strong = math.max(v, collapse ?? 0);
                notifier.update(
                  style.copyWith(
                    supportStrong: strong,
                    supportWeak: strong < style.supportWeak ? strong : null,
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// Legend switch, and its settings while shown, in the tree style panel.
class TreeLegendPanel extends ConsumerWidget {
  const TreeLegendPanel({super.key, this.isFirst = false});

  /// Whether the heading tops its panel, without a divider above.
  final bool isFirst;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final TreeViewStyleNotifier notifier =
        ref.read(treeViewStyleProvider.notifier);
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ViewerSectionHeading('Legend', isFirst: isFirst),
        SwitchListTile(
          key: const ValueKey('tree-legend'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('Show legend', style: text.bodyMedium),
          subtitle: Text(
            'Keys to symbols, branch colors, and node bars.',
            style: text.bodySmall!.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          value: style.showLegend,
          onChanged: (v) => notifier.update(style.copyWith(showLegend: v)),
        ),
        if (style.showLegend) const TreeLegendSettings(),
      ],
    );
  }
}

/// Where the legend sits, how it looks, and what it shows.
class TreeLegendSettings extends ConsumerWidget {
  const TreeLegendSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final TreeViewStyleNotifier notifier =
        ref.read(treeViewStyleProvider.notifier);
    final TextStyle label = Theme.of(context).textTheme.bodyMedium!;
    const ButtonStyle compact =
        ButtonStyle(visualDensity: VisualDensity.compact);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.sm,
      children: [
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            for (final MapEntry<TreeLegendCorner, String> entry
                in _corners.entries)
              ChoiceChip(
                label: Text(entry.value),
                visualDensity: VisualDensity.compact,
                selected: style.legendCorner == entry.key,
                onSelected: (_) =>
                    notifier.update(style.copyWith(legendCorner: entry.key)),
              ),
          ],
        ),
        Text('Background', style: label),
        SegmentedButton<TreeLegendBackground>(
          key: const ValueKey('tree-legend-background'),
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          style: compact,
          segments: [
            for (final MapEntry<TreeLegendBackground, String> entry
                in _backgrounds.entries)
              ButtonSegment(value: entry.key, label: Text(entry.value)),
          ],
          selected: {style.legendBackground},
          onSelectionChanged: (v) =>
              notifier.update(style.copyWith(legendBackground: v.first)),
        ),
        Text('Size', style: label),
        SegmentedButton<TreeLegendSize>(
          key: const ValueKey('tree-legend-size'),
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          style: compact,
          segments: [
            for (final MapEntry<TreeLegendSize, String> entry
                in _legendSizes.entries)
              ButtonSegment(value: entry.key, label: Text(entry.value)),
          ],
          selected: {style.legendSize},
          onSelectionChanged: (v) =>
              notifier.update(style.copyWith(legendSize: v.first)),
        ),
        if (style.legendSize == TreeLegendSize.custom)
          TreeStyleSlider(
            key: const ValueKey('tree-legend-font-size'),
            label: 'Text size',
            value: style.legendFontSize,
            min: treeLegendFontMin,
            max: treeLegendFontMax,
            divisions: (treeLegendFontMax - treeLegendFontMin).round(),
            shown: '${style.legendFontSize.round()}',
            onChanged: (v) =>
                notifier.update(style.copyWith(legendFontSize: v)),
          ),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            FilterChip(
              key: const ValueKey('tree-legend-bold'),
              label: const Text('Bold'),
              visualDensity: VisualDensity.compact,
              selected: style.legendBold,
              onSelected: (v) => notifier.update(style.copyWith(legendBold: v)),
            ),
            FilterChip(
              key: const ValueKey('tree-legend-italic'),
              label: const Text('Italic'),
              visualDensity: VisualDensity.compact,
              selected: style.legendItalic,
              onSelected: (v) =>
                  notifier.update(style.copyWith(legendItalic: v)),
            ),
          ],
        ),
        Text('Layout', style: label),
        SegmentedButton<TreeLegendLayout>(
          key: const ValueKey('tree-legend-layout'),
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          style: compact,
          segments: [
            for (final MapEntry<TreeLegendLayout, String> entry
                in _legendLayouts.entries)
              ButtonSegment(value: entry.key, label: Text(entry.value)),
          ],
          selected: {style.legendLayout},
          onSelectionChanged: (v) =>
              notifier.update(style.copyWith(legendLayout: v.first)),
        ),
        Text('Names', style: label),
        SegmentedButton<TreeLegendNames>(
          key: const ValueKey('tree-legend-names'),
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          style: compact,
          segments: [
            for (final MapEntry<TreeLegendNames, String> entry
                in _legendNames.entries)
              ButtonSegment(value: entry.key, label: Text(entry.value)),
          ],
          selected: {style.legendNames},
          onSelectionChanged: (v) =>
              notifier.update(style.copyWith(legendNames: v.first)),
        ),
        Row(
          children: [
            Expanded(child: Text('Title', style: label)),
            DropdownButton<TreeLegendTitle>(
              key: const ValueKey('tree-legend-title-kind'),
              isDense: true,
              underline: const SizedBox.shrink(),
              padding: dropdownPadding,
              value: style.legendTitle,
              items: [
                for (final MapEntry<TreeLegendTitle, String> entry
                    in _legendTitles.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (v) {
                if (v != null) notifier.update(style.copyWith(legendTitle: v));
              },
            ),
          ],
        ),
        if (style.legendTitle == TreeLegendTitle.custom)
          TextFormField(
            key: const ValueKey('tree-legend-title-text'),
            initialValue: style.legendTitleText,
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Legend title',
            ),
            onChanged: (v) =>
                notifier.update(style.copyWith(legendTitleText: v)),
          ),
        Text('Show', style: label),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            for (final MapEntry<TreeLegendItem, String> entry
                in _legendItems.entries)
              FilterChip(
                key: ValueKey('tree-legend-item-${entry.key.name}'),
                label: Text(entry.value),
                visualDensity: VisualDensity.compact,
                selected: style.legendItems.contains(entry.key),
                onSelected: (on) => notifier.update(
                  style.copyWith(
                    legendItems: on
                        ? {...style.legendItems, entry.key}
                        : ({...style.legendItems}..remove(entry.key)),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Collapse weak branches into polytomies, with the cutoff.
class TreeCollapseSettings extends StatelessWidget {
  const TreeCollapseSettings({
    super.key,
    required this.controller,
    required this.defaultCutoff,
    required this.step,
  });

  final TreeViewController controller;

  /// Cutoff when collapsing is turned on.
  final double defaultCutoff;
  final double step;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    void collapse(double? cutoff) {
      final String? error = controller.setCollapse(cutoff);
      if (error == null) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final double? cutoff = controller.collapseCutoff;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              key: const ValueKey('tree-collapse'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Collapse weak branches', style: text.bodyMedium),
              subtitle: Text(
                cutoff == null
                    ? 'Turn low support into polytomies.'
                    : '${controller.summary.collapsed} collapsed.',
                style: text.bodySmall!.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              value: cutoff != null,
              onChanged: (v) => collapse(v ? defaultCutoff : null),
            ),
            if (cutoff != null)
              TreeCutoffStepper(
                label: 'Collapse below',
                value: cutoff,
                step: step,
                onChanged: collapse,
              ),
          ],
        );
      },
    );
  }
}

/// Names for the values in support labels such as IQ-TREE `82.1/99`, one
/// field per value, with a reset to the guessed names.
class TreeSupportNames extends StatefulWidget {
  const TreeSupportNames({
    super.key,
    required this.names,
    required this.isRenamed,
    required this.onChanged,
  });

  /// Current names, one per value.
  final List<String> names;

  /// Whether any name was set, so it can be reset.
  final bool isRenamed;

  /// New names in order; empty after a reset.
  final ValueChanged<List<String>> onChanged;

  @override
  State<TreeSupportNames> createState() => _TreeSupportNamesState();
}

class _TreeSupportNamesState extends State<TreeSupportNames> {
  late List<TextEditingController> _fields = _newFields();

  List<TextEditingController> _newFields() => [
        for (final String name in widget.names)
          TextEditingController(text: name),
      ];

  @override
  void didUpdateWidget(TreeSupportNames oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A reset brings back the guessed names.
    if (oldWidget.isRenamed && !widget.isRenamed) {
      for (final TextEditingController field in _fields) {
        field.dispose();
      }
      _fields = _newFields();
    }
  }

  @override
  void dispose() {
    for (final TextEditingController field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: SeguiSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Value names', style: text.bodyMedium)),
              TextButton(
                onPressed:
                    widget.isRenamed ? () => widget.onChanged(const []) : null,
                child: const Text('Reset'),
              ),
            ],
          ),
          Wrap(
            spacing: SeguiSpacing.xs,
            runSpacing: SeguiSpacing.xs,
            children: [
              for (int i = 0; i < _fields.length; i++)
                SizedBox(
                  width: SeguiTreeLayout.styleLengthField,
                  child: TextField(
                    key: ValueKey('tree-support-name-$i'),
                    controller: _fields[i],
                    style: text.bodySmall,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: 'Value ${i + 1}',
                    ),
                    onChanged: (_) => widget.onChanged([
                      for (final TextEditingController field in _fields)
                        field.text,
                    ]),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A support cutoff stepped up or down by [step].
class TreeCutoffStepper extends StatelessWidget {
  const TreeCutoffStepper({
    super.key,
    required this.label,
    required this.value,
    required this.step,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double step;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    // Rounded to the step, so values stay tidy after many steps.
    double stepped(int direction) {
      final double next = ((value / step).round() + direction) * step;
      return double.parse(next.toStringAsFixed(4));
    }

    return Row(
      children: [
        Expanded(child: Text(label, style: text.bodyMedium)),
        IconButton(
          tooltip: 'Lower',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove_rounded),
          onPressed: value <= 0 ? null : () => onChanged(stepped(-1)),
        ),
        SizedBox(
          width: SeguiSpacing.xxxl,
          child: Text(
            treeLegendValue(value),
            textAlign: TextAlign.center,
            style: text.labelMedium,
          ),
        ),
        IconButton(
          tooltip: 'Higher',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add_rounded),
          onPressed: () => onChanged(stepped(1)),
        ),
      ],
    );
  }
}

/// A node support symbol, as drawn on the tree.
class TreeNodeSymbol extends StatelessWidget {
  const TreeNodeSymbol({
    super.key,
    required this.shape,
    required this.isStrong,
    this.color,
    this.size = SeguiTreeLayout.nodeSymbol,
  });

  final TreeNodeShape shape;
  final bool isStrong;

  /// Symbol color; the branch color when null.
  final Color? color;

  /// Width of the symbol.
  final double size;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      size: Size.square(size + SeguiSpacing.xxs),
      painter: _NodeSymbolPainter(
        size: size,
        shape: shape,
        isStrong: isStrong,
        color: color ?? scheme.onSurfaceVariant,
        background: scheme.surface,
      ),
    );
  }
}

class _NodeSymbolPainter extends CustomPainter {
  const _NodeSymbolPainter({
    required this.size,
    required this.shape,
    required this.isStrong,
    required this.color,
    required this.background,
  });

  final double size;
  final TreeNodeShape shape;
  final bool isStrong;
  final Color color;
  final Color background;

  @override
  void paint(Canvas canvas, Size area) => paintNodeSymbol(
        canvas,
        area.center(Offset.zero),
        shape,
        isStrong: isStrong,
        color: color,
        background: background,
        size: size,
      );

  @override
  bool shouldRepaint(_NodeSymbolPainter oldDelegate) =>
      size != oldDelegate.size ||
      shape != oldDelegate.shape ||
      isStrong != oldDelegate.isStrong ||
      color != oldDelegate.color ||
      background != oldDelegate.background;
}

/// Key to the node symbols, branch colors, node bars, and tree comparison
/// in use, for a corner of the tree panel. Empty when none is in use.
class TreeLegend extends StatelessWidget {
  const TreeLegend({
    super.key,
    required this.controller,
    required this.viewStyle,
    this.compare,
    this.fileName,
  });

  final TreeViewController controller;
  final TreeViewStyle viewStyle;

  /// The two trees being compared, for keys to links and conflicts.
  final TreeCompareController? compare;

  /// Open file, for a file name title.
  final String? fileName;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final double scale = treeLegendScale(viewStyle);
    final TextStyle text = switch (viewStyle.legendSize) {
      TreeLegendSize.small => theme.textTheme.bodySmall!,
      TreeLegendSize.medium => theme.textTheme.bodyMedium!,
      TreeLegendSize.large => theme.textTheme.bodyLarge!,
      TreeLegendSize.custom =>
        theme.textTheme.bodySmall!.copyWith(fontSize: viewStyle.legendFontSize),
    }
        .copyWith(
      fontWeight: viewStyle.legendBold ? FontWeight.bold : null,
      fontStyle: viewStyle.legendItalic ? FontStyle.italic : null,
    );
    final TextStyle dim = text.copyWith(color: scheme.onSurfaceVariant);
    final TreeCanvasStyle canvas = TreeCanvasStyle.of(theme);
    final Set<TreeLegendItem> items = viewStyle.legendItems;
    final TreeSupportInfo? support = !items.contains(TreeLegendItem.symbols) ||
            controller.supportPreset == null
        ? null
        : controller.supportInfo();
    final TreeColorBy? color =
        items.contains(TreeLegendItem.colors) ? controller.colorBy : null;
    final int? bar =
        controller.cladogram || !items.contains(TreeLegendItem.bars)
            ? null
            : controller.barLayer;
    final double? cutoff = items.contains(TreeLegendItem.collapse)
        ? controller.collapseCutoff
        : null;
    final TreeCompareController? tangle =
        items.contains(TreeLegendItem.compare) && compare?.data != null
            ? compare
            : null;
    final double swatch = SeguiSpacing.lg * scale;
    final double thickness = SeguiControlSize.indicator * scale;
    final String? title = switch (viewStyle.legendTitle) {
      TreeLegendTitle.none => null,
      TreeLegendTitle.fileName => fileName,
      TreeLegendTitle.custom => viewStyle.legendTitleText.trim().isEmpty
          ? null
          : viewStyle.legendTitleText.trim(),
    };
    // Each row as its name and its key, lined up in columns when stacked.
    Widget name(String value) => ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: SeguiTreeLayout.legendMax * scale / 2,
          ),
          child: Text(
            value,
            style: dim,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
    Widget keys(Key? key, List<Widget> children) => Row(
          key: key,
          mainAxisSize: MainAxisSize.min,
          spacing: SeguiSpacing.xs,
          children: children,
        );
    Widget swatchOf(Color color) =>
        TreeLegendSwatch(color: color, width: swatch, height: thickness);
    Widget lineOf(Color color, double width) =>
        TreeLegendLine(color: color, width: swatch, thickness: width);
    final List<TreeLegendRow> rows = [
      if (support != null && support.hasSupport)
        TreeLegendRow(
          // Labels with several values name the one used, such as UFboot.
          name: name(
            support.parts.length > 1 ? support.partName : support.label,
          ),
          sample: keys(const ValueKey('tree-legend-symbols'), [
            TreeNodeSymbol(
              shape: viewStyle.nodeShape,
              isStrong: true,
              size: SeguiTreeLayout.nodeSymbol * scale,
            ),
            Text(support.strongText, style: text),
            if (support.weakText.isNotEmpty) ...[
              const SizedBox(width: SeguiSpacing.xxs),
              TreeNodeSymbol(
                shape: viewStyle.nodeShape,
                isStrong: false,
                size: SeguiTreeLayout.nodeSymbol * scale,
              ),
              Text(support.weakText, style: text),
            ],
          ]),
        ),
      if (cutoff != null)
        TreeLegendRow(
          name: name('Collapsed'),
          sample: keys(const ValueKey('tree-legend-collapse'), [
            Text('< ${treeLegendValue(cutoff)}', style: text),
          ]),
        ),
      if (color != null)
        TreeLegendRow(
          name: name(controller.layers[color.layer]),
          sample: keys(const ValueKey('tree-legend-colors'), [
            Text(treeLegendValue(color.min), style: text),
            SizedBox(
              width: SeguiTableLayout.heatmapLegendWidth * scale,
              child: GradientBar(
                stops: [
                  for (int i = 0; i <= 4; i++) canvas.branchColor(i / 4),
                ],
                height: thickness,
              ),
            ),
            Text(treeLegendValue(color.max), style: text),
          ]),
        ),
      if (bar != null)
        TreeLegendRow(
          name: name(controller.layers[bar]),
          sample: keys(const ValueKey('tree-legend-bars'), [
            swatchOf(
              canvas
                  .barColor(viewStyle.barColor, null)
                  .withValues(alpha: viewStyle.barOpacity),
            ),
          ]),
        ),
      if (tangle != null)
        ...switch (tangle.view) {
          TreeCompareView.conflicts => [
              TreeLegendRow(
                name: name('Conflicting clade'),
                sample: keys(const ValueKey('tree-legend-conflict'), [
                  swatchOf(canvas.conflict),
                ]),
              ),
              TreeLegendRow(
                name: name('Unresolved'),
                sample: keys(null, [swatchOf(canvas.unresolved)]),
              ),
              TreeLegendRow(
                name: name('Moved clade'),
                sample: keys(null, [
                  lineOf(canvas.conflict, SeguiStroke.regular),
                ]),
              ),
            ],
          TreeCompareView.sideBySide => [
              TreeLegendRow(
                name: name('Tip link'),
                sample: keys(const ValueKey('tree-legend-links'), [
                  lineOf(
                    scheme.outline.withValues(alpha: 0.6),
                    SeguiStroke.thin,
                  ),
                ]),
              ),
              TreeLegendRow(
                name: name('Selected tip link'),
                sample: keys(null, [
                  lineOf(scheme.primary, SeguiStroke.regular),
                ]),
              ),
            ],
        },
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    final bool isRow = viewStyle.legendLayout == TreeLegendLayout.row;
    final TreeLegendNames names = viewStyle.legendNames;
    final Widget? heading = title == null
        ? null
        : Text(
            title,
            key: const ValueKey('tree-legend-title'),
            style: text.copyWith(fontWeight: FontWeight.bold),
            overflow: TextOverflow.ellipsis,
          );
    final Widget body = isRow
        ? Wrap(
            key: const ValueKey('tree-legend-row'),
            spacing: SeguiSpacing.md,
            runSpacing: SeguiSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (heading != null) heading,
              for (final TreeLegendRow row in rows)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: SeguiSpacing.sm,
                  children: row.cells(names),
                ),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: SeguiSpacing.xs,
            children: [
              if (heading != null) heading,
              Table(
                key: const ValueKey('tree-legend-table'),
                defaultColumnWidth: const IntrinsicColumnWidth(),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  for (int i = 0; i < rows.length; i++)
                    TableRow(
                      children: [
                        for (final (int column, Widget cell)
                            in rows[i].cells(names).indexed)
                          Padding(
                            padding: EdgeInsets.only(
                              right:
                                  column == 0 && names != TreeLegendNames.none
                                      ? SeguiSpacing.md
                                      : 0,
                              bottom:
                                  i == rows.length - 1 ? 0 : SeguiSpacing.xs,
                            ),
                            child: cell,
                          ),
                      ],
                    ),
                ],
              ),
            ],
          );
    return ConstrainedBox(
      constraints: BoxConstraints(
        // Rows side by side may take the panel width.
        maxWidth: isRow ? double.infinity : SeguiTreeLayout.legendMax * scale,
      ),
      child: DecoratedBox(
        key: const ValueKey('tree-legend-box'),
        decoration: treeLegendDecoration(viewStyle.legendBackground, scheme),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SeguiSpacing.sm,
            vertical: SeguiSpacing.xs,
          ),
          child: body,
        ),
      ),
    );
  }
}

/// What the legend sits on: a filled card, an outline, or nothing.
BoxDecoration treeLegendDecoration(
  TreeLegendBackground background,
  ColorScheme scheme,
) =>
    switch (background) {
      TreeLegendBackground.card => BoxDecoration(
          color: scheme.surfaceContainerHigh.withValues(alpha: 0.92),
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(SeguiRadius.sm),
        ),
      TreeLegendBackground.outline => BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(SeguiRadius.sm),
        ),
      TreeLegendBackground.none => const BoxDecoration(),
    };

/// A legend row: its dim [name] and its [sample], such as symbols, a
/// color bar, or a swatch.
class TreeLegendRow {
  const TreeLegendRow({required this.name, required this.sample});

  final Widget name;
  final Widget sample;

  /// The sample and its name, placed or left out by [names].
  List<Widget> cells(TreeLegendNames names) => switch (names) {
        TreeLegendNames.first => [name, sample],
        TreeLegendNames.last => [sample, name],
        TreeLegendNames.none => [sample],
      };
}

/// A filled block of [color], as for node bars and colored clades.
class TreeLegendSwatch extends StatelessWidget {
  const TreeLegendSwatch({
    super.key,
    required this.color,
    required this.width,
    required this.height,
  });

  final Color color;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(SeguiRadius.xs),
      ),
    );
  }
}

/// A line of [color], as for tip links and moved clades.
class TreeLegendLine extends StatelessWidget {
  const TreeLegendLine({
    super.key,
    required this.color,
    required this.width,
    required this.thickness,
  });

  final Color color;
  final double width;
  final double thickness;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Divider(height: thickness, thickness: thickness, color: color),
    );
  }
}

/// Where the legend sits in the tree panel.
Alignment treeLegendAlignment(TreeLegendCorner corner) => switch (corner) {
      TreeLegendCorner.bottomLeft => Alignment.bottomLeft,
      TreeLegendCorner.bottomRight => Alignment.bottomRight,
      TreeLegendCorner.topLeft => Alignment.topLeft,
      TreeLegendCorner.topRight => Alignment.topRight,
    };
