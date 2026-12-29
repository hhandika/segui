import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/io/database/search_fields.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/providers/databases.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Search bar of the Download page, with its options on one line below it.
class DownloadSearchBar extends ConsumerWidget {
  const DownloadSearchBar({super.key, required this.input});

  final DatabaseSearchInput input;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DatabaseState state =
        ref.watch(databaseSessionProvider(standaloneTarget));
    final DatabaseSession session =
        ref.read(databaseSessionProvider(standaloneTarget).notifier);
    final bool isSearch = state.mode == DatabaseEntryMode.search;
    void submit() {
      FocusScope.of(context).unfocus();
      final DatabaseState current =
          ref.read(databaseSessionProvider(standaloneTarget));
      if (current.mode == DatabaseEntryMode.paste) {
        session.lookUp(input.accessions.text);
      } else {
        session.search(input.queryFor(current));
      }
    }

    // Applying a filter narrows the results already shown.
    void applyFilter() {
      if (ref.read(databaseSessionProvider(standaloneTarget)).hasSearched) {
        submit();
      }
    }

    final Widget button = DownloadSearchButton(
      label: isSearch ? 'Search' : 'Find',
      isSearching: state.isSearching,
      onSearch: submit,
      onStop: session.stopSearch,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.lg,
      children: [
        if (isSearch)
          OrganismField(
            target: standaloneTarget,
            input: input,
            onSubmitted: submit,
            decoration: InputDecoration(
              hintText: 'Organism, e.g. Rattus norvegicus',
              filled: true,
              fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: Padding(
                // The field centers the button, which leaves md above and
                // below it.
                padding: const EdgeInsets.symmetric(
                  horizontal: SeguiSpacing.md,
                  vertical: SeguiSpacing.xs,
                ),
                child: button,
              ),
              border: _border,
              enabledBorder: _border,
              focusedBorder: _border.copyWith(
                borderSide: BorderSide(
                  color: Theme.of(context).colorScheme.primary,
                  width: SeguiStroke.regular,
                ),
              ),
            ),
          )
        else ...[
          TextField(
            controller: input.accessions,
            minLines: 2,
            maxLines: 5,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Accessions',
              hintText: accessionHint(state.content),
              helperText: 'Separate with commas, spaces, or lines.',
            ),
          ),
          Align(alignment: Alignment.centerRight, child: button),
        ],
        SearchOptionsRow(input: input, onApplied: applyFilter),
      ],
    );
  }
}

final OutlineInputBorder _border = OutlineInputBorder(
  borderRadius: BorderRadius.circular(SeguiRadius.full),
  borderSide: BorderSide.none,
);

/// Starts the search, or stops the one running.
class DownloadSearchButton extends StatelessWidget {
  const DownloadSearchButton({
    super.key,
    required this.label,
    required this.isSearching,
    required this.onSearch,
    required this.onStop,
  });

  final String label;
  final bool isSearching;
  final VoidCallback onSearch;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return isSearching
        ? OutlinedButton(onPressed: onStop, child: const Text('Stop'))
        : FilledButton(onPressed: onSearch, child: Text(label));
  }
}

/// A chip of [SearchOptionsRow] and the width it needs.
typedef SearchOption = ({Widget chip, double width, bool isSet});

/// The search options on one line. Chips that do not fit, last ones first,
/// move behind a button that stays in view.
class SearchOptionsRow extends ConsumerWidget {
  const SearchOptionsRow({
    super.key,
    required this.input,
    required this.onApplied,
  });

