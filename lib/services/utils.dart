import 'package:flutter_rust_bridge/flutter_rust_bridge.dart'
    show AnyhowException, PanicException;
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:segui/src/rust/api/common.dart';
import 'package:url_launcher/url_launcher.dart';

const String segulDocUrl = 'https://www.segul.app/';

/// Message of a failed run, without the bridge's wrapper or the Rust
/// backtrace below it.
String runErrorMessage(Object error) {
  final String message = switch (error) {
    AnyhowException(:final String message) => message,
    PanicException(:final String message) => message,
    _ => error.toString(),
  };
  return message.split('\n\nStack backtrace').first.trim();
}

/// The viewer's guide on the SEGUL website.
const String viewerGuideUrl = '${segulDocUrl}docs/gui-usage/viewer/';

/// Guides to each kind of viewer on the SEGUL website.
const String alignmentViewerGuideUrl =
    '${segulDocUrl}docs/gui-usage/viewer-alignment/';
const String treeViewerGuideUrl = '${segulDocUrl}docs/gui-usage/viewer-tree/';
const String mafViewerGuideUrl = '${segulDocUrl}docs/gui-usage/viewer-maf/';

/// Renaming tree tips, with the regex syntax.
const String treeRenameGuideUrl = '$treeViewerGuideUrl#rename-tips';
const String tableViewerGuideUrl = '${segulDocUrl}docs/gui-usage/viewer-table/';
const String reportViewerGuideUrl =
    '${segulDocUrl}docs/gui-usage/viewer-summary-reports/';
const String runReportGuideUrl =
    '${segulDocUrl}docs/gui-usage/viewer-run-reports/';

/// The guide to exporting and composing figures on the SEGUL website.
const String figureGuideUrl = '${segulDocUrl}docs/gui-usage/viewer-figures/';

/// The guide to downloading from GenBank and ENA on the SEGUL website.
const String downloadGuideUrl = '${segulDocUrl}docs/gui-usage/databases/';

/// The guide to rerunning an analysis on the SEGUL website.
const String rerunGuideUrl =
    '${segulDocUrl}docs/gui-usage/reproducibility/#rerun-an-analysis';

/// The SEGUL paper to cite, as on the documentation website.
const String segulArticleUrl = 'https://doi.org/10.1111/1755-0998.13964';

/// Citation authors and year, before the title.
const String segulCitationAuthors = 'Handika, H., and J. A. Esselstyn. 2024.';
const String segulCitationTitle = 'SEGUL: Ultrafast, memory-efficient and '
    'mobile-friendly software for manipulating and summarizing '
    'phylogenomic datasets.';
const String segulCitationJournal = 'Molecular Ecology Resources';
const String segulCitationIssue = '24(7)';

/// Plain-text citation for copying.
const String segulCitation = '$segulCitationAuthors $segulCitationTitle '
    '$segulCitationJournal, $segulCitationIssue. $segulArticleUrl';

const String _greetingDir = 'assets/images/greeting';

/// Time of day for the home greeting and its gull scene.
///
/// Every asset shares a 96 x 96 view box so the layers stack exactly.
enum GreetingTime {
  morning(
    message: 'Good morning!',
    skyAsset: '$_greetingDir/sun_morning.svg',
    sceneAsset: '$_greetingDir/scene_morning.svg',
  ),
  afternoon(
    message: 'Good afternoon!',
    skyAsset: '$_greetingDir/sun_afternoon.svg',
    sceneAsset: '$_greetingDir/scene_afternoon.svg',
  ),
  evening(
    message: 'Good evening!',
    skyAsset: '$_greetingDir/moon_evening.svg',
    sceneAsset: '$_greetingDir/scene_evening.svg',
    starsAsset: '$_greetingDir/stars_evening.svg',
  );

  const GreetingTime({
    required this.message,
    required this.skyAsset,
    required this.sceneAsset,
    this.starsAsset,
  });

  final String message;

  /// Sun or moon layer, animated on entrance.
  final String skyAsset;

  /// Static horizon, sea, and clouds.
  final String sceneAsset;

  /// Stars that fade in after the moon, if any.
  final String? starsAsset;

  /// Two-strand DNA helix the gull lands on.
  static const String helixAsset = '$_greetingDir/helix.svg';
  static const String gullBodyAsset = '$_greetingDir/gull_body.svg';
  static const String gullWingAsset = '$_greetingDir/gull_wing.svg';

  /// Greeting for the hour of [time].
  static GreetingTime of(DateTime time) {
    if (time.hour < 12) {
      return GreetingTime.morning;
    } else if (time.hour < 18) {
      return GreetingTime.afternoon;
    }
    return GreetingTime.evening;
  }

  /// Every asset the scene for this time draws.
  List<String> get assets => [
        skyAsset,
        sceneAsset,
        if (starsAsset != null) starsAsset!,
        helixAsset,
        gullBodyAsset,
        gullWingAsset,
      ];
}

final NumberFormat _countFormat = NumberFormat('#,##0');

/// [count] in at most four characters, such as 999, 1.2K, 12K, or 1.2M,
/// for badges. Rounds down, so a count never reads larger than it is.
String compactCount(int count) {
  if (count < 1000) return '$count';
  for (final (int unit, String suffix) in const [
    (1000000000, 'B'),
    (1000000, 'M'),
    (1000, 'K'),
  ]) {
    if (count < unit) continue;
    final int tenths = count * 10 ~/ unit;
    // One decimal below ten units, whole units from ten on.
    if (tenths < 100) {
      return tenths % 10 == 0
          ? '${tenths ~/ 10}$suffix'
          : '${tenths ~/ 10}.${tenths % 10}$suffix';
    }
    return '${count ~/ unit}$suffix';
  }
  return '$count';
}

/// [count] with thousands separators, such as 1,234.
String formatCount(int count) => _countFormat.format(count);

String get emptyDirIcon {
  return 'assets/images/sad-gull.svg';
}

void launchSegulArticleUrl() {
  launchUrl(Uri.parse(segulArticleUrl));
}

void launchSegulDocUrl() {
  String url = segulDocUrl;
  Uri uri = Uri.parse(url);
  launchUrl(uri);
}

/// Opens a tool's guide on the SEGUL website.
void launchToolGuideUrl(String url) {
  launchUrl(Uri.parse(url));
}

/// Opens the guide to renaming tree tips.
void launchTreeRenameGuide() {
  launchUrl(Uri.parse(treeRenameGuideUrl));
}

/// Opens the feature guides on the SEGUL website.
void launchSegulFeaturesUrl() {
  launchUrl(Uri.parse('${segulDocUrl}docs/features/'));
}

class SegulVersion {
  SegulVersion({
    required this.name,
    required this.version,
    required this.buildNumber,
    required this.apiVersion,
  });

  String name;
  String version;
  String buildNumber;
  String apiVersion;

  factory SegulVersion.empty() {
    return SegulVersion(
      name: '',
      version: '',
      buildNumber: '',
      apiVersion: '',
    );
  }

  Future<void> getVersions() async {
    PackageInfo guiPackageInfo = await PackageInfo.fromPlatform();
    String api = await getApiVersion();
    name = guiPackageInfo.appName;
    version = guiPackageInfo.version;
    buildNumber = guiPackageInfo.buildNumber;
    apiVersion = api;
  }
}
