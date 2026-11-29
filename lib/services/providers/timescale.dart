import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/src/rust/api/timescale.dart';

final timescaleChartProvider =
    AsyncNotifierProvider<TimescaleChartNotifier, TimescaleChart>(
  TimescaleChartNotifier.new,
);

/// The geologic timescale chart in use.
class TimescaleChartNotifier extends AsyncNotifier<TimescaleChart> {
  @override
  FutureOr<TimescaleChart> build() => const TimescaleServices().load();

  /// Loads the chart again, after a download, import, or restore.
  Future<void> reload() async {
    state = await AsyncValue.guard(() => const TimescaleServices().load());
  }
}

final timescaleSettingsProvider =
    NotifierProvider<TimescaleSettingsNotifier, TimescaleSettings>(
  TimescaleSettingsNotifier.new,
);

/// Remembers the timescale band settings on this device.
class TimescaleSettingsNotifier extends Notifier<TimescaleSettings> {
  static const String _show = 'timescaleShow';
  static const String _shading = 'timescaleShading';
  static const String _theme = 'timescaleTheme';
  static const String _ranks = 'timescaleRanks';
  static const String _unit = 'timescaleUnit';
  static const String _tipAge = 'timescaleTipAge';

  @override
  TimescaleSettings build() {
    final prefs = ref.watch(settingProvider);
    const TimescaleSettings defaults = TimescaleSettings();
    return TimescaleSettings(
      show: prefs.getBool(_show) ?? defaults.show,
      shading: prefs.getBool(_shading) ?? defaults.shading,
      theme: _byName(TimescaleThemeKind.values, prefs.getString(_theme)) ??
          defaults.theme,
      ranks: [
        for (final String name in prefs.getStringList(_ranks) ?? const [])
          if (_byName(TimescaleRank.values, name) case final TimescaleRank r) r,
      ],
      unit: _byName(TimescaleAgeUnit.values, prefs.getString(_unit)) ??
          defaults.unit,
      tipAgeMa: prefs.getDouble(_tipAge) ?? defaults.tipAgeMa,
    );
  }

  Future<void> update(TimescaleSettings settings) async {
    state = settings;
    final prefs = ref.read(settingProvider);
    await prefs.setBool(_show, settings.show);
    await prefs.setBool(_shading, settings.shading);
    await prefs.setString(_theme, settings.theme.name);
    await prefs.setStringList(
      _ranks,
      [for (final TimescaleRank r in settings.ranks) r.name],
    );
    await prefs.setString(_unit, settings.unit.name);
    await prefs.setDouble(_tipAge, settings.tipAgeMa);
  }

  static T? _byName<T extends Enum>(List<T> values, String? name) {
    for (final T value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}
