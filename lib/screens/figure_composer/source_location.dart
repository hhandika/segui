/// Where the files of a composed figure are.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/styles/design_tokens.dart';

/// Locations of the file a source reads, or of both compared trees. Empty
/// for sources without a file.
class FigureSourceLocations extends StatelessWidget {
  const FigureSourceLocations({super.key, required this.source});

  final FigureSource source;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.lg,
      children: [
        for (final String path in source.filePaths)
          FigureFileLocation(key: ValueKey('figure-file-$path'), path: path),
      ],
    );
  }
}

/// A file's name and folder, with buttons that copy its path and, on
/// desktop, open its folder.
class FigureFileLocation extends StatelessWidget {
  const FigureFileLocation({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeguiSpacing.xs,
      children: [
        Text(p.basename(path), style: theme.textTheme.bodyMedium),
        SelectableText(
          p.dirname(path),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Wrap(
          spacing: SeguiSpacing.sm,
          runSpacing: SeguiSpacing.md,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy path'),
              onPressed: () => _copy(context),
            ),
            if (runningPlatform == PlatformType.isDesktop)
              TextButton.icon(
                icon: const Icon(Icons.folder_open_rounded),
                label: const Text('Open folder'),
                onPressed: () => _openFolder(context),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _copy(BuildContext context) async {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    await Clipboard.setData(ClipboardData(text: path));
    messenger?.showSnackBar(const SnackBar(content: Text('Path copied')));
  }

  Future<void> _openFolder(BuildContext context) async {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    bool isOpened = false;
    try {
      final Directory folder = Directory(p.dirname(path));
      isOpened = await folder.exists() &&
          await UrlLauncherServices(file: File(folder.path))
              .launchExternalApp();
    } on Object {
      // Shown below like a folder that is gone.
    }
    if (!isOpened) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Could not open the folder')),
      );
    }
  }
}
