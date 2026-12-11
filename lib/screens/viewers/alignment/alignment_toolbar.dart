import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/alignment/alignment_overview.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

final NumberFormat _siteFormat = NumberFormat('#,###');

/// Taxa, sites, and data type of [data] in one line.
String alignmentSummary(AlignmentViewData data) {
  return '${_siteFormat.format(data.names.length)} taxa · '
      '${_siteFormat.format(data.length)} sites · '
      '${data.isDna ? 'DNA' : 'Amino acid'}'
      '${data.isAligned ? '' : ' · unaligned'}';
}

/// Top row of the viewer panel: [leading] (such as the file switcher) or
/// the file name, the file summary, go to site, the window list toggle, and
/// the button that shows or hides the display settings. Stays visible when
/// the settings are hidden.
class AlignmentHeaderBar extends ConsumerWidget {
  const AlignmentHeaderBar({
    super.key,
    required this.fileName,
    required this.data,
    required this.canShowWindowList,
    required this.siteController,
    required this.onGoToSite,
    required this.onGoToPartition,
    this.leading,
    this.partitionNavigator,
  });

  final String fileName;
  final AlignmentViewData data;
  final bool canShowWindowList;

  /// Steps between partitions, for concatenated alignments.
  final Widget? partitionNavigator;
  final TextEditingController siteController;

  /// Called with the submitted go-to text.
  final ValueChanged<String> onGoToSite;

  /// Called with a partition picked from the go-to suggestions.
  final ValueChanged<int> onGoToPartition;

  /// Shown in place of the file name, such as the file switcher.
  final Widget? leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    final AlignmentViewSettingsNotifier notifier =
        ref.read(alignmentViewSettingsProvider.notifier);
    final ThemeData theme = Theme.of(context);
    final Widget? leading = this.leading;
    // The buttons stay level with the first line when the rest wraps.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Wrap(
            spacing: SeguiSpacing.md,
            runSpacing: SeguiSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (leading != null)
                leading
              else
                Text(fileName, style: theme.textTheme.titleSmall),
              Text(
                alignmentSummary(data),
                style: theme.textTheme.labelSmall!.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              AlignmentGoToField(
                controller: siteController,
                data: data,
                onSubmitted: onGoToSite,
                onPartition: onGoToPartition,
              ),
              if (partitionNavigator != null) partitionNavigator!,
            ],
          ),
        ),
        if (canShowWindowList)
          IconButton(
            tooltip: settings.showWindowList
                ? (data.hasPartitions ? 'Hide side list' : 'Hide window list')
                : (data.hasPartitions ? 'Show side list' : 'Show window list'),
            isSelected: settings.showWindowList,
            visualDensity: controlDensity(context),
            // The outlined glyph draws thin and blurry on Windows; the
            // selected state shows as the filled button background.
            icon: const Icon(Icons.view_sidebar_rounded),
            onPressed: notifier.toggleWindowList,
          ),
        ViewerSettingsToggle(
          isShown: settings.showSettings,
          onPressed: notifier.toggleSettings,
        ),
      ],
    );
  }
}

/// Labeled groups of display controls: color, zoom, window navigation, and
/// the overview.
/// Groups wrap onto more lines when narrow.
class AlignmentToolbar extends StatelessWidget {
  const AlignmentToolbar({
    super.key,
    required this.data,
    required this.onPrevious,
    required this.onNext,
  });

  final AlignmentViewData data;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      runSpacing: SeguiSpacing.md,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const ViewerToolbarGroup(
          isFirst: true,
          label: 'Color',
          child: AlignmentColorControls(),
        ),
        const ViewerToolbarGroup(label: 'Zoom', child: AlignmentZoomControls()),
        ViewerToolbarGroup(
          label: 'Window',
          child: AlignmentWindowControls(
            data: data,
            onPrevious: onPrevious,
            onNext: onNext,
          ),
        ),
        const ViewerToolbarGroup(
          label: 'Overview',
          child: AlignmentOverviewModeControl(),
        ),
      ],
    );
  }
}

