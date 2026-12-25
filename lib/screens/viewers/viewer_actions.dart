/// App bar actions of a file viewer: send to a tool, figures, colors,
/// share, guide, and file info.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/settings/colors.dart';
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/home_button.dart';
import 'package:segui/screens/shared/io/info.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/services/io/export.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/send_to_tool.dart';
import 'package:segui/services/viewers/viewer_format.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';

/// What a viewer action does.
enum ViewerAction {
  // The outlined input glyph draws its box as two thin lines.
  sendToTool('Send to tool', Icons.input_rounded),
  figures('Composer', SeguiIcons.composerOutlined),
  colors('Colors', Icons.palette_outlined),
  colorVision(colorVisionLabel, Icons.visibility_outlined),
  share('Share', Icons.ios_share_outlined),
  guide('Guide', Icons.menu_book_outlined),
  info('File info', Icons.info_outline_rounded);

  const ViewerAction(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Viewer actions in groups set apart by dividers: icon buttons on wider
/// screens, and on phones File info with the rest in a menu. Home leads
/// the actions on every screen.
class ViewerActions extends ConsumerWidget {
  const ViewerActions({
    super.key,
    required this.file,
    this.guideUrl = viewerGuideUrl,
    this.kind = FileContentKind.other,
    this.format,
  });

  /// The open file.
  final File file;

  /// The viewer's guide on the SEGUL website.
  final String guideUrl;

  /// What the viewer shows the file as, which decides the tools it can be
  /// sent to.
  final FileContentKind kind;

  /// How the file is read when its extension does not say.
  final ViewerFormat? format;

  List<ToolTargetGroup> get _sendTargets =>
      toolTargetsFor(file, kind, format: format);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int trayCount = ref.watch(figureTrayProvider).length;
    final List<List<ViewerAction>> groups = viewerActionGroups(
      canSendToTool: _sendTargets.isNotEmpty,
      canShare: canShareFiles,
    );
    // Small screens list the actions in a bottom sheet and medium ones in
    // a menu; both keep File info in view. Wider screens show them all.
    if (!isTabletScreen(context)) {
      final List<List<ViewerAction>> menuGroups =
          groups.where((g) => !g.contains(ViewerAction.info)).toList();
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const HomeButton(),
          ViewerActionButton(
            action: ViewerAction.info,
            onPressed: () => _run(context, ref, ViewerAction.info),
          ),
          if (isPhoneScreen(context))
            IconButton(
              key: const ValueKey('viewer-actions-menu'),
              tooltip: 'More',
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: () => _openSheet(context, ref, menuGroups, trayCount),
            )
          else
            PopupMenuButton<ViewerAction>(
              key: const ValueKey('viewer-actions-menu'),
              tooltip: 'More',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (action) => _run(context, ref, action),
              itemBuilder: (context) => [
                for (final (int i, List<ViewerAction> group)
                    in menuGroups.indexed) ...[
                  if (i > 0) const PopupMenuDivider(),
                  for (final ViewerAction action in group)
                    PopupMenuItem(
                      value: action,
                      child: ViewerActionTile(
                        action: action,
                        badgeCount:
                            action == ViewerAction.figures && trayCount > 0
                                ? trayCount
                                : null,
                      ),
                    ),
                ],
              ],
            ),
          const SizedBox(width: SeguiSpacing.xs),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!(ModalRoute.of(context)?.isFirst ?? true)) ...const [
          HomeButton(),
          ViewerActionDivider(),
        ],
        for (final (int i, List<ViewerAction> group) in groups.indexed) ...[
          if (i > 0) const ViewerActionDivider(),
          for (final ViewerAction action in group)
            ViewerActionButton(
              action: action,
              badgeCount: action == ViewerAction.figures && trayCount > 0
                  ? trayCount
                  : null,
              onPressed: () => _run(context, ref, action),
            ),
        ],
        const SizedBox(width: SeguiSpacing.md),
      ],
    );
  }

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    ViewerAction action,
  ) async {
    final NavigatorState navigator = Navigator.of(context);
    switch (action) {
      case ViewerAction.sendToTool:
        await _sendToTool(context, ref);
      case ViewerAction.figures:
        // A file opened from a panel leads back to its composer.
        final FigureEditTarget? target = ref.read(figureEditTargetProvider);
        if (target != null && p.equals(target.path, file.path)) {
          await navigator.maybePop();
        } else {
          await openFigureComposer(navigator);
        }
      case ViewerAction.colors:
        await navigator.push(
          MaterialPageRoute<void>(builder: (context) => const ColorSettings()),
        );
      case ViewerAction.colorVision:
        await showColorVisionSheet(context);
      case ViewerAction.share:
        await IOServices().shareFile(context, file);
      case ViewerAction.guide:
        launchToolGuideUrl(guideUrl);
      case ViewerAction.info:
        await showResponsiveSheet<void>(
          context: context,
          builder: (context) => FileInfoScreen(file: file),
        );
    }
  }

  Future<void> _openSheet(
    BuildContext context,
    WidgetRef ref,
    List<List<ViewerAction>> groups,
    int trayCount,
  ) async {
    final ViewerAction? action = await showResponsiveSheet<ViewerAction>(
      context: context,
      builder: (context) =>
          ViewerActionSheet(groups: groups, trayCount: trayCount),
    );
    if (action != null && context.mounted) await _run(context, ref, action);
  }

  Future<void> _sendToTool(BuildContext context, WidgetRef ref) async {
    final ToolTarget? target = await showResponsiveSheet<ToolTarget>(
      context: context,
      builder: (context) => SendToToolSheet(groups: _sendTargets),
    );
    if (target == null || !context.mounted) return;
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    // Sent while the viewer is still open, as leaving it ends its ref.
    await sendToTool(ref.read, file, target);
    navigator.popUntil((route) => route.isFirst);
    messenger.showSnackBar(SnackBar(
      content: Text('Sent to ${target.label}'),
      showCloseIcon: true,
    ));
  }
}

