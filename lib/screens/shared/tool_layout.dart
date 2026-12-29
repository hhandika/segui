import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/illustrations.dart';
import 'package:segui/screens/shared/io/input_view.dart';
import 'package:segui/screens/shared/io/output_view.dart';
import 'package:segui/screens/shared/io/workbench_view.dart';
import 'package:segui/screens/shared/side_panel.dart';
import 'package:segui/services/home_features.dart';
import 'package:segui/services/providers/history.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/tasks/history.dart';
import 'package:segui/services/tasks/progress.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/services/workbench.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/screens/shared/badges.dart';

/// Widest the tool form, header, and action bar grow before centering.
const double maxToolFormWidth = 760;

/// Page width that fits the tool list, the form, and the file panel.
const double toolListPageWidth = 1180;

const double toolListWidth = 280;

/// Space the tool form needs: its widest size plus side padding.
const double _toolFormSpace = maxToolFormWidth + 64;

/// Hover delay before a tool's full description shows.
const Duration _descriptionDelay = Duration(milliseconds: 400);

/// Widest a tool description tooltip grows before wrapping.
const double _descriptionMaxWidth = 360;

/// Width of the file panel next to the tool form.
///
/// The panel starts at [defaultMinFilePanelWidth] and takes any space the
/// form does not need, up to [maxFilePanelWidth]. Dragging its edge sets
/// a width between [minFilePanelWidth] and [maxFilePanelWidth] that leaves
/// the form at least [minToolFormWidth].
const double minFilePanelWidth = 340;
const double maxFilePanelWidth = 640;

/// Narrowest default file panel. macOS sets the panel's segment labels
/// wider, so the panel starts wider there to keep each on one line.
double get defaultMinFilePanelWidth =>
    defaultTargetPlatform == TargetPlatform.macOS ? 388 : minFilePanelWidth;

/// Narrowest tool form left when the file panel is dragged wider.
const double minToolFormWidth = 420;

double filePanelWidth(
  double pageWidth, {
  required bool hasToolList,
  double? preferred,
}) {
  if (preferred != null) {
    return preferred.clamp(
      minFilePanelWidth,
      maxFilePanelWidthFor(pageWidth, hasToolList: hasToolList),
    );
  }
  final double used = hasToolList ? toolListWidth : 0;
  return (pageWidth - used - _toolFormSpace)
      .clamp(defaultMinFilePanelWidth, maxFilePanelWidth);
}

/// Widest the file panel can be dragged on a page of [pageWidth].
double maxFilePanelWidthFor(double pageWidth, {required bool hasToolList}) {
  final double used = hasToolList ? toolListWidth : 0;
  return (pageWidth - used - minToolFormWidth)
      .clamp(minFilePanelWidth, maxFilePanelWidth);
}

/// Narrowest run bar that fits the summary and buttons on one row.
const double _runBarRowWidth = 320;

/// Side list of every tool in one category, used to switch tools.
class ToolListPanel extends StatelessWidget {
  const ToolListPanel({
    super.key,
    required this.category,
    required this.selected,
  });

  final ToolCategory category;
  final HomeTool selected;

  @override
  Widget build(BuildContext context) {
    final List<HomeTool> tools = filterHomeTools(category, '');
    return SidePanel(
      width: toolListWidth,
      title: category.label,
      subtitle: tools.length == 1 ? '1 tool' : '${tools.length} tools',
      children: [
        for (final tool in tools)
          ToolListTile(tool: tool, isSelected: tool == selected),
      ],
    );
  }
}

/// One tool in [ToolListPanel] or the tool switcher sheet.
class ToolListTile extends ConsumerWidget {
  const ToolListTile({
    super.key,
    required this.tool,
    required this.isSelected,
    this.onOpened,
  });

  final HomeTool tool;
  final bool isSelected;

  /// Called after the tool opens, such as to close a sheet.
  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ToolDescriptionTooltip(
      tool: tool,
      child: SidePanelTile(
        icon: tool.icon,
        title: tool.title,
        isBeta: tool.isBeta,
        subtitle: tool.description,
        isSelected: isSelected,
        onTap: () {
          if (!isSelected) {
            ref.read(homeToolNavigatorProvider).open(tool);
          }
          onOpened?.call();
        },
      ),
    );
  }
}

/// Shows the tool's full description when [child] is hovered or held.
class ToolDescriptionTooltip extends StatelessWidget {
  const ToolDescriptionTooltip({
    super.key,
    required this.tool,
    required this.child,
  });

  final HomeTool tool;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tool.about,
      waitDuration: _descriptionDelay,
      constraints: const BoxConstraints(maxWidth: _descriptionMaxWidth),
      child: child,
    );
  }
}

