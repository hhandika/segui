import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/download/download_page.dart';
import 'package:segui/screens/figure_composer/actions.dart';
import 'package:segui/screens/home/components/pages.dart';
import 'package:segui/screens/run/run_page.dart';
import 'package:segui/screens/settings/about.dart';
import 'package:segui/screens/settings/colors.dart';
import 'package:segui/screens/settings/data_usage.dart';
import 'package:segui/screens/settings/folder_access.dart';
import 'package:segui/screens/settings/logs.dart';
import 'package:segui/screens/settings/reproducibility.dart';
import 'package:segui/screens/settings/settings.dart';
import 'package:segui/screens/settings/themes.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/viewers/viewer_page.dart';
import 'package:segui/services/io/folder_access.dart';
import 'package:segui/services/providers/databases.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/viewer.dart';
import 'package:segui/services/utils.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/segui_icons.dart';
import 'package:url_launcher/url_launcher.dart';

/// GUI guide on the documentation website.
const String _guideUrl = '${segulDocUrl}docs/gui-usage/intro/';

/// Phone tab with the Trees tools, viewer, downloads, and figure composer,
/// shortcuts to rerun, colors, logs, and guide, then settings: common ones change here, the rest open
/// their pages.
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
            ViewerShortcutRow(),
            SizedBox(height: SeguiSpacing.md),
            ComposerShortcutTile(),
            SizedBox(height: SeguiSpacing.md),
            MoreShortcutGrid(),
            SettingTitle(title: 'Quick settings'),
            OutlinedPanel(
              child: Column(
                children: [
                  ThemeModeTile(),
                  CommonDivider(),
                  ReduceMotionTile(isOutlined: false),
                ],
              ),
            ),
            SettingTitle(title: 'More settings'),
            MoreSettingsList(),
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

/// The viewer tile beside the Download tile.
class ViewerShortcutRow extends StatelessWidget {
  const ViewerShortcutRow({super.key});

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: SeguiSpacing.md,
      crossAxisSpacing: SeguiSpacing.md,
      childAspectRatio: SeguiControlSize.moreTileAspect,
      children: const [ViewerShortcutTile(), DownloadShortcutTile()],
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

/// Full-width tile that opens the figure composer.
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

/// Two-column tiles that open rerun, colors, logs, and guide.
class MoreShortcutGrid extends StatelessWidget {
  const MoreShortcutGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final List<MoreShortcut> shortcuts = [
      MoreShortcut(
        icon: Icons.replay_outlined,
        title: 'Run',
        subtitle: 'Rerun past analyses',
        onTap: () => _push(context, const RunPage()),
      ),
      MoreShortcut(
        icon: Icons.palette_outlined,
        title: 'Colors',
        subtitle: 'Charts and residues',
        onTap: () => _push(context, const ColorSettings()),
      ),
      MoreShortcut(
        icon: Icons.list_alt_outlined,
        title: 'Logs',
        subtitle: 'Past tasks',
        onTap: () => _push(context, const LogScreen()),
      ),
      MoreShortcut(
        icon: Icons.menu_book_outlined,
        title: 'Guide',
        subtitle: 'Online docs',
        onTap: () => launchUrl(Uri.parse(_guideUrl)),
      ),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: SeguiSpacing.md,
      crossAxisSpacing: SeguiSpacing.md,
      childAspectRatio: SeguiControlSize.moreTileAspect,
      children: [
        for (final MoreShortcut shortcut in shortcuts)
          MoreShortcutTile(shortcut: shortcut),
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
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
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
              Icon(shortcut.icon, color: theme.colorScheme.primary),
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

/// Light, system, or dark theme, chosen in place.
class ThemeModeTile extends ConsumerWidget {
  const ThemeModeTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode mode =
        ref.watch(themeSettingProvider).value ?? ThemeMode.system;
    return ListTile(
      leading: Icon(Icons.brightness_6_outlined, color: getIconColor(context)),
      title: const Text('Theme'),
      trailing: SegmentedButton<ThemeMode>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: const [
          ButtonSegment(value: ThemeMode.light, label: Text('Light')),
          ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
          ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
        ],
        selected: {mode},
        onSelectionChanged: (modes) =>
            ref.read(themeSettingProvider.notifier).setTheme(modes.first),
      ),
    );
  }
}

/// Settings that open their own pages.
class MoreSettingsList extends ConsumerWidget {
  const MoreSettingsList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return OutlinedPanel(
      child: Column(
        children: [
          SettingTile(
            title: 'Data usage',
            subtitle: 'View and manage app data',
            icon: Icons.data_usage_outlined,
            onTap: () {
              _push(context, const DataUsageScreen());
            },
          ),
          const CommonDivider(),
          SettingTile(
            title: 'Reproducibility',
            subtitle: 'Report SHA-256 checksums for verification',
            icon: Icons.verified_outlined,
            onTap: () => _push(context, const ReproducibilitySettings()),
          ),
          if (FolderAccessChannel.isSupported) ...[
            const CommonDivider(),
            SettingTile(
              title: 'Folder access',
              subtitle: 'Folders SEGUI opens without asking',
              icon: Icons.folder_outlined,
              onTap: () => _push(context, const FolderAccessScreen()),
            ),
          ],
          const CommonDivider(),
          SettingTile(
            title: 'About',
            subtitle: 'Version, authors, and licenses',
            icon: Icons.info_outline,
            onTap: () => showAppAbout(context),
          ),
        ],
      ),
    );
  }
}

void _push(BuildContext context, Widget page) {
  Navigator.of(context).push(MaterialPageRoute(builder: (context) => page));
}
