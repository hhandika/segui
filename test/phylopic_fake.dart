import 'dart:convert';

import 'package:segui/services/providers/phylopic.dart';
import 'package:segui/src/rust/api/silhouette.dart';

import 'databases_fake.dart';

const String ratSvg = '<svg xmlns="http://www.w3.org/2000/svg" '
    'viewBox="0 0 20 10"><path d="M0 0h20v10z" fill="#000000"/></svg>';

const FigureSilhouette ratSilhouette = FigureSilhouette(
  name: 'Rattus',
  svg: ratSvg,
  sourceId: 'rat-1',
  sourceUrl: 'https://www.phylopic.org/images/rat-1',
  licenseUrl: 'https://creativecommons.org/licenses/by/4.0/',
  attribution: 'A. Name',
);

/// Silhouette checks without the native library.
class FakeSilhouetteTools implements SilhouetteTools {
  const FakeSilhouetteTools();

  @override
  double ratio(FigureSilhouette silhouette) => silhouette.svg.contains('<svg')
      ? 2
      : throw const FormatException('Not an SVG image');

  @override
  String license(String url) => url.contains('zero') ? 'CC0 1.0' : 'CC BY 4.0';

  @override
  String? credits(List<FigureSilhouette> silhouettes) => silhouettes.isEmpty
      ? null
      : silhouettes.map((s) => '${s.name} by ${s.attribution}').join('; ');

  @override
  String? figureCredits(String recipe) => recipe.contains('"silhouette"')
      ? 'Silhouettes from PhyloPic: Rattus by A. Name.'
      : null;
}

Map<String, Object?> phyloPicItem(String id, String name) => {
      'uuid': id,
      'attribution': 'A. Name',
      '_links': {
        'license': {'href': 'https://creativecommons.org/licenses/by/4.0/'},
        'contributor': {'title': 'B. Upload'},
        'specificNode': {'title': name},
        'vectorFile': {
          'href': 'https://images.phylopic.org/images/$id/vector.svg',
        },
        'thumbnailFiles': [
          {
            'href': 'https://images.phylopic.org/images/$id/thumbnail/192.png',
            'sizes': '192x192',
          },
        ],
      },
    };

FakeReply _items(List<Object?> items, {bool hasNext = false}) => ok(jsonEncode({
      '_links': {
        'next': hasNext ? {'href': '/images?page=1'} : null,
      },
      '_embedded': {'items': items},
    }));

/// PhyloPic with `rattus`, on two pages of images, and `mus`, with one image. [staleBuilds]
/// lists answer that the index is outdated before one works.
FakeDatabaseClient fakePhyloPic({int staleBuilds = 0}) {
  int stale = staleBuilds;
  int build = 1;
  return FakeDatabaseClient((url, form) {
    final Map<String, String> query = url.queryParameters;
    if (url.path == '/' || url.path.isEmpty) {
      return ok(jsonEncode({'build': build}));
    }
    if (url.path.endsWith('.svg')) return ok(ratSvg);
    if (stale > 0) {
      stale--;
      build++;
      return (status: 410, body: '{}');
    }
    switch (url.path) {
      case '/autocomplete':
        return ok(jsonEncode({
          'matches': ['rattus', 'rattus rattus'],
        }));
      case '/nodes' when query['filter_name'] == 'rattus':
        return _items([
          {'uuid': 'node-rattus'},
        ]);
      case '/nodes' when query['filter_name'] == 'mus':
        return _items([
          {'uuid': 'node-mus'},
        ]);
      case '/images' when query['filter_clade'] == 'node-mus':
        return _items([phyloPicItem('mouse-1', 'Mus')]);
      case '/images' when query['page'] == '0':
        return _items([
          phyloPicItem('rat-1', 'Rattus'),
          phyloPicItem('rat-2', 'Rattus rattus'),
          {'uuid': 'broken'},
        ], hasNext: true);
      case '/images' when query['page'] == '1':
        return _items([phyloPicItem('rat-3', 'Rattus exulans')]);
    }
    return (status: 404, body: '{}');
  });
}