/// Tool font icon on a rounded tile, highlighted when [isSelected].
class ToolIconTile extends StatelessWidget {
  const ToolIconTile({
    super.key,
    required this.tool,
    required this.isSelected,
    this.size = 36,
  });

  final HomeTool tool;
  final bool isSelected;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IconTile(icon: tool.icon, isSelected: isSelected, size: size);
  }
}

/// Title and explanation above the tool form.
///
/// When the tool list is hidden, the title opens a tool switcher. On compact
/// screens a files button opens the input and output files.
class ToolHeader extends StatelessWidget {
  const ToolHeader({
    super.key,
    required this.tool,
    required this.showSwitcher,
    required this.isCompact,
  });

  final HomeTool tool;
  final bool showSwitcher;
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final TextStyle? titleStyle =
        (isCompact ? textTheme.titleLarge : textTheme.headlineSmall)
            ?.copyWith(fontWeight: FontWeight.w700);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        isCompact ? SeguiSpacing.xl : SeguiSpacing.xxxl,
        isCompact ? SeguiSpacing.lg : SeguiSpacing.xxl,
        isCompact ? SeguiSpacing.md : SeguiSpacing.xxxl,
        isCompact ? SeguiSpacing.xs : SeguiSpacing.md,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxToolFormWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: showSwitcher
                        ? ToolSwitcherButton(tool: tool, style: titleStyle)
                        : BetaTitle(
                            text: tool.title,
                            isBeta: tool.isBeta,
                            style: titleStyle,
                            maxLines: 2,
                          ),
                  ),
                  if (isCompact) const FilesButton(),
                ],
              ),
              Row(
                crossAxisAlignment: isCompact
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      tool.about,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                      maxLines: isCompact ? 1 : null,
                      overflow: isCompact ? TextOverflow.ellipsis : null,
                    ),
                  ),
                  const SizedBox(width: SeguiSpacing.sm),
                  ToolGuideButton(url: tool.guideUrl),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a guide on the SEGUL website, such as a tool's guide.
class ToolGuideButton extends StatelessWidget {
  const ToolGuideButton({super.key, required this.url});

  /// The guide's page on the SEGUL website.
  final String url;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      // Sized to its text so the description stays close to the title.
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        minimumSize: Size.zero,
        padding: const EdgeInsets.symmetric(
          horizontal: SeguiSpacing.sm,
          vertical: SeguiSpacing.xs,
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () => launchToolGuideUrl(url),
      icon: const Icon(Icons.menu_book_outlined),
      label: const Text('Guide'),
    );
  }
}

/// Tool title that opens a sheet listing the other tools in its category.
class ToolSwitcherButton extends StatelessWidget {
  const ToolSwitcherButton({super.key, required this.tool, this.style});

  final HomeTool tool;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(
        message: 'Switch tool',
        child: InkWell(
          borderRadius: BorderRadius.circular(SeguiRadius.md),
          onTap: () => showResponsiveSheet(
            context: context,
            builder: (context) => ToolSwitcherSheet(tool: tool),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: SeguiSpacing.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    tool.title,
                    style: style,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (tool.isBeta) ...[
                  const SizedBox(width: SeguiSpacing.sm),
                  const BetaBadge(),
                ],
                const SizedBox(width: SeguiSpacing.xs),
                const Icon(Icons.expand_more_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ToolSwitcherSheet extends StatelessWidget {
  const ToolSwitcherSheet({super.key, required this.tool});

  final HomeTool tool;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        // Sheets have a drag handle above; dialogs need their own top space.
        padding: EdgeInsets.fromLTRB(
            SeguiSpacing.lg,
            isPhoneScreen(context) ? 0 : SeguiSpacing.xl,
            SeguiSpacing.lg,
            SeguiSpacing.xl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                SeguiSpacing.lg, 0, SeguiSpacing.lg, SeguiSpacing.lg),
            child: Text(
              tool.category.label,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          for (final other in filterHomeTools(tool.category, ''))
            ToolListTile(
              tool: other,
              isSelected: other == tool,
              onOpened: () => Navigator.of(context).pop(),
            ),
        ],
      ),
    );
  }
}

/// Opens the input and output files on compact screens.
class FilesButton extends ConsumerWidget {
  const FilesButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int inputCount = ref.watch(fileInputProvider).value?.length ?? 0;
    return IconButton(
      tooltip: inputCount > 0
          ? 'Input and output files · ${formatCount(inputCount)} '
              '${inputCount == 1 ? 'input' : 'inputs'}'
          : 'Input and output files',
      visualDensity: VisualDensity.compact,
      // The count is anchored at the icon's right edge, so longer counts
      // grow over the icon instead of past the button and screen edge.
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.folder_open_outlined),
          if (inputCount > 0)
            Positioned(
              top: -SeguiSpacing.xs,
              right: -SeguiSpacing.xs,
              child: Badge(label: Text(compactCount(inputCount))),
            ),
        ],
      ),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (context) => const FilesPage()),
      ),
    );
  }
}

