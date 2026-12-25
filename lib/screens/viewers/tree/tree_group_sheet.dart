/// Labels runs of tips that share the start of their names, such as a
/// species beside its vouchers, in a dialog on larger screens and a bottom
/// sheet on phones.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/color_picker.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/viewers/tree/tree_mark_sheet.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/themes.dart';

/// Opens [TreeGroupSheet] and labels the shared names of [controller]:
/// in the selected clades, or the whole tree without a selection.
Future<void> showTreeGroupSheet(
  BuildContext context,
  TreeViewController controller,
) async {
  final TreeGroupSpec? spec = await showResponsiveSheet<TreeGroupSpec>(
    context: context,
    builder: (context) => TreeGroupSheet(
      isSelection: controller.isSelected,
      checkPattern: controller.source.tipGroupError,
    ),
  );
  if (spec == null) return;
  controller.groupTips(spec);
}

/// Most words a group can share.
const int treeGroupMaxWords = 4;

/// Settings of labels for neighboring tips that share their first words.
/// Pops a [TreeGroupSpec].
class TreeGroupSheet extends ConsumerStatefulWidget {
  const TreeGroupSheet({
    super.key,
    required this.isSelection,
    required this.checkPattern,
  });

  /// Whether the labels go on the selected clades, not the whole tree.
  final bool isSelection;

  /// Returns the error of an invalid pattern, or null.
  final String? Function(String pattern) checkPattern;

  @override
  ConsumerState<TreeGroupSheet> createState() => _TreeGroupSheetState();
}

class _TreeGroupSheetState extends ConsumerState<TreeGroupSheet> {
  final TextEditingController _pattern = TextEditingController();
  int _words = 2;
  bool _abbreviate = false;
  bool _hide = true;
  TreeLabelLook _look = (
    align: treeLabelLookDefault.align,
    textSize: treeLabelLookDefault.textSize,
    bold: treeLabelLookDefault.bold,
    italic: true,
    barWidth: treeLabelLookDefault.barWidth,
    shade: treeLabelLookDefault.shade,
    direction: treeLabelLookDefault.direction,
  );
  TreeMarkAlign _alignTo = TreeMarkAlign.tree;

  /// Null until picked: the second palette color.
  Color? _picked;

  @override
  void dispose() {
    _pattern.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<Color> series = SeguiColors.of(context).series;
    final Color color = _picked ?? series[1 % series.length];
    return SheetContent(
      title: 'Label shared names',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _pattern,
          builder: (context, value, _) => FilledButton(
            key: const ValueKey('tree-group-apply'),
            onPressed:
                _patternError(value.text) == null ? () => _apply(color) : null,
            child: const Text('Add labels'),
          ),
        ),
      ],
      child: FormCard(
        children: [
          FieldWithHelper(
            helper: widget.isSelection
                ? 'Groups neighboring tips in the selected clades.'
                : 'Groups neighboring tips in the whole tree.',
            child: SheetSection(
              label: 'Shared words',
              child: SegmentedButton<int>(
                key: const ValueKey('tree-group-words'),
                showSelectedIcon: false,
                segments: [
                  for (int i = 1; i <= treeGroupMaxWords; i++)
                    ButtonSegment(value: i, label: Text('$i')),
                ],
                selected: {_words},
                onSelectionChanged: (v) => setState(() => _words = v.first),
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _pattern,
            builder: (context, value, _) => FieldWithHelper(
              helper: 'Optional. The first group in ( ) is shared.',
              child: TextField(
                key: const ValueKey('tree-group-pattern'),
                controller: _pattern,
                decoration: InputDecoration(
                  labelText: 'Pattern',
                  errorText: _patternError(value.text),
                ),
              ),
            ),
          ),
          SwitchForm(
            key: const ValueKey('tree-group-abbreviate'),
            label: 'Abbreviate genus',
            helper: 'C. nigripes',
            value: _abbreviate,
            onPressed: (v) => setState(() => _abbreviate = v),
          ),
          SwitchForm(
            key: const ValueKey('tree-group-hide'),
            label: 'Hide shared text',
            helper: 'Tip names show only the rest',
            value: _hide,
            onPressed: (v) => setState(() => _hide = v),
          ),
          TreeLabelStyleFields(
            look: _look,
            onChanged: (look) => setState(() => _look = look),
          ),
          SheetSection(
            label: 'Align to',
            child: SegmentedButton<TreeMarkAlign>(
              key: const ValueKey('tree-group-align-to'),
              showSelectedIcon: false,
              segments: [
                for (final MapEntry<TreeMarkAlign, String> entry
                    in treeMarkAlignNames.entries)
                  ButtonSegment(value: entry.key, label: Text(entry.value)),
              ],
              selected: {_alignTo},
              onSelectionChanged: (v) => setState(() => _alignTo = v.first),
            ),
          ),
          SheetSection(
            label: 'Color',
            child: SeguiColorPicker(
              keyPrefix: 'tree-group-color',
              selected: color,
              warning: _warning(color),
              onChanged: (c) => setState(() => _picked = c),
            ),
          ),
        ],
      ),
    );
  }

  String? _patternError(String pattern) =>
      pattern.trim().isEmpty ? null : widget.checkPattern(pattern.trim());

  void _apply(Color color) {
    Navigator.of(context).pop<TreeGroupSpec>(
      TreeGroupSpec(
        words: _words,
        pattern: _pattern.text.trim(),
        abbreviate: _abbreviate,
        hideShared: _hide,
        mark: TreeMarkSpec(
          style: TreeMarkStyle.label,
          color: color.toARGB32(),
          label: '',
          reach: TreeBoxReach.names,
          radius: 0,
          align: _look.align,
          alignTo: _alignTo,
          textSize: _look.textSize,
          bold: _look.bold,
          italic: _look.italic,
          barWidth: _look.barWidth,
          shade: _look.shade,
          direction: _look.direction,
        ),
      ),
    );
  }

  // Label bars are lines drawn at full strength.
  String? _warning(Color color) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ref
        .read(colorLibraryProvider)
        .contrastWarning(color: color, surface: scheme.surface);
  }
}
