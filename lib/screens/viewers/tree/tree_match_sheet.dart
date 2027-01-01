/// Finds a silhouette for each tip of the selected clades and lets the user
/// review them, in a dialog on larger screens and a bottom sheet on phones.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/color_picker.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/phylopic/phylopic_sheet.dart';
import 'package:segui/screens/shared/phylopic/silhouette_image.dart';
import 'package:segui/screens/viewers/tree/tree_mark_sheet.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/phylopic/phylopic.dart';
import 'package:segui/services/phylopic/tip_matcher.dart';
import 'package:segui/services/providers/phylopic.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

/// Opens [TreeMatchSheet] for the selected clades of [controller] and marks
/// their tips with the silhouettes kept. Does nothing without a clade.
Future<void> showTreeMatchSheet(
  BuildContext context,
  TreeViewController controller,
) async {
  if (!controller.isCladeSelection) return;
  final List<TipNameGroup> groups =
      groupTipNames(controller.source.tipNamesUnder(controller.selectedNodes));
  final List<TreeTipMarks>? marks =
      await showResponsiveSheet<List<TreeTipMarks>>(
    context: context,
    builder: (context) => TreeMatchSheet(groups: groups),
  );
  if (marks != null) controller.markTips(marks);
}

/// Why tips cannot be matched, or null when they can.
String? treeMatchReason(TreeViewController controller) => !controller.isSelected
    ? 'Select a branch first'
    : controller.isCladeSelection
        ? null
        : 'Select an inner branch';

/// Tips and the silhouette to mark them with.
typedef TreeTipMarks = ({List<int> nodes, TreeMarkSpec spec});

// The silhouette of a name: one PhyloPic lists, or one picked instead.
class _Match {
  _Match(this.group, this.image);

  final TipNameGroup group;
  final PhyloPicImage? image;
  FigureSilhouette? silhouette;
  bool isKept = true;

  bool get isFound => image != null || silhouette != null;
}

/// Names of [groups] with the silhouettes found for them, to keep, change,
/// or leave out, and how they look. Pops the [TreeTipMarks] kept.
class TreeMatchSheet extends ConsumerStatefulWidget {
  const TreeMatchSheet({super.key, required this.groups});

  final List<TipNameGroup> groups;

  @override
  ConsumerState<TreeMatchSheet> createState() => _TreeMatchSheetState();
}