class FilesPage extends StatelessWidget {
  const FilesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Files')),
      body: const SafeArea(child: FilePanel()),
    );
  }
}

/// Workbench and input and output file lists, switched with a segmented
/// control.
class FilePanel extends ConsumerWidget {
  const FilePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int inputCount = ref.watch(fileInputProvider).value?.length ?? 0;
    final int outputCount = ref
            .watch(fileOutputProvider)
            .value
            ?.files
            .where((file) => file.isNew)
            .length ??
        0;
    final FilePanelView view = ref.watch(filePanelViewProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          SeguiSpacing.xl, SeguiSpacing.xl, SeguiSpacing.xl, SeguiSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<FilePanelView>(
            showSelectedIcon: false,
            segments: [
              const ButtonSegment(
                value: FilePanelView.workbench,
                label: Text('Workbench'),
              ),
              ButtonSegment(
                value: FilePanelView.input,
                label: Text('Input · ${compactCount(inputCount)}'),
              ),
              ButtonSegment(
                value: FilePanelView.output,
                label: Text('Output · ${compactCount(outputCount)}'),
              ),
            ],
            selected: {view},
            onSelectionChanged: (value) {
              ref.read(filePanelViewProvider.notifier).show(value.first);
            },
          ),
          Expanded(
            child: IndexedStack(
              index: view.index,
              sizing: StackFit.expand,
              children: const [
                WorkbenchView(),
                InputScreen(),
                OutputScreen(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Side panel that holds [FilePanel] on wide screens. Dragging its left
/// edge resizes it, and double-clicking the edge restores the default.
class FileSidePanel extends StatelessWidget {
  const FileSidePanel({
    super.key,
    required this.width,
    this.minWidth = minFilePanelWidth,
    this.maxWidth = maxFilePanelWidth,
  });

  final double width;
  final double minWidth;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    // Material paints the background so file tiles keep their ink splashes.
    return Material(
      color: colors.surfaceContainerLow,
      child: Container(
        width: width,
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: colors.outlineVariant)),
        ),
        child: Stack(
          children: [
            const Positioned.fill(child: FilePanel()),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: SeguiControlSize.resizeHandle,
              child: FilePanelResizeHandle(
                width: width,
                minWidth: minWidth,
                maxWidth: maxWidth,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grab area on the file panel's left edge. Dragging sets the panel width,
/// saved when the drag ends; double-clicking restores the default width.
class FilePanelResizeHandle extends ConsumerStatefulWidget {
  const FilePanelResizeHandle({
    super.key,
    required this.width,
    required this.minWidth,
    required this.maxWidth,
  });

  final double width;
  final double minWidth;
  final double maxWidth;

  @override
  ConsumerState<FilePanelResizeHandle> createState() =>
      _FilePanelResizeHandleState();
}

class _FilePanelResizeHandleState extends ConsumerState<FilePanelResizeHandle> {
  bool _isHovered = false;
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    final bool isActive = _isHovered || _isDragging;
    return Semantics(
      label: 'Resize file panel',
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => setState(() => _isDragging = true),
          onHorizontalDragUpdate: _resize,
          onHorizontalDragEnd: (_) => _finishDrag(),
          onHorizontalDragCancel: _finishDrag,
          onDoubleTap: () => ref.read(filePanelWidthProvider.notifier).reset(),
          child: Align(
            alignment: Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: SeguiStroke.regular,
              color: isActive
                  ? Theme.of(context).colorScheme.primary
                  : Colors.transparent,
            ),
          ),
        ),
      ),
    );
  }

  void _resize(DragUpdateDetails details) {
    // The handle sits on the left edge, so dragging left widens the panel.
    final double current = ref.read(filePanelWidthProvider) ?? widget.width;
    final double width =
        (current.clamp(widget.minWidth, widget.maxWidth) - details.delta.dx)
            .clamp(widget.minWidth, widget.maxWidth);
    ref.read(filePanelWidthProvider.notifier).resize(width);
  }

  void _finishDrag() {
    setState(() => _isDragging = false);
    ref.read(filePanelWidthProvider.notifier).save();
  }
}

/// Scrolling tool form with a run bar pinned below it.
///
/// [form] holds the input and output sections; [action] is the execution
/// button shown in the run bar.
/// Form and run bar of a tool page.
///
/// Tracks whether the user edited the form since the last run started, so the
/// execution button can offer a rerun after a successful run.
class ToolFormLayout extends ConsumerStatefulWidget {
  const ToolFormLayout({
    super.key,
    required this.form,
    required this.action,
  });

  final List<Widget> form;
  final Widget? action;

  @override
  ConsumerState<ToolFormLayout> createState() => _ToolFormLayoutState();
}

class _ToolFormLayoutState extends ConsumerState<ToolFormLayout> {
  bool _isEdited = false;

  /// Whether a finished run shows the workbench in place of the form on
  /// pages without a file panel.
  bool _isShowingResults = false;

  /// Last selected output directory. Output updates pass through a loading
  /// state, so the listener's previous value cannot be compared directly.
  String? _outputDir;

  @override
  void initState() {
    super.initState();
    _outputDir = ref.read(fileOutputProvider).value?.directory?.path;
  }

  @override
  Widget build(BuildContext context) {
    // Input files change only through user actions.
    ref.listen(fileInputProvider, (_, __) => _markEdited());
    ref.listen(
      fileOutputProvider.select((value) => value.value?.directory?.path),
      (_, String? next) {
        if (next == null) {
          return;
        }
        if (_outputDir != null && _outputDir != next) {
          _markEdited();
        }
        _outputDir = next;
      },
    );
    ref.listen(
      lastRunProvider,
      (_, ToolRun? next) => _setShowingResults(next != null),
    );
    final bool isCompact = isPhoneScreen(context);
    final double sidePadding = isCompact ? 16 : 32;
    final bool hasFilePanel =
        ToolWorkspaceScope.maybeOf(context)?.hasFilePanel ?? true;
    final bool showResults = _isShowingResults && !hasFilePanel;
    return PopScope(
      canPop: !showResults,
      onPopInvokedWithResult: (bool didPop, _) {
        if (!didPop) {
          _setShowingResults(false);
        }
      },
      child: ToolFormEditScope(
        isEdited: _isEdited,
        onRunStarted: _clearEdited,
        child: NotificationListener<FormEditedNotification>(
          onNotification: (_) {
            _markEdited();
            return true;
          },
          child: Column(
            children: [
              Expanded(
                // The form stays built under the results, so its options
                // survive switching back.
                child: IndexedStack(
                  index: showResults ? 1 : 0,
                  sizing: StackFit.expand,
                  children: [
                    LayoutBuilder(builder: (context, constraints) {
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          // Fill the height so the gull scene sits on the
                          // run bar when the form is short.
                          constraints:
                              BoxConstraints(minHeight: constraints.maxHeight),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: sidePadding),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: maxToolFormWidth,
                                    ),
                                    child: Form(
                                      onChanged: _markEdited,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: widget.form,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const Padding(
                                padding: EdgeInsets.only(top: SeguiSpacing.xxl),
                                child: ToolScene(),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    if (showResults)
                      ToolResultsView(
                        onEditOptions: () => _setShowingResults(false),
                      ),
                  ],
                ),
              ),
              ToolRunBar(action: widget.action),
            ],
          ),
        ),
      ),
    );
  }

  void _setShowingResults(bool value) {
    if (_isShowingResults == value || !mounted) {
      return;
    }
    // The last run clears while widgets build, such as when a new run
    // invalidates the input files.
    final SchedulerBinding binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => _setShowingResults(value));
      return;
    }
    setState(() => _isShowingResults = value);
  }

  void _markEdited() {
    if (_isEdited || !mounted) {
      return;
    }
    // Provider listeners can fire while widgets build, such as after a
    // provider is invalidated.
    final SchedulerBinding binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => _markEdited());
      return;
    }
    setState(() => _isEdited = true);
  }

  void _clearEdited() {
    if (_isEdited) {
      setState(() => _isEdited = false);
    }
  }
}

/// Tells a tool form whether its page shows the file panel beside it.
class ToolWorkspaceScope extends InheritedWidget {
  const ToolWorkspaceScope({
    super.key,
    required this.hasFilePanel,
    required super.child,
  });

  final bool hasFilePanel;

  static ToolWorkspaceScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ToolWorkspaceScope>();
  }

  @override
  bool updateShouldNotify(ToolWorkspaceScope oldWidget) {
    return hasFilePanel != oldWidget.hasFilePanel;
  }
}

/// Workbench and files shown after a run on pages without a file panel,
/// with a way back to the tool options.
class ToolResultsView extends StatelessWidget {
  const ToolResultsView({super.key, required this.onEditOptions});

  final VoidCallback onEditOptions;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SeguiSpacing.md),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onEditOptions,
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Edit options'),
            ),
          ),
        ),
        const Expanded(child: FilePanel()),
      ],
    );
  }
}

