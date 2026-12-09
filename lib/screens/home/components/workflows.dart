import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/screens/home/components/tool_catalog.dart';
import 'package:segui/screens/shared/equal_height_grid.dart';
import 'package:segui/screens/shared/info.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/workflow/workflow_page.dart';
import 'package:segui/services/home_features.dart';
import 'package:segui/services/workflow/files.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/screens/shared/badges.dart';

/// Width of the tool list beside the workflows on wide screens.
const double toolIndexWidth = SeguiContentWidth.panel;

/// Common workflows next to an alphabetical list of every tool.
class WorkflowPanel extends StatelessWidget {
  const WorkflowPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= expandedScreenSize) {
        // The workflows set the height. The tool list fills the same height
        // and scrolls, so it never extends past the workflow cards.
        return const Stack(
          children: [
            Padding(
              padding:
                  EdgeInsets.only(right: toolIndexWidth + SeguiSpacing.xxl),
              child: WorkflowList(),
            ),
            Positioned(
              top: 0,
              right: 0,
              bottom: 0,
              width: toolIndexWidth,
              child: ToolIndex(isScrollable: true),
            ),
          ],
        );
      }
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkflowList(),
          SizedBox(height: SeguiSpacing.xxl),
          ToolIndex(),
        ],
      );
    });
  }
}

/// Most saved workflows listed on the home page.
const int maxHomeSavedWorkflows = 5;

/// Workflows the user saved or ran, to run again on new samples. Hidden
/// when there are none.
class SavedWorkflowList extends ConsumerWidget {
  const SavedWorkflowList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<SavedWorkflow> saved =
        ref.watch(savedWorkflowsProvider).value ?? const [];
    if (saved.isEmpty) {
      return const SizedBox.shrink();
    }
    final List<SavedWorkflow> shown =
        saved.take(maxHomeSavedWorkflows).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: SeguiSpacing.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Your workflows',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: SeguiSpacing.md),
          OutlinedPanel(
            child: Column(
              children: [
                for (final (int i, SavedWorkflow workflow)
                    in shown.indexed) ...[
                  if (i > 0) const CommonDivider(),
                  ListTile(
                    leading: Icon(
                      Icons.account_tree_outlined,
                      color: getIconColor(context),
                    ),
                    title: Text(
                      workflow.header.name.isEmpty
                          ? 'Workflow'
                          : workflow.header.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${workflow.header.stepCount} steps',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => openWorkflowPage(context, workflow.path),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class WorkflowList extends StatelessWidget {
  const WorkflowList({super.key});

  @override
  Widget build(BuildContext context) {
    final bool isDesktop = isDesktopScreen(context);
    final Widget title = Text(
      'Common workflows',
      style: Theme.of(context).textTheme.titleMedium,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavedWorkflowList(),
        // Desktop has room for the note as a caption. Smaller screens
        // keep it behind an info icon.
        if (isDesktop) ...[
          title,
          const SizedBox(height: SeguiSpacing.xxs),
          const WorkflowNoteCaption(),
        ] else
          Row(
            children: [
              title,
              const SizedBox(width: SeguiSpacing.xs),
              const WorkflowNoteIcon(),
            ],
          ),
        const SizedBox(height: SeguiSpacing.md),
        LayoutBuilder(builder: (context, constraints) {
          return EqualHeightGrid(
            columns: gridColumnCount(
              constraints.maxWidth,
              minItemWidth: 360,
              maxColumns: 3,
            ),
            children: [
              for (final workflow in homeWorkflows)
                WorkflowCard(workflow: workflow),
            ],
          );
        }),
      ],
    );
  }
}

class WorkflowCard extends ConsumerWidget {
  const WorkflowCard({super.key, required this.workflow});

  final HomeWorkflow workflow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(SeguiSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(workflow.title, style: theme.textTheme.titleSmall),
            const SizedBox(height: SeguiSpacing.xs),
            Text(
              workflow.description,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: SeguiSpacing.lg),
            Wrap(
              spacing: SeguiSpacing.xs,
              runSpacing: SeguiSpacing.md,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final (index, tool) in workflow.steps.indexed) ...[
                  if (index > 0)
                    Icon(
                      Icons.arrow_forward,
                      size: SeguiControlSize.iconSmall,
                      color: theme.colorScheme.outline,
                    ),
                  ActionChip(
                    avatar: Icon(tool.icon),
                    label: Text(tool.title),
                    tooltip: tool.description,
                    onPressed: () => ref
                        .read(homeToolNavigatorProvider)
                        .open(tool, workflow: workflow),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Alphabetical list of every tool.
///
/// With [isScrollable], the list fills the height it is given and scrolls.
/// Otherwise, it shows every tool at full height.
class ToolIndex extends ConsumerWidget {
  const ToolIndex({super.key, this.isScrollable = false});

  final bool isScrollable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final List<HomeTool> tools = sortedHomeTools;
    final Widget title = Padding(
      padding: const EdgeInsets.only(
        left: SeguiSpacing.xl,
        bottom: SeguiSpacing.xs,
      ),
      child: Text('All tools', style: theme.textTheme.titleMedium),
    );
    return Card.filled(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        // Equal right and bottom padding keeps the scrollbar off both edges.
        padding: const EdgeInsets.only(
          top: SeguiSpacing.lg,
          right: SeguiSpacing.lg,
          bottom: SeguiSpacing.lg,
        ),
        child: isScrollable
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title,
                  Expanded(
                    child: ListView.builder(
                      itemCount: tools.length,
                      itemBuilder: (context, index) =>
                          ToolIndexTile(tool: tools[index]),
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title,
                  for (final tool in tools) ToolIndexTile(tool: tool)
                ],
              ),
      ),
    );
  }
}

/// A tool in [ToolIndex] that opens the tool when tapped.
class ToolIndexTile extends ConsumerWidget {
  const ToolIndexTile({super.key, required this.tool});

  final HomeTool tool;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      dense: true,
      leading: ToolCategoryIcon(tool: tool, size: SeguiControlSize.badge),
      title: BetaTitle(text: tool.title, isBeta: tool.isBeta),
      subtitle: Text(tool.category.label),
      onTap: () => ref.read(homeToolNavigatorProvider).open(tool),
    );
  }
}
