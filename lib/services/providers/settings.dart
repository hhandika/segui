import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/colors.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/src/rust/api/report.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Overridden in `ProviderScope` with the loaded preferences.
final settingProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(),
);

final themeSettingProvider =
    AsyncNotifierProvider<ThemeSetting, ThemeMode>(ThemeSetting.new);

class ThemeSetting extends AsyncNotifier<ThemeMode> {
  Future<ThemeMode> _fetchSetting() async {
    final prefs = ref.watch(settingProvider);
    final savedTheme = prefs.getString('themeMode');

    // Set to default system theme if no setting is found
    final ThemeMode currentTheme = _matchThemeMode(savedTheme);
    if (savedTheme == null) {
      await prefs.setString('themeMode', _matchThemeModeToString(currentTheme));
    }

    return currentTheme;
  }

  @override
  FutureOr<ThemeMode> build() async {
    return await _fetchSetting();
  }

  Future<void> setTheme(ThemeMode mode) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final prefs = ref.watch(settingProvider);
      final themeMode = _matchThemeModeToString(mode);
      await prefs.setString('themeMode', themeMode);
      return mode;
    });
  }

  ThemeMode _matchThemeMode(String? savedTheme) {
    if (savedTheme != null) {
      switch (savedTheme) {
        case 'dark':
          return ThemeMode.dark;
        case 'light':
          return ThemeMode.light;
        case 'system':
          return ThemeMode.system;
      }
    }
    return ThemeMode.system;
  }

  String _matchThemeModeToString(ThemeMode theme) {
    switch (theme) {
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.light:
        return 'light';
      case ThemeMode.system:
        return 'system';
    }
  }
}

/// Home screen layouts the user can switch between.
enum HomeView { tools, workflows }

final homeViewProvider =
    NotifierProvider<HomeViewSetting, HomeView>(HomeViewSetting.new);

/// Remembers whether the home screen shows all tools or common workflows.
class HomeViewSetting extends Notifier<HomeView> {
  static const String _key = 'homeView';

  @override
  HomeView build() {
    final String? saved = ref.watch(settingProvider).getString(_key);
    return HomeView.values.firstWhere(
      (view) => view.name == saved,
      orElse: () => HomeView.tools,
    );
  }

  Future<void> setView(HomeView view) async {
    state = view;
    await ref.read(settingProvider).setString(_key, view.name);
  }
}

final reduceMotionProvider =
    NotifierProvider<ReduceMotionSetting, bool>(ReduceMotionSetting.new);

/// Remembers whether the app stops decorative animations, such as the gull
/// at work. The device's reduce motion setting applies either way.
class ReduceMotionSetting extends Notifier<bool> {
  static const String _key = 'reduceMotion';

  @override
  bool build() => ref.watch(settingProvider).getBool(_key) ?? false;

  Future<void> setReduceMotion(bool value) async {
    state = value;
    await ref.read(settingProvider).setBool(_key, value);
  }
}

final ncbiApiKeyProvider =
    NotifierProvider<NcbiApiKeySetting, String>(NcbiApiKeySetting.new);

/// Optional NCBI API key stored on this device for faster GenBank requests.
class NcbiApiKeySetting extends Notifier<String> {
  static const String _key = 'ncbiApiKey';

  @override
  String build() => ref.watch(settingProvider).getString(_key) ?? '';

  Future<void> set(String key) async {
    final String trimmed = key.trim();
    state = trimmed;
    if (trimmed.isEmpty) {
      await ref.read(settingProvider).remove(_key);
    } else {
      await ref.read(settingProvider).setString(_key, trimmed);
    }
  }

  Future<void> clear() => set('');
}

/// SHA-256 checksum mode recorded inside `report.json` manifests.
enum ChecksumModeSetting {
  none('none', 'None', 'Fastest; skip SHA-256 digests'),
  outputs('outputs', 'Outputs', 'Hash generated output files'),
  inputs('inputs', 'Inputs', 'Hash input files only'),
  all('all', 'All', 'Hash both inputs and outputs');

  const ChecksumModeSetting(this.wireValue, this.label, this.description);

  final String wireValue;
  final String label;
  final String description;

  static ChecksumModeSetting fromWire(String? value) {
    return ChecksumModeSetting.values.firstWhere(
      (mode) => mode.wireValue == value || mode.name == value,
      orElse: () => ChecksumModeSetting.all,
    );
  }
}