class _TreeMatchSheetState extends ConsumerState<TreeMatchSheet> {
  late final List<TipNameGroup> _groups =
      widget.groups.take(tipMatchMost).toList();
  final Map<TipNameGroup, _Match> _matches = {};
  PhyloPicLicense _license = PhyloPicLicense.any;
  late TipMatcher _matcher = _newMatcher();
  CancelToken _cancel = CancelToken();
  bool _isSearching = false;
  bool _isAdding = false;
  String? _error;
  TreeSilhouetteSide _side = TreeSilhouetteSide.before;
  int _size = 100;
  Color? _picked;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Color> series = SeguiColors.of(context).series;
    final Color color = _picked ?? series[1 % series.length];
    final List<_Match> found = [
      for (final TipNameGroup group in _groups)
        if (_matches[group] case final _Match match when match.isFound) match,
    ];
    final List<_Match> missing = [
      for (final TipNameGroup group in _groups)
        if (_matches[group] case final _Match match when !match.isFound) match,
    ];
    final int kept = found.where((m) => m.isKept).length;
    final int left = widget.groups.length - _groups.length;
    return SheetContent(
      title: 'Match silhouettes to tips',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('tree-match-apply'),
          onPressed: kept == 0 || _isSearching || _isAdding
              ? null
              : () => unawaited(_apply(found, color)),
          child: Text(_isAdding ? 'Adding…' : 'Add $kept'),
        ),
      ],
      child: FormCard(
        children: [
          DropdownButtonFormField<PhyloPicLicense>(
            key: const ValueKey('tree-match-license'),
            initialValue: _license,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'License'),
            items: [
              for (final PhyloPicLicense license in PhyloPicLicense.values)
                DropdownMenuItem(value: license, child: Text(license.label)),
            ],
            onChanged: _isAdding ? null : _onLicense,
          ),
          if (_isSearching) ...[
            LinearProgressIndicator(
              value: _groups.isEmpty ? null : _matches.length / _groups.length,
            ),
            _TreeMatchNotice(
              text: 'Searching ${_matches.length} of ${_groups.length} names',
              action: 'Stop',
              onAction: _stop,
            ),
          ] else if (_error case final String error)
            _TreeMatchNotice(
              text: error,
              action: 'Try again',
              onAction: () => unawaited(_search()),
            )
          else if (_groups.isEmpty)
            const _TreeMatchNotice(text: 'No names to search in these tips.')
          else if (_matches.length < _groups.length)
            _TreeMatchNotice(
              text: 'Stopped at ${_matches.length} of ${_groups.length} names',
              action: 'Continue',
              onAction: () => unawaited(_search()),
            ),
          if (left > 0)
            _TreeMatchNotice(
              text: 'Only the first $tipMatchMost names are searched. '
                  '$left left out.',
            ),
          if (found.isNotEmpty)
            Column(
              children: [
                for (final _Match match in found)
                  _TreeMatchRow(
                    key: ValueKey('tree-match-${match.group.names.first}'),
                    match: match,
                    onKeep: (keep) => setState(() => match.isKept = keep),
                    onChange: () => unawaited(_change(match)),
                  ),
              ],
            ),
          if (missing.isNotEmpty)
            SheetSection(
              label: 'No silhouette found',
              child: Wrap(
                spacing: SeguiSpacing.xs,
                runSpacing: SeguiSpacing.xs,
                children: [
                  for (final _Match match in missing)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(match.group.name),
                      tooltip: 'Select a silhouette',
                      onPressed: () => unawaited(_change(match)),
                    ),
                ],
              ),
            ),
          if (found.isNotEmpty) ...[
            SheetSection(
              label: 'Position',
              child: SegmentedButton<TreeSilhouetteSide>(
                key: const ValueKey('tree-match-side'),
                showSelectedIcon: false,
                segments: [
                  for (final MapEntry<TreeSilhouetteSide, String> entry
                      in TreeSilhouettePlace.tips.sides.entries)
                    ButtonSegment(value: entry.key, label: Text(entry.value)),
                ],
                selected: {_side},
                onSelectionChanged: (value) =>
                    setState(() => _side = value.first),
              ),
            ),
            SheetSection(
              label: 'Size',
              child: TreePercentSlider(
                key: const ValueKey('tree-match-size'),
                value: _size,
                min: 50,
                max: 100,
                step: 10,
                onChanged: (size) => setState(() => _size = size),
              ),
            ),
            SheetSection(
              label: 'Color',
              child: SeguiColorPicker(
                keyPrefix: 'tree-match-color',
                selected: color,
                onChanged: (c) => setState(() => _picked = c),
              ),
            ),
          ],
          Text(
            'Names are sent to PhyloPic.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  TipMatcher _newMatcher() =>
      TipMatcher(ref.read(phyloPicProvider), license: _license);

  void _onLicense(PhyloPicLicense? license) {
    if (license == null || license == _license) return;
    _cancel.cancel();
    setState(() {
      _license = license;
      _matcher = _newMatcher();
      // Silhouettes picked by hand stay.
      _matches.removeWhere((_, match) => match.silhouette == null);
    });
    unawaited(_search());
  }

  void _stop() {
    _cancel.cancel();
    setState(() => _isSearching = false);
  }

  // Looks up the names without an answer yet.
  Future<void> _search() async {
    final CancelToken cancel = _cancel = CancelToken();
    final List<TipNameGroup> open = [
      for (final TipNameGroup group in _groups)
        if (!_matches.containsKey(group)) group,
    ];
    if (open.isEmpty) {
      if (_isSearching) setState(() => _isSearching = false);
      return;
    }
    setState(() {
      _isSearching = true;
      _error = null;
    });
    String? error;
    try {
      await _matcher.match(
        open,
        cancel: cancel,
        onMatch: (group, image) {
          if (!mounted || cancel.isCancelled) return;
          setState(() => _matches[group] = _Match(group, image));
        },
      );
    } on DatabaseCancelled {
      return;
    } on DatabaseException catch (e) {
      error = e.message;
    }
    if (!mounted || cancel.isCancelled) return;
    setState(() {
      _isSearching = false;
      _error = error;
    });
  }

  Future<void> _change(_Match match) async {
    final FigureSilhouette? silhouette = await showPhyloPicSheet(
      context,
      names: match.group.names,
      used: [
        for (final _Match other in _matches.values)
          if (other.silhouette case final FigureSilhouette used) used,
      ],
      usedLabel: 'Already selected',
    );
    if (silhouette == null || !mounted) return;
    setState(() {
      match
        ..silhouette = silhouette
        ..isKept = true;
    });
  }

  // Downloads the drawings kept, each once, and closes with their marks.
  Future<void> _apply(List<_Match> found, Color color) async {
    setState(() {
      _isAdding = true;
      _error = null;
    });
    final CancelToken cancel = _cancel = CancelToken();
    final PhyloPicService service = ref.read(phyloPicProvider);
    final SilhouetteTools tools = ref.read(silhouetteToolsProvider);
    final List<_Match> kept = found.where((m) => m.isKept).toList();
    final Map<String, PhyloPicImage> images = {
      for (final _Match match in kept)
        if (match.silhouette == null) match.image!.id: match.image!,
    };
    final Map<String, FigureSilhouette> drawings = {};
    final Set<String> unusable = {};
    String? error;
    try {
      await runParallel(images.values, (image) async {
        final FigureSilhouette silhouette =
            await service.download(image, cancel: cancel);
        try {
          tools.ratio(silhouette);
          drawings[image.id] = silhouette;
        } on Object {
          unusable.add(image.id);
        }
      });
    } on DatabaseCancelled {
      return;
    } on DatabaseException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    if (error == null && unusable.isEmpty) {
      Navigator.of(context).pop(_marksOf(kept, drawings, color));
      return;
    }
    setState(() {
      _isAdding = false;
      for (final _Match match in kept) {
        if (match.silhouette == null && unusable.contains(match.image!.id)) {
          match.isKept = false;
        }
      }
      _error = error ??
          'Some silhouettes cannot be used and were unchecked. '
              'Change them or add the rest.';
    });
  }

  // One mark for each drawing, on all the tips that share it.
  List<TreeTipMarks> _marksOf(
    List<_Match> kept,
    Map<String, FigureSilhouette> drawings,
    Color color,
  ) {
    final Map<String, (FigureSilhouette, List<int>)> tips = {};
    for (final _Match match in kept) {
      final FigureSilhouette silhouette =
          match.silhouette ?? drawings[match.image!.id]!;
      tips
          .putIfAbsent(silhouette.svg, () => (silhouette, []))
          .$2
          .addAll(match.group.nodes);
    }
    return [
      for (final (FigureSilhouette silhouette, List<int> nodes) in tips.values)
        (
          nodes: nodes,
          spec: TreeMarkSpec(
            style: TreeMarkStyle.silhouette,
            color: color.toARGB32(),
            label: '',
            reach: TreeBoxReach.names,
            radius: 0,
            align: TreeLabelAlign.center,
            alignTo: TreeMarkAlign.tree,
            textSize: 100,
            bold: false,
            italic: false,
            barWidth: 100,
            shade: false,
            silhouette: silhouette,
            side: _side,
            size: _size,
            eachTip: true,
          ),
        ),
    ];
  }
}

