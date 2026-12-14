/// Files opened with SEGUI from the system: Finder, a file manager, the
/// command line, or another app on phones.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:segui/services/io/mobile_io.dart';

/// Receives files opened with SEGUI on desktops. Windows and Linux pass
/// them as launch arguments; macOS sends them over a channel, also while
/// SEGUI runs.
class OpenWithChannel {
  OpenWithChannel._() {
    _channel.setMethodCallHandler(_handleCall);
  }

  static final OpenWithChannel instance = OpenWithChannel._();

  static const MethodChannel _channel = MethodChannel('segui/open_with');

  final StreamController<void> _opened = StreamController<void>.broadcast();
  List<String> _launchPaths = const [];

  /// Fires when files are opened while SEGUI runs. Take them with
  /// [takePending].
  Stream<void> get onOpened => _opened.stream;

  /// Keeps the files and folders among the launch [arguments], leaving out
  /// flags and paths that do not exist.
  void setLaunchArguments(List<String> arguments) {
    _launchPaths = launchPaths(arguments);
  }

  /// Files and folders opened with SEGUI that have not been taken yet.
  /// Each is taken only once.
  Future<List<String>> takePending() async {
    final List<String> paths = [..._launchPaths];
    _launchPaths = const [];
    try {
      final List<Object?>? sent =
          await _channel.invokeMethod<List<Object?>>('takePending');
      paths.addAll(sent?.whereType<String>() ?? const []);
    } on MissingPluginException {
      // Only macOS sends files over the channel.
    }
    return paths;
  }

  Future<void> _handleCall(MethodCall call) async {
    if (call.method == 'filesOpened') _opened.add(null);
  }
}

/// Paths among launch [arguments] that name an existing file or folder.
/// Flags, such as those macOS adds when debugging, are left out.
List<String> launchPaths(List<String> arguments) {
  return [
    for (final String argument in arguments)
      if (!argument.startsWith('-') &&
          FileSystemEntity.typeSync(argument) != FileSystemEntityType.notFound)
        p.normalize(p.absolute(argument)),
  ];
}

/// Copies the files opened with or shared to SEGUI on phones into a
/// folder of their own and returns their paths. The copies sit outside
/// the input cache, so pruning tool inputs leaves them alone.
Future<List<String>> takeMobileOpenedFiles() async {
  final Directory temp = await getTemporaryDirectory();
  final String stamp = DateTime.now().microsecondsSinceEpoch.toString();
  final Directory destination =
      await Directory(p.join(temp.path, 'segui-opened', stamp))
          .create(recursive: true);
  return MobileIoChannel.instance.takeSharedFiles(destination);
}
