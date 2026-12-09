import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:path/path.dart' as p;
import 'package:segui/src/rust/frb_generated.dart';

/// Resolves and initializes the bundled native `rust_lib` library.
class RustLibraryService {
  const RustLibraryService._();

  static const String stem = 'rust_lib';
  static const String envOverrideKey =
      'FRB_DART_LOAD_EXTERNAL_LIBRARY_NATIVE_LIB_DIR';

  /// Initializes [RustLib] once using the bundled native asset library.
  static Future<void> init({ExternalLibrary? externalLibrary}) async {
    if (RustLib.instance.initialized) {
      return;
    }
    final ExternalLibrary library =
        externalLibrary ?? ExternalLibrary.open(resolveLibraryPath());
    await RustLib.init(externalLibrary: library);
  }

  /// Returns the bundled Rust library path inside an app bundle, or `null` on
  /// Android where the library lives inside the APK.
  static String? bundledLibraryPath({
    String? operatingSystem,
    String? resolvedExecutable,
    p.Context? pathContext,
  }) {
    final String os = operatingSystem ?? Platform.operatingSystem;
    final p.Context ctx = pathContext ?? p.context;
    final String executableDir =
        ctx.dirname(resolvedExecutable ?? Platform.resolvedExecutable);
    return switch (os) {
      'linux' => ctx.join(executableDir, 'lib', 'lib$stem.so'),
      'windows' => ctx.join(executableDir, '$stem.dll'),
      'macos' => ctx.join(
          ctx.dirname(executableDir),
          'Frameworks',
          '$stem.framework',
          stem,
        ),
      'ios' => ctx.join(executableDir, 'Frameworks', '$stem.framework', stem),
      _ => null,
    };
  }

  /// Resolves the `dlopen` target for the active platform and execution mode.
  ///
  /// Unlike `flutter_rust_bridge`'s default loader, this never probes
  /// `rust/target/release/`, opens Apple frameworks by their stamped `@rpath`
  /// install name, and resolves `build/native_assets/<os>/` under
  /// `flutter test`.
  static String resolveLibraryPath({
    String? operatingSystem,
    String? resolvedExecutable,
    String? currentDirectory,
    Map<String, String>? environment,
    bool Function(String path)? fileExists,
    p.Context? pathContext,
  }) {
    final String os = operatingSystem ?? Platform.operatingSystem;
    final p.Context ctx = pathContext ?? p.context;
    final Map<String, String> env = environment ?? Platform.environment;
    final bool Function(String) exists =
        fileExists ?? (String path) => File(path).existsSync();
    final String fileName = _libraryFileName(os);

    final String? envDir = env[envOverrideKey];
    if (envDir != null && envDir.isNotEmpty) {
      final String candidate = ctx.join(envDir, fileName);
      if (exists(candidate)) {
        return candidate;
      }
    }

    if (os == 'android') {
      return fileName;
    }

    final String? bundled = bundledLibraryPath(
      operatingSystem: os,
      resolvedExecutable: resolvedExecutable,
      pathContext: ctx,
    );

    if (os == 'ios') {
      return '@rpath/$stem.framework/$stem';
    }

    if (os == 'macos') {
      if (bundled != null && exists(bundled)) {
        return '@rpath/$stem.framework/$stem';
      }
      final String? testAsset = _testNativeAssetPath(
        os: os,
        fileName: fileName,
        currentDirectory: currentDirectory,
        exists: exists,
        ctx: ctx,
      );
      return testAsset ?? '@rpath/$stem.framework/$stem';
    }

    if (os == 'linux' || os == 'windows') {
      if (bundled != null && exists(bundled)) {
        return bundled;
      }
      final String? testAsset = _testNativeAssetPath(
        os: os,
        fileName: fileName,
        currentDirectory: currentDirectory,
        exists: exists,
        ctx: ctx,
      );
      return testAsset ?? fileName;
    }

    throw UnsupportedError('Unsupported platform for $stem: $os');
  }

  static String _libraryFileName(String os) {
    return switch (os) {
      'windows' => '$stem.dll',
      'macos' || 'ios' => 'lib$stem.dylib',
      'linux' || 'android' => 'lib$stem.so',
      _ => throw UnsupportedError('Unsupported platform for $stem: $os'),
    };
  }

  static String? _testNativeAssetPath({
    required String os,
    required String fileName,
    required String? currentDirectory,
    required bool Function(String path) exists,
    required p.Context ctx,
  }) {
    final String cwd = currentDirectory ?? Directory.current.path;
    final String candidate =
        ctx.join(cwd, 'build', 'native_assets', os, fileName);
    return exists(candidate) ? candidate : null;
  }
}
