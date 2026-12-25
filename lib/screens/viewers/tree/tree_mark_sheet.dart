/// Highlights, boxes, or labels the selected clades, puts silhouettes beside
/// them, at their nodes, or on their tips, or edits their marks, in a dialog
/// on larger screens and a bottom sheet on phones.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/color_picker.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/phylopic/phylopic_sheet.dart';
import 'package:segui/screens/shared/phylopic/silhouette_image.dart';
import 'package:segui/screens/viewers/tree/tree_mark_places.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

/// Opens [TreeMarkSheet] for the selection of [controller] and marks the
/// selected clades with a mark of [style]. A silhouette is picked from
/// PhyloPic first. Does nothing without a selection.
Future<void> showTreeMarkSheet(
  BuildContext context,
  TreeViewController controller, {
  TreeMarkStyle style = TreeMarkStyle.branches,
}) async {
  if (!controller.isSelected) return;
  final List<String> names = controller.silhouetteNames;
  FigureSilhouette? silhouette;
  if (style == TreeMarkStyle.silhouette) {
    silhouette = await showPhyloPicSheet(
      context,
      names: names,
      used: controller.source.silhouettes,
    );
    if (silhouette == null || !context.mounted) return;
  }
  final TreeMarkResult? result = await showResponsiveSheet<TreeMarkResult>(
    context: context,
    builder: (context) => TreeMarkSheet(
      style: style,
      count: controller.selectedNodes.length,
      silhouette: silhouette,
      silhouetteSize: controller.silhouetteSize,
      silhouetteNames: names,
      usedSilhouettes: controller.source.silhouettes,
      isClade: controller.isCladeSelection,
    ),
  );
  if (result == null || !controller.isSelected) return;
  controller.markSelection(result.spec);
}

/// Opens [TreeMarkSheet] on the marks of the selected clades of
/// [controller] and saves the edited mark. Does nothing without marks.
Future<void> showTreeMarkEditSheet(
  BuildContext context,
  TreeViewController controller,
) async {
  final List<TreeMarkEntry> entries = controller.selectionMarks;
  if (entries.isEmpty) return;
  final TreeMarkResult? result = await showResponsiveSheet<TreeMarkResult>(
    context: context,
    builder: (context) => TreeMarkSheet(
      style: entries.first.spec.style,
      count: controller.selectedNodes.length,
      entries: entries,
      silhouetteNames: controller.silhouetteNames,
      usedSilhouettes: controller.source.silhouettes,
      hasNode: controller.source.cladeMarkHasNode,
    ),
  );
  final int? index = result?.index;
  if (result == null || index == null) return;
  controller.updateMark(index, result.spec);
}

/// What [TreeMarkSheet] pops: the mark's settings, and the index of the
/// mark edited, or null for a new mark.
typedef TreeMarkResult = ({int? index, TreeMarkSpec spec});

/// Names of the mark styles.
const Map<TreeMarkStyle, String> treeMarkStyleNames = {
  TreeMarkStyle.branches: 'Highlight',
  TreeMarkStyle.box: 'Box',
  TreeMarkStyle.label: 'Label',
  TreeMarkStyle.silhouette: 'Silhouette',
};

/// Where a silhouette goes: once beside the names, at the node, or on every
/// tip.
enum TreeSilhouettePlace {
  beside('Beside names', TreeSilhouetteSide.after, _nameSides),
  node('At node', TreeSilhouetteSide.above, {
    TreeSilhouetteSide.above: 'Above branch',
    TreeSilhouetteSide.below: 'Below branch',
    TreeSilhouetteSide.node: 'On node',
  }),
  tips('Every tip', TreeSilhouetteSide.before, _nameSides);

  const TreeSilhouettePlace(this.label, this.usual, this.sides);

  /// The place of a mark of [spec].
  factory TreeSilhouettePlace.of(TreeMarkSpec spec) => spec.side.isAtNode
      ? node
      : spec.eachTip
          ? tips
          : beside;

