import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Silhouettes ready to paint, read from their SVG text once. Listeners
/// repaint when one is ready.
class SilhouettePictures extends ChangeNotifier {
  SilhouettePictures._();

  static final SilhouettePictures instance = SilhouettePictures._();

  /// Pictures kept; a tree rarely shows more.
  static const int _most = 128;

  final Map<String, PictureInfo?> _pictures = {};

  /// The picture of [svg], or null until it is ready or when it cannot be
  /// drawn.
  PictureInfo? of(String svg) {
    if (!_pictures.containsKey(svg)) {
      _pictures[svg] = null;
      unawaited(_load(svg));
    }
    return _pictures[svg];
  }

  Future<void> _load(String svg) async {
    try {
      final PictureInfo picture =
          await vg.loadPicture(SvgStringLoader(svg), null);
      while (_pictures.length > _most) {
        // Left to the garbage collector, as a frame may still show it.
        _pictures.remove(_pictures.keys.first);
      }
      _pictures[svg] = picture;
      notifyListeners();
    } on Object catch (e) {
      // SEGUL checked the drawing, so this is rare; its place stays empty.
      debugPrint('Failed reading a silhouette: $e');
    }
  }
}
