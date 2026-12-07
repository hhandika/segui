import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/src/rust/api/common.dart';
import 'package:segui/src/rust/frb_generated.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => RustLibraryService.init());

  tearDownAll(RustLib.dispose);

  test('Loader opens the Rust library and is idempotent', () async {
    await RustLibraryService.init();
    expect(await getApiVersion(), isNotEmpty);
  });

  test('Native assets bundle the Rust library with the app', () {
    final path = RustLibraryService.bundledLibraryPath()!;
    expect(File(path).existsSync(), isTrue, reason: path);
  }, skip: Platform.isAndroid ? 'The library lives inside the APK' : false);

  test('The process maps the bundled library, not a Cargo build', () async {
    final bundled = File(RustLibraryService.bundledLibraryPath()!)
        .resolveSymbolicLinksSync();
    final maps = await File(p.join('/proc', 'self', 'maps')).readAsLines();
    final mapped = {
      for (final line in maps)
        if (line.endsWith('librust_lib.so'))
          File(line.substring(line.indexOf('/'))).resolveSymbolicLinksSync(),
    };
    expect(mapped, {bundled});
  }, skip: Platform.isLinux ? false : 'Only Linux exposes /proc/self/maps');
}
