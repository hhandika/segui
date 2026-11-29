import 'dart:io';
import 'dart:ui' show Color;

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:segui/src/rust/api/timescale.dart';

/// The ICS chart bundled with the app.
const String timescaleAsset = 'assets/timescale/ics-chart.json';

/// Pixels each interval needs, on average, for automatic divisions.
const double timescaleMinBandWidth = 56;

/// Loads, updates, and checks the geologic timescale chart.
///
/// The bundled chart is used unless a newer valid chart was downloaded or
/// imported into the app support folder.
class TimescaleServices {
  const TimescaleServices();

  /// Folder that holds the downloaded chart.
  Future<String> cacheDir() async {
    final dir = await getApplicationSupportDirectory();
    return p.join(dir.path, 'timescale');
  }

  /// The newer of the bundled and downloaded charts.
  Future<TimescaleChart> load() async {
    final String json = await rootBundle.loadString(timescaleAsset);
    return TimescaleChart.load(bundledJson: json, cacheDir: await cacheDir());
  }

  /// The latest release published by the ICS.
  Future<String> latestRelease() => latestTimescaleRelease();

  /// Downloads the latest chart when it is newer, or always with [force].
  Future<TimescaleUpdate> update({bool force = false}) async =>
      updateTimescale(cacheDir: await cacheDir(), force: force);

  /// Problems found in the chart file at [path], or null when it is valid.
  String? validate(String path) => validateTimescaleFile(path: path);

  /// Uses the chart file at [path] after checking it.
  Future<TimescaleInfo> import(String path) async =>
      importTimescale(path: path, cacheDir: await cacheDir());

  /// Removes the downloaded chart, so the bundled one is used.
  Future<void> restoreBundled() async =>
      clearTimescale(cacheDir: await cacheDir());

  /// Lets the user pick a chart file. Null when cancelled.
  Future<String?> pickFile() async {
    if (Platform.isAndroid) {
      final List<PlatformFile> picked =
          await FilePicker.pickFiles(type: FileType.any);
      return picked.isEmpty ? null : picked.first.path;
    }
    const XTypeGroup json = XTypeGroup(label: 'JSON', extensions: ['json']);
    final XFile? file = await openFile(acceptedTypeGroups: const [json]);
    return file?.path;
  }
}

/// Band settings for dated trees.
class TimescaleSettings {
  const TimescaleSettings({
    this.show = true,
    this.shading = false,
    this.theme = TimescaleThemeKind.icsAccessible,
    this.ranks = const [],
    this.unit = TimescaleAgeUnit.ma,
    this.tipAgeMa = 0,
  });

  /// Bands under the tree.
  final bool show;

  /// Faint columns behind the tree for the finest division.
  final bool shading;
  final TimescaleThemeKind theme;

  /// Divisions shown, coarse to fine; empty picks them to fit.
  final List<TimescaleRank> ranks;
  final TimescaleAgeUnit unit;

  /// Age of the youngest tip in Ma, for trees of extinct taxa.
  final double tipAgeMa;

  bool get isAuto => ranks.isEmpty;

  TimescaleSettings copyWith({
    bool? show,
    bool? shading,
    TimescaleThemeKind? theme,
    List<TimescaleRank>? ranks,
    TimescaleAgeUnit? unit,
    double? tipAgeMa,
  }) {
    return TimescaleSettings(
      show: show ?? this.show,
      shading: shading ?? this.shading,
      theme: theme ?? this.theme,
      ranks: ranks ?? this.ranks,
      unit: unit ?? this.unit,
      tipAgeMa: tipAgeMa ?? this.tipAgeMa,
    );
  }

  /// [rank] added or removed, kept coarse to fine.
  TimescaleSettings toggleRank(TimescaleRank rank) {
    final Set<TimescaleRank> chosen = {...ranks};
    if (!chosen.remove(rank)) chosen.add(rank);
    return copyWith(
      ranks: [
        for (final TimescaleRank r in TimescaleRank.values)
          if (chosen.contains(r)) r,
      ],
    );
  }

