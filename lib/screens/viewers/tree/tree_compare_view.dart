import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_compare_colors.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/src/rust/api/tree_compare.dart';
import 'package:segui/src/rust/api/tree_view.dart';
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
  late final TreeScrollLink _scrollLink = TreeScrollLink(
    leftVertical: _leftVertical,
    rightVertical: _rightVertical,
    leftHorizontal: _leftHorizontal,
    rightHorizontal: _rightHorizontal,
    isOn: () => widget.compare.scrollTogether,
  );

  @override
  void dispose() {
    _scrollLink.dispose();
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

/// Keeps two trees side by side scrolled alike while [isOn] says so: down
/// in step, and across mirrored, since the right tree is drawn mirrored.
/// Trees of different lengths move by the same share of their scroll.
class TreeScrollLink {
  TreeScrollLink({
    required this.leftVertical,
    required this.rightVertical,
    required this.leftHorizontal,
    required this.rightHorizontal,
    required this.isOn,
  }) {
    leftVertical.addListener(_onLeftVertical);
    rightVertical.addListener(_onRightVertical);
    leftHorizontal.addListener(_onLeftHorizontal);
    rightHorizontal.addListener(_onRightHorizontal);
  }

  final ScrollController leftVertical;
  final ScrollController rightVertical;
  final ScrollController leftHorizontal;
  final ScrollController rightHorizontal;
  final bool Function() isOn;

  // Set while one controller moves the other, so it does not move back.
  bool _isFollowing = false;

  void _onLeftVertical() => _follow(leftVertical, rightVertical);
  void _onRightVertical() => _follow(rightVertical, leftVertical);
  void _onLeftHorizontal() =>
      _follow(leftHorizontal, rightHorizontal, isMirrored: true);
  void _onRightHorizontal() =>
      _follow(rightHorizontal, leftHorizontal, isMirrored: true);

  void _follow(
    ScrollController from,
    ScrollController to, {
    bool isMirrored = false,
  }) {
    if (_isFollowing || !isOn() || !from.hasClients || !to.hasClients) return;
    final double fromMax = from.position.maxScrollExtent;
    final double toMax = to.position.maxScrollExtent;
    double share = fromMax <= 0 ? 0 : (from.offset / fromMax).clamp(0, 1);
    if (isMirrored) {
      // Without room to scroll across, either tree stays where it is.
      if (fromMax <= 0) return;
      share = 1 - share;
    }
    final double target = share * math.max(0, toMax);
    if ((to.offset - target).abs() < 0.5) return;
    _isFollowing = true;
    try {
      to.jumpTo(target);
    } finally {
      _isFollowing = false;
    }
  }

  void dispose() {
    leftVertical.removeListener(_onLeftVertical);
    rightVertical.removeListener(_onRightVertical);
    leftHorizontal.removeListener(_onLeftHorizontal);
    rightHorizontal.removeListener(_onRightHorizontal);
  }
}

/// The view, untangling, scrolling, rooting, line colors, swapping, and
/// closing the comparison, with a short summary.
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
          FilterChip(
            key: const ValueKey('tree-compare-scroll-together'),
            label: const Text('Scroll together'),
            tooltip: 'Scroll both trees as one',
            selected: compare.scrollTogether,
            onSelected: compare.setScrollTogether,
          ),
        FilterChip(
          key: const ValueKey('tree-compare-root-both'),
          label: const Text('Root both'),
          tooltip: 'Root both trees on the same branch',
          selected: compare.rootBoth,
          onSelected: compare.setRootBoth,
        ),
        if (isTangle)
          IconButton(
            key: const ValueKey('tree-compare-line-colors'),
            tooltip: 'Line colors',
            icon: const Icon(Icons.palette_outlined),
            onPressed: compare.data == null
                ? null
                : () => showTreeLinkColorSheet(context, compare),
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

/// Both trees side by side, the right one mirrored, with lines from each
/// linked tip to its match.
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
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TreeCanvasStyle style = TreeCanvasStyle.of(theme).withTips(viewStyle);
    final double leftNames =
        treeNameWidth(context, left.source.summary, viewStyle);
    final double rightNames =
        treeNameWidth(context, right.source.summary, viewStyle);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Behind the trees, so lines run up to the names without covering
        // them.
        IgnorePointer(
          child: ClipRect(
            child: CustomPaint(
              painter: TangleLinkPainter(
                compare: compare,
                leftVertical: leftVertical,
                rightVertical: rightVertical,
                leftHorizontal: leftHorizontal,
                rightHorizontal: rightHorizontal,
                viewStyle: viewStyle,
                labelStyle: style.labelStyle,
                textScaler: MediaQuery.textScalerOf(context),
                leftNames: leftNames,
                rightNames: rightNames,
                plain: scheme.outline,
                moved: style.conflict,
                highlight: scheme.primary,
              ),
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: TreeCanvas(
                key: ValueKey(left),
                controller: left,
                vertical: leftVertical,
                horizontal: leftHorizontal,
                nameWidth: leftNames,
                viewStyle: viewStyle,
              ),
            ),
            const SizedBox(width: SeguiTreeLayout.tangleGutter),
            Expanded(
              child: TreeCanvas(
                key: ValueKey(right),
                controller: right,
                vertical: rightVertical,
                horizontal: rightHorizontal,
                nameWidth: rightNames,
                viewStyle: viewStyle,
                mirrored: true,
              ),
            ),
          ],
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

/// Lines between linked tips of two trees side by side, from the end of
/// each left name to the start of the matching right name, following both
/// trees as they scroll and zoom. Links of the selected clades stand out.
class TangleLinkPainter extends CustomPainter {
  TangleLinkPainter({
    required this.compare,
    required this.leftVertical,
    required this.rightVertical,
    required this.leftHorizontal,
    required this.rightHorizontal,
    required this.viewStyle,
    required this.labelStyle,
    required this.textScaler,
    required this.leftNames,
    required this.rightNames,
    required this.plain,
    required this.moved,
    required this.highlight,
  }) : super(
          repaint: Listenable.merge([
            compare,
            leftVertical,
            rightVertical,
            leftHorizontal,
            rightHorizontal,
            compare.left,
            compare.right,
            compare.left.rows,
            compare.right.rows,
          ]),
        );

  final TreeCompareController compare;
  final ScrollController leftVertical;
  final ScrollController rightVertical;
  final ScrollController leftHorizontal;
  final ScrollController rightHorizontal;
  final TreeViewStyle viewStyle;
  final TextStyle labelStyle;
  final TextScaler textScaler;

  /// Name column widths of the left and right trees.
  final double leftNames;
  final double rightNames;

  /// Plain lines, lines of moved tips, and lines of selected clades.
  final Color plain;
  final Color moved;
  final Color highlight;

  final Map<InlineSpan, double> _widths = {};

  @override
  void paint(Canvas canvas, Size size) {
    final TreeCompareData? data = compare.data;
    if (data == null) return;
    const double gutter = SeguiTreeLayout.tangleGutter;
    final double side = math.max(0, (size.width - gutter) / 2);
    final TreeViewController left = compare.left;
    final TreeViewController right = compare.right;
    final _Side l = _Side(
      tree: left,
      vertical: leftVertical,
      horizontal: leftHorizontal,
      geometry: _geometry(left, side, leftNames),
      height: size.height,
    );
    final _Side r = _Side(
      tree: right,
      vertical: rightVertical,
      horizontal: rightHorizontal,
      geometry: _geometry(right, side, rightNames),
      height: size.height,
    );
    final List<double> leftYs = compare.tipYs(left);
    final List<double> rightYs = compare.tipYs(right);
    final List<int> colors = compare.linkColors(
      plain: plain.toARGB32(),
      moved: moved.toARGB32(),
    );
    final Set<int> selected = compare.highlightedLinks;
    final Map<int, TreeRowItem> leftItems = l.visibleItems();
    final Map<int, TreeRowItem> rightItems = r.visibleItems();
    final double leftEdge = side;
    final double rightEdge = side + gutter;
    final List<(Path, Color, bool)> paths = [];
    for (int i = 0; i < data.links.length; i++) {
      if (i >= leftYs.length || i >= rightYs.length) break;
      final double a = leftYs[i];
      final double b = rightYs[i];
      if (a < 0 || b < 0) continue;
      final double y1 = l.geometry.yCenter(a) - l.top;
      final double y2 = r.geometry.yCenter(b) - r.top;
      if ((y1 < 0 && y2 < 0) || (y1 > size.height && y2 > size.height)) {
        continue;
      }
      // Names on screen anchor the line; tips out of view anchor at the
      // gutter.
      final double x1 = switch (leftItems[a.round()]) {
        final TreeRowItem item =>
          (_nameEnd(left, l.geometry, item) - l.left).clamp(0, leftEdge),
        null => leftEdge,
      };
      final double x2 = switch (rightItems[b.round()]) {
        final TreeRowItem item => (rightEdge +
                r.contentWidth(side) -
                _nameEnd(right, r.geometry, item) -
                r.left)
            .clamp(rightEdge, size.width),
        null => rightEdge,
      };
      final double mid = side + gutter / 2;
      final Path path = Path()
        ..moveTo(x1, y1)
        ..lineTo(leftEdge, y1)
        ..cubicTo(mid, y1, mid, y2, rightEdge, y2)
        ..lineTo(x2, y2);
      final bool isSelected = selected.contains(i);
      final Color color = i < colors.length ? Color(colors[i]) : plain;
      paths.add((path, isSelected ? highlight : color, isSelected));
    }
    // Selected clades last, over the rest.
    for (final bool top in [false, true]) {
      for (final (Path path, Color color, bool isSelected) in paths) {
        if (isSelected != top) continue;
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..strokeWidth = isSelected ? SeguiStroke.regular : SeguiStroke.thin
            ..style = PaintingStyle.stroke,
        );
      }
    }
  }

  TreeGeometry _geometry(TreeViewController tree, double width, double names) =>
      TreeGeometry(
        controller: tree,
        viewportWidth: width,
        nameWidth: names,
        rowHeight: viewStyle.rowHeight,
      );

  // End of the name of [item] in canvas pixels, short of the canvas edge
  // where long names are cut.
  double _nameEnd(
    TreeViewController tree,
    TreeGeometry geometry,
    TreeRowItem item,
  ) {
    final double end = treeTipNameEnd(
      controller: tree,
      geometry: geometry,
      viewStyle: viewStyle,
      labelStyle: labelStyle,
      measure: _spanWidth,
      x: item.x,
      label: item.label,
      isFolded: item.isFolded,
      tips: item.tips,
    );
    return end + SeguiSpacing.xs;
  }

  double _spanWidth(InlineSpan span) => _widths.putIfAbsent(span, () {
        final TextPainter painter = TextPainter(
          text: span,
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
          maxLines: 1,
        )..layout();
        final double width = painter.width;
        painter.dispose();
        return width;
      });

  @override
  bool shouldRepaint(TangleLinkPainter oldDelegate) => true;
}

// One tree of a tangle as scrolled now.
class _Side {
  _Side({
    required this.tree,
    required ScrollController vertical,
    required ScrollController horizontal,
    required this.geometry,
    required this.height,
  })  : top = vertical.hasClients ? vertical.offset : 0,
        left = horizontal.hasClients ? horizontal.offset : 0;

  final TreeViewController tree;
  final TreeGeometry geometry;
  final double height;

  /// Scroll offsets down and across.
  final double top;
  final double left;

  /// Width of the scrolled content in a view [viewport] wide.
  double contentWidth(double viewport) => math.max(geometry.width, viewport);

  /// Tips and folded clades on the rows in view, by row.
  Map<int, TreeRowItem> visibleItems() {
    final int count = geometry.rowCount;
    if (count == 0) return const {};
    final int first = geometry.rowAt(top).floor().clamp(0, count - 1);
    final int last = geometry.rowAt(top + height).ceil().clamp(0, count - 1);
    final Map<int, TreeRowItem> items = {};
    for (int page = first ~/ TreeRowCache.pageRows;
        page <= last ~/ TreeRowCache.pageRows;
        page++) {
      final TreeRowPage? rows = tree.rows.pageAt(page);
      if (rows == null) continue;
      for (final TreeRowItem item in rows.items) {
        if (item.row >= first && item.row <= last) items[item.row] = item;
      }
    }
    return items;
  }
}
