import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_timescale.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/styles/design_tokens.dart';

/// A tree in rows that scrolls, with its rulers and timescale. Vertical
/// trees are the same view turned.
class TreeScrollView extends StatelessWidget {
  const TreeScrollView({
    super.key,
    required this.canvasKey,
    required this.controller,
    required this.vertical,
    required this.horizontal,
    required this.nameWidth,
    required this.markColumns,
    required this.matches,
    required this.viewStyle,
    required this.shades,
    required this.onNodeLongPress,
    required this.onTipEdit,
    required this.onRowHeight,
  });

  /// Measures the canvas column, to line other plots up with it.
  final GlobalKey canvasKey;
  final TreeViewController controller;
  final ScrollController vertical;
  final ScrollController horizontal;
  final double nameWidth;
  final TreeMarkRoom markColumns;
  final Set<int> matches;
  final TreeViewStyle viewStyle;
  final TreeShadeBuilder? shades;
  final VoidCallback? onNodeLongPress;
  final VoidCallback onTipEdit;
  final void Function(double height, double? anchorY) onRowHeight;

  @override
  Widget build(BuildContext context) {
    return RotatedBox(
      quarterTurns: treeQuarterTurns(viewStyle.shape),
      child: Column(
        key: canvasKey,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Rulers come and go with the axis style.
          if (viewStyle.showTopRuler) ...[
            TreeRuler(
              unit: viewStyle.axisUnit,
              controller: controller,
              horizontal: horizontal,
              nameWidth: nameWidth,
              markColumns: markColumns,
              decimals: viewStyle.axisDecimals,
            ),
            const Divider(height: SeguiStroke.thin),
          ],
          // Keyed, so the canvas and its scroll views stay when
          // the rulers around it come and go.
          Expanded(
            key: const ValueKey('tree-canvas'),
            child: TreeCanvas(
              controller: controller,
              vertical: vertical,
              horizontal: horizontal,
              nameWidth: nameWidth,
              markColumns: markColumns,
              matches: matches,
              viewStyle: viewStyle,
              shades: shades,
              onNodeLongPress: onNodeLongPress,
              onTipEdit: onTipEdit,
              onRowHeight: onRowHeight,
            ),
          ),
          // Cladograms have no lengths to measure.
          if (viewStyle.showBottomRuler && !controller.cladogram) ...[
            const Divider(height: SeguiStroke.thin),
            TreeRuler(
              unit: viewStyle.axisUnit,
              controller: controller,
              horizontal: horizontal,
              nameWidth: nameWidth,
              markColumns: markColumns,
              edge: TreeRulerEdge.bottom,
              decimals: viewStyle.axisDecimals,
            ),
          ],
          // Geologic timescale under dated trees.
          TreeTimescaleBand(
            controller: controller,
            horizontal: horizontal,
            nameWidth: nameWidth,
            markColumns: markColumns,
          ),
        ],
      ),
    );
  }
}
