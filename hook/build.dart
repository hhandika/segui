import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

/// Builds the Rust crate in `rust/` and bundles it as a native code asset.
void main(List<String> args) async {
  await build(args, (input, output) async {
    final bool isIos =
        input.config.buildCodeAssets && input.config.code.targetOS == OS.iOS;
    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: 'rust',
      extraCargoEnvironmentVariables: {
        // Rust's own strip leaves a misaligned LINKEDIT string pool on iOS
        // dylibs, which the iOS 27 dyld refuses to load. Flutter still strips
        // release iOS frameworks via `xcrun strip -x -S`.
        if (isIos) 'CARGO_PROFILE_RELEASE_STRIP': 'false',
      },
    ).run(input: input, output: output);
  });
}
