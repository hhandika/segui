import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/viewers/viewer_format.dart';

/// Formats files are read as when their extension does not say, keyed by
/// path: read from their content or picked by the user. Viewers that load
/// by path, such as the alignment viewer, read the format here.
final viewerFormatProvider =
    NotifierProvider<ViewerFormats, Map<String, ViewerFormat>>(
        ViewerFormats.new);

class ViewerFormats extends Notifier<Map<String, ViewerFormat>> {
  @override
  Map<String, ViewerFormat> build() => const {};

  /// Reads the file at [path] as [format] from now on.
  void set(String path, ViewerFormat format) {
    if (state[path] == format) return;
    state = {...state, path: format};
  }
}