/// Sync the active checksum mode and optional SEGUI app version to Rust.
Future<void> syncReportConfig(
  ChecksumModeSetting mode, {
  String appVersion = '',
}) async {
  try {
    await setReportConfig(
      checksumMode: mode.wireValue,
      appVersion: appVersion,
    );
  } catch (_) {
    // Allow unit and widget tests without a loaded native Rust library.
  }
}

final checksumModeProvider =
    NotifierProvider<ChecksumModeSettingNotifier, ChecksumModeSetting>(
  ChecksumModeSettingNotifier.new,
);

/// Controls SHA-256 checksum calculation for run reports.
class ChecksumModeSettingNotifier extends Notifier<ChecksumModeSetting> {
  static const String prefsKey = 'reportChecksumMode';

  @override
  ChecksumModeSetting build() {
    final String? saved = ref.watch(settingProvider).getString(prefsKey);
    return ChecksumModeSetting.fromWire(saved);
  }

  Future<void> setMode(ChecksumModeSetting mode) async {
    state = mode;
    await ref.read(settingProvider).setString(prefsKey, mode.wireValue);
    await syncReportConfig(mode);
  }
}

/// Most connections SEGUI opens to one download server. Phones and tablets
/// open fewer.
final connectionLimitProvider = Provider<int>(
  (ref) => runningPlatform == PlatformType.isMobile ? 4 : 8,
);

final maxConnectionsProvider =
    NotifierProvider<MaxConnectionsSetting, int>(MaxConnectionsSetting.new);

/// Remembers how many connections SEGUI may open to one server for GenBank
/// and ENA downloads, up to [connectionLimitProvider].
class MaxConnectionsSetting extends Notifier<int> {
  static const String _key = 'downloadConnections';

  /// Named modes saved before the number could be chosen.
  static const String _modeKey = 'downloadConcurrency';

  @override
  int build() {
    final int limit = ref.watch(connectionLimitProvider);
    final SharedPreferences preferences = ref.watch(settingProvider);
    final int saved = preferences.getInt(_key) ??
        switch (preferences.getString(_modeKey)) {
          'single' => 1,
          'conservative' => limit ~/ 2,
          _ => limit,
        };
    return saved.clamp(1, limit);
  }

  Future<void> set(int connections) async {
    state = connections.clamp(1, ref.read(connectionLimitProvider));
    await ref.read(settingProvider).setInt(_key, state);
  }
}

final chartPaletteProvider = NotifierProvider<ColorNameSetting, String>(
  () => ColorNameSetting('chartPalette', defaultChartPalette),
);

final heatmapColormapProvider = NotifierProvider<ColorNameSetting, String>(
  () => ColorNameSetting('heatmapColormap', defaultHeatmapColormap),
);

final residueSchemeProvider = NotifierProvider<ColorNameSetting, String>(
  () => ColorNameSetting('residueScheme', defaultResidueScheme),
);

/// Remembers a SEGUL color name, such as a palette or colormap.
class ColorNameSetting extends Notifier<String> {
  ColorNameSetting(this._key, this._default);

  final String _key;
  final String _default;

  @override
  String build() => ref.watch(settingProvider).getString(_key) ?? _default;

  Future<void> set(String name) async {
    state = name;
    await ref.read(settingProvider).setString(_key, name);
  }
}

final tableBarColorProvider =
    NotifierProvider<TableBarColorSetting, TableBarColor>(
  TableBarColorSetting.new,
);

/// Remembers where table data bars take their color from.
class TableBarColorSetting extends Notifier<TableBarColor> {
  static const String _key = 'tableBarColor';

  @override
  TableBarColor build() {
    final String? saved = ref.watch(settingProvider).getString(_key);
    return TableBarColor.values.firstWhere(
      (c) => c.name == saved,
      orElse: () => TableBarColor.themePrimary,
    );
  }

  Future<void> set(TableBarColor color) async {
    state = color;
    await ref.read(settingProvider).setString(_key, color.name);
  }
}

final alignmentColorModeProvider =
    NotifierProvider<AlignmentColorModeSetting, AlignmentColorMode>(
  AlignmentColorModeSetting.new,
);

/// Remembers how the alignment viewer colors residues.
class AlignmentColorModeSetting extends Notifier<AlignmentColorMode> {
  static const String _key = 'alignmentColorMode';

  @override
  AlignmentColorMode build() {
    final String? saved = ref.watch(settingProvider).getString(_key);
    return AlignmentColorMode.values.firstWhere(
      (mode) => mode.name == saved,
      orElse: () => AlignmentColorMode.base,
    );
  }