/// Shares a tool form's edit state with its execution button.
class ToolFormEditScope extends InheritedWidget {
  const ToolFormEditScope({
    super.key,
    required this.isEdited,
    required this.onRunStarted,
    required super.child,
  });

  /// Whether the user edited the form since the last run started.
  final bool isEdited;

  /// Called when a run starts, so later edits count against that run.
  final VoidCallback onRunStarted;

  static ToolFormEditScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ToolFormEditScope>();
  }

  @override
  bool updateShouldNotify(ToolFormEditScope oldWidget) {
    return isEdited != oldWidget.isEdited;
  }
}

/// Bottom bar that summarizes the run and holds the execution button.
class ToolRunBar extends StatelessWidget {
  const ToolRunBar({super.key, required this.action});

  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool isCompact = isPhoneScreen(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: isCompact ? SeguiSpacing.xl : SeguiSpacing.xxxl,
          vertical: SeguiSpacing.lg,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxToolFormWidth),
            child: LayoutBuilder(builder: (context, constraints) {
              // Stack the summary over the buttons when they cannot share
              // a row, so the success buttons can wrap.
              if (constraints.maxWidth < _runBarRowWidth) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const RunStatus(),
                    if (action != null) ...[
                      const SizedBox(height: SeguiSpacing.md),
                      Align(alignment: Alignment.centerRight, child: action),
                    ],
                  ],
                );
              }
              return Row(
                children: [
                  const Expanded(child: RunStatus()),
                  const SizedBox(width: SeguiSpacing.lg),
                  if (action != null) action!,
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}

/// File progress while a tracked task runs, otherwise the run summary.
class RunStatus extends ConsumerWidget {
  const RunStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RunProgress? progress = ref.watch(currentRunProgressProvider);
    if (progress == null) {
      return const RunSummary();
    }
    return TaskProgressBar(
      progress: progress,
      estimate: ref.watch(runEstimateProvider).value,
    );
  }
}

