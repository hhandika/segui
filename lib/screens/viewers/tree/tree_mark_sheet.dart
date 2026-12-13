/// Highlights or labels the selected clades, in a dialog on larger screens
/// and a bottom sheet on phones.
library;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

/// How to mark the selected clades: a highlight [style] or a label with
/// [label], in [color] (`0xAARRGGBB`).
typedef TreeMarkRequest = ({TreeMarkStyle style, int color, String label});

/// Opens [TreeMarkSheet] for the selection of [controller] and marks the
/// selected clades as chosen. [isLabel] opens it for a clade label instead
/// of a highlight. Does nothing without a selection.
Future<void> showTreeMarkSheet(
  BuildContext context,
  TreeViewController controller, {
  bool isLabel = false,
}) async {
  if (!controller.isSelected) return;
  final List<int> nodes = controller.selectedNodes;
  final TreeMarkRequest? request = await showResponsiveSheet<TreeMarkRequest>(
    context: context,
    builder: (context) => TreeMarkSheet(
      isLabel: isLabel,
      count: nodes.length,
    ),
  );
  if (request == null || !controller.isSelected) return;
  if (request.style == TreeMarkStyle.label) {
    controller.labelSelection(request.label, request.color);
  } else {
    controller.highlightSelection(request.style, request.color);
  }
}

/// Names of the highlight styles.
const Map<TreeMarkStyle, String> treeHighlightNames = {
  TreeMarkStyle.branches: 'Branches',
  TreeMarkStyle.box: 'Box',
};

/// A highlight style or a clade label, and a color, for [count] selected
/// clades. Pops a [TreeMarkRequest].
class TreeMarkSheet extends StatefulWidget {
  const TreeMarkSheet({super.key, required this.isLabel, required this.count});

  /// Labels the clades instead of highlighting them.
  final bool isLabel;

  /// Number of selected clades.
  final int count;

  @override
  State<TreeMarkSheet> createState() => _TreeMarkSheetState();
}

class _TreeMarkSheetState extends State<TreeMarkSheet> {
  final TextEditingController _label = TextEditingController();
  TreeMarkStyle _style = TreeMarkStyle.branches;
  int _colorIndex = 1;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<Color> colors = SeguiColors.of(context).series;
    final String clades =
        widget.count == 1 ? 'clade' : '${widget.count} clades';
    return SheetContent(
      title: widget.isLabel ? 'Label $clades' : 'Highlight $clades',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _label,
          builder: (context, value, _) => FilledButton(
            onPressed: widget.isLabel && value.text.trim().isEmpty
                ? null
                : () => _apply(colors),
            child: Text(widget.isLabel ? 'Add label' : 'Highlight'),
          ),
        ),
      ],
      child: FormCard(
        children: [
          if (widget.isLabel)
            FieldWithHelper(
              helper: 'Shown beside the tip names with a bar.',
              child: TextField(
                key: const ValueKey('tree-mark-label'),
                controller: _label,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Label'),
                onSubmitted: (_) {
                  if (_label.text.trim().isNotEmpty) _apply(colors);
                },
              ),
            )
          else
            SheetSection(
              label: 'Style',
              child: SegmentedButton<TreeMarkStyle>(
                key: const ValueKey('tree-mark-style'),
                showSelectedIcon: false,
                segments: [
                  for (final MapEntry<TreeMarkStyle, String> entry
                      in treeHighlightNames.entries)
                    ButtonSegment(value: entry.key, label: Text(entry.value)),
                ],
                selected: {_style},
                onSelectionChanged: (value) =>
                    setState(() => _style = value.first),
              ),
            ),
          SheetSection(
            label: 'Color',
            child: Wrap(
              spacing: SeguiSpacing.sm,
              runSpacing: SeguiSpacing.sm,
              children: [
                for (int i = 0; i < colors.length; i++)
                  TreeMarkSwatch(
                    key: ValueKey('tree-mark-color-$i'),
                    color: colors[i],
                    isSelected: i == _colorIndex,
                    onTap: () => setState(() => _colorIndex = i),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _apply(List<Color> colors) {
    final int color =
        colors[_colorIndex.clamp(0, colors.length - 1)].toARGB32();
    Navigator.of(context).pop<TreeMarkRequest>((
      style: widget.isLabel ? TreeMarkStyle.label : _style,
      color: color,
      label: _label.text.trim(),
    ));
  }
}

/// A round color choice, ringed when selected.
class TreeMarkSwatch extends StatelessWidget {
  const TreeMarkSwatch({
    super.key,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: isSelected,
      child: InkResponse(
        onTap: onTap,
        radius: SeguiControlSize.swatch,
        child: Container(
          width: SeguiControlSize.swatch,
          height: SeguiControlSize.swatch,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: isSelected ? scheme.onSurface : scheme.outlineVariant,
              width: isSelected ? SeguiStroke.regular : SeguiStroke.thin,
            ),
          ),
        ),
      ),
    );
  }
}