/// Picks what the overview shows: a sheet of choices on phones, a menu
/// elsewhere.
class AlignmentOverviewModeControl extends ConsumerWidget {
  const AlignmentOverviewModeControl({super.key, this.isSheet = false});

  /// Whether the modes list as radio buttons, as in the settings sheet.
  final bool isSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentOverviewMode mode =
        ref.watch(alignmentViewSettingsProvider.select((s) => s.overviewMode));
    final AlignmentViewSettingsNotifier notifier =
        ref.read(alignmentViewSettingsProvider.notifier);
    if (isSheet) {
      return SheetRadioChoice<AlignmentOverviewMode>(
        value: mode,
        choices: [
          for (final AlignmentOverviewMode m in AlignmentOverviewMode.values)
            (value: m, label: m.label),
        ],
        onSelected: notifier.setOverviewMode,
      );
    }
    if (isPhoneScreen(context)) {
      return ChoiceSheetButton<AlignmentOverviewMode>(
        title: 'Overview',
        value: mode,
        choices: [
          for (final AlignmentOverviewMode m in AlignmentOverviewMode.values)
            (value: m, label: m.label),
        ],
        onSelected: notifier.setOverviewMode,
      );
    }
    return DropdownButton<AlignmentOverviewMode>(
      value: mode,
      isDense: true,
      underline: const SizedBox.shrink(),
      borderRadius: BorderRadius.circular(SeguiRadius.sm),
      items: [
        for (final AlignmentOverviewMode m in AlignmentOverviewMode.values)
          DropdownMenuItem(value: m, child: Text(m.label)),
      ],
      onChanged: (m) {
        if (m != null) notifier.setOverviewMode(m);
      },
    );
  }
}

/// Phone header: [leading], such as the file switcher, on its own row,
/// then zoom beside buttons that open the window list and the display
/// settings as sheets, and the button that folds the overview away.
/// Without [leading], the app bar names the file.
class AlignmentPhoneHeader extends ConsumerWidget {
  const AlignmentPhoneHeader({
    super.key,
    required this.onShowWindows,
    required this.onShowSettings,
    this.leading,
  });

  final VoidCallback onShowWindows;
  final VoidCallback onShowSettings;
  final Widget? leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget? leading = this.leading;
    final bool showOverview =
        ref.watch(alignmentViewSettingsProvider.select((s) => s.showSettings));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (leading != null)
          Align(alignment: Alignment.centerLeft, child: leading),
        Row(
          children: [
            const Expanded(child: AlignmentZoomControls(expand: true)),
            IconButton(
              tooltip: 'Windows',
              icon: const Icon(Icons.view_agenda_outlined),
              onPressed: onShowWindows,
            ),
            ReportSettingsButton(onPressed: onShowSettings),
            ViewerFoldToggle(
              isShown: showOverview,
              onPressed: ref
                  .read(alignmentViewSettingsProvider.notifier)
                  .toggleSettings,
            ),
          ],
        ),
      ],
    );
  }
}

/// Color mode and the letters toggle.
class AlignmentColorControls extends ConsumerWidget {
  const AlignmentColorControls({super.key, this.expand = false});

  /// Whether the color modes fill the width, as in the settings sheet.
  final bool expand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    final AlignmentViewSettingsNotifier notifier =
        ref.read(alignmentViewSettingsProvider.notifier);
    final Widget modes = SegmentedButton<AlignmentColorMode>(
      showSelectedIcon: false,
      style: ButtonStyle(visualDensity: controlDensity(context)),
      segments: [
        for (final AlignmentColorMode mode in AlignmentColorMode.values)
          ButtonSegment(value: mode, label: Text(mode.label)),
      ],
      selected: {settings.colorMode},
      onSelectionChanged: (modes) => notifier.setColorMode(modes.first),
    );
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (expand)
          SizedBox(width: double.infinity, child: modes)
        else
          // Shrinks rather than overflows when the toolbar is narrow.
          FittedBox(fit: BoxFit.scaleDown, child: modes),
        FilterChip(
          label: const Text('Letters'),
          visualDensity: controlDensity(context),
          selected: settings.showLetters,
          onSelected: (_) => notifier.toggleLetters(),
        ),
      ],
    );
  }
}