  final DatabaseSearchInput input;
  final VoidCallback onApplied;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DatabaseState state =
        ref.watch(databaseSessionProvider(standaloneTarget));
    final DatabaseSession session =
        ref.read(databaseSessionProvider(standaloneTarget).notifier);
    return ListenableBuilder(
      listenable: input.filters,
      builder: (context, _) {
        final List<SearchOption> options = _options(context, state, session);
        return LayoutBuilder(builder: (context, constraints) {
          final int shown = _fitting(context, options, constraints.maxWidth);
          final List<SearchOption> hidden = options.sublist(shown);
          return Row(
            children: [
              Flexible(
                // Only the narrowest windows and largest text need to scroll.
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: SeguiSpacing.md,
                    children: [
                      for (final option in options.take(shown)) option.chip,
                    ],
                  ),
                ),
              ),
              if (hidden.isNotEmpty) ...[
                const SizedBox(width: SeguiSpacing.md),
                MoreOptionsChip(
                  setCount: hidden.where((option) => option.isSet).length,
                  onPressed: () => _openAll(context),
                ),
              ],
            ],
          );
        });
      },
    );
  }

  List<SearchOption> _options(
    BuildContext context,
    DatabaseState state,
    DatabaseSession session,
  ) {
    return [
      _choice<DatabaseSource>(
        context,
        title: 'Database',
        value: state.source,
        choices: [
          for (final source in session.support.sources)
            (value: source, label: source.label),
        ],
        onSelected: session.setSource,
      ),
      _choice<DownloadContent>(
        context,
        title: 'Content',
        value: state.content,
        choices: [
          for (final item in session.support.contentsOf(state.source))
            (value: item, label: item.label),
        ],
        onSelected: session.setContent,
      ),
      _choice<DatabaseEntryMode>(
        context,
        title: 'Find records by',
        value: state.mode,
        choices: const [
          (value: DatabaseEntryMode.search, label: 'By organism'),
          (value: DatabaseEntryMode.paste, label: 'By accession'),
        ],
        onSelected: session.setMode,
      ),
      if (state.mode == DatabaseEntryMode.search) ...[
        if (state.content.isSequence)
          _filter(context, 'Gene', [
            (controller: input.gene, label: 'Gene', hint: 'CYTB'),
          ]),
        _filter(context, 'Keyword', [
          (
            controller: input.keyword,
            label: 'Keyword',
            hint: keywordHint(state.content),
          ),
        ]),
        if (hasLengthFilter(state))
          _filter(
            context,
            'Length',
            [
              (controller: input.minLength, label: 'Min length', hint: '500'),
              (controller: input.maxLength, label: 'Max length', hint: '20000'),
            ],
            isNumber: true,
          ),
        if (hasRefSeqFilter(state))
          (
            chip: FilterChip(
              label: const Text('RefSeq only'),
              selected: input.isRefSeqOnly.value,
              onSelected: (value) {
                input.isRefSeqOnly.value = value;
                onApplied();
              },
            ),
            // Room for the checkmark, so selecting it moves nothing.
            width: _chipWidth(context, 'RefSeq only', hasIcon: true),
            isSet: input.isRefSeqOnly.value,
          ),
      ],
    ];
  }

  SearchOption _choice<T>(
    BuildContext context, {
    required String title,
    required T value,
    required List<SheetChoice<T>> choices,
    required ValueChanged<T> onSelected,
  }) {
    final String current =
        choices.firstWhere((choice) => choice.value == value).label;
    return (
      chip: ChoiceChipMenu<T>(
        title: title,
        value: value,
        choices: choices,
        onSelected: onSelected,
      ),
      width: _chipWidth(context, current, hasIcon: true),
      isSet: false,
    );
  }

  SearchOption _filter(
    BuildContext context,
    String label,
    List<SearchFilterField> fields, {
    bool isNumber = false,
  }) {
    final String? value = filterValue(fields);
    return (
      chip: SearchFilterChip(
        label: label,
        fields: fields,
        isNumber: isNumber,
        onApplied: onApplied,
      ),
      width: _chipWidth(
        context,
        value == null ? label : '$label: $value',
        hasIcon: value != null,
      ),
      isSet: value != null,
    );
  }

  /// How many of [options] fit in [maxWidth]. The database and the content
  /// always show.
  int _fitting(
    BuildContext context,
    List<SearchOption> options,
    double maxWidth,
  ) {
    double widthOf(int count) =>
        options.take(count).fold(0.0, (sum, option) => sum + option.width) +
        SeguiSpacing.md * (count - 1);
    if (widthOf(options.length) <= maxWidth) return options.length;
    final double more = SeguiSpacing.md +
        _chipWidth(
          context,
          MoreOptionsChip.labelFor(context, options.length),
          hasIcon: true,
        );
    int count = options.length - 1;
    while (count > 2 && widthOf(count) + more > maxWidth) {
      count--;
    }
    return count;
  }

  double _chipWidth(
    BuildContext context,
    String label, {
    required bool hasIcon,
  }) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(context).textTheme.labelLarge,
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: SeguiContentWidth.optionChipLabel);
    final double width = painter.width;
    painter.dispose();
    return width +
        SeguiControlSize.chipInset +
        (hasIcon ? SeguiControlSize.chipIcon : 0);
  }

  Future<void> _openAll(BuildContext context) async {
    final bool? isApplied = await showResponsiveSheet<bool>(
      context: context,
      builder: (context) => SearchOptionsSheet(input: input),
    );
    if (isApplied == true) onApplied();
  }
}