  static const Map<TreeSilhouetteSide, String> _nameSides = {
    TreeSilhouetteSide.before: 'Before names',
    TreeSilhouetteSide.after: 'After names',
  };

  final String label;

  /// The position picked first.
  final TreeSilhouetteSide usual;

  /// Positions there, with their names.
  final Map<TreeSilhouetteSide, String> sides;
}

/// Names of the mark alignments past the tip names.
const Map<TreeMarkAlign, String> treeMarkAlignNames = {
  TreeMarkAlign.clade: 'Selection',
  TreeMarkAlign.tree: 'Whole tree',
};

/// Names of the box reaches.
const Map<TreeBoxReach, String> treeBoxReachNames = {
  TreeBoxReach.tips: 'Tip ends',
  TreeBoxReach.names: 'Tip names',
};

/// Names of the directions label text reads in.
const Map<TreeLabelDirection, String> treeLabelDirectionNames = {
  TreeLabelDirection.horizontal: 'Horizontal',
  TreeLabelDirection.vertical: 'Vertical',
};

/// Names of the label positions along a bar.
const Map<TreeLabelAlign, String> treeLabelAlignNames = {
  TreeLabelAlign.top: 'Top',
  TreeLabelAlign.center: 'Center',
  TreeLabelAlign.bottom: 'Bottom',
};

/// Settings of a mark of [style] for [count] selected clades: colored
/// branches, a box, a labeled bar, or a silhouette. Given [entries], edits one of those
/// marks instead, picked at the top. Pops a [TreeMarkResult].
class TreeMarkSheet extends ConsumerStatefulWidget {
  const TreeMarkSheet({
    super.key,
    required this.style,
    required this.count,
    this.entries = const [],
    this.silhouette,
    this.silhouetteSize = 200,
    this.silhouetteNames = const [],
    this.usedSilhouettes = const [],
    this.isClade = false,
    this.hasNode,
  });

  final TreeMarkStyle style;

  /// Number of selected clades.
  final int count;

  /// Marks to edit; empty adds a new mark.
  final List<TreeMarkEntry> entries;

  /// The drawing of a new silhouette, and its height in percent of a row.
  final FigureSilhouette? silhouette;
  final int silhouetteSize;

  /// Names to search first when changing the silhouette.
  final List<String> silhouetteNames;

  /// Silhouettes on the tree, to pick again.
  final List<FigureSilhouette> usedSilhouettes;

  /// Whether a new silhouette can go at a node or on every tip.
  final bool isClade;

  /// Whether the mark at an index can sit at a node.
  final bool Function(int index)? hasNode;

  @override
  ConsumerState<TreeMarkSheet> createState() => _TreeMarkSheetState();
}

class _TreeMarkSheetState extends ConsumerState<TreeMarkSheet> {
  final TextEditingController _label = TextEditingController();
  late TreeMarkStyle _style = widget.style;
  TreeBoxReach _reach = TreeBoxReach.names;
  int _radius = 20;
  TreeLabelLook _look = treeLabelLookDefault;
  TreeMarkAlign _alignTo = TreeMarkAlign.clade;
  late FigureSilhouette? _silhouette = widget.silhouette;
  late int _size = widget.silhouetteSize;
  TreeSilhouettePlace _place = TreeSilhouettePlace.beside;
  TreeSilhouetteSide _side = TreeSilhouetteSide.after;
  bool _flip = false;
  int _opacity = 100;

  /// Mark edited, as a position in the entries; null adds a mark.
  int? _editing;

  /// Null until picked: the second palette color.
  Color? _picked;

  bool get _isLabel => _style == TreeMarkStyle.label;

  bool get _isSilhouette => _style == TreeMarkStyle.silhouette;