  Future<void> set(AlignmentColorMode mode) async {
    state = mode;
    await ref.read(settingProvider).setString(_key, mode.name);
  }
}

final alignmentOverviewModeProvider =
    NotifierProvider<AlignmentOverviewModeSetting, AlignmentOverviewMode>(
  AlignmentOverviewModeSetting.new,
);

/// Remembers what the alignment viewer overview shows.
class AlignmentOverviewModeSetting extends Notifier<AlignmentOverviewMode> {
  static const String _key = 'alignmentOverviewMode';

  @override
  AlignmentOverviewMode build() {
    final String? saved = ref.watch(settingProvider).getString(_key);
    return AlignmentOverviewMode.values.firstWhere(
      (mode) => mode.name == saved,
      orElse: () => AlignmentOverviewMode.residues,
    );
  }

  Future<void> set(AlignmentOverviewMode mode) async {
    state = mode;
    await ref.read(settingProvider).setString(_key, mode.name);
  }
}

final alignmentTranslationProvider =
    NotifierProvider<AlignmentTranslationSetting, AlignmentTranslation>(
  AlignmentTranslationSetting.new,
);

/// Remembers how the alignment viewer shows codons of DNA.
class AlignmentTranslationSetting extends Notifier<AlignmentTranslation> {
  static const String _key = 'alignmentTranslation';

  @override
  AlignmentTranslation build() {
    final String? saved = ref.watch(settingProvider).getString(_key);
    return AlignmentTranslation.values.firstWhere(
      (mode) => mode.name == saved,
      orElse: () => AlignmentTranslation.off,
    );
  }

  Future<void> set(AlignmentTranslation mode) async {
    state = mode;
    await ref.read(settingProvider).setString(_key, mode.name);
  }
}

final alignmentGeneticCodeProvider =
    NotifierProvider<AlignmentGeneticCodeSetting, String>(
  AlignmentGeneticCodeSetting.new,
);

/// Remembers the NCBI genetic code the alignment viewer translates with.
class AlignmentGeneticCodeSetting extends Notifier<String> {
  static const String _key = 'alignmentGeneticCode';

  @override
  String build() => ref.watch(settingProvider).getString(_key) ?? '1';

  Future<void> set(String table) async {
    state = table;
    await ref.read(settingProvider).setString(_key, table);
  }
}

final alignmentStopsInNamesProvider =
    NotifierProvider<AlignmentStopsInNamesSetting, bool>(
  AlignmentStopsInNamesSetting.new,
);

/// Remembers whether translated alignments show stop codon counts beside
/// sequence names.
class AlignmentStopsInNamesSetting extends Notifier<bool> {
  static const String _key = 'alignmentStopsInNames';

  @override
  bool build() => ref.watch(settingProvider).getBool(_key) ?? true;

  Future<void> set(bool isShown) async {
    state = isShown;
    await ref.read(settingProvider).setBool(_key, isShown);
  }
}

final colorSettingsProvider = Provider<ColorPreferences>(
  (ref) => ColorPreferences(
    palette: ref.watch(chartPaletteProvider),
    colormap: ref.watch(heatmapColormapProvider),
    residueScheme: ref.watch(residueSchemeProvider),
    tableBar: ref.watch(tableBarColorProvider),
  ),
);

final colorLibraryProvider = Provider<ColorLibraryServices>(
  (ref) => const ColorLibraryServices(),
);

/// Chart, table, and residue colors for a theme brightness, from the SEGUL
/// color library and the saved color settings.
final seguiColorsProvider = Provider.family<SeguiColors, Brightness>(
  (ref, brightness) {
    final ColorScheme scheme = brightness == Brightness.light
        ? SeguiTheme.lightColorScheme
        : SeguiTheme.darkColorScheme;
    return ref.watch(colorLibraryProvider).load(
          settings: ref.watch(colorSettingsProvider),
          brightness: brightness,
          surface: scheme.surface,
        );
  },
);

/// Color choices with preview colors for a theme brightness.
final colorChoicesProvider = Provider.family<ColorChoices, Brightness>(
  (ref, brightness) {
    final ColorScheme scheme = brightness == Brightness.light
        ? SeguiTheme.lightColorScheme
        : SeguiTheme.darkColorScheme;
    return ref.watch(colorLibraryProvider).choices(
          brightness: brightness,
          surface: scheme.surface,
        );
  },
);
