/// Trim panel of edit mode: try trimming criteria and see which sites go
/// before removing them.
library;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/services/tasks/trimming.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/alignment_edit.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

final NumberFormat _countFormat = NumberFormat('#,###');

/// Options always shown as chips on phones and on other small screens.
const int _trimChipsPhone = 1;
const int _trimChipsCompact = 3;

/// Chooses trimming criteria for the open alignment. Every change reports the
/// sites that would be removed, which the grid marks.
class AlignmentTrimPanel extends StatefulWidget {
  const AlignmentTrimPanel({
    super.key,
    required this.data,
    required this.choices,
    required this.onChoices,
    required this.onPreview,
    required this.onApply,
    required this.onClose,
  });

  final AlignmentViewData data;

  /// Criteria to start with, kept by the viewer after the panel closes.
  final TrimChoices choices;
  final ValueChanged<TrimChoices> onChoices;

  /// Called with the sites that would be removed.
  final ValueChanged<List<AlignmentSiteSpan>> onPreview;

  /// Removes the previewed sites.
  final VoidCallback onApply;
  final VoidCallback onClose;

  @override
  State<AlignmentTrimPanel> createState() => _AlignmentTrimPanelState();
}

class _AlignmentTrimPanelState extends State<AlignmentTrimPanel> {
  AlignmentTrimPreview? _preview;
  String? _error;

  /// Counts requests, so an older preview never replaces a newer one.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(AlignmentTrimPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.choices != widget.choices ||
        !identical(oldWidget.data, widget.data)) {
      _update();
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<_TrimOption> options = _options;
    final bool canTrim = _preview?.removed.isNotEmpty ?? false;
    final Widget result = _TrimResult(preview: _preview, error: _error);
    final Widget trim = FilledButton(
      onPressed: canTrim ? widget.onApply : null,
      child: const Text('Trim'),
    );
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: SeguiSpacing.md,
        children: [
          if (constraints.maxWidth < SeguiAlignmentLayout.trimChipsFull)
            _TrimOptionRow(
              options: options,
              most:
                  isPhoneScreen(context) ? _trimChipsPhone : _trimChipsCompact,
            )
          else
            Wrap(
              spacing: SeguiSpacing.md,
              runSpacing: SeguiSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final _TrimOption option in options)
                  _TrimChip(option: option),
              ],
            ),
          Row(
            spacing: SeguiSpacing.md,
            children: [
              Expanded(child: result),
              if (isPhoneScreen(context))
                IconButton(
                  tooltip: 'Close',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded),
                )
              else
                TextButton(
                  onPressed: widget.onClose,
                  child: const Text('Close'),
                ),
              trim,
            ],
          ),
        ],
      ),
    );
  }

  List<_TrimOption> get _options {
    final TrimChoices choices = widget.choices;
    _TrimOption criterion(
      String label,
      TrimCriterion criterion, {
      Widget? value,
    }) =>
        _TrimOption(
          label: label,
          isOn: choices.has(criterion),
          onPressed: () => _toggle(criterion),
          value: value,
        );
    return [
      criterion(
        'Missing data',
        TrimCriterion.missingData,
        value: _PercentMenu(
          value: choices.maxMissing,
          onChanged: (v) => _set(choices.copyWith(maxMissing: v)),
        ),
      ),
      criterion('Gap cutoff', TrimCriterion.autoGap),
      criterion('Informative only', TrimCriterion.informative),
      criterion('No singletons', TrimCriterion.singletons),
      criterion(
        'Entropy',
        TrimCriterion.entropy,
        value: _PercentMenu(
          value: choices.maxEntropy,
          onChanged: (v) => _set(choices.copyWith(maxEntropy: v)),
        ),
      ),
      if (widget.data.isDna)
        _TrimOption(
          label: 'Whole codons',
          isOn: choices.codon,
          onPressed: () => _set(choices.copyWith(codon: !choices.codon)),
        ),
      _TrimOption(
        label: 'Ends only',
        isOn: choices.endsOnly,
        onPressed: () => _set(choices.withEndsOnly(!choices.endsOnly)),
      ),
      _TrimOption(
        label: 'Shortest block',
        isOn: choices.removeShortBlocks,
        onPressed: () =>
            _set(choices.withShortBlocks(!choices.removeShortBlocks)),
        value: _TrimMenu(
          value: choices.minBlock,
          items: const ['3', '5', '10', '20', '50', '100'],
          labelOf: (v) => '$v sites',
          onChanged: (v) => _set(choices.copyWith(minBlock: v)),
        ),
      ),
    ];
  }

  void _toggle(TrimCriterion criterion) =>
      _set(widget.choices.toggle(criterion));

  void _set(TrimChoices choices) => widget.onChoices(choices);

  Future<void> _update() async {
    final int request = ++_request;
    AlignmentTrimPreview? preview;
    String? error;
    if (widget.choices.criteria.isEmpty) {
      error = 'Select at least one way to trim.';
    } else {
      try {
        preview = await widget.data.residues.trimPreview(
          widget.choices.toSettings(isDna: widget.data.isDna),
        );
      } catch (e) {
        error = alignmentEditError(e);
      }
    }
    // Lets the frame that changed the choices finish.
    await Future<void>.value();
    if (!mounted || request != _request) return;
    setState(() {
      _preview = preview;
      _error = error;
    });
    widget.onPreview(preview?.removed ?? const []);
  }
}

