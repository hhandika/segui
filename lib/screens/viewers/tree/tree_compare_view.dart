import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/src/rust/api/tree_compare.dart';
import 'package:segui/styles/design_tokens.dart';

/// Two trees compared: side by side with lines between linked tips, or one
/// tree with conflicting clades colored and linked.
class TreeComparePanel extends StatefulWidget {
  const TreeComparePanel({
    super.key,
    required this.compare,
    required this.viewStyle,
    required this.onClose,
  });

  final TreeCompareController compare;

  /// Row height, branch width, and names, shared by both trees.
  final TreeViewStyle viewStyle;
  final VoidCallback onClose;

  @override
  State<TreeComparePanel> createState() => _TreeComparePanelState();
}

class _TreeComparePanelState extends State<TreeComparePanel> {
  final ScrollController _leftVertical = ScrollController();
  final ScrollController _leftHorizontal = ScrollController();
  final ScrollController _rightVertical = ScrollController();
  final ScrollController _rightHorizontal = ScrollController();
  // Its own, since both views are briefly built while switching.
  final ScrollController _conflictVertical = ScrollController();
  final ScrollController _conflictHorizontal = ScrollController();

  @override
  void dispose() {
    _leftVertical.dispose();
    _leftHorizontal.dispose();
    _rightVertical.dispose();
    _rightHorizontal.dispose();
    _conflictVertical.dispose();
    _conflictHorizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.compare,
      builder: (context, _) {
        final TreeCompareController compare = widget.compare;
        // The scale bar would sit between the lines; rulers stay outside.
        final TreeViewStyle viewStyle = widget.viewStyle.copyWith(
          showScaleBar: false,
          shape: TreeViewShape.rectangular,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TreeCompareBar(compare: compare, onClose: widget.onClose),
            const SizedBox(height: SeguiSpacing.sm),
            Expanded(
              child: switch (compare.view) {
                TreeCompareView.sideBySide => TreeTangle(
                    compare: compare,
                    viewStyle: viewStyle,
                    leftVertical: _leftVertical,
                    leftHorizontal: _leftHorizontal,
                    rightVertical: _rightVertical,
                    rightHorizontal: _rightHorizontal,
                  ),
                TreeCompareView.conflicts => TreeConflicts(
                    compare: compare,
                    viewStyle: viewStyle,
                    vertical: _conflictVertical,
                    horizontal: _conflictHorizontal,
                  ),
              },
            ),
          ],
        );
      },
    );
  }
}

/// The view, untangling, swapping, and closing the comparison, with a short
/// summary.
class TreeCompareBar extends StatelessWidget {
  const TreeCompareBar({
    super.key,
    required this.compare,
    required this.onClose,
  });

  final TreeCompareController compare;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool isTangle = compare.view == TreeCompareView.sideBySide;
    return Wrap(
      spacing: SeguiSpacing.sm,
      runSpacing: SeguiSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SegmentedButton<TreeCompareView>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: TreeCompareView.sideBySide,
              label: Text('Side by side'),
            ),
            ButtonSegment(
              value: TreeCompareView.conflicts,
              label: Text('Conflicts'),
            ),
          ],
          selected: {compare.view},
          onSelectionChanged: (value) => compare.setView(value.first),
        ),
        if (isTangle)
          FilterChip(
            label: const Text('Untangle'),
            tooltip: 'Rotate clades to cross fewer lines',
            selected: compare.untangle,
            onSelected: compare.isBusy ? null : compare.setUntangle,
          ),
        if (isTangle)
          IconButton(
            tooltip: 'Swap sides',
            icon: const Icon(Icons.swap_horiz_rounded),
            onPressed: compare.isBusy ? null : compare.swapSides,
          ),
        IconButton(
          tooltip: 'Close comparison',
          icon: const Icon(Icons.close_rounded),
          onPressed: onClose,
        ),
        Text(
          '${compare.secondaryName} · ${compare.summary}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: compare.error == null
                ? theme.colorScheme.onSurfaceVariant
                : theme.colorScheme.error,
          ),
        ),
      ],
    );
  }
}

/// Both trees side by side, the right one mirrored, with lines between
/// linked tips.
class TreeTangle extends StatelessWidget {
  const TreeTangle({
    super.key,
    required this.compare,
    required this.viewStyle,
    required this.leftVertical,
    required this.leftHorizontal,
    required this.rightVertical,
    required this.rightHorizontal,
  });

  final TreeCompareController compare;
  final TreeViewStyle viewStyle;
  final ScrollController leftVertical;
  final ScrollController leftHorizontal;
  final ScrollController rightVertical;
  final ScrollController rightHorizontal;