  @override
  void initState() {
    super.initState();
    if (widget.entries.isNotEmpty) _edit(0);
  }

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
    final bool isEditing = _editing != null;
    final (String title, String action) = isEditing
        ? switch (_style) {
            TreeMarkStyle.branches => ('Edit highlight', 'Save'),
            TreeMarkStyle.box => ('Edit box', 'Save'),
            TreeMarkStyle.label => ('Edit label', 'Save'),
            TreeMarkStyle.silhouette => ('Edit silhouette', 'Save'),
          }
        : switch (_style) {
            TreeMarkStyle.branches => ('Highlight $clades', 'Highlight'),
            TreeMarkStyle.box => ('Box $clades', 'Add box'),
            TreeMarkStyle.label => ('Label $clades', 'Add label'),
            TreeMarkStyle.silhouette => ('Add silhouette', 'Add silhouette'),
          };
    // Marks past the names line up after names, so alignment applies.
    final bool hasAlignTo = _isLabel ||
        (_isSilhouette && _side == TreeSilhouetteSide.after) ||
        (_style == TreeMarkStyle.box && _reach == TreeBoxReach.names);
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
            onPressed: (_isLabel && value.text.trim().isEmpty) ||
                    (_isSilhouette && _silhouette == null)
                ? null
                : () => _apply(color),
            child: Text(action),
          ),
        ),
      ],
      child: FormCard(
        children: [
          if (widget.entries.length > 1)
            DropdownButtonFormField<int>(
              key: const ValueKey('tree-mark-edit-pick'),
              initialValue: _editing,
              decoration: const InputDecoration(labelText: 'Mark'),
              items: [
                for (int i = 0; i < widget.entries.length; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(_entryName(widget.entries[i])),
                  ),
              ],
              onChanged: (i) {
                if (i != null) setState(() => _edit(i));
              },
            ),
          if (_isLabel) ...[
            FieldWithHelper(
              helper: !isEditing && widget.count > 1
                  ? 'One bar spans all selected clades.'
                  : 'Shown beside the tip names with a bar.',
              child: TextField(
                key: const ValueKey('tree-mark-label'),
                controller: _label,
                autofocus: !isEditing,
                decoration: const InputDecoration(labelText: 'Label'),
                onSubmitted: (_) {
                  if (_label.text.trim().isNotEmpty) _apply(color);
                },
              ),
            ),
            TreeLabelStyleFields(
              look: _look,
              onChanged: (look) => setState(() => _look = look),
            ),
          ],
          if (_style == TreeMarkStyle.box) ...[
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
          if (_silhouette case final FigureSilhouette silhouette
              when _isSilhouette)
            TreeSilhouetteFields(
              silhouette: silhouette,
              color: color,
              places: _places,
              place: _place,
              side: _side,
              size: _size,
              flip: _flip,
              opacity: _opacity,
              onChange: () => _changeSilhouette(context),
              onPlace: _moveTo,
              onSide: (side) => setState(() => _side = side),
              onOpacity: (opacity) => setState(() => _opacity = opacity),
              onSize: (size) => setState(() => _size = size),
              onFlip: (flip) => setState(() => _flip = flip),
            ),
          if (hasAlignTo)
            SheetSection(
              label: 'Align to',
              child: SegmentedButton<TreeMarkAlign>(
                key: const ValueKey('tree-mark-align-to'),
                showSelectedIcon: false,
                segments: [
                  for (final MapEntry<TreeMarkAlign, String> entry
                      in treeMarkAlignNames.entries)
                    ButtonSegment(value: entry.key, label: Text(entry.value)),
                ],
                selected: {_alignTo},
                onSelectionChanged: (value) =>
                    setState(() => _alignTo = value.first),
              ),
            ),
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

  // Where the silhouette can go.
  List<TreeSilhouettePlace> get _places {
    final int? editing = _editing;
    if (editing == null) {
      return widget.isClade
          ? TreeSilhouettePlace.values
          : const [TreeSilhouettePlace.beside];
    }
    final TreeMarkEntry entry = widget.entries[editing];
    return [
      TreeSilhouettePlace.beside,
      if (_place == TreeSilhouettePlace.node ||
          (widget.hasNode?.call(entry.index) ?? false))
        TreeSilhouettePlace.node,
      if (entry.tips > 1 || entry.spec.eachTip) TreeSilhouettePlace.tips,
    ];
  }

  // Moves the silhouette to [place], at the usual size there.
  void _moveTo(TreeSilhouettePlace place) {
    if (place == _place) return;
    setState(() {
      _place = place;
      _side = place.usual;
      _size = switch (place) {
        TreeSilhouettePlace.beside => widget.silhouetteSize,
        TreeSilhouettePlace.node => 200,
        TreeSilhouettePlace.tips => 100,
      };
    });
  }

  // Fills the fields from the entry at [i].
  void _edit(int i) {
    final TreeMarkSpec spec = widget.entries[i].spec;
    _editing = i;
    _style = spec.style;
    _label.text = spec.label;
    _reach = spec.reach;
    _radius = spec.radius;
    _alignTo = spec.alignTo;
    _silhouette = spec.silhouette;
    _place = TreeSilhouettePlace.of(spec);
    _side = spec.side;
    _size = spec.size;
    _flip = spec.flip;
    _opacity = spec.opacity;
    _look = (
      align: spec.align,
      textSize: spec.textSize,
      bold: spec.bold,
      italic: spec.italic,
      barWidth: spec.barWidth,
      shade: spec.shade,
      direction: spec.direction,
    );
    _picked = Color(spec.color);
  }

  String _entryName(TreeMarkEntry entry) {
    final String style = treeMarkStyleNames[entry.spec.style]!;
    if (entry.spec.label.isNotEmpty) return '$style · ${entry.spec.label}';
    if (entry.spec.silhouette case final FigureSilhouette silhouette) {
      return '$style · ${silhouette.name}';
    }
    return '$style · ${entry.tips} tips';
  }

  Future<void> _changeSilhouette(BuildContext context) async {
    final FigureSilhouette? picked = await showPhyloPicSheet(
      context,
      names: widget.silhouetteNames,
      used: widget.usedSilhouettes,
    );
    if (picked != null && mounted) setState(() => _silhouette = picked);
  }

  void _apply(Color color) {
    final int? editing = _editing;
    Navigator.of(context).pop<TreeMarkResult>((
      index: editing == null ? null : widget.entries[editing].index,
      spec: TreeMarkSpec(
        style: _style,
        color: color.toARGB32(),
        label: _isLabel ? _label.text.trim() : '',
        reach: _reach,
        radius: _radius,
        align: _look.align,
        alignTo: _alignTo,
        textSize: _look.textSize,
        bold: _look.bold,
        italic: _look.italic,
        barWidth: _look.barWidth,
        shade: _isLabel && _look.shade,
        direction: _isLabel ? _look.direction : TreeLabelDirection.horizontal,
        silhouette: _isSilhouette ? _silhouette : null,
        side: _side,
        size: _size,
        flip: _isSilhouette && _flip,
        opacity: _isSilhouette ? _opacity : 100,
        eachTip: _isSilhouette && _place == TreeSilhouettePlace.tips,
      ),
    ));
  }

  /// Boxes are translucent fills under tip names; branches and label bars
  /// are lines drawn at full strength.
  String? _warning(Color color) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool isBox = _style == TreeMarkStyle.box;
    return ref.read(colorLibraryProvider).contrastWarning(
          color: isBox
              ? color.withValues(alpha: SeguiTreeLayout.cladeBoxOpacity)
              : color,
          surface: scheme.surface,
          text: isBox ? scheme.onSurface : null,
        );
  }
}

/// Fields of a silhouette mark: the drawing with its credit, where it sits,
/// its size, opacity, and the way it faces.
class TreeSilhouetteFields extends StatelessWidget {
  const TreeSilhouetteFields({
    super.key,
    required this.silhouette,
    required this.color,
    required this.places,
    required this.place,
    required this.side,
    required this.size,
    required this.flip,
    required this.opacity,
    required this.onChange,
    required this.onPlace,
    required this.onSide,
    required this.onOpacity,
    required this.onSize,
    required this.onFlip,
  });

  final FigureSilhouette silhouette;
  final Color color;

  /// Where it can go, and where it goes.
  final List<TreeSilhouettePlace> places;
  final TreeSilhouettePlace place;
  final TreeSilhouetteSide side;

  /// Height in percent of a row.
  final int size;
  final bool flip;

  /// In percent.
  final int opacity;

  /// Picks another drawing.
  final VoidCallback onChange;
  final ValueChanged<TreeSilhouettePlace> onPlace;
  final ValueChanged<TreeSilhouetteSide> onSide;
  final ValueChanged<int> onOpacity;
  final ValueChanged<int> onSize;
  final ValueChanged<bool> onFlip;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: SeguiFormLayout.fieldGap,
      children: [
        SilhouettePreview(
          silhouette: silhouette,
          color: color.withValues(alpha: opacity / 100),
          flip: flip,
          onChange: onChange,
        ),
        if (places.length > 1)
          SheetSection(
            label: 'Place',
            child: SegmentedButton<TreeSilhouettePlace>(
              key: const ValueKey('tree-silhouette-place'),
              showSelectedIcon: false,
              segments: [
                for (final TreeSilhouettePlace p in places)
                  ButtonSegment(value: p, label: Text(p.label)),
              ],
              selected: {place},
              onSelectionChanged: (value) => onPlace(value.first),
            ),
          ),
        SheetSection(
          label: 'Position',
          child: SegmentedButton<TreeSilhouetteSide>(
            key: const ValueKey('tree-silhouette-side'),
            showSelectedIcon: false,
            segments: [
              for (final MapEntry<TreeSilhouetteSide, String> entry
                  in place.sides.entries)
                ButtonSegment(value: entry.key, label: Text(entry.value)),
            ],
            selected: {side},
            onSelectionChanged: (value) => onSide(value.first),
          ),
        ),
        SheetSection(
          label: 'Size',
          child: FieldWithHelper(
            helper: place == TreeSilhouettePlace.tips
                ? 'At most as tall as a row.'
                : side == TreeSilhouetteSide.before
                    ? 'At most as tall as the marked rows.'
                    : null,
            child: TreePercentSlider(
              key: const ValueKey('tree-silhouette-size'),
              value: size,
              min: 50,
              max: place == TreeSilhouettePlace.tips ? 100 : 1000,
              step: place == TreeSilhouettePlace.tips ? 10 : 50,
              onChanged: onSize,
            ),
          ),
        ),
        SheetSection(
          label: 'Opacity',
          child: TreePercentSlider(
            key: const ValueKey('tree-silhouette-opacity'),
            value: opacity,
            min: 10,
            max: 100,
            step: 10,
            onChanged: onOpacity,
          ),
        ),
        SwitchForm(
          key: const ValueKey('tree-silhouette-flip'),
          label: 'Flip',
          value: flip,
          onPressed: onFlip,
        ),
      ],
    );
  }
}

