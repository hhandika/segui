import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/phylopic/phylopic.dart';
import 'package:segui/services/phylopic/silhouette_file.dart';
import 'package:segui/src/rust/api/silhouette.dart' as rust;
import 'package:segui/src/rust/api/silhouette.dart' show FigureSilhouette;

final phyloPicClientProvider = Provider<DatabaseClient>((ref) {
  final HttpDatabaseClient client =
      HttpDatabaseClient(isAllowed: isPhyloPicUrl);
  ref.onDispose(client.close);
  return client;
});

final phyloPicProvider = Provider<PhyloPicService>(
  (ref) => PhyloPicService(ref.watch(phyloPicClientProvider)),
);

/// Asks for an SVG file; replaced in tests.
final silhouettePathProvider =
    Provider<Future<String?> Function()>((ref) => pickSilhouettePath);

/// What SEGUL knows about silhouettes; replaced in tests, which run without
/// the native library.
class SilhouetteTools {
  const SilhouetteTools();

  /// Width divided by height. Throws when [silhouette] cannot be drawn.
  double ratio(FigureSilhouette silhouette) =>
      rust.silhouetteRatio(silhouette: silhouette);

  /// Short name of the license at [url], such as `CC BY 4.0`.
  String license(String url) => rust.silhouetteLicense(url: url);

  /// One credit for all [silhouettes], or null without any.
  String? credits(List<FigureSilhouette> silhouettes) =>
      rust.silhouetteCredits(silhouettes: silhouettes);

  /// One credit for the silhouettes of a figure [recipe] and its trees.
  String? figureCredits(String recipe) => rust.figureCredits(recipe: recipe);
}

final silhouetteToolsProvider =
    Provider<SilhouetteTools>((ref) => const SilhouetteTools());