  @override
  Widget build(BuildContext context) {
    final TreeViewController left = compare.left;
    final TreeViewController right = compare.right;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: TreeCanvas(
            key: ValueKey(left),
            controller: left,
            vertical: leftVertical,
            horizontal: leftHorizontal,
            nameWidth: treeNameWidth(context, left.source.summary, viewStyle),
            viewStyle: viewStyle,
          ),
        ),
        SizedBox(
          width: SeguiTreeLayout.tangleGutter,
          child: ClipRect(
            child: CustomPaint(
              painter: TangleLinkPainter(
                compare: compare,
                leftVertical: leftVertical,
                rightVertical: rightVertical,
                rowHeight: viewStyle.rowHeight,
                color: scheme.outline,
                highlight: scheme.primary,
              ),
            ),
          ),
        ),
        Expanded(
          child: TreeCanvas(
            key: ValueKey(right),
            controller: right,
            vertical: rightVertical,
            horizontal: rightHorizontal,
            nameWidth: treeNameWidth(context, right.source.summary, viewStyle),
            viewStyle: viewStyle,
            mirrored: true,
          ),
        ),
      ],
    );
  }
}

/// The opened tree, with clades the other tree groups differently colored
/// and lines from moved clades to where the other tree puts them.
class TreeConflicts extends StatelessWidget {
  const TreeConflicts({
    super.key,
    required this.compare,
    required this.viewStyle,
    required this.vertical,
    required this.horizontal,
  });

  final TreeCompareController compare;
  final TreeViewStyle viewStyle;
  final ScrollController vertical;
  final ScrollController horizontal;

  @override
  Widget build(BuildContext context) {
    final TreeViewController tree = compare.primary;
    final TreeCanvasStyle style = TreeCanvasStyle.of(Theme.of(context));
    final Map<int, Color> colors = {
      for (final MapEntry<int, TreeCladeStatus> entry
          in compare.statusOf(tree).entries)
        entry.key: switch (entry.value) {
          TreeCladeStatus.conflict => style.conflict,
          TreeCladeStatus.unresolved => style.unresolved,
        },
    };
    final List<TreeConflictArc> moved = compare.arcsOf(tree);
    final List<double> ys = compare.nodeYs(tree, [
      for (final TreeConflictArc arc in moved) ...[arc.from, arc.to],
    ]);
    final List<TreeArc> arcs = [
      for (int i = 0; i < moved.length; i++)
        if (ys[2 * i] >= 0 && ys[2 * i + 1] >= 0)
          TreeArc(fromY: ys[2 * i], toY: ys[2 * i + 1]),
    ];
    return TreeCanvas(
      controller: tree,
      vertical: vertical,
      horizontal: horizontal,
      nameWidth: treeNameWidth(context, tree.source.summary, viewStyle),
      viewStyle: viewStyle,
      branchColors: colors,
      arcs: arcs,
    );
  }
}

/// Lines between linked tips of two trees side by side, following both
/// trees as they scroll. Links of a selected tip stand out.
class TangleLinkPainter extends CustomPainter {
  TangleLinkPainter({
    required this.compare,
    required this.leftVertical,
    required this.rightVertical,
    required this.rowHeight,
    required this.color,
    required this.highlight,
  }) : super(
          repaint: Listenable.merge([
            compare,
            leftVertical,
            rightVertical,
            compare.left.rows,
            compare.right.rows,
          ]),
        );

  final TreeCompareController compare;
  final ScrollController leftVertical;
  final ScrollController rightVertical;
  final double rowHeight;
  final Color color;
  final Color highlight;

  @override
  void paint(Canvas canvas, Size size) {
    final TreeCompareData? data = compare.data;
    if (data == null) return;
    final TreeViewController left = compare.left;
    final TreeViewController right = compare.right;
    final List<double> leftYs = compare.tipYs(left);
    final List<double> rightYs = compare.tipYs(right);
    final double leftTop = leftVertical.hasClients ? leftVertical.offset : 0;
    final double rightTop = rightVertical.hasClients ? rightVertical.offset : 0;
    final int? leftCursor = left.isSelected ? left.cursor : null;
    final int? rightCursor = right.isSelected ? right.cursor : null;
    final Paint muted = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = SeguiStroke.thin
      ..style = PaintingStyle.stroke;
    final Paint strong = Paint()
      ..color = highlight
      ..strokeWidth = SeguiStroke.regular
      ..style = PaintingStyle.stroke;
    final List<Path> selected = [];
    for (int i = 0; i < data.links.length; i++) {
      final double a = leftYs[i];
      final double b = rightYs[i];
      if (a < 0 || b < 0) continue;
      final double y1 = a * rowHeight + rowHeight / 2 - leftTop;
      final double y2 = b * rowHeight + rowHeight / 2 - rightTop;
      if ((y1 < 0 && y2 < 0) || (y1 > size.height && y2 > size.height)) {
        continue;
      }
      final double mid = size.width / 2;
      final Path path = Path()
        ..moveTo(0, y1)
        ..cubicTo(mid, y1, mid, y2, size.width, y2);
      // Links pair nodes of the left tree with nodes of the right one.
      final TreeTipLink link = data.links[i];
      final bool isSelected =
          leftCursor == link.left || rightCursor == link.right;
      if (isSelected) {
        selected.add(path);
      } else {
        canvas.drawPath(path, muted);
      }
    }
    // Over the rest, so they stay visible.
    for (final Path path in selected) {
      canvas.drawPath(path, strong);
    }
  }

  @override
  bool shouldRepaint(TangleLinkPainter oldDelegate) => true;
}
