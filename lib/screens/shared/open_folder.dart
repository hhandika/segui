import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:segui/services/io/io.dart';

/// Opens [folder] in the system file manager, or says that it could not.
Future<void> openFolder(BuildContext context, Directory folder) async {
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  bool isOpened = false;
  try {
    isOpened = await folder.exists() &&
        await UrlLauncherServices(file: File(folder.path)).launchExternalApp();
  } on Object {
    // Shown below like a folder that is gone.
  }
  if (!isOpened) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Could not open the folder')),
    );
  }
}