/// The actions a viewer shows, in groups: sending the file on, settings
/// and help, then file info. Empty groups are left out.
List<List<ViewerAction>> viewerActionGroups({
  required bool canSendToTool,
  bool canShare = true,
}) {
  final List<List<ViewerAction>> groups = [
    [
      if (canSendToTool) ViewerAction.sendToTool,
      ViewerAction.figures,
    ],
    [
      ViewerAction.colors,
      ViewerAction.colorVision,
      // Linux has no system share sheet for files.
      if (canShare) ViewerAction.share,
      ViewerAction.guide,
    ],
    const [ViewerAction.info],
  ];
  return groups.where((group) => group.isNotEmpty).toList();
}

/// An icon button for a viewer action, with its label as the tooltip.
class ViewerActionButton extends StatelessWidget {
  const ViewerActionButton({
    super.key,
    required this.action,
    required this.onPressed,
    this.badgeCount,
  });

  final ViewerAction action;
  final VoidCallback onPressed;

  /// Count shown on the icon, such as items in the figure tray.
  final int? badgeCount;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: ValueKey('viewer-action-${action.name}'),
      tooltip: action.label,
      onPressed: onPressed,
      icon: Badge(
        isLabelVisible: badgeCount != null,
        label: Text('${badgeCount ?? ''}'),
        child: Icon(action.icon),
      ),
    );
  }
}

/// Viewer actions in a bottom sheet on small screens, in groups set apart
/// by dividers. Returns the picked action.
class ViewerActionSheet extends StatelessWidget {
  const ViewerActionSheet({
    super.key,
    required this.groups,
    required this.trayCount,
  });

  final List<List<ViewerAction>> groups;

  /// Items in the figure tray, shown on Figures.
  final int trayCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SeguiSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (int i, List<ViewerAction> group) in groups.indexed) ...[
            if (i > 0) const Divider(height: SeguiSpacing.lg),
            for (final ViewerAction action in group)
              InkWell(
                key: ValueKey('viewer-sheet-${action.name}'),
                onTap: () => Navigator.of(context).pop(action),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SeguiSpacing.xl,
                  ),
                  child: ViewerActionTile(
                    action: action,
                    badgeCount: action == ViewerAction.figures && trayCount > 0
                        ? trayCount
                        : null,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Icon, label, and an optional count of a viewer action in a list.
class ViewerActionTile extends StatelessWidget {
  const ViewerActionTile({super.key, required this.action, this.badgeCount});

  final ViewerAction action;
  final int? badgeCount;

  @override
  Widget build(BuildContext context) {
    final int? count = badgeCount;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(action.icon),
      title: Text(action.label),
      trailing: count == null ? null : Badge(label: Text('$count')),
    );
  }
}

/// Short line between groups of viewer actions.
class ViewerActionDivider extends StatelessWidget {
  const ViewerActionDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('viewer-action-divider'),
      width: SeguiStroke.thin,
      height: SeguiControlSize.toolbarDivider,
      margin: const EdgeInsets.symmetric(horizontal: SeguiSpacing.sm),
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

/// Tools to send the open file to, by tab. Returns the picked
/// [ToolTarget].
class SendToToolSheet extends StatelessWidget {
  const SendToToolSheet({super.key, required this.groups});

  final List<ToolTargetGroup> groups;

  @override
  Widget build(BuildContext context) {
    return SheetContent(
      title: 'Send to tool',
      hasDone: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (int i, ToolTargetGroup group) in groups.indexed) ...[
            if (i > 0) const SizedBox(height: SeguiSpacing.lg),
            SectionHeader(title: group.title),
            for (final ToolTarget target in group.targets)
              SendToToolTile(target: target),
          ],
        ],
      ),
    );
  }
}

/// A tool to send the open file to.
class SendToToolTile extends StatelessWidget {
  const SendToToolTile({super.key, required this.target});

  final ToolTarget target;

  @override
  Widget build(BuildContext context) {
    final String? inputLabel = target.inputLabel;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(target.label),
      subtitle: inputLabel == null ? null : Text(inputLabel),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context).pop(target),
    );
  }
}
