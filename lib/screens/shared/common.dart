// Module for shared components
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

class CommonDivider extends StatelessWidget {
  const CommonDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Divider(
      thickness: SeguiStroke.regular,
      height: SeguiStroke.regular,
      color: getBorderColor(context),
    );
  }
}

class DrawerDivider extends StatelessWidget {
  const DrawerDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return const Divider(
      thickness: SeguiStroke.regular,
      indent: SeguiSpacing.md,
      endIndent: SeguiSpacing.md,
    );
  }
}

/// Short divider between navigation rail groups.
class RailDivider extends StatelessWidget {
  const RailDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: SeguiControlSize.railIndicatorWidth,
      child: Divider(
        thickness: SeguiStroke.regular,
        height: SeguiSpacing.xl,
      ),
    );
  }
}

/// Section title inside a navigation drawer, aligned with the row icons.
class DrawerSectionHeader extends StatelessWidget {
  const DrawerSectionHeader(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SeguiSpacing.xl + SeguiSpacing.xs,
        SeguiSpacing.lg,
        SeguiSpacing.xl,
        SeguiSpacing.xs,
      ),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Labeled navigation rail item that opens a page instead of a tab.
class RailLinkButton extends StatelessWidget {
  const RailLinkButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(SeguiRadius.lg),
        child: Padding(
          // Spaced like the rail's tool destinations.
          padding: const EdgeInsets.symmetric(vertical: SeguiSpacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: SeguiControlSize.railIndicatorWidth,
                height: SeguiControlSize.railIndicatorHeight,
                child: Icon(icon, color: color),
              ),
              const SizedBox(height: SeguiSpacing.xs),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ellipsized label bounded to the inner width of a navigation drawer row.
class NavigationDrawerLabel extends StatelessWidget {
  const NavigationDrawerLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: navigationDrawerLabelWidth),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class TopDivider extends StatelessWidget {
  const TopDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Divider(
      thickness: SeguiStroke.thick,
      height: SeguiStroke.thick,
      color: getBorderColor(context),
    );
  }
}

class SecondaryMenuTile extends StatelessWidget {
  const SecondaryMenuTile({
    super.key,
    required this.text,
    required this.icon,
    required this.onTap,
  });

  final String text;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Matches the drawer destinations' insets and indicator shape.
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SeguiSpacing.xs,
        vertical: SeguiSpacing.xxs,
      ),
      child: ListTile(
        shape: getIndicatorShape(context),
        minTileHeight: SeguiControlSize.drawerTile,
        leading: Icon(icon),
        title: Text(text, style: Theme.of(context).textTheme.labelLarge),
        onTap: onTap,
      ),
    );
  }
}

class SharedProgressIndicator extends StatelessWidget {
  const SharedProgressIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: SeguiControlSize.iconSmall,
      width: SeguiControlSize.iconSmall,
      child: CircularProgressIndicator(strokeWidth: SeguiStroke.regular),
    );
  }
}

class FileIcon extends StatelessWidget {
  const FileIcon({
    super.key,
    required this.file,
  });

  final File file;

  @override
  Widget build(BuildContext context) {
    if (file.existsSync()) {
      return CostumFileIcon(
        iconColor: getIconColor(context),
        file: file,
      );
    } else {
      return const Icon(Icons.error_outline);
    }
  }
}

class PrimaryFileIcon extends StatelessWidget {
  const PrimaryFileIcon({super.key, required this.file, this.iconSize = 24});

  final File file;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return CostumFileIcon(
      iconColor: Theme.of(context).colorScheme.primary,
      file: file,
      iconSize: iconSize,
    );
  }
}

class CostumFileIcon extends StatelessWidget {
  const CostumFileIcon({
    super.key,
    required this.iconColor,
    required this.file,
    this.iconSize = 24,
  });

  final Color iconColor;
  final File file;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final FileAssociation association = FileAssociation(file: file);
    return SvgPicture.asset(
      association.matchingIconPath,
      width: iconSize,
      height: iconSize,
      colorFilter: ColorFilter.mode(
        iconColor,
        BlendMode.srcIn,
      ),
    );
  }
}

