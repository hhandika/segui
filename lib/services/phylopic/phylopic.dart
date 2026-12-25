//! Searches PhyloPic for silhouettes of organisms and downloads them.

import 'dart:convert';
import 'dart:io';

import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/src/rust/api/silhouette.dart';

/// Whether [url] is an HTTPS address of PhyloPic. Addresses come from
/// responses, so anything else is refused.
bool isPhyloPicUrl(Uri url) =>
    url.isScheme('https') &&
    const {'api.phylopic.org', 'images.phylopic.org'}.contains(url.host);

/// Which licenses to show.
enum PhyloPicLicense {
  any('Any license'),
  commercial('Commercial use'),
  noCredit('No credit needed');

  const PhyloPicLicense(this.label);

  final String label;

  Map<String, String> get _filters => switch (this) {
        PhyloPicLicense.any => const {},
        PhyloPicLicense.commercial => const {'filter_license_nc': 'false'},
        PhyloPicLicense.noCredit => const {
            'filter_license_nc': 'false',
            'filter_license_sa': 'false',
            'filter_license_by': 'false',
          },
      };
}

/// A silhouette PhyloPic lists.
class PhyloPicImage {
  const PhyloPicImage({
    required this.id,
    required this.name,
    required this.vectorUrl,
    this.thumbnailUrl,
    this.licenseUrl,
    this.attribution,
    this.contributor,
  });

  final String id;

  /// The taxon it shows.
  final String name;
  final Uri vectorUrl;
  final Uri? thumbnailUrl;
  final String? licenseUrl;

  /// Who to credit.
  final String? attribution;
  final String? contributor;

  /// The page about the image on the website.
  String get pageUrl => 'https://www.phylopic.org/images/$id';

  /// Who to name beside the image.
  String? get creator => attribution ?? contributor;

  /// The image of [json], or null when it has no drawing at PhyloPic.
  static PhyloPicImage? fromJson(Object? json) {
    if (json
        case {
          'uuid': final String id,
          '_links': final Map<String, Object?> links,
        }) {
      final Uri? vector = _address(_link(links['vectorFile'], 'href'));
      if (vector == null) return null;
      return PhyloPicImage(
        id: id,
        name: _link(links['specificNode'], 'title') ??
            _link(links['self'], 'title') ??
            'Silhouette',
        vectorUrl: vector,
        thumbnailUrl: _thumbnail(links['thumbnailFiles']),
        licenseUrl: _link(links['license'], 'href'),
        attribution: _text(json['attribution']),
        contributor: _link(links['contributor'], 'title'),
      );
    }
    return null;
  }

  static String? _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  static String? _link(Object? link, String key) =>
      link is Map<String, Object?> ? _text(link[key]) : null;

  static Uri? _address(String? href) {
    final Uri? url = href == null ? null : Uri.tryParse(href);
    return url != null && isPhyloPicUrl(url) ? url : null;
  }

  // The middle size, sharp enough for grid tiles on dense screens.
  static Uri? _thumbnail(Object? files) {
    if (files is! List<Object?> || files.isEmpty) return null;
    final Object? file = files.firstWhere(
      (f) => _link(f, 'sizes')?.startsWith('192') ?? false,
      orElse: () => files.first,
    );
    return _address(_link(file, 'href'));
  }
}

/// Silhouettes found for a name, a page at a time.
class PhyloPicResults {
  const PhyloPicResults({
    required this.name,
    required this.images,
    this.node,
    this.license = PhyloPicLicense.any,
    this.page = 0,
    this.hasMore = false,
  });

  /// The name the silhouettes were found for, which may be the genus of the
  /// name searched.
  final String name;
  final List<PhyloPicImage> images;

  /// The taxon searched below, or null when none matched.
  final String? node;
  final PhyloPicLicense license;
  final int page;
  final bool hasMore;
}

