/// The tree style panel and its fields.
library;

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/tree/tree_support.dart';
import 'package:segui/screens/viewers/tree/tree_timescale.dart';
import 'package:segui/screens/viewers/tree/tree_toolbar.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Opens the [TreeStylePanel] from the header.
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
    if (isPhoneScreen(context)) {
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
    return MenuAnchor(
      menuChildren: [
        // Styling keeps the selection, as taps here count as the tree's.
        TapRegion(
          groupId: treeTapGroup,
          child: TreeStylePanel(
            hasBars: hasBars,
            hasAges: hasAges,
            checkTipFormat: checkTipFormat,
            supportInfo: supportInfo,
            controller: controller,
          ),
        ),
      ],
      builder: (context, menu, _) => IconButton(
        tooltip: 'Style',
        visualDensity: controlDensity(context),
        icon: const Icon(Icons.palette_outlined),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// Tip names, branch width, node bars, axis, and decimals of the tree
/// viewer.
class TreeStylePanel extends ConsumerWidget {
  const TreeStylePanel({
    super.key,
    required this.hasBars,
    this.hasAges = false,
    this.checkTipFormat,
    this.supportInfo,
    this.controller,
    this.isSheet = false,
  });

  /// Whether the panel fills a sheet rather than a menu.
  final bool isSheet;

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

  static const Map<TreeItalicRule, String> _italicRules = {
    TreeItalicRule.off: 'Off',
    TreeItalicRule.genusSpecies: 'Genus species',
    TreeItalicRule.withSubspecies: 'With subspecies',
    TreeItalicRule.firstWords: 'First words',
    TreeItalicRule.pattern: 'Regex',
  };

  static const Map<TreeBarColor, String> _barColors = {
    TreeBarColor.primary: 'Primary',
    TreeBarColor.secondary: 'Secondary',
    TreeBarColor.tertiary: 'Tertiary',
    TreeBarColor.error: 'Red',
    TreeBarColor.branch: 'Branch colors',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TreeViewStyle style = ref.watch(treeViewStyleProvider);
    final TreeViewStyleNotifier notifier =
        ref.read(treeViewStyleProvider.notifier);
    final TextTheme text = Theme.of(context).textTheme;
    final TextStyle helper = text.bodySmall!.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    // The first section has no divider above it.
    final String first =
        style.shape == TreeViewShape.circular ? 'Circular tree' : 'Selection';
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
            if (style.shape == TreeViewShape.circular) ...[
              ViewerSectionHeading('Circular tree',
                  isFirst: first == 'Circular tree'),
              TreeStyleSlider(
                label: 'Opening',
                value: style.openAngle,
                min: 30,
                max: 360,
                divisions: 11,
                shown: '${style.openAngle.round()}°',
                onChanged: (v) => notifier.update(style.copyWith(openAngle: v)),
              ),
            ],
            ViewerSectionHeading('Selection', isFirst: first == 'Selection'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Show selection', style: text.bodyMedium),
              subtitle: Text(
                'Off draws the selected node like the others.',
                style: helper,
              ),
              value: style.showSelection,
              onChanged: (v) =>
                  notifier.update(style.copyWith(showSelection: v)),
            ),
            ViewerSectionHeading('Branches', isFirst: first == 'Branches'),
            TreeStyleSlider(
              label: 'Width',
              value: style.branchWidth,
              min: 0.5,
              max: 4,
              divisions: 14,
              shown: style.branchWidth.toStringAsFixed(2),
              onChanged: (v) => notifier.update(style.copyWith(branchWidth: v)),
            ),
            ViewerSectionHeading('Labels', isFirst: first == 'Labels'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Tip names', style: text.bodyMedium),
              value: style.showTipNames,
              onChanged: (v) =>
                  notifier.update(style.copyWith(showTipNames: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Branch labels', style: text.bodyMedium),
              subtitle: Text('Layer values on branches', style: helper),
              value: style.showBranchLabels,
              onChanged: (v) =>
                  notifier.update(style.copyWith(showBranchLabels: v)),
            ),
            if (style.showTipNames)
              TreeTipNameSettings(
                style: style,
                notifier: notifier,
                check: checkTipFormat ?? (_) => null,
              ),
            if (hasBars) ...[
              ViewerSectionHeading('Node bars', isFirst: first == 'Node bars'),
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
                onChanged: (v) =>
                    notifier.update(style.copyWith(barOpacity: v)),
              ),
              TreeStyleSlider(
                label: 'Thickness',
                value: style.barThickness,
                min: 0.2,
                max: 1,
                divisions: 8,
                shown: '${(style.barThickness * 100).round()}%',
                onChanged: (v) =>
                    notifier.update(style.copyWith(barThickness: v)),
              ),
            ],
            if (supportInfo != null)
              TreeSupportSettings(
                supportInfo: supportInfo!,
                controller: controller,
              ),
            if (hasAges) const TreeTimescaleSettings(),
            ViewerSectionHeading('Axis', isFirst: first == 'Axis'),
            Wrap(
              spacing: SeguiSpacing.xs,
              runSpacing: SeguiSpacing.xs,
              children: [
                FilterChip(
                  label: const Text('Top ruler'),
                  visualDensity: VisualDensity.compact,
                  selected: style.showTopRuler,
                  onSelected: (v) =>
                      notifier.update(style.copyWith(showTopRuler: v)),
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
                  onSelected: (v) =>
                      notifier.update(style.copyWith(showGrid: v)),
                ),
                FilterChip(
                  label: const Text('Scale bar'),
                  visualDensity: VisualDensity.compact,
                  selected: style.showScaleBar,
                  onSelected: (v) =>
                      notifier.update(style.copyWith(showScaleBar: v)),
                ),
              ],
            ),
            if (style.showScaleBar) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('End marks', style: text.bodyMedium),
                value: style.scaleBarEnds,
                onChanged: (v) =>
                    notifier.update(style.copyWith(scaleBarEnds: v)),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TreeControlLabel('Length position'),
                  const SizedBox(height: SeguiSpacing.xxs),
                  SegmentedButton<TreeScaleBarLabel>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(
                        value: TreeScaleBarLabel.right,
                        label: Text('Right'),
                      ),
                      ButtonSegment(
                        value: TreeScaleBarLabel.above,
                        label: Text('Above'),
                      ),
                      ButtonSegment(
                        value: TreeScaleBarLabel.below,
                        label: Text('Below'),
                      ),
                    ],
                    selected: {style.scaleBarLabel},
                    onSelectionChanged: (value) => notifier
                        .update(style.copyWith(scaleBarLabel: value.first)),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TreeControlLabel('Place'),
                  const SizedBox(height: SeguiSpacing.xxs),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(value: true, label: Text('Top')),
                      ButtonSegment(value: false, label: Text('Bottom')),
                    ],
                    selected: {style.scaleBarTop},
                    onSelectionChanged: (value) => notifier
                        .update(style.copyWith(scaleBarTop: value.first)),
                  ),
                ],
              ),
              const SizedBox(height: SeguiSpacing.xs),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TreeControlLabel('Align'),
                  const SizedBox(height: SeguiSpacing.xxs),
                  SegmentedButton<TreeScaleBarAlign>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(
                        value: TreeScaleBarAlign.left,
                        label: Text('Left'),
                      ),
                      ButtonSegment(
                        value: TreeScaleBarAlign.center,
                        label: Text('Center'),
                      ),
                      ButtonSegment(
                        value: TreeScaleBarAlign.right,
                        label: Text('Right'),
                      ),
                    ],
                    selected: {style.scaleBarAlign},
                    onSelectionChanged: (value) => notifier
                        .update(style.copyWith(scaleBarAlign: value.first)),
                  ),
                ],
              ),
              TreeScaleBarLengthField(
                value: style.scaleBarLength,
                onChanged: (v) =>
                    notifier.update(style.copyWith(scaleBarLength: () => v)),
              ),
            ],
            TreeDecimalsField(
              label: 'Axis decimals',
              value: style.axisDecimals,
              onChanged: (v) =>
                  notifier.update(style.copyWith(axisDecimals: () => v)),
            ),
            ViewerSectionHeading('Values', isFirst: first == 'Values'),
            TreeDecimalsField(
              label: 'Value decimals',
              value: style.labelDecimals,
              onChanged: (v) =>
                  notifier.update(style.copyWith(labelDecimals: () => v)),
            ),
          ],
        ),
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

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double themeSize = text.bodySmall?.fontSize ?? 12;
    // Errors of the rename and the italic pattern, checked apart.
    final String? renameError =
        check(style.copyWith(italicRule: TreeItalicRule.off).tipFormat);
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
              label: const Text('Align'),
              visualDensity: VisualDensity.compact,
              selected: style.alignTips,
              onSelected: (v) => notifier.update(style.copyWith(alignTips: v)),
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
                in TreeStylePanel._italicRules.entries)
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
        TreeTipTextField(
          fieldKey: const ValueKey('tree-tip-find'),
          label: 'Find',
          value: style.tipFind,
          errorText: renameError == null ? null : 'Invalid regex',
          onChanged: (v) => notifier.update(style.copyWith(tipFind: v)),
        ),
        TreeTipTextField(
          fieldKey: const ValueKey('tree-tip-replace'),
          label: 'Replace',
          value: style.tipReplace,
          hint: style.tipRegex ? r'Text or $1' : 'Text',
          onChanged: (v) => notifier.update(style.copyWith(tipReplace: v)),
        ),
        const SizedBox(height: SeguiSpacing.xs),
        Wrap(
          spacing: SeguiSpacing.xs,
          runSpacing: SeguiSpacing.xs,
          children: [
            FilterChip(
              label: const Text('Regex'),
              visualDensity: VisualDensity.compact,
              selected: style.tipRegex,
              onSelected: (v) => notifier.update(style.copyWith(tipRegex: v)),
            ),
            if (style.tipRegex)
              FilterChip(
                label: const Text('All matches'),
                visualDensity: VisualDensity.compact,
                selected: style.tipAllMatches,
                onSelected: (v) =>
                    notifier.update(style.copyWith(tipAllMatches: v)),
              ),
          ],
        ),
      ],
    );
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
