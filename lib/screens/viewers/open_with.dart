/// Opens files sent to SEGUI from the system in the viewer.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/screens/viewers/viewer_page.dart';
import 'package:segui/services/io/mobile_io.dart';
import 'package:segui/services/io/open_with.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/viewer.dart';

/// Lists [paths] in the viewer and opens them: a single file in its
/// viewer, several files or a folder in the viewer page. Files keep their
/// place in the list even when SEGUI cannot tell their format, so they
/// open on the page that asks for one.
Future<void> openPathsInViewer(
  BuildContext context,
  WidgetRef ref,
  List<String> paths,
) async {
  if (paths.isEmpty) return;
  final ViewerFiles viewerFiles = ref.read(viewerFilesProvider.notifier);
  final List<File> files = [];
  bool hasFolder = false;
  for (final String path in paths) {
    if (FileSystemEntity.isDirectorySync(path)) {
      hasFolder = true;
      await viewerFiles.addFolder(Directory(path));
    } else {
      files.add(File(path));
    }
  }
  viewerFiles.addFiles(files);
  if (!context.mounted) return;
  if (files.length == 1 && !hasFolder) {
    await openFileView(
      context,
      files.single,
      siblings: ref.read(viewerFilesProvider),
    );
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (context) => const ViewerPage()),
  );
}

/// Takes the files shared to SEGUI on a phone and opens them in the
/// viewer, instead of a tool.
Future<void> openSharedInViewer(BuildContext context, WidgetRef ref) async {
  final List<String> paths = await takeMobileOpenedFiles();
  ref.read(sharedInputProvider.notifier).clear();
  if (context.mounted) await openPathsInViewer(context, ref, paths);
}

/// Opens files sent to SEGUI from the system while [child] shows: files
/// opened from Finder, a file manager, or the command line, and on phones
/// files opened with SEGUI from another app. Files that arrive before the
/// app starts open once it shows.
class OpenWithListener extends ConsumerStatefulWidget {
  const OpenWithListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<OpenWithListener> createState() => _OpenWithListenerState();
}

class _OpenWithListenerState extends ConsumerState<OpenWithListener> {
  final List<StreamSubscription<Object?>> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    if (MobileIoChannel.isSupported) {
      _subscriptions.add(
        MobileIoChannel.instance.onOpened.listen((_) => _openMobile()),
      );
    } else {
      _subscriptions.add(
        OpenWithChannel.instance.onOpened.listen((_) => _openDesktop()),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _openWaiting());
  }

  @override
  void dispose() {
    for (final StreamSubscription<Object?> subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;

  Future<void> _openWaiting() async {
    if (!MobileIoChannel.isSupported) return _openDesktop();
    try {
      if (await MobileIoChannel.instance.pendingOpened()) await _openMobile();
    } on MissingPluginException {
      // Tests and platforms without the channel have nothing waiting.
    }
  }

  Future<void> _openDesktop() async {
    final List<String> paths = await OpenWithChannel.instance.takePending();
    if (mounted) await openPathsInViewer(context, ref, paths);
  }

  Future<void> _openMobile() async {
    final List<String> paths = await takeMobileOpenedFiles();
    if (mounted) await openPathsInViewer(context, ref, paths);
  }
}