/// Names to look for given a tip or clade [label], most specific first:
/// `Rattus_norvegicus_MVZ123` looks for the species, then the genus.
List<String> phyloPicNames(String label) {
  final List<String> words = label
      .replaceAll(RegExp(r'''['"]'''), '')
      .split(RegExp(r'[\s_|]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final RegExp name = RegExp(r'^\p{L}[\p{L}-]*$', unicode: true);
  final List<String> names = words.takeWhile(name.hasMatch).toList();
  if (names.isEmpty) return const [];
  final String genus = names.first.toLowerCase();
  if (names.length == 1) return [genus];
  // An epithet is in lower case; anything else is a code or an author.
  final String epithet = names[1];
  const Set<String> open = {'sp', 'spp', 'cf', 'aff', 'nr'};
  if (epithet != epithet.toLowerCase() || open.contains(epithet)) {
    return [genus];
  }
  return ['$genus $epithet', genus];
}

/// Requests to PhyloPic, which only see the text searched for.
class PhyloPicService {
  PhyloPicService(this._client);

  final DatabaseClient _client;

  /// Version of the PhyloPic index, which every list needs.
  String? _build;

  /// Names PhyloPic knows that start like [text].
  Future<List<String>> suggest(String text, {CancelToken? cancel}) async {
    final String query = _clean(text);
    if (query.length < 2) return const [];
    final Map<String, Object?>? json =
        await _get('/autocomplete', {'query': query}, cancel);
    final Object? matches = json?['matches'];
    return [
      if (matches is List<Object?>)
        for (final Object? match in matches)
          if (match is String) match,
    ];
  }

  /// Silhouettes of the first of [names] that has some.
  Future<PhyloPicResults> search(
    List<String> names, {
    PhyloPicLicense license = PhyloPicLicense.any,
    CancelToken? cancel,
  }) async {
    for (final String name in names) {
      final String query = _clean(name);
      if (query.isEmpty) continue;
      final Map<String, Object?>? json = await _get(
        '/nodes',
        {'filter_name': query, 'page': '0', 'embed_items': 'true'},
        cancel,
      );
      final Object? first = _items(json).firstOrNull;
      final Object? node = first is Map<String, Object?> ? first['uuid'] : null;
      if (node is! String) continue;
      final PhyloPicResults results =
          await _images(query, node, license, 0, cancel);
      if (results.images.isNotEmpty) return results;
    }
    return PhyloPicResults(
      name: names.firstOrNull ?? '',
      images: const [],
      license: license,
    );
  }

  /// The page after [results], with only its own silhouettes.
  Future<PhyloPicResults> more(PhyloPicResults results, {CancelToken? cancel}) {
    final String? node = results.node;
    if (node == null || !results.hasMore) {
      return Future.value(
        PhyloPicResults(name: results.name, images: const []),
      );
    }
    return _images(
      results.name,
      node,
      results.license,
      results.page + 1,
      cancel,
    );
  }

  /// Downloads the drawing of [image] with its source and license.
  Future<FigureSilhouette> download(
    PhyloPicImage image, {
    CancelToken? cancel,
  }) async {
    final HttpTextResponse response =
        await _client.read(image.vectorUrl, cancel: cancel);
    if (!response.isOk) {
      throw const DatabaseException('Could not download the silhouette.');
    }
    return FigureSilhouette(
      name: image.name,
      svg: response.body,
      sourceId: image.id,
      sourceUrl: image.pageUrl,
      licenseUrl: image.licenseUrl,
      attribution: image.attribution,
      contributor: image.contributor,
    );
  }

  Future<PhyloPicResults> _images(
    String name,
    String node,
    PhyloPicLicense license,
    int page,
    CancelToken? cancel,
  ) async {
    final Map<String, Object?>? json = await _get(
      '/images',
      {
        'filter_clade': node,
        'page': '$page',
        'embed_items': 'true',
        ...license._filters,
      },
      cancel,
    );
    final Object? links = json?['_links'];
    return PhyloPicResults(
      name: name,
      node: node,
      license: license,
      page: page,
      hasMore: links is Map<String, Object?> && links['next'] != null,
      images: [
        for (final Object? item in _items(json))
          if (PhyloPicImage.fromJson(item) case final PhyloPicImage image)
            image,
      ],
    );
  }

  List<Object?> _items(Map<String, Object?>? json) {
    final Object? embedded = json?['_embedded'];
    final Object? items =
        embedded is Map<String, Object?> ? embedded['items'] : null;
    return items is List<Object?> ? items : const [];
  }

  // The response of [path], or null when nothing matches, which PhyloPic
  // answers with 404. An outdated index is read again once.
  Future<Map<String, Object?>?> _get(
    String path,
    Map<String, String> query,
    CancelToken? cancel, {
    bool isRetry = false,
  }) async {
    final String build = _build ??= await _readBuild(cancel);
    final HttpTextResponse response = await _client.read(
      Uri.https('api.phylopic.org', path, {'build': build, ...query}),
      cancel: cancel,
    );
    if (response.status == HttpStatus.gone && !isRetry) {
      _build = null;
      return _get(path, query, cancel, isRetry: true);
    }
    if (response.status == HttpStatus.notFound) return null;
    if (!response.isOk) {
      throw DatabaseException(
        'PhyloPic refused the request (${response.status}).',
      );
    }
    return _decode(response.body);
  }

  Future<String> _readBuild(CancelToken? cancel) async {
    final HttpTextResponse response =
        await _client.read(Uri.https('api.phylopic.org', '/'), cancel: cancel);
    final Object? build =
        response.isOk ? _decode(response.body)['build'] : null;
    if (build == null) {
      throw const DatabaseException('PhyloPic is not available. Try again.');
    }
    return '$build';
  }

  Map<String, Object?> _decode(String body) {
    try {
      final Object? json = jsonDecode(body);
      if (json is Map<String, Object?>) return json;
    } on FormatException {
      // Reported below.
    }
    throw const DatabaseException('PhyloPic sent an unknown response.');
  }

  static String _clean(String text) =>
      text.trim().toLowerCase().replaceAll(RegExp(r'[\s_]+'), ' ');
}