/// Bar that fills as files finish, with the file count, the current file,
/// and the elapsed time.
class TaskProgressBar extends StatefulWidget {
  const TaskProgressBar({super.key, required this.progress, this.estimate});

  final RunProgress progress;

  /// Time the run is likely to take, if known.
  final RunEstimate? estimate;

  @override
  State<TaskProgressBar> createState() => _TaskProgressBarState();
}

class _TaskProgressBarState extends State<TaskProgressBar> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    // Redraw the elapsed time even when no file finishes for a while.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final RunProgress progress = widget.progress;
    final String elapsed =
        formatElapsed(DateTime.now().difference(progress.startedAt));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _title(progress),
          style: textTheme.titleSmall,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: SeguiSpacing.xs),
        ClipRRect(
          borderRadius: BorderRadius.circular(SeguiRadius.full),
          child: LinearProgressIndicator(value: progress.fraction),
        ),
        const SizedBox(height: SeguiSpacing.xs),
        Text(
          [
            if (_detail(progress) case final String detail) detail,
            if (widget.estimate case final RunEstimate estimate)
              '$elapsed of about ${estimate.label}'
            else
              elapsed,
          ].join(' · '),
          style: textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  String _title(RunProgress progress) {
    if (progress.isCancelling) {
      return 'Cancelling';
    }
    if (progress.total == 0) {
      return 'Starting';
    }
    final String files = progress.total == 1 ? 'file' : 'files';
    return '${progress.done} of ${progress.total} $files';
  }

  String? _detail(RunProgress progress) {
    return progress.stage ?? progress.currentFile;
  }
}

/// Counts the selected input files and names the output directory.
class RunSummary extends ConsumerWidget {
  const RunSummary({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final int inputCount = ref.watch(fileInputProvider).value?.length ?? 0;
    final String? outputDir =
        ref.watch(fileOutputProvider).value?.directory?.path;
    final RunEstimate? estimate = ref.watch(runEstimateProvider).value;
    final String inputLabel = switch (inputCount) {
      0 => 'No input files',
      1 => '1 input file',
      _ => '$inputCount input files',
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [
            inputLabel,
            if (estimate != null) 'about ${estimate.label}',
          ].join(' · '),
          style: textTheme.titleSmall,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          outputDir == null
              ? 'Output folder not selected'
              : 'Saving to ${p.basename(outputDir)}',
          style: textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
