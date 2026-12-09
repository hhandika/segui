import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/startup_error_app.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/src/rust/api/common.dart';
import 'package:segui/src/rust/frb_generated.dart';

void main() {
  group('RustLibraryService.bundledLibraryPath', () {
    test('resolves Linux bundled path next to executable', () {
      final ctx = p.Context(style: p.Style.posix);
      expect(
        RustLibraryService.bundledLibraryPath(
          operatingSystem: 'linux',
          resolvedExecutable: '/opt/segui/segui',
          pathContext: ctx,
        ),
        '/opt/segui/lib/librust_lib.so',
      );
    });

    test('resolves Windows bundled path next to executable', () {
      final ctx = p.Context(style: p.Style.windows);
      expect(
        RustLibraryService.bundledLibraryPath(
          operatingSystem: 'windows',
          resolvedExecutable: r'C:\Program Files\SEGUI\segui.exe',
          pathContext: ctx,
        ),
        r'C:\Program Files\SEGUI\rust_lib.dll',
      );
    });

    test('resolves macOS bundled framework inside app bundle', () {
      final ctx = p.Context(style: p.Style.posix);
      expect(
        RustLibraryService.bundledLibraryPath(
          operatingSystem: 'macos',
          resolvedExecutable: '/Applications/SEGUI.app/Contents/MacOS/segui',
          pathContext: ctx,
        ),
        '/Applications/SEGUI.app/Contents/Frameworks/rust_lib.framework/rust_lib',
      );
    });

    test('resolves iOS bundled framework inside Runner.app', () {
      final ctx = p.Context(style: p.Style.posix);
      expect(
        RustLibraryService.bundledLibraryPath(
          operatingSystem: 'ios',
          resolvedExecutable: '/var/Containers/Runner.app/Runner',
          pathContext: ctx,
        ),
        '/var/Containers/Runner.app/Frameworks/rust_lib.framework/rust_lib',
      );
    });

    test('returns null on Android', () {
      final ctx = p.Context(style: p.Style.posix);
      expect(
        RustLibraryService.bundledLibraryPath(
          operatingSystem: 'android',
          resolvedExecutable: '/system/bin/app_process64',
          pathContext: ctx,
        ),
        isNull,
      );
    });
  });

  group('RustLibraryService.resolveLibraryPath', () {
    test('uses explicit env override when file exists', () {
      final ctx = p.Context(style: p.Style.posix);
      const overridePath = '/custom/native/librust_lib.dylib';
      expect(
        RustLibraryService.resolveLibraryPath(
          operatingSystem: 'macos',
          resolvedExecutable: '/Applications/SEGUI.app/Contents/MacOS/segui',
          currentDirectory: '/repo',
          environment: {RustLibraryService.envOverrideKey: '/custom/native'},
          fileExists: (path) => path == overridePath,
          pathContext: ctx,
        ),
        overridePath,
      );
    });

    test('never hijacks bundled apps with stale rust/target/release builds',
        () {
      final posix = p.Context(style: p.Style.posix);
      const staleMac = '/repo/rust/target/release/librust_lib.dylib';
      const macFramework =
          '/Applications/SEGUI.app/Contents/Frameworks/rust_lib.framework/rust_lib';
      expect(
        RustLibraryService.resolveLibraryPath(
          operatingSystem: 'macos',
          resolvedExecutable: '/Applications/SEGUI.app/Contents/MacOS/segui',
          currentDirectory: '/repo',
          environment: const {},
          fileExists: (path) => path == staleMac || path == macFramework,
          pathContext: posix,
        ),
        '@rpath/rust_lib.framework/rust_lib',
      );

      const staleLinux = '/repo/rust/target/release/librust_lib.so';
      const linuxBundled = '/opt/segui/lib/librust_lib.so';
      expect(
        RustLibraryService.resolveLibraryPath(
          operatingSystem: 'linux',
          resolvedExecutable: '/opt/segui/segui',
          currentDirectory: '/repo',
          environment: const {},
          fileExists: (path) => path == staleLinux || path == linuxBundled,
          pathContext: posix,
        ),
        linuxBundled,
      );

      final windows = p.Context(style: p.Style.windows);
      const staleWin = r'C:\repo\rust\target\release\rust_lib.dll';
      const winBundled = r'C:\SEGUI\rust_lib.dll';
      expect(
        RustLibraryService.resolveLibraryPath(
          operatingSystem: 'windows',
          resolvedExecutable: r'C:\SEGUI\segui.exe',
          currentDirectory: r'C:\repo',
          environment: const {},
          fileExists: (path) => path == staleWin || path == winBundled,
          pathContext: windows,
        ),
        winBundled,
      );
    });

    test('uses @rpath framework install name on iOS', () {
      final ctx = p.Context(style: p.Style.posix);
      expect(
        RustLibraryService.resolveLibraryPath(
          operatingSystem: 'ios',
          resolvedExecutable: '/var/Containers/Runner.app/Runner',
          currentDirectory: '/repo',
          environment: const {},
          fileExists: (_) => true,
          pathContext: ctx,
        ),
        '@rpath/rust_lib.framework/rust_lib',
      );
    });

    test('uses librust_lib.so on Android', () {
      final ctx = p.Context(style: p.Style.posix);
      expect(
        RustLibraryService.resolveLibraryPath(
          operatingSystem: 'android',
          resolvedExecutable: '/system/bin/app_process64',
          currentDirectory: '/',
          environment: const {},
          fileExists: (_) => false,
          pathContext: ctx,
        ),
        'librust_lib.so',
      );
    });

    test('resolves host native assets under flutter test', () {
      final posix = p.Context(style: p.Style.posix);
      const macTestAsset = '/repo/build/native_assets/macos/librust_lib.dylib';
      expect(
        RustLibraryService.resolveLibraryPath(
          operatingSystem: 'macos',
          resolvedExecutable: '/sdk/flutter_tester',
          currentDirectory: '/repo',
          environment: const {},
          fileExists: (path) => path == macTestAsset,
          pathContext: posix,
        ),
        macTestAsset,
      );

      const linuxTestAsset = '/repo/build/native_assets/linux/librust_lib.so';
      expect(
        RustLibraryService.resolveLibraryPath(
          operatingSystem: 'linux',
          resolvedExecutable: '/sdk/flutter_tester',
          currentDirectory: '/repo',
          environment: const {},
          fileExists: (path) => path == linuxTestAsset,
          pathContext: posix,
        ),
        linuxTestAsset,
      );

      final windows = p.Context(style: p.Style.windows);
      const winTestAsset = r'C:\repo\build\native_assets\windows\rust_lib.dll';
      expect(
        RustLibraryService.resolveLibraryPath(
          operatingSystem: 'windows',
          resolvedExecutable: r'C:\sdk\flutter_tester.exe',
          currentDirectory: r'C:\repo',
          environment: const {},
          fileExists: (path) => path == winTestAsset,
          pathContext: windows,
        ),
        winTestAsset,
      );
    });
  });

  group('RustLibraryService.init (host native asset)', () {
    tearDownAll(() {
      if (RustLib.instance.initialized) {
        RustLib.dispose();
      }
    });

    test('loads the compiled host native asset and is idempotent', () async {
      await RustLibraryService.init();
      await RustLibraryService.init();
      expect(await getApiVersion(), isNotEmpty);

      final dir = await Directory.systemTemp.createTemp('segui-logger-test-');
      addTearDown(() => dir.delete(recursive: true));
      await initLogger(logDir: dir.path);
      await initLogger(logDir: dir.path);
    });
  });

  testWidgets('StartupErrorApp displays load failure details', (tester) async {
    await tester.pumpWidget(
      StartupErrorApp(
        error: ArgumentError('Failed to load dynamic library'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unable to start SEGUI'), findsOneWidget);
    expect(
        find.textContaining('Failed to load dynamic library'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Copy details'), findsOneWidget);
  });
}
