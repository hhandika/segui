import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/screens/viewers/alignment/alignment_edit.dart';
import 'package:segui/screens/viewers/alignment/alignment_overview.dart';
import 'package:segui/screens/viewers/alignment/alignment_selection.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/types.dart'
    show translationTable, translationTableMap;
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
/// the file name and the file summary, then go to site, the window list
/// toggle, and the button that shows or hides the display settings. Stays visible when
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
    this.onLoadPartitions,
    this.onSave,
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

  /// Asks for a partition file, or null when partitions cannot be loaded.
  final VoidCallback? onLoadPartitions;

  /// Opens the save choices; no save button when null.
  final VoidCallback? onSave;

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
    // Controls of different heights share one center line, and go to sits
    // on the right, as in the tree viewer.
    return Row(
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
              if (partitionNavigator != null) partitionNavigator!,
            ],
          ),
        ),
        const SizedBox(width: SeguiSpacing.md),
        AlignmentGoToField(
          controller: siteController,
          data: data,
          onSubmitted: onGoToSite,
          onPartition: onGoToPartition,
        ),
        const _HeaderDivider(),
        const AlignmentModeButton(),
        if (onSave != null)
          AlignmentSaveButton(isEdited: data.isEdited, onPressed: onSave!),
        if (onLoadPartitions != null)
          IconButton(
            tooltip:
                data.hasPartitions ? 'Replace partitions' : 'Load partitions',
            visualDensity: controlDensity(context),
            icon: const Icon(Icons.view_week_rounded),
            onPressed: onLoadPartitions,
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

/// A thin line between groups of header controls.
class _HeaderDivider extends StatelessWidget {
  const _HeaderDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: SeguiStroke.thin,
      height: SeguiControlSize.toolbarDivider,
      margin: const EdgeInsets.symmetric(horizontal: SeguiSpacing.md),
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

/// Display settings: color, translation, zoom, window, and overview, then,
/// on a row of their own, the reading frame and genetic code while
/// translating or showing the stop codon overview, the stop codon tools
/// while translating, the edit tools while editing, and what to do
/// with selected sequences otherwise. Compact toolbars, as on laptops, keep
/// each row to one line: choices are menus, and zoom and the actions on
/// selected sequences sit under the grid.
class AlignmentToolbar extends ConsumerWidget {
  const AlignmentToolbar({
    super.key,
    required this.data,
    required this.onPrevious,
    required this.onNext,
    this.path,
    this.onStepStop,
    this.editActions,
    this.editNote,
    this.isCompact = false,
  });

  final AlignmentViewData data;

  /// The alignment file, recorded with overview graphs added to the
  /// composer.
  final String? path;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  /// Moves to the next stop codon, or the previous one when false.
  final ValueChanged<bool>? onStepStop;

  /// What the edit tools do; they show while editing when given.
  final AlignmentEditActions? editActions;

  /// What the last edit did.
  final ValueListenable<String?>? editNote;

  /// Whether the groups keep to one line, without zoom and the actions on
  /// selected sequences.
  final bool isCompact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isTranslated = data.isDna &&
        ref.watch(
          alignmentViewSettingsProvider.select((s) => s.translation.isOn),
        );
    final AlignmentEditActions? editActions = this.editActions;
    final bool isEditing = editActions != null &&
        ref.watch(alignmentViewSettingsProvider.select((s) => s.isEditing));
    final bool hasSelection = !isCompact &&
        !isEditing &&
        ref.watch(alignmentRowSelectionProvider.select((s) => !s.isEmpty));
    // The stop codon overview reads codons even when bases are shown.
    final bool readsCodons = data.isDna &&
        ref.watch(alignmentViewSettingsProvider.select((s) => s.readsCodons));
    final List<Widget> groups = [
      ViewerToolbarGroup(
        isFirst: true,
        label: 'Color',
        child: AlignmentColorControls(isCompact: isCompact),
      ),
      if (data.isDna)
        ViewerToolbarGroup(
          label: 'Translate',
          child: AlignmentTranslationModeControl(isCompact: isCompact),
        ),
      if (!isCompact)
        const ViewerToolbarGroup(label: 'Zoom', child: AlignmentZoomControls()),
      ViewerToolbarGroup(
        label: 'Window',
        child: AlignmentWindowControls(
          data: data,
          onPrevious: onPrevious,
          onNext: onNext,
          isCompact: isCompact,
        ),
      ),
      ViewerToolbarGroup(
        label: 'Overview',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: SeguiSpacing.xs,
          children: [
            AlignmentOverviewModeControl(
              isDna: data.isDna,
              isCompact: isCompact,
            ),
            AlignmentOverviewFigureButton(data: data, path: path),
          ],
        ),
      ),
    ];
    final List<Widget> codonGroups = [
      if (readsCodons) ...[
        ViewerToolbarGroup(
          isFirst: true,
          label: 'Frame',
          child: AlignmentReadingFrameControl(data: data),
        ),
        ViewerToolbarGroup(
          label: 'Code',
          child: AlignmentGeneticCodeControl(isCompact: isCompact),
        ),
      ],
      if (isTranslated)
        ViewerToolbarGroup(
          label: 'Stops',
          child: AlignmentStopControls(data: data, onStepStop: onStepStop),
        ),
    ];
    // Compact rows have no room for both, so these start their own.
    final bool isFirst = isCompact || !readsCodons;
    final List<Widget> actionGroups = [
      if (isEditing) ...[
        ViewerToolbarGroup(
          isFirst: isFirst,
          label: 'Edit',
          child: AlignmentEditHistoryButtons(data: data, actions: editActions),
        ),
        ViewerToolbarGroup(
          label: 'Taxa',
          child: AlignmentTaxaEditButtons(actions: editActions),
        ),
        ViewerToolbarGroup(
          label: 'Sites',
          child: AlignmentSiteEditButtons(actions: editActions),
        ),
        ViewerToolbarGroup(child: AlignmentEditNote(note: editNote)),
      ],
      if (hasSelection)
        ViewerToolbarGroup(
          isFirst: isFirst,
          label: 'Selected',
          child: AlignmentSelectionControls(data: data),
        ),
    ];
    final List<List<Widget>> rows = [
      groups,
      if (isCompact) ...[
        codonGroups,
        actionGroups,
      ] else
        [...codonGroups, ...actionGroups],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.md,
      children: [
        for (final List<Widget> row in rows)
          if (row.isNotEmpty)
            ViewerToolbar(
              wrapWidth: mediumScreenSize,
              isSingleLine: isCompact,
              children: row,
            ),
      ],
    );
  }
}

