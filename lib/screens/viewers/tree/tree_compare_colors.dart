/// Colors of the lines between linked tips of two trees side by side.
library;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/color_picker.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/styles/design_tokens.dart';

/// Opens [TreeLinkColorSheet] for [compare].
Future<void> showTreeLinkColorSheet(
  BuildContext context,
  TreeCompareController compare,
) {
  return showResponsiveSheet<void>(
    context: context,
    builder: (context) => SheetContent(
      title: 'Line colors',
      hasDone: true,
      child: TreeLinkColorSheet(compare: compare),
    ),
  );
}

/// How lines are colored, the plain line color, and colors painted on the
/// selected clade.
class TreeLinkColorSheet extends StatefulWidget {
  const TreeLinkColorSheet({super.key, required this.compare});

  final TreeCompareController compare;

  @override
  State<TreeLinkColorSheet> createState() => _TreeLinkColorSheetState();
}

class _TreeLinkColorSheetState extends State<TreeLinkColorSheet> {
  // Color to paint the selected clade with; null until picked.
  Color? _paint;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.compare,
      builder: (context, _) {
        final TreeCompareController compare = widget.compare;
        final Color paint = _paint ?? scheme.primary;
        final bool isSelected = compare.active.isSelected;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: SeguiSpacing.xl,
          children: [
            SheetSection(
              label: 'Color by',
              child: SegmentedButton<TreeLinkColorMode>(
                key: const ValueKey('tree-link-color-mode'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: TreeLinkColorMode.plain,
                    label: Text('One color'),
                  ),
                  ButtonSegment(
                    value: TreeLinkColorMode.cladeMarks,
                    label: Text('Clade marks'),
                  ),
                  ButtonSegment(
                    value: TreeLinkColorMode.status,
                    label: Text('Moved tips'),
                  ),
                ],
                selected: {compare.linkColorMode},
                onSelectionChanged: (value) =>
                    compare.setLinkColorMode(value.first),
              ),
            ),
            SheetSection(
              label: 'Line color',
              child: FieldWithHelper(
                helper: 'Lines without another color.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: SeguiSpacing.sm,
                  children: [
                    SeguiColorPicker(
                      keyPrefix: 'tree-link-color',
                      selected:
                          Color(compare.linkColor ?? scheme.outline.toARGB32()),
                      onChanged: (color) =>
                          compare.setLinkColor(color.toARGB32()),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.restart_alt_rounded),
                      label: const Text('Theme color'),
                      onPressed: compare.linkColor == null
                          ? null
                          : () => compare.setLinkColor(null),
                    ),
                  ],
                ),
              ),
            ),
            SheetSection(
              label: 'Selected clade',
              child: FieldWithHelper(
                helper: isSelected
                    ? 'Colors the lines of its tips.'
                    : 'Select a clade in either tree.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: SeguiSpacing.sm,
                  children: [
                    SeguiColorPicker(
                      keyPrefix: 'tree-link-paint',
                      selected: paint,
                      onChanged: (color) => setState(() => _paint = color),
                    ),
                    Wrap(
                      spacing: SeguiSpacing.sm,
                      runSpacing: SeguiSpacing.sm,
                      children: [
                        FilledButton.tonalIcon(
                          key: const ValueKey('tree-link-paint-apply'),
                          icon: const Icon(Icons.format_color_fill_rounded),
                          label: const Text('Color lines'),
                          onPressed: isSelected
                              ? () => compare.paintSelectedClade(
                                    paint.toARGB32(),
                                  )
                              : null,
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.format_color_reset_rounded),
                          label: const Text('Clear colors'),
                          onPressed: compare.hasPaintedLinks
                              ? compare.clearLinkPaint
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
