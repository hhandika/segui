import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/download/download_page.dart';
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/home/components/pages.dart';
import 'package:segui/screens/run/run_page.dart';
import 'package:segui/screens/settings/colors.dart';
import 'package:segui/screens/settings/settings.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/viewers/viewer_page.dart';
import 'package:segui/services/providers/databases.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/providers/viewer.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';
import 'package:url_launcher/url_launcher.dart';

/// GUI guide on the documentation website.
const String _guideUrl = '${segulDocUrl}docs/gui-usage/intro/';

/// Phone tab with the Trees tools and the pages of the wide navigation rail,
/// in the same order, along with colors and the guide.
class MorePage extends StatelessWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: SeguiContentWidth.form),
        child: ListView(
          padding: const EdgeInsets.all(SeguiSpacing.lg),
          children: const [
            TreesShortcutTile(),
            SizedBox(height: SeguiSpacing.md),
            MoreShortcutGrid(),
            // Sets the guide apart from the pages inside the app.
            SizedBox(height: SeguiSpacing.xxl),
            GuideShortcutTile(),
          ],
        ),
      ),
    );
  }
}

/// Full-width tile that opens the Trees tools, which have no bottom bar tab.
class TreesShortcutTile extends ConsumerWidget {
  const TreesShortcutTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MoreShortcutTile(
      shortcut: MoreShortcut(
        icon: SeguiIcons.treesOutlined,
        title: 'Trees',
        subtitle: 'Infer, summarize, compare, and convert trees',
        onTap: () => ref.read(tabSelectionProvider.notifier).setTab(treeTab),
      ),
    );
  }
}

/// Full-width tile that opens the online guide in the browser.
class GuideShortcutTile extends StatelessWidget {
  const GuideShortcutTile({super.key});

  @override
  Widget build(BuildContext context) {
    return MoreShortcutTile(
      shortcut: MoreShortcut(
        icon: Icons.menu_book_outlined,
        title: 'Guide',
        subtitle: 'Online docs',
        opensBrowser: true,
        onTap: () => launchUrl(Uri.parse(_guideUrl)),
      ),
    );
  }
}

/// Tile that opens the Download page.
class DownloadShortcutTile extends ConsumerWidget {
  const DownloadShortcutTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isDownloading = ref.watch(
      databaseSessionProvider(standaloneTarget)
          .select((state) => state.isDownloading),
    );
    return MoreShortcutTile(
      shortcut: MoreShortcut(
        icon: Icons.download_outlined,
        title: 'Download',
        subtitle: isDownloading ? 'Downloading…' : 'GenBank and ENA',
        onTap: () => _push(context, const DownloadPage()),
      ),
    );
  }
}

/// Tile that opens the figure composer.
class ComposerShortcutTile extends ConsumerWidget {
  const ComposerShortcutTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int trayCount = ref.watch(figureTrayProvider).length;
    return MoreShortcutTile(
      key: const ValueKey('more-figures-tile'),
      shortcut: MoreShortcut(
        icon: SeguiIcons.composerOutlined,
        title: 'Composer',
        subtitle: trayCount == 0 ? 'Compose figures' : '$trayCount in tray',
        onTap: () => openFigureComposer(Navigator.of(context)),
      ),
    );
  }
}

/// Tile that opens the viewer.
class ViewerShortcutTile extends ConsumerWidget {
  const ViewerShortcutTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int recents = ref.watch(viewerRecentsProvider).length;
    return MoreShortcutTile(
      shortcut: MoreShortcut(
        icon: Icons.visibility_outlined,
        title: 'Viewer',
        subtitle: recents == 0 ? 'Open files to view' : '$recents recent',
        onTap: () => _push(context, const ViewerPage()),
      ),
    );
  }
}

/// Two-column tiles, in the order of the navigation rail.
class MoreShortcutGrid extends StatelessWidget {
  const MoreShortcutGrid({super.key});

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: SeguiSpacing.md,
      crossAxisSpacing: SeguiSpacing.md,
      childAspectRatio: SeguiControlSize.moreTileAspect,
      children: [
        const ViewerShortcutTile(),
        const ComposerShortcutTile(),
        const DownloadShortcutTile(),
        MoreShortcutTile(
          shortcut: MoreShortcut(
            icon: Icons.replay_outlined,
            title: 'Run',
            subtitle: 'Rerun past analyses',
            onTap: () => _push(context, const RunPage()),
          ),
        ),
        MoreShortcutTile(
          shortcut: MoreShortcut(
            icon: Icons.palette_outlined,
            title: 'Colors',
            subtitle: 'Charts and residues',
            onTap: () => _push(context, const ColorSettings()),
          ),
        ),
        MoreShortcutTile(
          shortcut: MoreShortcut(
            icon: Icons.settings_outlined,
            title: 'Settings',
            subtitle: 'Theme, data, and about',
            onTap: () => _push(
              context,
              const SettingMenu(isFromNavigationDrawer: false),
            ),
          ),
        ),
      ],
    );
  }
}

/// What a shortcut tile shows and does.
class MoreShortcut {
  const MoreShortcut({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.opensBrowser = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Adds an icon that says the tile leaves the app.
  final bool opensBrowser;
}

class MoreShortcutTile extends StatelessWidget {
  const MoreShortcutTile({super.key, required this.shortcut});

  final MoreShortcut shortcut;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return OutlinedPanel(
      child: InkWell(
        onTap: shortcut.onTap,
        child: Padding(
          padding: const EdgeInsets.all(SeguiSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(shortcut.icon, color: theme.colorScheme.primary),
                  if (shortcut.opensBrowser)
                    Tooltip(
                      message: 'Opens in browser',
                      child: Icon(
                        Icons.open_in_new_rounded,
                        size: SeguiControlSize.iconMedium,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: SeguiSpacing.sm),
              Text(
                shortcut.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              Text(
                shortcut.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall!.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _push(BuildContext context, Widget page) {
  Navigator.of(context).push(MaterialPageRoute(builder: (context) => page));
}
