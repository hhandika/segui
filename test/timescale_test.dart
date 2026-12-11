import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:shared_preferences/shared_preferences.dart';

TimescaleBand band(TimescaleRank rank, String name) => TimescaleBand(
      rank: rank,
      id: name,
      name: name,
      fromX: 0,
      toX: 1,
      youngMa: 0,
      oldMa: 1,
      startMa: 1,
      endMa: 0,
      fill: 0xFFFFFFFF,
      text: 0xFF000000,
    );

// Rank toggling and labels come from SEGUL; integration_test/timescale_test.dart
// checks them with the native library.
void main() {
  test('bands group into rows by rank', () {
    final rows = timescaleRows([
      band(TimescaleRank.age, 'Calabrian'),
      band(TimescaleRank.epoch, 'Pleistocene'),
      band(TimescaleRank.age, 'Gelasian'),
    ]);
    expect(rows.length, 2);
    expect(rows.first.single.name, 'Pleistocene');
    expect(rows.last.map((b) => b.name), ['Calabrian', 'Gelasian']);
  });

  test('ages in Ma read well', () {
    expect(formatMa(0), '0');
    expect(formatMa(2.58), '2.58');
    expect(formatMa(0.0117), '0.0117');
    expect(formatMa(538.8), '538.8');
  });

  test('settings are saved on the device', () async {
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final ProviderContainer container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(timescaleSettingsProvider.notifier);
    await notifier.update(
      const TimescaleSettings(
        shading: true,
        theme: TimescaleThemeKind.greyscale,
        ranks: [TimescaleRank.period, TimescaleRank.epoch],
        unit: TimescaleAgeUnit.ka,
        tipAgeMa: 66,
      ),
    );

    final ProviderContainer reopened = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(reopened.dispose);
    final TimescaleSettings saved = reopened.read(timescaleSettingsProvider);
    expect(saved.shading, isTrue);
    expect(saved.theme, TimescaleThemeKind.greyscale);
    expect(saved.ranks, [TimescaleRank.period, TimescaleRank.epoch]);
    expect(saved.unit, TimescaleAgeUnit.ka);
    expect(saved.tipAgeMa, 66);
  });
}