/// A criterion or limit to turn on, and the value it takes.
class _TrimOption {
  const _TrimOption({
    required this.label,
    required this.isOn,
    required this.onPressed,
    this.value,
  });

  final String label;
  final bool isOn;
  final VoidCallback onPressed;
  final Widget? value;
}

/// An option as a chip, with its value next to it while on.
class _TrimChip extends StatelessWidget {
  const _TrimChip({super.key, required this.option});

  final _TrimOption option;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilterChip(
          label: Text(option.label),
          visualDensity: controlDensity(context),
          selected: option.isOn,
          onSelected: (_) => option.onPressed(),
        ),
        if (option.isOn && option.value != null) option.value!,
      ],
    );
  }
}

/// One line of chips for small screens: the first [most] options and the
/// ones in use, which scroll sideways. The rest are listed under More.
class _TrimOptionRow extends StatelessWidget {
  const _TrimOptionRow({required this.options, required this.most});

  final List<_TrimOption> options;
  final int most;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: SeguiSpacing.md,
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: SeguiSpacing.md,
              children: [
                for (int i = 0; i < options.length; i++)
                  if (i < most || options[i].isOn)
                    _TrimChip(
                      key: ValueKey(options[i].label),
                      option: options[i],
                    ),
              ],
            ),
          ),
        ),
        _TrimMore(options: options.sublist(most)),
      ],
    );
  }
}

/// A chip that lists [options] with checkboxes, and counts the ones on.
class _TrimMore extends StatelessWidget {
  const _TrimMore({required this.options});

  final List<_TrimOption> options;

  @override
  Widget build(BuildContext context) {
    final int count = options.where((option) => option.isOn).length;
    return MenuAnchor(
      menuChildren: [
        for (final _TrimOption option in options)
          CheckboxMenuButton(
            closeOnActivate: false,
            value: option.isOn,
            onChanged: (_) => option.onPressed(),
            child: Text(option.label),
          ),
      ],
      builder: (context, menu, _) => FilterChip(
        key: const ValueKey('trim-more'),
        avatar: const Icon(Icons.expand_more_rounded),
        showCheckmark: false,
        label: Text(count == 0 ? 'More' : 'More ($count)'),
        tooltip: 'More ways to trim',
        visualDensity: controlDensity(context),
        selected: count > 0,
        onSelected: (_) => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// A proportion in steps of 5%.
class _PercentMenu extends StatelessWidget {
  const _PercentMenu({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  static final List<String> _steps = [
    for (int percent = 0; percent <= 100; percent += 5) '${percent / 100}',
  ];

  @override
  Widget build(BuildContext context) {
    return _TrimMenu(
      value: value,
      items: _steps,
      labelOf: (v) => '≤ ${(100 * double.parse(v)).round()}%',
      onChanged: onChanged,
    );
  }
}

class _TrimMenu extends StatelessWidget {
  const _TrimMenu({
    required this.value,
    required this.items,
    required this.labelOf,
    required this.onChanged,
  });

  final String value;
  final List<String> items;
  final String Function(String value) labelOf;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButton<String>(
      value: value,
      isDense: true,
      underline: const SizedBox.shrink(),
      padding: dropdownPadding,
      borderRadius: BorderRadius.circular(SeguiRadius.sm),
      items: [
        for (final String item in items)
          DropdownMenuItem(value: item, child: Text(labelOf(item))),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

/// What trimming would remove, or why it cannot.
class _TrimResult extends StatelessWidget {
  const _TrimResult({required this.preview, required this.error});

  final AlignmentTrimPreview? preview;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle style = theme.textTheme.labelMedium!.copyWith(
      color: error == null
          ? theme.colorScheme.onSurfaceVariant
          : theme.colorScheme.error,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Text(error ?? _describe(preview), style: style);
  }

  String _describe(AlignmentTrimPreview? preview) {
    if (preview == null) return 'Checking sites…';
    final AlignmentTrimTotals before = preview.before;
    final AlignmentTrimTotals after = preview.after;
    final int removed = before.sites - after.sites;
    if (removed == 0) return 'No sites to remove.';
    String percent(double share) => '${(100 * share).toStringAsFixed(1)}%';
    return [
      'Removes ${_countFormat.format(removed)} of '
          '${_countFormat.format(before.sites)} sites '
          '(${percent(removed / before.sites)})',
      'informative ${_count(before.informative)} → '
          '${_count(after.informative)}',
      'missing ${percent(before.missing)} → ${percent(after.missing)}',
    ].join(' · ');
  }

  String _count(int value) => NumberFormat('#,##0').format(value);
}