/// Zoom out, cell size slider, and zoom in. With [expand], the slider
/// takes the rest of the row.
class AlignmentZoomControls extends ConsumerWidget {
  const AlignmentZoomControls({super.key, this.expand = false});

  final bool expand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    final AlignmentViewSettingsNotifier notifier =
        ref.read(alignmentViewSettingsProvider.notifier);
    final Widget slider = Slider(
      value: settings.cellSize,
      min: SeguiAlignmentLayout.cellMin,
      max: SeguiAlignmentLayout.cellMax,
      divisions:
          (SeguiAlignmentLayout.cellMax - SeguiAlignmentLayout.cellMin).round(),
      label: '${settings.cellSize.round()} px',
      onChanged: notifier.setCellSize,
    );
    return Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Zoom out',
          visualDensity: controlDensity(context),
          icon: const Icon(Icons.remove_rounded),
          onPressed: notifier.zoomOut,
        ),
        if (expand)
          Expanded(child: slider)
        else
          SizedBox(width: SeguiContentWidth.summaryTile, child: slider),
        IconButton(
          tooltip: 'Zoom in',
          visualDensity: controlDensity(context),
          icon: const Icon(Icons.add_rounded),
          onPressed: notifier.zoomIn,
        ),
      ],
    );
  }
}

/// Window size, and previous and next window with the current range.
class AlignmentWindowControls extends ConsumerWidget {
  const AlignmentWindowControls({
    super.key,
    required this.data,
    required this.onPrevious,
    required this.onNext,
    this.isSheet = false,
  });

  final AlignmentViewData data;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  /// Whether window sizes list as radio buttons, as in the settings sheet.
  final bool isSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    final AlignmentViewSettingsNotifier notifier =
        ref.read(alignmentViewSettingsProvider.notifier);
    final AlignmentWindows windows =
        AlignmentWindows(length: data.length, size: settings.windowSize);
    final int window = windows.clamp(settings.window);
    // Kept together, so the arrows never wrap away from the range.
    final Widget navigator = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Previous window',
          visualDensity: controlDensity(context),
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: window > 0 ? onPrevious : null,
        ),
        Flexible(
          child: Text(
            '${_siteFormat.format(windows.startOf(window) + 1)}–'
            '${_siteFormat.format(windows.endOf(window))} '
            '(${window + 1} of ${windows.count})',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        IconButton(
          tooltip: 'Next window',
          visualDensity: controlDensity(context),
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: window < windows.count - 1 ? onNext : null,
        ),
      ],
    );
    if (isSheet) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetRadioChoice<int>(
            value: settings.windowSize,
            choices: [
              for (final int size in alignmentWindowSizes)
                (value: size, label: '${_siteFormat.format(size)} sites'),
            ],
            onSelected: notifier.setWindowSize,
          ),
          navigator,
        ],
      );
    }
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (isPhoneScreen(context))
          ChoiceSheetButton<int>(
            title: 'Window size',
            value: settings.windowSize,
            choices: [
              for (final int size in alignmentWindowSizes)
                (value: size, label: '${_siteFormat.format(size)} sites'),
            ],
            onSelected: notifier.setWindowSize,
          )
        else
          DropdownButton<int>(
            value: settings.windowSize,
            isDense: true,
            underline: const SizedBox.shrink(),
            borderRadius: BorderRadius.circular(SeguiRadius.sm),
            items: [
              for (final int size in alignmentWindowSizes)
                DropdownMenuItem(
                  value: size,
                  child: Text('${_siteFormat.format(size)} sites'),
                ),
            ],
            onChanged: (size) {
              if (size != null) notifier.setWindowSize(size);
            },
          ),
        navigator,
      ],
    );
  }
}

/// Display settings in a sheet on phones: color, windows, overview, go to
/// site, and the legend.
class AlignmentSettingsSheet extends StatelessWidget {
  const AlignmentSettingsSheet({
    super.key,
    required this.data,
    required this.siteController,
    required this.onPrevious,
    required this.onNext,
    required this.onGoToSite,
    required this.onGoToPartition,
  });

