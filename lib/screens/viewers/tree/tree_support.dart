import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/settings/color_previews.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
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

/// Node support symbols and legend settings in the tree style panel.
class TreeSupportSettings extends ConsumerWidget {
  const TreeSupportSettings({
    super.key,
    required this.supportInfo,
    this.controller,
  });

  /// Cutoffs and legend text for a preset, with custom cutoffs on value
  /// `part`, from the open tree.
  final TreeSupportInfo Function(TreeSupportPreset? preset, [int? part])
      supportInfo;

  /// The open tree, for collapsing weak branches.
  final TreeViewController? controller;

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
        const ViewerSectionHeading('Node support'),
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
                value: style.supportStrong,
                step: step,
                onChanged: (v) => notifier.update(
                  style.copyWith(
                    supportStrong: v,
                    supportWeak: v < style.supportWeak ? v : null,
                  ),
                ),
              ),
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
        if (style.showLegend)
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
  });

  final TreeNodeShape shape;
  final bool isStrong;

  /// Symbol color; the branch color when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      size: const Size.square(SeguiTreeLayout.nodeSymbol + SeguiSpacing.xxs),
      painter: _NodeSymbolPainter(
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
    required this.shape,
    required this.isStrong,
    required this.color,
    required this.background,
  });

  final TreeNodeShape shape;
  final bool isStrong;
  final Color color;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) => paintNodeSymbol(
        canvas,
        size.center(Offset.zero),
        shape,
        isStrong: isStrong,
        color: color,
        background: background,
      );

  @override
  bool shouldRepaint(_NodeSymbolPainter oldDelegate) =>
      shape != oldDelegate.shape ||
      isStrong != oldDelegate.isStrong ||
      color != oldDelegate.color ||
      background != oldDelegate.background;
}

/// Key to the node symbols, branch colors, and node bars in use, for a
/// corner of the tree panel. Empty when none is in use.
class TreeLegend extends StatelessWidget {
  const TreeLegend({
    super.key,
    required this.controller,
    required this.viewStyle,
  });

  final TreeViewController controller;
  final TreeViewStyle viewStyle;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle text = theme.textTheme.bodySmall!;
    final TextStyle dim =
        text.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final TreeCanvasStyle canvas = TreeCanvasStyle.of(theme);
    final TreeSupportInfo? support =
        controller.supportPreset == null ? null : controller.supportInfo();
    final TreeColorBy? color = controller.colorBy;
    final int? bar = controller.cladogram ? null : controller.barLayer;
    final List<Widget> rows = [
      if (support != null && support.hasSupport)
        Wrap(
          key: const ValueKey('tree-legend-symbols'),
          spacing: SeguiSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TreeNodeSymbol(shape: viewStyle.nodeShape, isStrong: true),
            Text(support.strongText, style: text),
            const SizedBox(width: SeguiSpacing.xxs),
            TreeNodeSymbol(shape: viewStyle.nodeShape, isStrong: false),
            Text(support.weakText, style: text),
            const SizedBox(width: SeguiSpacing.xxs),
            // Labels with several values name the one used, such as UFboot.
            Text(
              support.parts.length > 1 ? support.partName : support.label,
              style: dim,
            ),
          ],
        ),
      if (controller.collapseCutoff case final double cutoff)
        Wrap(
          key: const ValueKey('tree-legend-collapse'),
          spacing: SeguiSpacing.xs,
          children: [
            Text('Collapsed <', style: dim),
            Text(treeLegendValue(cutoff), style: text),
          ],
        ),
      if (color != null)
        Row(
          key: const ValueKey('tree-legend-colors'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                controller.layers[color.layer],
                style: dim,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: SeguiSpacing.sm),
            Text(treeLegendValue(color.min), style: text),
            const SizedBox(width: SeguiSpacing.xs),
            // Gives way to the values in narrow panels.
            Flexible(
              child: SizedBox(
                width: SeguiTableLayout.heatmapLegendWidth,
                child: GradientBar(
                  stops: [
                    for (int i = 0; i <= 4; i++) canvas.branchColor(i / 4),
                  ],
                  height: SeguiControlSize.indicator,
                ),
              ),
            ),
            const SizedBox(width: SeguiSpacing.xs),
            Text(treeLegendValue(color.max), style: text),
          ],
        ),
      if (bar != null)
        Row(
          key: const ValueKey('tree-legend-bars'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: SeguiSpacing.lg,
              height: SeguiControlSize.indicator,
              decoration: BoxDecoration(
                color: canvas
                    .barColor(viewStyle.barColor, null)
                    .withValues(alpha: viewStyle.barOpacity),
                borderRadius: BorderRadius.circular(SeguiRadius.xs),
              ),
            ),
            const SizedBox(width: SeguiSpacing.sm),
            Flexible(
              child: Text(
                controller.layers[bar],
                style: text,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: SeguiTreeLayout.legendMax),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.92),
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(SeguiRadius.sm),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SeguiSpacing.sm,
            vertical: SeguiSpacing.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: SeguiSpacing.xs,
            children: rows,
          ),
        ),
      ),
    );
  }
}

/// Whole numbers without decimals, others with up to four.
String treeLegendValue(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value
      .toStringAsFixed(4)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// Where the legend sits in the tree panel.
Alignment treeLegendAlignment(TreeLegendCorner corner) => switch (corner) {
      TreeLegendCorner.bottomLeft => Alignment.bottomLeft,
      TreeLegendCorner.bottomRight => Alignment.bottomRight,
      TreeLegendCorner.topLeft => Alignment.topLeft,
      TreeLegendCorner.topRight => Alignment.topRight,
    };