/// Bases, amino acids, or bases colored by amino acid: buttons filling the
/// settings sheet, a menu in the toolbar.
class AlignmentTranslationModeControl extends ConsumerWidget {
  const AlignmentTranslationModeControl({
    super.key,
    this.isSheet = false,
    this.isCompact = false,
  });

  /// Whether the modes show as buttons filling the width.
  final bool isSheet;

  /// Whether the button is only as wide as the picked choice.
  final bool isCompact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentTranslation translation = ref.watch(
      alignmentViewSettingsProvider.select((s) => s.translation),
    );
    final ValueChanged<AlignmentTranslation> onSelected =
        ref.read(alignmentViewSettingsProvider.notifier).setTranslation;
    if (isCompact) {
      return ViewerChoiceMenu<AlignmentTranslation>(
        value: translation,
        choices: [
          for (final AlignmentTranslation mode in AlignmentTranslation.values)
            (value: mode, label: mode.label, reason: null),
        ],
        onSelected: onSelected,
      );
    }
    if (!isSheet) {
      return DropdownButton<AlignmentTranslation>(
        value: translation,
        isDense: true,
        underline: const SizedBox.shrink(),
        padding: dropdownPadding,
        borderRadius: BorderRadius.circular(SeguiRadius.sm),
        items: [
          for (final AlignmentTranslation mode in AlignmentTranslation.values)
            DropdownMenuItem(value: mode, child: Text(mode.label)),
        ],
        onChanged: (mode) {
          if (mode != null) onSelected(mode);
        },
      );
    }
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<AlignmentTranslation>(
        showSelectedIcon: false,
        style: ButtonStyle(visualDensity: controlDensity(context)),
        segments: [
          for (final AlignmentTranslation mode in AlignmentTranslation.values)
            ButtonSegment(value: mode, label: Text(mode.label)),
        ],
        selected: {translation},
        onSelectionChanged: (modes) => onSelected(modes.first),
      ),
    );
  }
}

