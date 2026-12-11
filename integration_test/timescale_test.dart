// Checks the timescale settings that come from SEGUL. Run on a native
// target:
//
//   flutter test integration_test/timescale_test.dart -d linux
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/frb_generated.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => RustLibraryService.init());

  tearDownAll(RustLib.dispose);

  test('toggling ranks keeps them coarse to fine', () {
    TimescaleSettings settings = const TimescaleSettings();
    expect(settings.isAuto, isTrue);
    settings =
        settings.toggleRank(TimescaleRank.age).toggleRank(TimescaleRank.epoch);
    expect(settings.ranks, [TimescaleRank.epoch, TimescaleRank.age]);
    settings = settings.toggleRank(TimescaleRank.age);
    expect(settings.ranks, [TimescaleRank.epoch]);
    settings = settings.toggleRank(TimescaleRank.epoch);
    expect(settings.isAuto, isTrue);
  });

  test('labels match segul view tree', () {
    expect(timescaleRankLabel(rank: TimescaleRank.subPeriod), 'Sub-period');
    expect(
      timescaleThemeLabel(theme: TimescaleThemeKind.icsAccessible),
      'ICS, colorblind friendly',
    );
    expect(
      timescaleUnitLabel(unit: TimescaleAgeUnit.ka),
      'Thousand years (ka)',
    );
  });
}