  final AlignmentViewData data;
  final TextEditingController siteController;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  /// Called with the submitted go-to text, after the sheet closes.
  final ValueChanged<String> onGoToSite;

  /// Called with a suggested partition, after the sheet closes.
  final ValueChanged<int> onGoToPartition;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: SeguiSpacing.xl,
      children: [
        Text(
          alignmentSummary(data),
          style: theme.textTheme.bodySmall!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SheetSection(
          label: 'Color',
          child: AlignmentColorControls(expand: true),
        ),
        SheetSection(
          label: 'Window',
          child: AlignmentWindowControls(
            data: data,
            onPrevious: onPrevious,
            onNext: onNext,
            isSheet: true,
          ),
        ),
        const SheetSection(
          label: 'Overview',
          child: AlignmentOverviewModeControl(isSheet: true),
        ),
        AlignmentGoToField(
          controller: siteController,
          data: data,
          onSubmitted: (text) {
            Navigator.of(context).pop();
            onGoToSite(text);
          },
          onPartition: (index) {
            Navigator.of(context).pop();
            onGoToPartition(index);
          },
        ),
        Consumer(
          builder: (context, ref, _) => SheetSection(
            label: 'Legend',
            child: AlignmentLegend(
              isDna: data.isDna,
              overviewMode: ref.watch(
                alignmentViewSettingsProvider.select((s) => s.overviewMode),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Go-to field for a site, partition, `partition:site`, or taxon, sized to
/// its label or hint. Partitions matching the text are suggested as you type.
class AlignmentGoToField extends StatefulWidget {
  const AlignmentGoToField({
    super.key,
    required this.controller,
    required this.data,
    required this.onSubmitted,
    required this.onPartition,
  });

  final TextEditingController controller;
  final AlignmentViewData data;

  /// Called with the submitted text when no suggestion is chosen.
  final ValueChanged<String> onSubmitted;

  /// Called with a chosen partition.
  final ValueChanged<int> onPartition;

  @override
  State<AlignmentGoToField> createState() => _AlignmentGoToFieldState();
}

class _AlignmentGoToFieldState extends State<AlignmentGoToField> {
  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AlignmentViewData data = widget.data;
    final ThemeData theme = Theme.of(context);
    return RawAutocomplete<int>(
      textEditingController: widget.controller,
      focusNode: _focus,
      optionsBuilder: (value) => goToMatches(data, value.text),
      displayStringForOption: (index) => data.partitions[index].name,
      onSelected: widget.onPartition,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        return ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: SeguiAlignmentLayout.siteFieldMax,
          ),
          child: IntrinsicWidth(
            child: FormFieldTheme(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                textInputAction: TextInputAction.go,
                decoration: InputDecoration(
                  isDense: true,
                  maintainLabelSize: true,
                  maintainHintSize: true,
                  labelText: 'Go to',
                  hintText: data.hasPartitions
                      ? 'Site or partition'
                      : '1–${_siteFormat.format(data.length)}',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: SeguiControlSize.iconSmall,
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: SeguiControlSize.badge,
                  ),
                ),
                onSubmitted: (text) {
                  // A highlighted suggestion wins, unless a site is given.
                  if (!text.contains(':') &&
                      goToMatches(data, text).isNotEmpty) {
                    onFieldSubmitted();
                  } else {
                    widget.onSubmitted(text);
                  }
                },
              ),
            ),
          ),
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        final int highlighted = AutocompleteHighlightedOption.of(context);
        final List<int> items = options.toList();
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(SeguiRadius.md),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280, maxWidth: 360),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final AlignmentPartition partition =
                      data.partitions[items[i]];
                  return ListTile(
                    dense: true,
                    selected: i == highlighted,
                    title: Text(partition.name),
                    trailing: Text(
                      '${_siteFormat.format(partition.start + 1)}–'
                      '${_siteFormat.format(partition.end)}',
                      style: theme.textTheme.labelSmall,
                    ),
                    onTap: () => onSelected(items[i]),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
