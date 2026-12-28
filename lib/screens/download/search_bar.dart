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

/// Search bar of the Download page, with the database, the content, and the
/// filters as chips below it.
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
                padding: const EdgeInsets.all(SeguiSpacing.xs),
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
        Wrap(
          spacing: SeguiSpacing.md,
          runSpacing: SeguiSpacing.md,
          children: [
            ChoiceChipMenu<DatabaseSource>(
              title: 'Database',
              value: state.source,
              choices: [
                for (final source in session.support.sources)
                  (value: source, label: source.label),
              ],
              onSelected: session.setSource,
            ),
            ChoiceChipMenu<DownloadContent>(
              title: 'Content',
              value: state.content,
              choices: [
                for (final item in session.support.contentsOf(state.source))
                  (value: item, label: item.label),
              ],
              onSelected: session.setContent,
            ),
            ChoiceChipMenu<DatabaseEntryMode>(
              title: 'Find records by',
              value: state.mode,
              choices: const [
                (value: DatabaseEntryMode.search, label: 'By organism'),
                (value: DatabaseEntryMode.paste, label: 'By accession'),
              ],
              onSelected: session.setMode,
            ),
            if (isSearch) ...[
              if (state.content.isSequence)
                SearchFilterChip(
                  label: 'Gene',
                  fields: [
                    (controller: input.gene, label: 'Gene', hint: 'CYTB'),
                  ],
                  onApplied: applyFilter,
                ),
              SearchFilterChip(
                label: 'Keyword',
                fields: [
                  (
                    controller: input.keyword,
                    label: 'Keyword',
                    hint: keywordHint(state.content),
                  ),
                ],
                onApplied: applyFilter,
              ),
              if (hasLengthFilter(state))
                SearchFilterChip(
                  label: 'Length',
                  isNumber: true,
                  fields: [
                    (
                      controller: input.minLength,
                      label: 'Min length',
                      hint: '500',
                    ),
                    (
                      controller: input.maxLength,
                      label: 'Max length',
                      hint: '20000',
                    ),
                  ],
                  onApplied: applyFilter,
                ),
              if (hasRefSeqFilter(state))
                ValueListenableBuilder<bool>(
                  valueListenable: input.isRefSeqOnly,
                  builder: (context, isRefSeqOnly, _) => FilterChip(
                    label: const Text('RefSeq only'),
                    selected: isRefSeqOnly,
                    onSelected: (value) {
                      input.isRefSeqOnly.value = value;
                      applyFilter();
                    },
                  ),
                ),
            ],
          ],
        ),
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
        final List<String> values = [
          for (final field in fields) field.controller.text.trim(),
        ];
        final bool isSet = values.any((value) => value.isNotEmpty);
        return InputChip(
          label: Text(isSet ? '$label: ${values.join('–')}' : label),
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