/// Opens every search option, and counts the hidden ones in use.
class MoreOptionsChip extends StatelessWidget {
  const MoreOptionsChip({
    super.key,
    required this.setCount,
    required this.onPressed,
  });

  final int setCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final String label = labelFor(context, setCount);
    return FilterChip(
      selected: setCount > 0,
      showCheckmark: false,
      tooltip: 'More options',
      label: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: label.isEmpty ? 0 : SeguiSpacing.xs,
        children: [
          const Icon(Icons.tune_rounded, size: SeguiControlSize.iconMedium),
          Text(label),
        ],
      ),
      onSelected: (_) => onPressed(),
    );
  }

  /// Phones show the icon, and the count when there is one.
  static String labelFor(BuildContext context, int setCount) {
    final bool isPhone = isPhoneScreen(context);
    if (setCount == 0) return isPhone ? '' : 'More';
    return isPhone ? '$setCount' : 'More · $setCount';
  }
}

/// How to find records and every filter, for rows without room for them.
/// Returns true to apply.
class SearchOptionsSheet extends ConsumerWidget {
  const SearchOptionsSheet({super.key, required this.input});

  final DatabaseSearchInput input;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DatabaseState state =
        ref.watch(databaseSessionProvider(standaloneTarget));
    final bool isSearch = state.mode == DatabaseEntryMode.search;
    void apply() => Navigator.of(context).pop(true);
    return Padding(
      // Keeps the fields above the keyboard on phones.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SheetContent(
        title: 'Search options',
        actions: [
          if (isSearch)
            TextButton(
              onPressed: () {
                input.clearFilters();
                apply();
              },
              child: const Text('Clear filters'),
            ),
          FilledButton(onPressed: apply, child: const Text('Apply')),
        ],
        child: FormFieldTheme(
          child: Column(
            spacing: SeguiFormLayout.fieldGap,
            children: [
              SegmentedField(
                label: 'Find records by',
                value: state.mode.label,
                items: [
                  for (final mode in DatabaseEntryMode.values) mode.label
                ],
                onChanged: (label) => ref
                    .read(databaseSessionProvider(standaloneTarget).notifier)
                    .setMode(DatabaseEntryMode.values
                        .firstWhere((mode) => mode.label == label)),
              ),
              if (isSearch)
                SearchFilterFields(
                  state: state,
                  input: input,
                  onSubmitted: apply,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A chip that shows the current choice and opens the others: a menu, or a
/// sheet on phones.
class ChoiceChipMenu<T> extends StatelessWidget {
  const ChoiceChipMenu({
    super.key,
    required this.title,
    required this.value,
    required this.choices,
    required this.onSelected,
  });

  final String title;
  final T value;
  final List<SheetChoice<T>> choices;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final String current =
        choices.firstWhere((choice) => choice.value == value).label;
    final bool isPhone = isPhoneScreen(context);
    return MenuAnchor(
      menuChildren: [
        for (final SheetChoice<T> choice in choices)
          MenuItemButton(
            trailingIcon:
                choice.value == value ? const Icon(Icons.check_rounded) : null,
            onPressed: () => onSelected(choice.value),
            child: Text(choice.label),
          ),
      ],
      builder: (context, menu, _) => FilterChip(
        selected: true,
        showCheckmark: false,
        tooltip: title,
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(current),
            const Icon(
              Icons.arrow_drop_down_rounded,
              size: SeguiControlSize.iconMedium,
            ),
          ],
        ),
        onSelected: (_) async {
          if (!isPhone) {
            menu.isOpen ? menu.close() : menu.open();
            return;
          }
          final T? picked = await showChoiceSheet<T>(
            context: context,
            title: title,
            choices: choices,
            selected: value,
          );
          if (picked != null) onSelected(picked);
        },
      ),
    );
  }
}

/// A text field of a [SearchFilterChip].
typedef SearchFilterField = ({
  TextEditingController controller,
  String label,
  String hint,
});

/// What [fields] hold, or null when all are empty.
String? filterValue(List<SearchFilterField> fields) {
  final List<String> values = [
    for (final field in fields) field.controller.text.trim(),
  ];
  return values.any((value) => value.isNotEmpty) ? values.join('–') : null;
}

/// A chip that shows a filter's value and opens its fields. The delete
/// button clears it.
class SearchFilterChip extends StatelessWidget {
  const SearchFilterChip({
    super.key,
    required this.label,
    required this.fields,
    required this.onApplied,
    this.isNumber = false,
  });

  final String label;

  /// One field, or the two ends of a range.
  final List<SearchFilterField> fields;
  final VoidCallback onApplied;
  final bool isNumber;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([for (final f in fields) f.controller]),
      builder: (context, _) {
        final String? value = filterValue(fields);
        final bool isSet = value != null;
        return InputChip(
          label: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: SeguiContentWidth.optionChipLabel,
            ),
            child: Text(
              isSet ? '$label: $value' : label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          selected: isSet,
          showCheckmark: false,
          onPressed: () => _open(context),
          deleteButtonTooltipMessage: 'Clear ${label.toLowerCase()}',
          onDeleted: isSet ? _clear : null,
        );
      },
    );
  }

  void _clear() {
    for (final field in fields) {
      field.controller.clear();
    }
    onApplied();
  }

  Future<void> _open(BuildContext context) async {
    final bool? isApplied = await showResponsiveSheet<bool>(
      context: context,
      builder: (context) => SearchFilterSheet(
        title: label,
        fields: fields,
        isNumber: isNumber,
      ),
    );
    if (isApplied == true) onApplied();
  }
}

class SearchFilterSheet extends StatelessWidget {
  const SearchFilterSheet({
    super.key,
    required this.title,
    required this.fields,
    required this.isNumber,
  });

  final String title;
  final List<SearchFilterField> fields;
  final bool isNumber;

  @override
  Widget build(BuildContext context) {
    void apply() => Navigator.of(context).pop(true);
    return Padding(
      // Keeps the fields above the keyboard on phones.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SheetContent(
        title: title,
        actions: [
          FilledButton(onPressed: apply, child: const Text('Apply')),
        ],
        child: FormFieldTheme(
          child: Column(
            spacing: SeguiFormLayout.fieldGap,
            children: [
              // Room for the floating label.
              const SizedBox.shrink(),
              for (final field in fields)
                DatabaseTextField(
                  controller: field.controller,
                  label: field.label,
                  hint: field.hint,
                  isNumber: isNumber,
                  onSubmitted: apply,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