  TimescaleAges ages(double heightTop) => TimescaleAges(
        unit: unit,
        tipAgeMa: tipAgeMa,
        heightTop: heightTop,
      );
}

/// Short menu name of [unit].
String timescaleUnitLabel(TimescaleAgeUnit unit) => switch (unit) {
      TimescaleAgeUnit.ma => 'Ma',
      TimescaleAgeUnit.ka => 'ka',
      TimescaleAgeUnit.years => 'Years',
    };

/// Short menu name of [rank].
String timescaleRankName(TimescaleRank rank) => switch (rank) {
      TimescaleRank.superEon => 'Super-eon',
      TimescaleRank.eon => 'Eon',
      TimescaleRank.era => 'Era',
      TimescaleRank.period => 'Period',
      TimescaleRank.subPeriod => 'Sub-period',
      TimescaleRank.epoch => 'Epoch',
      TimescaleRank.age => 'Age',
    };

/// Menu name of [theme].
String timescaleThemeName(TimescaleThemeKind theme) => switch (theme) {
      TimescaleThemeKind.icsAccessible => 'ICS, colorblind friendly',
      TimescaleThemeKind.ics => 'ICS standard',
      TimescaleThemeKind.greyscale => 'Greyscale',
      TimescaleThemeKind.segul => 'SEGUL colorblind friendly',
    };

/// [bands] grouped into rows, coarse to fine.
List<List<TimescaleBand>> timescaleRows(List<TimescaleBand> bands) {
  final Map<TimescaleRank, List<TimescaleBand>> rows = {};
  for (final TimescaleBand band in bands) {
    rows.putIfAbsent(band.rank, () => []).add(band);
  }
  return [
    for (final TimescaleRank rank in TimescaleRank.values)
      if (rows[rank] case final List<TimescaleBand> row) row,
  ];
}

/// An age in Ma with sensible decimals.
String formatMa(double ma) {
  if (ma == 0) return '0';
  if (ma >= 100) return ma.toStringAsFixed(1);
  if (ma >= 1) return ma.toStringAsFixed(2);
  if (ma >= 0.1) return ma.toStringAsFixed(3);
  return ma.toStringAsFixed(4);
}

/// Finest-division shading behind the tree, as tree positions and colors
/// faded into [background]. Empty when shading is off.
List<(double, double, Color)> timescaleShades({
  required TimescaleChart chart,
  required TimescaleSettings settings,
  required double ageTop,
  required double xMin,
  required double xMax,
  required double treeWidth,
  required Color background,
}) {
  if (!settings.show || !settings.shading) return const [];
  final List<List<TimescaleBand>> rows = timescaleRows(
    chart.bands(
      theme: settings.theme,
      ranks: settings.ranks,
      ages: settings.ages(ageTop),
      xMin: xMin,
      xMax: xMax,
      width: treeWidth,
      minWidth: timescaleMinBandWidth,
    ),
  );
  if (rows.isEmpty) return const [];
  final double alpha = background.computeLuminance() < 0.5 ? 0.22 : 0.4;
  return [
    for (final TimescaleBand band in rows.last)
      (
        band.fromX,
        band.toX,
        Color.lerp(background, Color(band.fill), alpha)!,
      ),
  ];
}

/// A chart, its settings, and the root age of a dated tree: what a viewer
/// needs to lay out timescale bands.
class TimescaleLayer {
  const TimescaleLayer({
    required this.chart,
    required this.settings,
    required this.ageTop,
  });

  final TimescaleChart chart;
  final TimescaleSettings settings;

  /// Root age in tree units; positions count back from it.
  final double ageTop;

  /// Band rows, coarse to fine, for tree positions [xMin] to [xMax] drawn
  /// [width] pixels long.
  List<List<TimescaleBand>> rows({
    required double xMin,
    required double xMax,
    required double width,
  }) {
    if (!settings.show) return const [];
    return timescaleRows(
      chart.bands(
        theme: settings.theme,
        ranks: settings.ranks,
        ages: settings.ages(ageTop),
        xMin: xMin,
        xMax: xMax,
        width: width,
        minWidth: timescaleMinBandWidth,
      ),
    );
  }
}
