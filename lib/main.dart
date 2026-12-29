import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:segui/services/providers/history.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/screens/home/home.dart';
import 'package:segui/screens/shared/motion.dart';
import 'package:segui/screens/shared/startup_error_app.dart';
import 'package:segui/services/io/folder_access.dart';
import 'package:segui/services/io/input_cache.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/services/tasks/history.dart';
import 'package:segui/src/rust/api/common.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:segui/screens/viewers/open_with.dart';
import 'package:segui/services/io/open_with.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Windows and Linux pass files opened with SEGUI as arguments.
  OpenWithChannel.instance.setLaunchArguments(args);
  try {
    await RustLibraryService.init();
  } catch (error, stackTrace) {
    if (kDebugMode) {
      debugPrint('Failed to load native Rust library: $error\n$stackTrace');
    }
    runApp(StartupErrorApp(error: error, stackTrace: stackTrace));
    return;
  }
  final prefs = await SharedPreferences.getInstance();
  final logDir = await getSeguiDirectory();
  String appVersion = '';
  try {
    final PackageInfo info = await PackageInfo.fromPlatform();
    appVersion = info.version;
  } catch (_) {}
  final ChecksumModeSetting savedChecksumMode = ChecksumModeSetting.fromWire(
    prefs.getString(ChecksumModeSettingNotifier.prefsKey),
  );
  await syncReportConfig(savedChecksumMode, appVersion: appVersion);
  await const RunHistoryServices().configure(
    isEnabled: prefs.getBool(RunHistorySetting.prefsKey) ?? true,
  );
  try {
    await initLogger(logDir: logDir.path);
  } catch (e) {
    if (kDebugMode) {
      debugPrint('Failed to initialize logger: $e');
    }
  }
  unawaited(_clearInputCache());
  // Reopen the folders the user allowed before, ahead of any task.
  await FolderAccessChannel.instance.restore();
  runApp(ProviderScope(
    overrides: [
      settingProvider.overrideWithValue(prefs),
    ],
    child: const MyApp(),
  ));
}

/// Deletes input copies left by the last session, which no input uses
/// at startup.
Future<void> _clearInputCache() async {
  try {
    final cache = await InputCacheServices.create();
    await cache.clear();
  } on Exception catch (e) {
    if (kDebugMode) {
      print('Failed to clear the input cache: $e');
    }
  }
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'SEGUI',
      debugShowCheckedModeBanner: false,
      theme: SeguiTheme.lightTheme(
        colors: ref.watch(seguiColorsProvider(Brightness.light)),
      ),
      darkTheme: SeguiTheme.darkTheme(
        colors: ref.watch(seguiColorsProvider(Brightness.dark)),
      ),
      themeMode: ref.watch(themeSettingProvider).when(
            data: (settings) => settings,
            loading: () => ThemeMode.system,
            error: (err, stack) => ThemeMode.system,
          ),
      builder: (context, child) =>
          ReduceMotionScope(child: child ?? const SizedBox.shrink()),
      home: const OpenWithListener(child: SegulHome()),
    );
  }
}