/// Reading frame with its stop codon counts, and, with partitions, whether
/// each partition starts the frame again.
class AlignmentReadingFrameControl extends ConsumerWidget {
  const AlignmentReadingFrameControl({super.key, required this.data});

  final AlignmentViewData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    final AlignmentViewSettingsNotifier notifier =
        ref.read(alignmentViewSettingsProvider.notifier);
    final AlignmentStopSummary? stops = ref
        .watch(alignmentStopSummaryProvider(
          (data: data, settings: settings.codonSettings),
        ))
        .value;
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _ReadingFrameControl(
          frame: settings.readingFrame,
          stopsPerFrame: stops?.perFrame,
          onSelected: notifier.setReadingFrame,
        ),
        if (data.hasPartitions)
          FilterChip(
            label: const Text('Per partition'),
            tooltip: 'Start the frame at each partition',
            visualDensity: controlDensity(context),
            selected: settings.frameFromPartitions,
            onSelected: (_) => notifier.toggleFrameFromPartitions(),
          ),
      ],
    );
  }
}

/// Stops only, stop counts beside names, and previous and next stop codon
/// with the stop count.
class AlignmentStopControls extends ConsumerWidget {
  const AlignmentStopControls({
    super.key,
    required this.data,
    this.onStepStop,
  });

  final AlignmentViewData data;

  /// Moves to the next stop codon, or the previous one when false.
  final ValueChanged<bool>? onStepStop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    final AlignmentStopSummary? stops = ref
        .watch(alignmentStopSummaryProvider(
          (data: data, settings: settings.codonSettings),
        ))
        .value;
    final VisualDensity density = controlDensity(context);
    final ValueChanged<bool>? onStepStop = this.onStepStop;
    // Nothing to find, so only a way out of Stops only stays.
    final bool hasNone = stops != null && stops.total == 0;
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (hasNone)
          Text('No stops', style: Theme.of(context).textTheme.labelMedium),
        if (!hasNone || settings.stopsOnly)
          FilterChip(
            label: const Text('Stops only'),
            visualDensity: density,
            selected: settings.stopsOnly,
            onSelected: (_) => ref
                .read(alignmentViewSettingsProvider.notifier)
                .toggleStopsOnly(),
          ),
        if (!hasNone)
          FilterChip(
            label: const Text('In names'),
            tooltip: 'Show stop counts beside names',
            visualDensity: density,
            selected: settings.stopsInNames,
            onSelected: (_) => ref
                .read(alignmentViewSettingsProvider.notifier)
                .toggleStopsInNames(),
          ),
        if (onStepStop != null && !hasNone)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Previous stop codon',
                visualDensity: density,
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: () => onStepStop(false),
              ),
              Text(
                stops == null
                    ? 'Stops'
                    : '${_siteFormat.format(stops.total)} '
                        '${stops.total == 1 ? 'stop' : 'stops'}',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              IconButton(
                tooltip: 'Next stop codon',
                visualDensity: density,
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: () => onStepStop(true),
              ),
            ],
          ),
      ],
    );
  }
}

/// Reading frame 1 to 3, each with its stop codons once counted.
class _ReadingFrameControl extends StatelessWidget {
  const _ReadingFrameControl({
    required this.frame,
    required this.stopsPerFrame,
    required this.onSelected,
  });

  /// Zero-based frame.
  final int frame;
  final List<int>? stopsPerFrame;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final List<int>? stops = stopsPerFrame;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SegmentedButton<int>(
        showSelectedIcon: false,
        style: ButtonStyle(visualDensity: controlDensity(context)),
        segments: [
          for (int i = 0; i < 3; i++)
            ButtonSegment(
              value: i,
              tooltip: stops == null || i >= stops.length
                  ? 'Frame ${i + 1}'
                  : 'Frame ${i + 1}: ${_siteFormat.format(stops[i])} stops',
              label: Text(
                stops == null || i >= stops.length
                    ? '${i + 1}'
                    : '${i + 1} · ${_siteFormat.format(stops[i])}',
              ),
            ),
        ],
        selected: {frame},
        onSelectionChanged: (frames) => onSelected(frames.first),
      ),
    );
  }
}