// A name with its silhouette: a checkbox, the drawing, its credit, and a way
// to pick another.
class _TreeMatchRow extends ConsumerWidget {
  const _TreeMatchRow({
    super.key,
    required this.match,
    required this.onKeep,
    required this.onChange,
  });

  final _Match match;
  final ValueChanged<bool> onKeep;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final FigureSilhouette? silhouette = match.silhouette;
    final String shown = silhouette?.name ?? match.image?.name ?? '';
    final String? license =
        silhouette == null ? match.image?.licenseUrl : silhouette.licenseUrl;
    final int tips = match.group.nodes.length;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SeguiSpacing.xs),
      child: Row(
        spacing: SeguiSpacing.sm,
        children: [
          Checkbox(
            value: match.isKept,
            semanticLabel: match.group.name,
            onChanged: (keep) => onKeep(keep ?? false),
          ),
          SizedBox.square(
            dimension: SeguiControlSize.matchThumbnail,
            child: silhouette == null
                ? PhyloPicThumbnail(url: match.image?.thumbnailUrl)
                : SilhouetteImage(
                    silhouette: silhouette,
                    color: theme.colorScheme.onSurface,
                  ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tips == 1
                      ? match.group.name
                      : '${match.group.name} · $tips tips',
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
                Text(
                  [
                    shown,
                    if (license != null)
                      ref.read(silhouetteToolsProvider).license(license),
                  ].join(' · '),
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onChange, child: const Text('Change')),
        ],
      ),
    );
  }
}

// A muted line with something to do about it.
class _TreeMatchNotice extends StatelessWidget {
  const _TreeMatchNotice({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        if (action case final String action)
          TextButton(onPressed: onAction, child: Text(action)),
      ],
    );
  }
}