/// How a clade label looks: where its text sits and which way it reads, the
/// text size and style, the bar width, and whether its rows are shaded.
typedef TreeLabelLook = ({
  TreeLabelAlign align,
  int textSize,
  bool bold,
  bool italic,
  int barWidth,
  bool shade,
  TreeLabelDirection direction,
});

/// The usual look of a clade label.
const TreeLabelLook treeLabelLookDefault = (
  align: TreeLabelAlign.center,
  textSize: 100,
  bold: false,
  italic: false,
  barWidth: 100,
  shade: false,
  direction: TreeLabelDirection.horizontal,
);

/// Fields that set a [TreeLabelLook], shared by the label and group sheets.
class TreeLabelStyleFields extends StatelessWidget {
  const TreeLabelStyleFields({
    super.key,
    required this.look,
    required this.onChanged,
  });

  final TreeLabelLook look;
  final ValueChanged<TreeLabelLook> onChanged;

  @override
  Widget build(BuildContext context) {
    final TreeLabelLook l = look;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: SeguiFormLayout.fieldGap,
      children: [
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
            selected: {l.align},
            onSelectionChanged: (value) => onChanged((
              align: value.first,
              textSize: l.textSize,
              bold: l.bold,
              italic: l.italic,
              barWidth: l.barWidth,
              shade: l.shade,
              direction: l.direction,
            )),
          ),
        ),
        SheetSection(
          label: 'Text direction',
          child: FieldWithHelper(
            helper: l.direction == TreeLabelDirection.vertical
                ? 'Text longer than its bar stays horizontal'
                : null,
            child: SegmentedButton<TreeLabelDirection>(
              key: const ValueKey('tree-mark-direction'),
              showSelectedIcon: false,
              segments: [
                for (final MapEntry<TreeLabelDirection, String> entry
                    in treeLabelDirectionNames.entries)
                  ButtonSegment(value: entry.key, label: Text(entry.value)),
              ],
              selected: {l.direction},
              onSelectionChanged: (value) => onChanged((
                align: l.align,
                textSize: l.textSize,
                bold: l.bold,
                italic: l.italic,
                barWidth: l.barWidth,
                shade: l.shade,
                direction: value.first,
              )),
            ),
          ),
        ),
        SheetSection(
          label: 'Text size',
          child: TreePercentSlider(
            key: const ValueKey('tree-mark-text-size'),
            value: l.textSize,
            min: 50,
            max: 300,
            step: 10,
            onChanged: (v) => onChanged((
              align: l.align,
              textSize: v,
              bold: l.bold,
              italic: l.italic,
              barWidth: l.barWidth,
              shade: l.shade,
              direction: l.direction,
            )),
          ),
        ),
        SheetSection(
          label: 'Text style',
          child: Wrap(
            spacing: SeguiSpacing.xs,
            children: [
              FilterChip(
                key: const ValueKey('tree-mark-bold'),
                label: const Text('Bold'),
                selected: l.bold,
                onSelected: (v) => onChanged((
                  align: l.align,
                  textSize: l.textSize,
                  bold: v,
                  italic: l.italic,
                  barWidth: l.barWidth,
                  shade: l.shade,
                  direction: l.direction,
                )),
              ),
              FilterChip(
                key: const ValueKey('tree-mark-italic'),
                label: const Text('Italic'),
                selected: l.italic,
                onSelected: (v) => onChanged((
                  align: l.align,
                  textSize: l.textSize,
                  bold: l.bold,
                  italic: v,
                  barWidth: l.barWidth,
                  shade: l.shade,
                  direction: l.direction,
                )),
              ),
            ],
          ),
        ),
        SheetSection(
          label: 'Bar width',
          child: TreePercentSlider(
            key: const ValueKey('tree-mark-bar-width'),
            value: l.barWidth,
            min: 50,
            max: 400,
            step: 25,
            onChanged: (v) => onChanged((
              align: l.align,
              textSize: l.textSize,
              bold: l.bold,
              italic: l.italic,
              barWidth: v,
              shade: l.shade,
              direction: l.direction,
            )),
          ),
        ),
        SwitchForm(
          key: const ValueKey('tree-mark-shade'),
          label: 'Shade group',
          helper: 'Band fading from the bar to the tips',
          value: l.shade,
          onPressed: (v) => onChanged((
            align: l.align,
            textSize: l.textSize,
            bold: l.bold,
            italic: l.italic,
            barWidth: l.barWidth,
            shade: v,
            direction: l.direction,
          )),
        ),
      ],
    );
  }
}

/// A slider of a size in percent from [min] to [max] in [step]s, with the
/// value after it.
class TreePercentSlider extends StatelessWidget {
  const TreePercentSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
  });

  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final int shown = value.clamp(min, max);
    return Row(
      children: [
        Expanded(
          child: Slider(
            value: shown.toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: (max - min) ~/ step,
            label: '$shown%',
            onChanged: (v) => onChanged(v.round()),
          ),
        ),
        SizedBox(
          width: SeguiSpacing.xxxl,
          child: Text(
            '$shown%',
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
      ],
    );
  }
}