/// NCBI genetic code picker.
class AlignmentGeneticCodeControl extends ConsumerWidget {
  const AlignmentGeneticCodeControl({
    super.key,
    this.expand = false,
    this.isCompact = false,
  });

  /// Whether the picker fills the width, as in the settings sheet.
  final bool expand;

  /// Whether the button is only as wide as the picked choice.
  final bool isCompact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String table = ref.watch(
      alignmentViewSettingsProvider.select((s) => s.geneticCode),
    );
    final ValueChanged<String> onSelected =
        ref.read(alignmentViewSettingsProvider.notifier).setGeneticCode;
    if (isCompact) {
      return ViewerChoiceMenu<String>(
        key: const ValueKey('alignment-genetic-code'),
        maxLabelWidth: SeguiAlignmentLayout.codeLabel,
        value: table,
        choices: [
          for (int i = 0; i < translationTable.length; i++)
            (
              value: translationTableMap[i]!,
              label: '${translationTableMap[i]}. ${translationTable[i]}',
              reason: null,
            ),
        ],
        onSelected: onSelected,
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth:
            expand ? double.infinity : SeguiContentWidth.geneticCodePicker,
      ),
      child: DropdownButton<String>(
        value: table,
        isDense: true,
        isExpanded: true,
        underline: const SizedBox.shrink(),
        padding: dropdownPadding,
        borderRadius: BorderRadius.circular(SeguiRadius.sm),
        items: [
          for (int i = 0; i < translationTable.length; i++)
            DropdownMenuItem(
              value: translationTableMap[i],
              child: Text(
                '${translationTableMap[i]}. ${translationTable[i]}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (value) {
          if (value != null) onSelected(value);
        },
      ),
    );
  }
}

/// Picks what the overview shows: a sheet of choices on phones, a menu
/// elsewhere.
class AlignmentOverviewModeControl extends ConsumerWidget {
  const AlignmentOverviewModeControl({
    super.key,
    this.isSheet = false,
    this.isDna = true,
    this.isCompact = false,
  });

  /// Whether the modes list as radio buttons, as in the settings sheet.
  final bool isSheet;

  /// Whether stop-codon overview is shown.
  final bool isDna;

  /// Whether the button is only as wide as the picked choice.
  final bool isCompact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentOverviewMode rawMode =
        ref.watch(alignmentViewSettingsProvider.select((s) => s.overviewMode));
    final AlignmentOverviewMode mode =
        !isDna && rawMode == AlignmentOverviewMode.stops
            ? AlignmentOverviewMode.residues
            : rawMode;
    final List<AlignmentOverviewMode> modes = [
      for (final AlignmentOverviewMode m in AlignmentOverviewMode.values)
        if (isDna || m != AlignmentOverviewMode.stops) m,
    ];
    final AlignmentViewSettingsNotifier notifier =
        ref.read(alignmentViewSettingsProvider.notifier);
    if (isSheet) {
      return SheetRadioChoice<AlignmentOverviewMode>(
        value: mode,
        choices: [
          for (final AlignmentOverviewMode m in modes)
            (value: m, label: m.label),
        ],
        onSelected: notifier.setOverviewMode,
      );
    }
    if (isCompact) {
      return ViewerChoiceMenu<AlignmentOverviewMode>(
        value: mode,
        choices: [
          for (final AlignmentOverviewMode m in modes)
            (value: m, label: m.label, reason: null),
        ],
        onSelected: notifier.setOverviewMode,
      );
    }
    if (isPhoneScreen(context)) {
      return ChoiceSheetButton<AlignmentOverviewMode>(
        title: 'Overview',
        value: mode,
        choices: [
          for (final AlignmentOverviewMode m in modes)
            (value: m, label: m.label),
        ],
        onSelected: notifier.setOverviewMode,
      );
    }
    return DropdownButton<AlignmentOverviewMode>(
      value: mode,
      isDense: true,
      underline: const SizedBox.shrink(),
      padding: dropdownPadding,
      borderRadius: BorderRadius.circular(SeguiRadius.sm),
      items: [
        for (final AlignmentOverviewMode m in modes)
          DropdownMenuItem(value: m, child: Text(m.label)),
      ],
      onChanged: (m) {
        if (m != null) notifier.setOverviewMode(m);
      },
    );
  }
}