class FileErrorIcon extends StatelessWidget {
  const FileErrorIcon({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
        padding: const EdgeInsets.all(SeguiSpacing.md),
        child: SvgPicture.asset(
          'assets/images/error.svg',
          height: SeguiControlSize.illustration,
          colorFilter: ColorFilter.mode(
            getIconColor(context),
            BlendMode.srcIn,
          ),
        ));
  }
}

/// Tabs over the content they pick. With [isPinned], the tabs stay in place
/// and only the content scrolls, for a panel of fixed height; otherwise both
/// sit in the parent's scroll, such as a sheet.
class PinnedTabs extends StatelessWidget {
  const PinnedTabs({
    super.key,
    required this.tabs,
    required this.child,
    this.isPinned = false,
    this.scrollKey,
  });

  final Widget tabs;
  final Widget child;
  final bool isPinned;

  /// Key of the content's scroll view when pinned.
  final Key? scrollKey;

  @override
  Widget build(BuildContext context) {
    if (!isPinned) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: SeguiSpacing.md,
        children: [tabs, child],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SeguiSpacing.lg,
            SeguiSpacing.lg,
            SeguiSpacing.lg,
            SeguiSpacing.md,
          ),
          child: tabs,
        ),
        Expanded(
          child: SingleChildScrollView(
            key: scrollKey,
            padding: const EdgeInsets.fromLTRB(
              SeguiSpacing.lg,
              0,
              SeguiSpacing.lg,
              SeguiSpacing.lg,
            ),
            child: child,
          ),
        ),
      ],
    );
  }
}

/// Rounded, outlined page section, the panel form of
/// [getContainerDecoration].
///
/// A [Material] rather than a decorated box: children are clipped to the
/// rounded corners with the outline drawn over them, and list tiles inside
/// keep their background and ink splashes.
class OutlinedPanel extends StatelessWidget {
  const OutlinedPanel({
    super.key,
    required this.child,
    this.padding,
    this.width,
    this.height,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        shape: getContainerShape(context),
        clipBehavior: Clip.antiAlias,
        child:
            padding == null ? child : Padding(padding: padding!, child: child),
      ),
    );
  }
}

/// Widest a dialog from [showResponsiveSheet] grows.
const double responsiveDialogMaxWidth = 560;

/// Shows [builder] as a bottom sheet on phones and as a dialog on larger
/// screens.
Future<T?> showResponsiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  if (isPhoneScreen(context)) {
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      // The sheet only caps its child's width, so narrow content would
      // leave the sheet short of the screen edges.
      builder: (context) => SafeArea(
        child: SizedBox(width: double.infinity, child: builder(context)),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    builder: (context) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: responsiveDialogMaxWidth),
        child: builder(context),
      ),
    ),
  );
}

/// Title, message, and actions laid out to read well in both a dialog and
/// a bottom sheet from [showResponsiveSheet].
class SheetContent extends StatelessWidget {
  const SheetContent({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.hasDone = false,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;

  /// Adds a Done button that closes a dialog. Bottom sheets on phones skip
  /// it, as they close with a swipe or a tap outside.
  final bool hasDone;

  @override
  Widget build(BuildContext context) {
    final bool isCompact = isPhoneScreen(context);
    final List<Widget> actions = [
      ...this.actions,
      if (hasDone && !isCompact)
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(SeguiSpacing.xxl,
          isCompact ? 0 : SeguiSpacing.xxl, SeguiSpacing.xxl, SeguiSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: SeguiSpacing.xl),
          Flexible(child: SingleChildScrollView(child: child)),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: SeguiSpacing.xl),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: SeguiSpacing.md,
                runSpacing: SeguiSpacing.md,
                children: actions,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Muted [label] above [child], for a group of controls in a sheet.
class SheetSection extends StatelessWidget {
  const SheetSection({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: SeguiSpacing.sm,
      children: [
        Text(label, style: theme.textTheme.titleSmall),
        child,
      ],
    );
  }
}
