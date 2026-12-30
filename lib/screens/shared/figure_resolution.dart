/// Picker of the resolution figures are drawn at.
library;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/services/io/figure_export.dart';

/// Resolutions to pick from, under a label.
class FigureResolutionPicker extends StatelessWidget {
  const FigureResolutionPicker({
    super.key,
    required this.selected,
    required this.onChanged,
    this.allowed = FigureResolution.values,
  });

  final FigureResolution selected;
  final ValueChanged<FigureResolution> onChanged;

  /// Resolutions that can be picked. The others are disabled.
  final List<FigureResolution> allowed;

  @override
  Widget build(BuildContext context) {
    return SheetSection(
      label: 'Resolution',
      child: SegmentedButton<FigureResolution>(
        showSelectedIcon: false,
        segments: [
          for (final FigureResolution resolution in FigureResolution.values)
            ButtonSegment(
              value: resolution,
              label: Text(resolution.label),
              enabled: allowed.contains(resolution),
            ),
        ],
        selected: {selected},
        onSelectionChanged: (value) => onChanged(value.first),
      ),
    );
  }
}