/// Phone header: [leading], such as the file switcher, on its own row,
/// then zoom beside buttons that open the window or block list and the
/// display settings as sheets, and the button that folds the overview away.
/// Without [leading], the app bar names the file. Shared with the MAF viewer.
class AlignmentPhoneHeader extends ConsumerWidget {
  const AlignmentPhoneHeader({
    super.key,
    required this.onShowList,
    required this.onShowSettings,
    this.listTooltip = 'Windows',
    this.leading,
  });

  final VoidCallback onShowList;

  /// What the list button opens.
  final String listTooltip;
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
              tooltip: listTooltip,
              icon: const Icon(Icons.view_agenda_outlined),
              onPressed: onShowList,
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
  const AlignmentColorControls({
    super.key,
    this.expand = false,
    this.isCompact = false,
  });

  /// Whether the color modes fill the width, as in the settings sheet.
  final bool expand;

  /// Whether the color modes are a menu and letters an icon button.
  final bool isCompact;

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
        if (isCompact)
          ViewerChoiceMenu<AlignmentColorMode>(
            key: const ValueKey('alignment-color-menu'),
            value: settings.colorMode,
            choices: [
              for (final AlignmentColorMode mode in AlignmentColorMode.values)
                (value: mode, label: mode.label, reason: null),
            ],
            onSelected: notifier.setColorMode,
          )
        else if (expand)
          SizedBox(width: double.infinity, child: modes)
        else
          // Shrinks rather than overflows when the toolbar is narrow.
          FittedBox(fit: BoxFit.scaleDown, child: modes),
        if (isCompact)
          IconButton(
            tooltip: 'Letters',
            visualDensity: controlDensity(context),
            isSelected: settings.showLetters,
            icon: const Icon(Icons.text_fields_rounded),
            onPressed: notifier.toggleLetters,
          )
        else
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
          SizedBox(width: SeguiContentWidth.zoomSlider, child: slider),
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
    this.isCompact = false,
  });

  final AlignmentViewData data;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  /// Whether window sizes list as radio buttons, as in the settings sheet.
  final bool isSheet;

  /// Whether the size is a short menu, with the sites of the window in a
  /// tooltip.
  final bool isCompact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AlignmentViewSettings settings =
        ref.watch(alignmentViewSettingsProvider);
    final AlignmentWindows windows = AlignmentWindows(
      length: data.length,
      size: settings.windowSizeFor(data.length),
    );
    final int window = windows.clamp(settings.window);
    // Null stands for the entry that asks for a custom size.
    final List<SheetChoice<AlignmentWindowSize?>> choices =
        _choicesOf(settings.windowSize);
    void onSelected(AlignmentWindowSize? size) =>
        _select(context, ref, size, settings.windowSize);
    final String range = '${_siteFormat.format(windows.startOf(window) + 1)}–'
        '${_siteFormat.format(windows.endOf(window))}';
    final String position = '${_siteFormat.format(window + 1)} of '
        '${_siteFormat.format(windows.count)}';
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
          child: Tooltip(
            message: isCompact ? 'Sites $range' : '',
            child: Text(
              isCompact ? position : '$range ($position)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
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
          SheetRadioChoice<AlignmentWindowSize?>(
            value: settings.windowSize,
            choices: choices,
            onSelected: onSelected,
          ),
          if (windows.count > 1) navigator,
        ],
      );
    }
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (isCompact)
          ViewerChoiceMenu<AlignmentWindowSize?>(
            key: const ValueKey('window-size'),
            value: settings.windowSize,
            choices: [
              for (final SheetChoice<AlignmentWindowSize?> c in choices)
                (value: c.value, label: c.label, reason: null),
            ],
            onSelected: onSelected,
            selectedLabel: settings.windowSize.isAuto ? 'Auto' : null,
          )
        else if (isPhoneScreen(context))
          ChoiceSheetButton<AlignmentWindowSize?>(
            title: 'Window size',
            value: settings.windowSize,
            choices: choices,
            onSelected: onSelected,
          )
        else
          DropdownButton<AlignmentWindowSize?>(
            key: const ValueKey('window-size'),
            value: settings.windowSize,
            isDense: true,
            underline: const SizedBox.shrink(),
            padding: dropdownPadding,
            borderRadius: BorderRadius.circular(SeguiRadius.sm),
            // The custom entry opens a dialog, so the button keeps showing
            // the size in use.
            selectedItemBuilder: (context) => List.filled(
              choices.length,
              Text(_labelOf(settings.windowSize)),
            ),
            items: [
              for (final SheetChoice<AlignmentWindowSize?> c in choices)
                DropdownMenuItem(value: c.value, child: Text(c.label)),
            ],
            onChanged: onSelected,
          ),
        // One window has nowhere to page.
        if (windows.count > 1) navigator,
      ],
    );
  }

  List<SheetChoice<AlignmentWindowSize?>> _choicesOf(
    AlignmentWindowSize current,
  ) {
    return [
      (value: const AlignmentWindowSize.auto(), label: _labelOf(null)),
      for (final int size in alignmentWindowSizes)
        (
          value: AlignmentWindowSize.fixed(size),
          label: '${_siteFormat.format(size)} sites',
        ),
      if (current.isCustom) (value: current, label: _labelOf(current)),
      (value: null, label: 'Custom…'),
    ];
  }

  String _labelOf(AlignmentWindowSize? size) {
    if (size == null || size.isAuto) {
      return 'Auto (${_siteFormat.format(autoAlignmentWindowSize(data.length))}'
          ' sites)';
    }
    return '${_siteFormat.format(size.sites)} sites';
  }

  Future<void> _select(
    BuildContext context,
    WidgetRef ref,
    AlignmentWindowSize? size,
    AlignmentWindowSize current,
  ) async {
    final AlignmentViewSettingsNotifier notifier =
        ref.read(alignmentViewSettingsProvider.notifier);
    AlignmentWindowSize? picked = size;
    if (picked == null) {
      final int? sites = await showDialog<int>(
        context: context,
        builder: (context) => AlignmentWindowSizeDialog(
          length: data.length,
          initial: current.resolve(data.length),
        ),
      );
      if (sites == null) return;
      picked = AlignmentWindowSize.fixed(sites);
    }
    notifier.setWindowSize(picked, length: data.length);
  }
}

