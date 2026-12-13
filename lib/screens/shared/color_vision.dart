/// Colorblind view: previews viewer and composer content as seen with a
/// color vision deficiency. Exports and saved colors stay unchanged.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/services/providers/color_vision.dart';
import 'package:segui/services/providers/settings.dart';

/// Label of the colorblind view control.
const String colorVisionLabel = 'Colorblind view';

/// Draws [child] as seen with the color vision deficiency picked in
/// [colorVisionProvider], or as is for normal vision.
class ColorVisionFilter extends ConsumerWidget {
  const ColorVisionFilter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? cvd = ref.watch(colorVisionProvider);
    final List<double>? matrix = cvd == null
        ? null
        : ref.watch(colorLibraryProvider).cvdFilterMatrix(cvd);
    if (matrix == null) return child;
    // The simulation works on linear RGB, as in SEGUL, so decode sRGB
    // before the matrix and encode it again after.
    return ColorFiltered(
      key: const ValueKey('color-vision-filter'),
      colorFilter: const ColorFilter.linearToSrgbGamma(),
      child: ColorFiltered(
        colorFilter: ColorFilter.matrix(matrix),
        child: ColorFiltered(
          colorFilter: const ColorFilter.srgbToLinearGamma(),
          child: child,
        ),
      ),
    );
  }
}

/// Opens [ColorVisionSheet].
Future<void> showColorVisionSheet(BuildContext context) {
  return showResponsiveSheet<void>(
    context: context,
    builder: (context) => const ColorVisionSheet(),
  );
}

/// Picks normal vision or a color vision deficiency to preview.
class ColorVisionSheet extends ConsumerWidget {
  const ColorVisionSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? cvd = ref.watch(colorVisionProvider);
    final List<(String, String)> kinds =
        ref.watch(colorChoicesProvider(Theme.of(context).brightness)).cvdKinds;
    final ColorVision notifier = ref.read(colorVisionProvider.notifier);
    return SheetContent(
      title: colorVisionLabel,
      child: RadioGroup<String>(
        groupValue: cvd ?? '',
        onChanged: (value) {
          notifier.set(value == null || value.isEmpty ? null : value);
          Navigator.of(context).pop();
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const RadioListTile<String>(
              key: ValueKey('color-vision-normal'),
              value: '',
              title: Text('Typical vision'),
            ),
            for (final (String name, String label) in kinds)
              RadioListTile<String>(
                key: ValueKey('color-vision-$name'),
                value: name,
                title: Text(label),
              ),
          ],
        ),
      ),
    );
  }
}

/// An icon button that opens [ColorVisionSheet], filled while a color
/// vision deficiency is previewed.
class ColorVisionButton extends ConsumerWidget {
  const ColorVisionButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isActive = ref.watch(colorVisionProvider) != null;
    return IconButton(
      key: const ValueKey('color-vision-button'),
      tooltip: colorVisionLabel,
      isSelected: isActive,
      icon: const Icon(Icons.visibility_outlined),
      selectedIcon: const Icon(Icons.visibility),
      onPressed: () => showColorVisionSheet(context),
    );
  }
}

/// A list tile that opens [ColorVisionSheet] and names the current view.
class ColorVisionTile extends ConsumerWidget {
  const ColorVisionTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? cvd = ref.watch(colorVisionProvider);
    final List<(String, String)> kinds =
        ref.watch(colorChoicesProvider(Theme.of(context).brightness)).cvdKinds;
    final String current = cvd == null
        ? 'Typical vision'
        : kinds.firstWhere((k) => k.$1 == cvd, orElse: () => (cvd, cvd)).$2;
    return ListTile(
      key: const ValueKey('color-vision-tile'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(cvd == null ? Icons.visibility_outlined : Icons.visibility),
      title: const Text(colorVisionLabel),
      subtitle: Text(current),
      onTap: () => showColorVisionSheet(context),
    );
  }
}
