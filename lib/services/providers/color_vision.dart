import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Color vision deficiency simulated in viewers and the figure composer,
/// such as `deuteranopia`, or null for normal vision. Kept for the session.
final colorVisionProvider =
    NotifierProvider<ColorVision, String?>(ColorVision.new);

class ColorVision extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? cvd) => state = cvd;
}