/// Asks for a window size from 1 to [length] sites.
class AlignmentWindowSizeDialog extends StatefulWidget {
  const AlignmentWindowSizeDialog({
    super.key,
    required this.length,
    required this.initial,
  });

  final int length;
  final int initial;

  @override
  State<AlignmentWindowSizeDialog> createState() =>
      _AlignmentWindowSizeDialogState();
}

class _AlignmentWindowSizeDialogState extends State<AlignmentWindowSizeDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: '${widget.initial}');
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Window size'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: 'Sites per window',
          helperText: '1 to ${_siteFormat.format(widget.length)}',
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _apply(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _apply, child: const Text('Apply')),
      ],
    );
  }

  void _apply() {
    final int? sites =
        int.tryParse(_controller.text.replaceAll(',', '').trim());
    final int max = widget.length < 1 ? 1 : widget.length;
    if (sites == null || sites < 1 || sites > max) {
      setState(() => _error = 'Enter 1 to ${_siteFormat.format(max)}.');
      return;
    }
    Navigator.of(context).pop(sites);
  }
}

/// Display settings in a sheet on phones: color, windows, overview, go to
/// site, and the legend.
class AlignmentSettingsSheet extends ConsumerWidget {
  const AlignmentSettingsSheet({
    super.key,
    required this.data,
    required this.siteController,
    required this.onPrevious,
    required this.onNext,
    required this.onGoToSite,
    required this.onGoToPartition,
    this.path,
    this.onLoadPartitions,
    this.onStepStop,
  });

  final AlignmentViewData data;

  /// The alignment file, recorded with overview graphs added to the
  /// composer.
  final String? path;
  final TextEditingController siteController;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  /// Moves to the next or previous stop codon, after the sheet closes.
  final ValueChanged<bool>? onStepStop;

  /// Asks for a partition file, after the sheet closes.
  final VoidCallback? onLoadPartitions;

  /// Called with the submitted go-to text, after the sheet closes.
  final ValueChanged<String> onGoToSite;

