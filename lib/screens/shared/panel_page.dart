import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Page laid out like a tool page, such as the Viewer and Run pages.
///
/// Wide windows show [sidePanel] beside [body] inside an outlined panel on
/// the app background. Narrower windows show [body] alone. Widgets inside
/// learn which layout is shown from [PanelPageScope].
class PanelPage extends StatelessWidget {
  const PanelPage({
    super.key,
    required this.title,
    required this.sidePanel,
    required this.body,
    this.isPanelAtEnd = false,
  });

  /// App bar title.
  final String title;
  final Widget sidePanel;
  final Widget body;

  /// Whether [sidePanel] sits on the right of [body].
  final bool isPanelAtEnd;

  @override
  Widget build(BuildContext context) {
    final Color? background = getSEGULBackgroundColor(context);
    return Scaffold(
      appBar: AppBar(title: Text(title), backgroundColor: background),
      backgroundColor: background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth <= expandedScreenSize) {
              return PanelPageScope(
                isCompact: true,
                child: Material(child: body),
              );
            }
            return PanelPageScope(
              isCompact: false,
              child: Padding(
                padding: const EdgeInsets.all(SeguiSpacing.md),
                // Outlined like the tool pages; the clip keeps the side
                // panel inside the rounded border.
                child: OutlinedPanel(
                  child: Row(
                    children: [
                      if (!isPanelAtEnd) sidePanel,
                      Expanded(child: body),
                      if (isPanelAtEnd) sidePanel,
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Tells widgets in a [PanelPage] whether the page leaves out its side
/// panel.
class PanelPageScope extends InheritedWidget {
  const PanelPageScope({
    super.key,
    required this.isCompact,
    required super.child,
  });

  final bool isCompact;

  /// Whether the enclosing [PanelPage] is compact. Pages outside one count
  /// as compact.
  static bool isCompactOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<PanelPageScope>()
            ?.isCompact ??
        true;
  }

  @override
  bool updateShouldNotify(PanelPageScope oldWidget) =>
      isCompact != oldWidget.isCompact;
}

/// Title and a short description that links to the guide, styled like the
/// tool header, with an optional [bottom] widget below.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    required this.description,
    required this.guideUrl,
    this.bottom,
    this.maxWidth = maxToolFormWidth,
  });

  final String title;
  final String description;

  /// Widest the header grows, centered in wider pages. Pages whose content
  /// spans the width, such as the figure composer, pass infinity to keep
  /// the header at the start.
  final double maxWidth;

  /// The page's guide on the SEGUL website.
  final String guideUrl;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final bool isCompact = PanelPageScope.isCompactOf(context);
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
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: titleStyle),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      description,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: SeguiSpacing.sm),
                  ToolGuideButton(url: guideUrl),
                ],
              ),
              if (bottom != null) ...[
                const SizedBox(height: SeguiSpacing.md),
                bottom!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Main content below a [PageHeader]: as wide as the header, centered, and
/// kept off the bottom edge so lists never scroll under it.
class PanelPageContent extends StatelessWidget {
  const PanelPageContent({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bool isCompact = PanelPageScope.isCompactOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        isCompact ? SeguiSpacing.xl : SeguiSpacing.xxxl,
        SeguiSpacing.md,
        isCompact ? SeguiSpacing.md : SeguiSpacing.xxxl,
        isCompact ? SeguiPageMargin.compact : SeguiPageMargin.regular,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxToolFormWidth),
          child: child,
        ),
      ),
    );
  }
}

/// Muted section title with an optional action at the end, such as the
/// Recent list's Clear button.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleSmall!.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (action != null) action!,
      ],
    );
  }
}
