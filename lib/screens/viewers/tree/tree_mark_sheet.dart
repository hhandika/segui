/// Highlights, boxes, or labels the selected clades, in a dialog on larger screens
/// and a bottom sheet on phones.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/color_picker.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

/// Opens [TreeMarkSheet] for the selection of [controller] and marks the
/// selected clades with a mark of [style]. Does nothing without a
/// selection.
Future<void> showTreeMarkSheet(
  BuildContext context,
  TreeViewController controller, {
  TreeMarkStyle style = TreeMarkStyle.branches,
}) async {
  if (!controller.isSelected) return;
  final TreeMarkSpec? spec = await showResponsiveSheet<TreeMarkSpec>(
    context: context,
    builder: (context) => TreeMarkSheet(
      style: style,
      count: controller.selectedNodes.length,
    ),
  );
  if (spec == null || !controller.isSelected) return;
  controller.markSelection(spec);
}

/// Names of the box reaches.
const Map<TreeBoxReach, String> treeBoxReachNames = {
  TreeBoxReach.tips: 'Tip ends',
  TreeBoxReach.names: 'Tip names',
};

/// Names of the label positions along a bar.
const Map<TreeLabelAlign, String> treeLabelAlignNames = {
  TreeLabelAlign.top: 'Top',
  TreeLabelAlign.center: 'Center',
  TreeLabelAlign.bottom: 'Bottom',
};

/// Settings of a mark of [style] for [count] selected clades: colored
/// branches, a box, or a labeled bar. Pops a [TreeMarkSpec].
class TreeMarkSheet extends ConsumerStatefulWidget {
  const TreeMarkSheet({super.key, required this.style, required this.count});

  final TreeMarkStyle style;

  /// Number of selected clades.
  final int count;

  @override
  ConsumerState<TreeMarkSheet> createState() => _TreeMarkSheetState();
}

class _TreeMarkSheetState extends ConsumerState<TreeMarkSheet> {
  final TextEditingController _label = TextEditingController();
  TreeBoxReach _reach = TreeBoxReach.names;
  int _radius = 20;
  TreeLabelAlign _align = TreeLabelAlign.center;

  /// Null until picked: the second palette color.
  Color? _picked;

  bool get _isLabel => widget.style == TreeMarkStyle.label;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<Color> series = SeguiColors.of(context).series;
    final Color color = _picked ?? series[1 % series.length];
    final String clades =
        widget.count == 1 ? 'clade' : '${widget.count} clades';
    final (String title, String action) = switch (widget.style) {
      TreeMarkStyle.branches => ('Highlight $clades', 'Highlight'),
      TreeMarkStyle.box => ('Box $clades', 'Add box'),
      TreeMarkStyle.label => ('Label $clades', 'Add label'),
    };
    return SheetContent(
      title: title,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _label,
          builder: (context, value, _) => FilledButton(
            key: const ValueKey('tree-mark-apply'),
            onPressed: _isLabel && value.text.trim().isEmpty
                ? null
                : () => _apply(color),
            child: Text(action),
          ),
        ),
      ],
      child: FormCard(
        children: [
          if (_isLabel) ...[
            FieldWithHelper(
              helper: widget.count > 1
                  ? 'One bar spans all selected clades.'
                  : 'Shown beside the tip names with a bar.',
              child: TextField(
                key: const ValueKey('tree-mark-label'),
                controller: _label,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Label'),
                onSubmitted: (_) {
                  if (_label.text.trim().isNotEmpty) _apply(color);
                },
              ),
            ),
            SheetSection(
              label: 'Label position',
              child: SegmentedButton<TreeLabelAlign>(
                key: const ValueKey('tree-mark-align'),
                showSelectedIcon: false,
                segments: [
                  for (final MapEntry<TreeLabelAlign, String> entry
                      in treeLabelAlignNames.entries)
                    ButtonSegment(value: entry.key, label: Text(entry.value)),
                ],
                selected: {_align},
                onSelectionChanged: (value) =>
                    setState(() => _align = value.first),
              ),
            ),
          ],
          if (widget.style == TreeMarkStyle.box) ...[
            SheetSection(
              label: 'Reach',
              child: SegmentedButton<TreeBoxReach>(
                key: const ValueKey('tree-mark-reach'),
                showSelectedIcon: false,
                segments: [
                  for (final MapEntry<TreeBoxReach, String> entry
                      in treeBoxReachNames.entries)
                    ButtonSegment(value: entry.key, label: Text(entry.value)),
                ],
                selected: {_reach},
                onSelectionChanged: (value) =>
                    setState(() => _reach = value.first),
              ),
            ),
            SheetSection(
              label: 'Corners',
              child: Row(
                children: [
                  Expanded(
                    child: Slider(
                      key: const ValueKey('tree-mark-radius'),
                      value: _radius.toDouble(),
                      max: 100,
                      divisions: 20,
                      label: '$_radius%',
                      onChanged: (v) => setState(() => _radius = v.round()),
                    ),
                  ),
                  SizedBox(
                    width: SeguiSpacing.xxxl,
                    child: Text(
                      _radius == 0 ? 'Square' : '$_radius%',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ],
              ),
            ),
          ],
          SheetSection(
            label: 'Color',
            child: SeguiColorPicker(
              keyPrefix: 'tree-mark-color',
              selected: color,
              warning: _warning(color),
              onChanged: (c) => setState(() => _picked = c),
            ),
          ),
        ],
      ),
    );
  }

  void _apply(Color color) {
    Navigator.of(context).pop<TreeMarkSpec>(TreeMarkSpec(
      style: widget.style,
      color: color.toARGB32(),
      label: _isLabel ? _label.text.trim() : '',
      reach: _reach,
      radius: _radius,
      align: _align,
    ));
  }

  /// Boxes are translucent fills under tip names; branches and label bars
  /// are lines drawn at full strength.
  String? _warning(Color color) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool isBox = widget.style == TreeMarkStyle.box;
    return ref.read(colorLibraryProvider).contrastWarning(
          color: isBox
              ? color.withValues(alpha: SeguiTreeLayout.cladeBoxOpacity)
              : color,
          surface: scheme.surface,
          text: isBox ? scheme.onSurface : null,
        );
  }
}