  /// Called with a suggested partition, after the sheet closes.
  final ValueChanged<int> onGoToPartition;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final bool isTranslated = ref.watch(
      alignmentViewSettingsProvider.select((s) => s.translation.isOn),
    );
    // While translating, these sit under Translate.
    final bool showOverviewCodons = data.isDna &&
        !isTranslated &&
        ref.watch(
          alignmentViewSettingsProvider.select((s) => s.readsCodons),
        );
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
        if (data.isDna)
          const SheetSection(
            label: 'Translate',
            child: AlignmentTranslationModeControl(isSheet: true),
          ),
        if (data.isDna && isTranslated) ...[
          SheetSection(
            label: 'Reading frame',
            child: AlignmentReadingFrameControl(data: data),
          ),
          const SheetSection(
            label: 'Genetic code',
            child: AlignmentGeneticCodeControl(expand: true),
          ),
          SheetSection(
            label: 'Stop codons',
            child: AlignmentStopControls(
              data: data,
              onStepStop: onStepStop == null
                  ? null
                  : (forward) {
                      Navigator.of(context).pop();
                      onStepStop!(forward);
                    },
            ),
          ),
        ],
        SheetSection(
          label: 'Window',
          child: AlignmentWindowControls(
            data: data,
            onPrevious: onPrevious,
            onNext: onNext,
            isSheet: true,
          ),
        ),
        SheetSection(
          label: 'Overview',
          child: AlignmentOverviewModeControl(isSheet: true, isDna: data.isDna),
        ),
        if (showOverviewCodons) ...[
          SheetSection(
            label: 'Reading frame',
            child: AlignmentReadingFrameControl(data: data),
          ),
          const SheetSection(
            label: 'Genetic code',
            child: AlignmentGeneticCodeControl(expand: true),
          ),
        ],
        AlignmentOverviewFigureButton(data: data, path: path, isSheet: true),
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
        if (onLoadPartitions != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.view_week_rounded),
            title: Text(
              data.hasPartitions ? 'Replace partitions' : 'Load partitions',
            ),
            onTap: () {
              Navigator.of(context).pop();
              onLoadPartitions!();
            },
          ),
        const SheetSection(
          label: 'Mode',
          child: AlignmentModeToggle(expand: true),
        ),
        Consumer(
          builder: (context, ref, _) {
            final AlignmentOverviewMode rawMode = ref.watch(
              alignmentViewSettingsProvider.select((s) => s.overviewMode),
            );
            final AlignmentOverviewMode overviewMode =
                !data.isDna && rawMode == AlignmentOverviewMode.stops
                    ? AlignmentOverviewMode.residues
                    : rawMode;
            return SheetSection(
              label: 'Legend',
              child: AlignmentLegend(
                isDna: data.isDna,
                isTranslated: data.isDna &&
                    ref.watch(alignmentViewSettingsProvider
                        .select((s) => s.translation.isOn)),
                overviewMode: overviewMode,
              ),
            );
          },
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
    // As tall as the tree viewer's find field and the icon buttons beside
    // it, except on phones.
    final double? height = isPhoneScreen(context)
        ? null
        : SeguiControlSize.control + theme.visualDensity.baseSizeAdjustment.dy;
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
                textAlignVertical: TextAlignVertical.center,
                style: theme.textTheme.bodyMedium,
                // The cursor spans the letters, not the whole line.
                cursorHeight: theme.textTheme.bodyLarge?.fontSize,
                decoration: InputDecoration(
                  isDense: true,
                  hintStyle: theme.textTheme.bodyMedium!.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  maintainHintSize: true,
                  constraints: height == null
                      ? null
                      : BoxConstraints.tightFor(height: height),
                  hintText: data.hasPartitions
                      ? 'Go to site or partition'
                      : 'Go to 1–${_siteFormat.format(data.length)}',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: SeguiSpacing.sm,
                    vertical: SeguiSpacing.xs,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: SeguiControlSize.iconSmall,
                  ),
                  // As tall as the field, so empty text centers like typed
                  // text.
                  prefixIconConstraints: BoxConstraints(
                    minWidth: SeguiControlSize.iconSmall + SeguiSpacing.xl,
                    minHeight: height ?? SeguiControlSize.iconSmall,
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
