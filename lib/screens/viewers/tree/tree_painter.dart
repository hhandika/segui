import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/services/phylopic/silhouette_pictures.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

/// Timescale columns for tree positions `xMin..xMax` of a tree `treeWidth`
/// pixels wide: from and to positions, and color.
typedef TreeShadeBuilder = List<(double, double, Color)> Function(
  double xMin,
  double xMax,
  double treeWidth,
);

/// Tip name [spans] in [style], with italic runs.
TextSpan tipTextSpan(List<TreeTipSpan> spans, TextStyle style) => TextSpan(
      style: style,
      children: [
        for (final TreeTipSpan span in spans)
          TextSpan(
            text: span.text,
            style: span.isItalic
                ? const TextStyle(fontStyle: FontStyle.italic)
                : null,
          ),
      ],
    );

/// A line on one tree from a moved clade, at height [fromY] in rows, to
/// where the other tree puts it, at [toY].
class TreeArc {
  const TreeArc({required this.fromY, required this.toY});

  final double fromY;
  final double toY;
}

/// Colors for drawing a tree, from the theme.
class TreeCanvasStyle {
  const TreeCanvasStyle({
    required this.branch,
    required this.cursor,
    required this.cursorRow,
    required this.layerText,
    required this.text,
    required this.folded,
    required this.match,
    required this.scheme,
    required this.conflict,
    required this.unresolved,
    required this.colors,
    required this.labelStyle,
    required this.valueStyle,
  });

  factory TreeCanvasStyle.of(ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle base = theme.textTheme.bodySmall!;
    return TreeCanvasStyle(
      branch: scheme.onSurfaceVariant,
      cursor: scheme.primary,
      cursorRow: scheme.primary.withValues(alpha: 0.12),
      layerText: scheme.tertiary,
      text: scheme.onSurface,
      folded: scheme.primary,
      match: scheme.tertiaryContainer,
      scheme: scheme,
      conflict: scheme.error,
      unresolved: scheme.outline,
      colors: SeguiColors.fromTheme(theme),
      labelStyle: base.copyWith(color: scheme.onSurface),
      valueStyle: theme.textTheme.labelSmall!.copyWith(color: scheme.tertiary),
    );
  }

  final Color branch;
  final Color cursor;
  final Color cursorRow;
  final Color layerText;
  final Color text;
  final Color folded;
  final Color match;

  /// Clades the other tree groups differently, and those it leaves
  /// unresolved.
  final Color conflict;
  final Color unresolved;

  /// Theme colors node bars can take.
  final ColorScheme scheme;
  final SeguiColors colors;
  final TextStyle labelStyle;
  final TextStyle valueStyle;

  /// The same colors with tip names sized and weighted by [viewStyle].
  TreeCanvasStyle withTips(TreeViewStyle viewStyle) => TreeCanvasStyle(
        branch: branch,
        cursor: cursor,
        cursorRow: cursorRow,
        layerText: layerText,
        text: text,
        folded: folded,
        match: match,
        scheme: scheme,
        conflict: conflict,
        unresolved: unresolved,
        colors: colors,
        labelStyle: labelStyle.copyWith(
          fontSize: viewStyle.tipFontSize,
          fontWeight: viewStyle.boldTips ? FontWeight.bold : null,
        ),
        valueStyle: valueStyle,
      );

  /// Branch color for a layer value from 0 to 1.
  Color branchColor(double t) =>
      colors.heatmapAt(t) ?? Color.lerp(branch, cursor, t)!;

  /// Node bar fill for [color], with the branch color value [t] when bars
  /// follow the branch colors.
  Color barColor(TreeBarColor color, double? t) => switch (color) {
        TreeBarColor.primary => scheme.primary,
        TreeBarColor.secondary => scheme.secondary,
        TreeBarColor.tertiary => scheme.tertiary,
        TreeBarColor.error => scheme.error,
        TreeBarColor.branch => t == null ? scheme.primary : branchColor(t),
      };
}

/// Draws a node support symbol of [shape] centered on [center], [size]
/// pixels wide: filled for strong support, an outline over [background]
/// for weak support, so branches do not show through.
void paintNodeSymbol(
  Canvas canvas,
  Offset center,
  TreeNodeShape shape, {
  required bool isStrong,
  required Color color,
  required Color background,
  double size = SeguiTreeLayout.nodeSymbol,
}) {
  final double r = size / 2;
  final Path path = switch (shape) {
    TreeNodeShape.circle => Path()
      ..addOval(Rect.fromCircle(center: center, radius: r)),
    TreeNodeShape.square => Path()
      ..addRect(Rect.fromCenter(center: center, width: size, height: size)),
    TreeNodeShape.diamond => Path()
      ..moveTo(center.dx, center.dy - r)
      ..lineTo(center.dx + r, center.dy)
      ..lineTo(center.dx, center.dy + r)
      ..lineTo(center.dx - r, center.dy)
      ..close(),
    TreeNodeShape.triangle => Path()
      ..moveTo(center.dx, center.dy - r)
      ..lineTo(center.dx + r, center.dy + r)
      ..lineTo(center.dx - r, center.dy + r)
      ..close(),
  };
  canvas.drawPath(path, Paint()..color = isStrong ? color : background);
  if (!isStrong) {
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = SeguiTreeLayout.branch,
    );
  }
}

/// Draws the rows in view of a tree, from pages read through the
/// controller's row cache.
class TreePainter extends CustomPainter {
  TreePainter({
    required this.controller,
    required this.geometry,
    required this.vertical,
    required this.horizontal,
    required this.viewportHeight,
    required this.viewportWidth,
    required this.style,
    required this.viewStyle,
    required this.matches,
    required this.textScaler,
    this.shades,
    this.mirrored = false,
    this.branchColors = const {},
    this.arcs = const [],
  }) : super(
          repaint: Listenable.merge([
            vertical,
            horizontal,
            controller.rows,
            SilhouettePictures.instance,
          ]),
        );

  final TreeViewController controller;
  final TreeGeometry geometry;
  final ScrollController vertical;
  final ScrollController horizontal;
  final double viewportHeight;
  final double viewportWidth;
  final TreeCanvasStyle style;
  final TreeViewStyle viewStyle;
  final Set<int> matches;
  final TextScaler textScaler;

  /// Timescale columns behind the tree, for the positions in view.
  final TreeShadeBuilder? shades;

  /// Draws the root on the right, with names still reading left to right.
  final bool mirrored;

  /// Branch colors by node, over layer colors.
  final Map<int, Color> branchColors;

  /// Lines from moved clades to where the other tree puts them.
  final List<TreeArc> arcs;

  /// Where names start, past the silhouettes before them.
  late final TreeNamePlaces _places = TreeNamePlaces.of(
    geometry.markColumns.before > 0 ? controller.cladeMarks : const [],
    geometry: geometry,
    controller: controller,
    viewStyle: viewStyle,
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (!mirrored) {
      _paintTree(canvas, size);
      return;
    }
    canvas
      ..save()
      ..translate(size.width, 0)
      ..scale(-1, 1);
    _paintTree(canvas, size);
    canvas.restore();
  }

  void _paintTree(Canvas canvas, Size size) {
    final double rowHeight = geometry.rowHeight;
    final double top = vertical.shownOffset;
    final int rowCount = geometry.rowCount;
    if (rowCount == 0) return;
    final int first = geometry.rowAt(top).floor().clamp(0, rowCount - 1);
    final int last =
        geometry.rowAt(top + viewportHeight).ceil().clamp(0, rowCount - 1);
    final TreeScaleMap scale = geometry.scale;
    final bool hasAxis = !controller.cladogram;

    // Timescale shading, behind everything.
    final double left = horizontal.shownOffset;
    for (final (double from, double to, Color color) in shades?.call(
          scale.toValue(left),
          scale.toValue(left + viewportWidth),
          geometry.treeWidth,
        ) ??
        const <(double, double, Color)>[]) {
      canvas.drawRect(
        Rect.fromLTRB(
          scale.toPixel(from),
          top,
          scale.toPixel(to),
          top + viewportHeight,
        ),
        Paint()..color = color,
      );
    }

    // Grid lines at the axis steps, behind everything.
    if (hasAxis && viewStyle.showGrid) {
      final Paint grid = Paint()
        ..color = style.scheme.outlineVariant
        ..strokeWidth = SeguiStroke.thin;
      for (final (double value, String _) in treeAxisTicks(
        scale,
        ageTop: treeAgeTop(controller),
      )) {
        final double x = scale.toPixel(value);
        canvas.drawLine(
          Offset(x, top),
          Offset(x, top + viewportHeight),
          grid,
        );
      }
    }

    // Centered on each selected node, which may sit between rows.
    // Selection highlights only while a node is selected and shown.
    final bool showCursor = controller.isSelected && viewStyle.showSelection;
    final Set<int> selected =
        showCursor ? controller.selectedNodes.toSet() : const {};
    for (final int node in selected) {
      final double? y = node == controller.cursor
          ? controller.cursorInfo?.y
          : controller.source.nodeInfo(node)?.y;
      if (y == null || y < first - 1 || y > last + 1) continue;
      canvas.drawRect(
        Rect.fromLTWH(
          0,
          geometry.yCenter(y) - rowHeight / 2,
          size.width,
          rowHeight,
        ),
        Paint()..color = style.cursorRow,
      );
    }

    // Labels stop short of the right edge, cut with an ellipsis, and short
    // of clade bars and conflict lines.
    final double arcRoom = arcs.isEmpty ? 0 : SeguiTreeLayout.arcRoom;
    final double barsLeft = size.width - arcRoom - geometry.marksWidth;
    final double right = barsLeft - SeguiSpacing.xs;
    final List<TreeCladeMark> cladeMarks =
        controller.hasCladeMarks ? controller.cladeMarks : const [];
    // Marks past the names end after the tree's longest name, or their
    // own rows' longest name, never past the room kept for clade bars.
    final double treeNamesEnd = cladeMarks.isEmpty
        ? right
        : math.min(_namesEnd(controller.tipNameFrontier), right);
    double namesEndOf(TreeCladeMark mark) => mark.alignTo == TreeMarkAlign.tree
        ? treeNamesEnd
        : math.min(_namesEnd(mark.nameTips), right);
    // Shaded boxes behind boxed clades, from the node to the farthest tip
    // or past the names.
    final double boxPad = rowHeight * SeguiTreeLayout.cladeBoxPad;
    for (final TreeCladeMark mark in cladeMarks) {
      if (mark.style != TreeMarkStyle.box) continue;
      if (mark.bottomY < first - 1 || mark.topY > last + 1) continue;
      final double boxLeft = scale.toPixel(mark.x) - boxPad;
      final double boxRight = mark.reach == TreeBoxReach.tips
          ? scale.toPixel(mark.tipsX) + boxPad
          : namesEndOf(mark);
      final double boxTop = geometry.yCenter(mark.topY) - rowHeight / 2;
      final double boxBottom = geometry.yCenter(mark.bottomY) + rowHeight / 2;
      final double corner = math.min(boxRight - boxLeft, boxBottom - boxTop) /
          2 *
          mark.radius.clamp(0, 100) /
          100;
      canvas.drawRRect(
        RRect.fromLTRBR(
          boxLeft,
          boxTop,
          boxRight,
          boxBottom,
          Radius.circular(math.max(0, corner)),
        ),
        Paint()
          ..color = Color(mark.color)
              .withValues(alpha: SeguiTreeLayout.cladeBoxOpacity),
      );
    }
    // Bars of labeled clades, placed once: shades behind the names start
    // from them, and the bars draw after the names.
    final List<(TreeCladeMark, double)> cladeBars =
        _placeCladeBars(cladeMarks, namesEndOf, barsLeft);
    _paintCladeShades(canvas, cladeBars, first, last);
    // Branch colors of highlighted clades, later marks over earlier ones.
    final Map<int, Color> highlights = {
      for (final TreeCladeMark mark in cladeMarks)
        if (mark.style == TreeMarkStyle.branches)
          for (final int node in mark.nodes) node: Color(mark.color),
    };

    final List<TreeRowPage> pages = [
      for (int page = first ~/ TreeRowCache.pageRows;
          page <= last ~/ TreeRowCache.pageRows;
          page++)
        if (controller.rows.pageAt(page) case final TreeRowPage rows) rows,
    ];
    final Map<int, TreeNodeMark> marks = {
      for (final TreeRowPage page in pages)
        for (final TreeNodeMark mark in page.marks) mark.node: mark,
    };
    Paint paintFor(int node) {
      final bool isSelected = selected.contains(node);
      final Color? highlight = highlights[node];
      final double? t = marks[node]?.color;
      return Paint()
        ..color = isSelected
            ? style.cursor
            : (highlight ??
                branchColors[node] ??
                (t == null ? style.branch : style.branchColor(t)))
        ..strokeWidth = isSelected
            ? viewStyle.branchWidth + SeguiTreeLayout.branchSelectedExtra
            : highlight != null
                ? viewStyle.branchWidth + SeguiTreeLayout.branchMarkedExtra
                : viewStyle.branchWidth
        ..strokeCap = StrokeCap.square;
    }

    // Node bars, such as 95% HPD intervals, behind the branches.
    final double half = rowHeight * viewStyle.barThickness / 2;
    for (final TreeRowPage page in pages) {
      for (final TreeBranch b in page.branches) {
        if (b.row < first || b.row > last) continue;
        final TreeNodeMark? mark = marks[b.node];
        final double? from = mark?.barFrom;
        final double? to = mark?.barTo;
        if (from == null || to == null) continue;
        final double y = geometry.yCenter(b.y);
        final Color color = style.barColor(viewStyle.barColor, mark?.color);
        canvas.drawRRect(
          RRect.fromLTRBR(
            scale.toPixel(from),
            y - half,
            math.max(scale.toPixel(to), scale.toPixel(from) + 2),
            y + half,
            Radius.circular(half / 2),
          ),
          Paint()..color = color.withValues(alpha: viewStyle.barOpacity),
        );
      }
    }

    // Connectors may reach far past the view; draw only the visible part.
    final double clipTop = geometry.yCenter(first - 1.5);
    final double clipBottom = geometry.yCenter(last + 1.5);
    // Slanted and curved trees join each node to its parent directly.
    final bool isAngled = viewStyle.shape == TreeViewShape.slanted ||
        viewStyle.shape == TreeViewShape.curved;
    for (final TreeRowPage page in isAngled ? const <TreeRowPage>[] : pages) {
      for (final TreeConnector c in page.connectors) {
        final double x = scale.toPixel(c.x);
        final double y1 = math.max(geometry.yCenter(c.topY), clipTop);
        final double y2 = math.min(geometry.yCenter(c.bottomY), clipBottom);
        if (y1 < y2) {
          canvas.drawLine(Offset(x, y1), Offset(x, y2), paintFor(c.node));
        }
      }
    }
    for (final TreeRowPage page in pages) {
      for (final TreeBranch b in page.branches) {
        // An angled branch from a row in view can start far above or below.
        if (!isAngled && (b.row < first || b.row > last)) continue;
        final double y = geometry.yCenter(b.y);
        final double x2 = scale.toPixel(b.to);
        final double x1 =
            b.isRoot ? x2 - SeguiTreeLayout.inset / 2 : scale.toPixel(b.from);
        final double? parentY = b.parentY;
        if (isAngled && parentY != null) {
          final double y1 = geometry.yCenter(parentY);
          final Path path = Path()..moveTo(x1, y1);
          if (viewStyle.shape == TreeViewShape.curved) {
            // Leaves the parent upright and bends into the branch.
            path.quadraticBezierTo(x1, y, x2, y);
          } else {
            path.lineTo(x2, y);
          }
          canvas.drawPath(
            path,
            paintFor(b.node)..style = PaintingStyle.stroke,
          );
        } else {
          canvas.drawLine(Offset(x1, y), Offset(x2, y), paintFor(b.node));
        }
        final String? text =
            viewStyle.showBranchLabels ? marks[b.node]?.text : null;
        final bool isTip = page.items.any((i) => i.node == b.node);
        if (text != null && !isTip) {
          // Above the branch, right before the node and its symbol, when
          // it fits.
          final double end = marks[b.node]?.support == null
              ? x2
              : x2 - SeguiTreeLayout.nodeSymbol / 2;
          final TextPainter value = _text(text, style.valueStyle);
          if (value.width + SeguiSpacing.xs < end - x1) {
            _paintText(
              canvas,
              value,
              Offset(end - value.width - SeguiSpacing.xxs, y - value.height),
            );
          }
        }
      }
    }
    // Support symbols on internal nodes, over the branches.
    for (final TreeRowPage page in pages) {
      for (final TreeBranch b in page.branches) {
        if (b.row < first || b.row > last) continue;
        final TreeSupportClass? support = marks[b.node]?.support;
        if (support == null) continue;
        if (page.items.any((i) => i.node == b.node)) continue;
        paintNodeSymbol(
          canvas,
          Offset(scale.toPixel(b.to), geometry.yCenter(b.y)),
          viewStyle.nodeShape,
          isStrong: support == TreeSupportClass.strong,
          color: paintFor(b.node).color,
          background: style.scheme.surface,
        );
      }
    }
    // Aligned names start after the farthest tip, with dotted leaders.
    final double? alignedX = _places.column;
    final Paint leader = Paint()
      ..color = style.branch.withValues(alpha: 0.5)
      ..strokeWidth = SeguiStroke.thin;
    // A folded clade tall enough to cross pages is on each of them.
    final Set<int> drawnFolds = {};
    for (final TreeRowPage page in pages) {
      for (final TreeRowItem item in page.items) {
        final double foldTop = item.foldTop ?? item.row.toDouble();
        final double foldBottom = item.foldBottom ?? item.row.toDouble();
        if (foldBottom < first - 1 || foldTop > last + 1) continue;
        if (item.isFolded && !drawnFolds.add(item.node)) continue;
        // Tips sit on whole rows, folded clades maybe between two.
        final double y = geometry.yCenter((foldTop + foldBottom) / 2);
        double x = scale.toPixel(item.x) + SeguiSpacing.xs;
        final bool isCursor = selected.contains(item.node);
        TextStyle labelStyle = style.labelStyle;
        if (isCursor) {
          labelStyle = labelStyle.copyWith(
            color: style.cursor,
            fontWeight: FontWeight.bold,
          );
        }
        if (item.isFolded) {
          // Points to the branch, widening to the height of the line that
          // joined the clade.
          final double x0 = scale.toPixel(item.x);
          final double width =
              treeFoldWidth(foldBottom - foldTop, geometry.rowHeight);
          canvas.drawPath(
            Path()
              ..moveTo(x0, y)
              ..lineTo(x0 + width, geometry.yCenter(foldTop))
              ..lineTo(x0 + width, geometry.yCenter(foldBottom))
              ..close(),
            Paint()..color = style.folded.withValues(alpha: 0.35),
          );
          x = _places.start((foldTop + foldBottom) / 2) ?? x + width;
          if (!viewStyle.showTipNames) continue;
          final String tips = '${item.tips} tips';
          labelStyle = labelStyle.copyWith(color: style.folded);
          final String text =
              item.label.isEmpty ? tips : '${item.label} · $tips';
          _label(
            canvas,
            TextSpan(text: text, style: labelStyle),
            x,
            y,
            right,
            false,
          );
          continue;
        }
        if (!viewStyle.showTipNames) {
          // Without names, matches still show as a mark at the tip.
          if (matches.contains(item.node)) {
            canvas.drawCircle(
              Offset(x, y),
              SeguiTreeLayout.nodeSymbol / 2,
              Paint()..color = style.match,
            );
          }
          continue;
        }
        final double nameX =
            _places.start(item.row.toDouble()) ?? alignedX ?? x;
        // Leaders stop at a silhouette before the name.
        final double leaderEnd =
            _places.silhouetteAt(item.row.toDouble()) ?? alignedX ?? x;
        if (alignedX != null && x < leaderEnd) {
          paintDottedLine(
            canvas,
            Offset(x, y),
            Offset(leaderEnd - SeguiSpacing.xs, y),
            leader,
          );
        }
        x = math.max(x, nameX);
        final double end = _label(
          canvas,
          tipTextSpan(controller.source.tipSpans(item.label), labelStyle),
          x,
          y,
          right,
          matches.contains(item.node),
        );
        final String? values =
            viewStyle.showBranchLabels ? marks[item.node]?.text : null;
        final double valueX = end + SeguiSpacing.md;
        if (values != null && valueX < right) {
          final TextPainter value =
              _text(values, style.valueStyle, maxWidth: right - valueX);
          _paintText(canvas, value, Offset(valueX, y - value.height / 2));
        }
      }
    }
    _paintCladeBars(canvas, cladeBars, first, last);
    for (final (TreeCladeMark mark, double x) in [
      ..._places.silhouettes,
      ...cladeBars,
    ]) {
      if (mark.style != TreeMarkStyle.silhouette) continue;
      if (mark.drawBottom < first - 1 || mark.drawTop > last + 1) continue;
      _paintSilhouette(canvas, mark, x);
    }
    if (hasAxis && viewStyle.showScaleBar) {
      _paintScaleBar(canvas, top);
    }
    if (arcs.isNotEmpty) _paintArcs(canvas, size, arcRoom);
  }

  // Left edge of each bar beside the names of labeled clades, after the
  // names [namesEnd] gives and no farther than [maxLeft], in columns
  // outward. A bar sits past bars of lower columns on rows it shares, so
  // bars never cross.
  List<(TreeCladeMark, double)> _placeCladeBars(
    List<TreeCladeMark> cladeMarks,
    double Function(TreeCladeMark) namesEnd,
    double maxLeft,
  ) {
    final List<double> columns = geometry.markColumns.columns;
    final List<TreeCladeMark> bars = [
      for (final TreeCladeMark mark in cladeMarks)
        if (mark.column < columns.length &&
            (mark.style == TreeMarkStyle.label ||
                (mark.style == TreeMarkStyle.silhouette &&
                    mark.side == TreeSilhouetteSide.after)))
          mark,
    ]..sort((a, b) => a.column.compareTo(b.column));
    final List<double> anchors = [];
    for (int i = 0; i < bars.length; i++) {
      final TreeCladeMark bar = bars[i];
      double anchor = math.min(namesEnd(bar), maxLeft);
      for (int j = 0; j < i; j++) {
        final TreeCladeMark lower = bars[j];
        final bool overlaps = lower.column < bar.column &&
            treeSpansOverlap(treeMarkEdges(lower), treeMarkEdges(bar));
        if (overlaps) anchor = math.max(anchor, anchors[j]);
      }
      anchors.add(anchor);
    }
    return [
      for (int b = 0; b < bars.length; b++)
        (
          bars[b],
          anchors[b] +
              SeguiTreeLayout.cladeBarGap +
              columns.take(bars[b].column).fold(0.0, (sum, w) => sum + w),
        ),
    ];
  }

  // Bands behind shaded labels, from the first tip name of their rows to
  // the bar.
  void _paintCladeShades(
    Canvas canvas,
    List<(TreeCladeMark, double)> bars,
    int first,
    int last,
  ) {
    final double rowHeight = geometry.rowHeight;
    // As tall as the bar, so bands of neighboring groups stay apart.
    final double inset = rowHeight * SeguiTreeLayout.cladeBarInset;
    for (final (TreeCladeMark mark, double x) in bars) {
      if (mark.style != TreeMarkStyle.label || !mark.shade) continue;
      if (mark.bottomY < first - 1 || mark.topY > last + 1) continue;
      final double names = geometry.scale.toPixel(mark.namesX);
      if (x <= names) continue;
      // The band runs from the names to the bar, fading out toward the tips.
      final Rect band = Rect.fromLTRB(
        names,
        geometry.yCenter(mark.topY) - rowHeight / 2 + inset,
        x,
        geometry.yCenter(mark.bottomY) + rowHeight / 2 - inset,
      );
      final Color color = Color(mark.color);
      canvas.drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: SeguiTreeLayout.cladeBoxOpacity),
            ],
          ).createShader(band),
      );
    }
  }

  // Bars of labeled clades at their placed left edges, with their labels
  // after them.
  void _paintCladeBars(
    Canvas canvas,
    List<(TreeCladeMark, double)> bars,
    int first,
    int last,
  ) {
    final double rowHeight = geometry.rowHeight;
    final double inset = rowHeight * SeguiTreeLayout.cladeBarInset;
    for (final (TreeCladeMark mark, double x) in bars) {
      if (mark.style != TreeMarkStyle.label) continue;
      if (mark.bottomY < first - 1 || mark.topY > last + 1) continue;
      final double y1 = geometry.yCenter(mark.topY) - rowHeight / 2 + inset;
      final double y2 = geometry.yCenter(mark.bottomY) + rowHeight / 2 - inset;
      final double bar = treeCladeBarWidth(mark);
      canvas.drawRect(
        Rect.fromLTRB(x, y1, x + bar, y2),
        Paint()..color = Color(mark.color),
      );
      if (mark.label.isEmpty) continue;
      final TextPainter label = _text(
        mark.label,
        treeCladeLabelStyle(style.labelStyle, mark),
      );
      _paintText(
        canvas,
        label,
        Offset(
          x + bar + SeguiSpacing.xs,
          switch (mark.align) {
            TreeLabelAlign.top => y1,
            TreeLabelAlign.center => (y1 + y2) / 2 - label.height / 2,
            TreeLabelAlign.bottom => y2 - label.height,
          },
        ),
      );
    }
  }

  // The silhouette of [mark] from left edge [x], in its color.
  void _paintSilhouette(Canvas canvas, TreeCladeMark mark, double x) {
    final String? svg = mark.silhouette?.svg;
    final PictureInfo? picture =
        svg == null ? null : SilhouettePictures.instance.of(svg);
    if (picture == null || picture.size.isEmpty) return;
    final double rowHeight = geometry.rowHeight;
    final Rect box = Rect.fromLTWH(
      x,
      geometry.yCenter(mark.drawTop),
      treeSilhouetteWidth(mark, rowHeight),
      (mark.drawBottom - mark.drawTop) * rowHeight,
    );
    canvas
      ..save()
      ..translate(box.left, box.top)
      ..scale(
        box.width / picture.size.width,
        box.height / picture.size.height,
      );
    // A mirrored canvas flips it once already.
    if (mark.flip != mirrored) {
      canvas
        ..translate(picture.size.width, 0)
        ..scale(-1, 1);
    }
    canvas
      ..saveLayer(
        Offset.zero & picture.size,
        Paint()
          ..colorFilter = ColorFilter.mode(Color(mark.color), BlendMode.srcIn),
      )
      ..drawPicture(picture.picture)
      ..restore()
      ..restore();
  }

  // Lines from each moved clade to where the other tree puts it, in lanes
  // at the right edge so they do not overlap, with an arrow at the target.
  void _paintArcs(Canvas canvas, Size size, double room) {
    final List<TreeArc> sorted = [...arcs]..sort(
        (a, b) => (a.fromY - a.toY).abs().compareTo((b.fromY - b.toY).abs()));
    final List<List<(double, double)>> lanes = [];
    final Paint line = Paint()
      ..color = style.conflict
      ..strokeWidth = SeguiStroke.regular
      ..style = PaintingStyle.stroke;
    final double edge = size.width - room;
    for (final TreeArc arc in sorted) {
      final double a = geometry.yCenter(arc.fromY);
      final double b = geometry.yCenter(arc.toY);
      final double lo = math.min(a, b);
      final double hi = math.max(a, b);
      int lane = lanes.indexWhere(
        (used) => used.every((span) => hi < span.$1 || lo > span.$2),
      );
      if (lane < 0) {
        lanes.add([]);
        lane = lanes.length - 1;
      }
      lanes[lane].add((lo, hi));
      final double reach = math.min(
        room - SeguiSpacing.xs,
        SeguiSpacing.md * (lane + 1),
      );
      final Path path = Path()
        ..moveTo(edge, a)
        ..cubicTo(edge + reach, a, edge + reach, b, edge, b);
      canvas.drawPath(path, line);
      final Path head = Path()
        ..moveTo(edge, b)
        ..lineTo(edge + SeguiSpacing.sm, b - SeguiSpacing.xs)
        ..lineTo(edge + SeguiSpacing.sm, b + SeguiSpacing.xs)
        ..close();
      canvas.drawPath(head, Paint()..color = style.conflict);
    }
  }

  // Paints text at [at], turned back to read left to right on a mirrored
  // canvas.
  void _paintText(Canvas canvas, TextPainter painter, Offset at) {
    if (!mirrored) {
      painter.paint(canvas, at);
      return;
    }
    final double center = at.dx + painter.width / 2;
    canvas
      ..save()
      ..translate(center, 0)
      ..scale(-1, 1)
      ..translate(-center, 0);
    painter.paint(canvas, at);
    canvas.restore();
  }

  // A bar of a round length about a fifth of the view wide, with its
  // length, at the bottom left of the view.
  void _paintScaleBar(Canvas canvas, double top) {
    final TreeScaleMap scale = geometry.scale;
    if (scale.width <= 0 || scale.max <= scale.min) return;
    final double perPixel = (scale.max - scale.min) / scale.width;
    final double length =
        viewStyle.scaleBarLength ?? niceStep(perPixel * viewportWidth / 5);
    final double pixels = length / perPixel;
    final int decimals = viewStyle.axisDecimals ?? treeLengthDecimals(length);
    final TextPainter label = _text(
      treeScaleBarText(length, decimals, viewStyle.axisUnit),
      style.valueStyle.copyWith(color: style.branch),
    );
    final double left = scaleBarLeft(
      viewLeft: horizontal.shownOffset,
      viewWidth: viewportWidth,
      pixels: pixels,
      label: label.size,
      style: viewStyle,
    );
    // At the top, the bar takes the reserved room above the first row.
    final double space = geometry.topSpace;
    final ({double lineY, Offset label}) at = scaleBarLayout(
      left: left,
      bottom: viewStyle.scaleBarTop
          ? top + space - SeguiSpacing.sm + SeguiSpacing.md
          : top + viewportHeight,
      pixels: pixels,
      label: label.size,
      position: viewStyle.scaleBarLabel,
    );
    final double y = at.lineY;
    final Paint line = Paint()
      ..color = style.branch
      ..strokeWidth = viewStyle.branchWidth;
    canvas.drawLine(Offset(left, y), Offset(left + pixels, y), line);
    if (viewStyle.scaleBarEnds) {
      const double end = scaleBarEnd;
      canvas
        ..drawLine(Offset(left, y - end), Offset(left, y + end), line)
        ..drawLine(
          Offset(left + pixels, y - end),
          Offset(left + pixels, y + end),
          line,
        );
    }
    _paintText(canvas, label, at.label);
  }

  // Paints [span] centered on [y] from [x], cut to end by [right]; returns
  // where it ends.
  double _label(
    Canvas canvas,
    InlineSpan span,
    double x,
    double y,
    double right,
    bool isMatch,
  ) {
    if (x >= right) return x;
    final TextPainter painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: right - x);
    final Offset at = Offset(x, y - painter.height / 2);
    if (isMatch) {
      canvas.drawRect(
        (at & painter.size).inflate(SeguiSpacing.xxs),
        Paint()..color = style.match,
      );
    }
    _paintText(canvas, painter, at);
    return x + painter.width;
  }

  // Short dashes from [from] to [to] at [y].
  // Right end of [names] as drawn, or of the tips without names. Widths
  // are measured once per painter.
  double _namesEnd(List<TreeNameTip> names) {
    double end = double.negativeInfinity;
    for (final TreeNameTip name in names) {
      end = math.max(
        end,
        treeTipNameEnd(
          controller: controller,
          geometry: geometry,
          viewStyle: viewStyle,
          labelStyle: style.labelStyle,
          measure: _spanWidth,
          x: name.x,
          label: name.label,
          isFolded: name.isFolded,
          foldHeight: name.foldHeight,
          tips: name.tips,
          y: name.y,
          places: _places,
        ),
      );
    }
    if (!end.isFinite) return geometry.scale.toPixel(controller.tipX);
    return end + SeguiSpacing.xs;
  }

  final Map<InlineSpan, double> _widths = {};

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

  TextPainter _text(
    String text,
    TextStyle textStyle, {
    double maxWidth = double.infinity,
  }) {
    return TextPainter(
      text: TextSpan(text: text, style: textStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
  }

  @override
  bool shouldRepaint(TreePainter oldDelegate) => true;
}

/// Top and bottom in rows of what [mark] draws beside the names.
(double, double) treeMarkEdges(TreeCladeMark mark) =>
    mark.style == TreeMarkStyle.silhouette
        ? (mark.drawTop, mark.drawBottom)
        : (mark.topY - 0.5, mark.bottomY + 0.5);

/// Whether two spans of rows overlap.
bool treeSpansOverlap((double, double) a, (double, double) b) =>
    a.$1 < b.$2 - 1e-9 && b.$1 < a.$2 - 1e-9;

/// Where tip names start with silhouettes between them and the tips, as
/// figures place them: past the silhouettes on their rows. Aligned names
/// keep one column, so all of them move.
class TreeNamePlaces {
  const TreeNamePlaces._(this.silhouettes, this._ends, this.column);

  factory TreeNamePlaces.of(
    List<TreeCladeMark> marks, {
    required TreeGeometry geometry,
    required TreeViewController controller,
    required TreeViewStyle viewStyle,
  }) {
    final TreeScaleMap scale = geometry.scale;
    double? column = viewStyle.alignTips && viewStyle.showTipNames
        ? scale.toPixel(controller.tipX) + SeguiSpacing.xs
        : null;
    final List<TreeCladeMark> before = [
      for (final TreeCladeMark mark in marks)
        if (mark.style == TreeMarkStyle.silhouette &&
            mark.side == TreeSilhouetteSide.before)
          mark,
    ]..sort((a, b) => a.column.compareTo(b.column));
    final List<(TreeCladeMark, double)> placed = [];
    final List<double> ends = [];
    for (final TreeCladeMark mark in before) {
      double x = column ?? 0;
      for (final TreeNameTip tip in mark.nameTips) {
        final double wedge = tip.isFolded
            ? treeFoldWidth(tip.foldHeight, geometry.rowHeight)
            : 0;
        x = math.max(x, scale.toPixel(tip.x) + wedge + SeguiSpacing.xs);
      }
      for (int i = 0; i < placed.length; i++) {
        final TreeCladeMark lower = placed[i].$1;
        if (treeSpansOverlap(
          (lower.topY - 0.5, lower.bottomY + 0.5),
          (mark.topY - 0.5, mark.bottomY + 0.5),
        )) {
          x = math.max(x, ends[i]);
        }
      }
      placed.add((mark, x));
      ends.add(
        x + treeSilhouetteWidth(mark, geometry.rowHeight) + SeguiSpacing.xs,
      );
    }
    if (column != null) column = ends.fold(column, math.max);
    return TreeNamePlaces._(placed, ends, column);
  }

  /// Silhouettes before the names, with their left edges.
  final List<(TreeCladeMark, double)> silhouettes;
  final List<double> _ends;

  /// Where aligned names start, or null when names follow their tips.
  final double? column;

  bool _covers(TreeCladeMark mark, double y) =>
      mark.topY <= y && y <= mark.bottomY;

  /// Where the name at height [y] in rows starts past silhouettes, or null
  /// without one there.
  double? start(double y) {
    double? end;
    for (int i = 0; i < silhouettes.length; i++) {
      if (_covers(silhouettes[i].$1, y)) {
        end = math.max(end ?? 0, column ?? _ends[i]);
      }
    }
    return end;
  }

  /// Left edge of the first silhouette at height [y] in rows, if any.
  double? silhouetteAt(double y) {
    double? left;
    for (final (TreeCladeMark mark, double x) in silhouettes) {
      if (_covers(mark, y)) left = math.min(left ?? x, x);
    }
    return left;
  }
}

/// Width of the triangle of a folded clade [height] rows high, in a tree with
/// rows [rowHeight] high. Figures use the same shape.
double treeFoldWidth(double height, double rowHeight) =>
    (height * 0.5).clamp(0.5, 1.5) * rowHeight;

/// Right end, in canvas pixels, of the name of a tip at position [x]
/// across as [TreePainter] draws it, or of the tip itself without names.
/// [measure] gives the width of a name. Selected names draw [isBold];
/// [values] follow the name; and the name and values are cut at [right].
/// [places] move the name at height [y] in rows past silhouettes.
double treeTipNameEnd({
  required TreeViewController controller,
  required TreeGeometry geometry,
  required TreeViewStyle viewStyle,
  required TextStyle labelStyle,
  required double Function(InlineSpan span) measure,
  required double x,
  required String label,
  required bool isFolded,
  double foldHeight = 0,
  required int tips,
  bool isBold = false,
  String? values,
  TextStyle? valueStyle,
  double right = double.infinity,
  double y = 0,
  TreeNamePlaces? places,
}) {
  final TreeScaleMap scale = geometry.scale;
  final double? pushed = places?.start(y);
  double start = scale.toPixel(x);
  if (!viewStyle.showTipNames) return pushed ?? start;
  start += SeguiSpacing.xs;
  final TextStyle style =
      isBold ? labelStyle.copyWith(fontWeight: FontWeight.bold) : labelStyle;
  final InlineSpan span;
  if (isFolded) {
    start += treeFoldWidth(foldHeight, geometry.rowHeight);
    final String count = '$tips tips';
    span = TextSpan(
      text: label.isEmpty ? count : '$label · $count',
      style: style,
    );
  } else {
    // Aligned names start after the farthest tip.
    if (viewStyle.alignTips) {
      start = math.max(
        start,
        places?.column ?? scale.toPixel(controller.tipX) + SeguiSpacing.xs,
      );
    }
    span = tipTextSpan(controller.source.tipSpans(label), style);
  }
  if (pushed != null) start = pushed;
  if (start >= right) return start;
  final double nameEnd = math.min(start + measure(span), right);
  // Folded clades draw no values.
  if (isFolded || values == null || values.isEmpty || valueStyle == null) {
    return nameEnd;
  }
  final double valueX = nameEnd + SeguiSpacing.md;
  if (valueX >= right) return nameEnd;
  return math.min(
    valueX + measure(TextSpan(text: values, style: valueStyle)),
    right,
  );
}

/// Dotted line from [from] to [to], such as a leader to an aligned name.
void paintDottedLine(Canvas canvas, Offset from, Offset to, Paint paint) {
  const double dash = 2;
  const double gap = 3;
  final Offset delta = to - from;
  final double length = delta.distance;
  if (length <= 0) return;
  final Offset unit = delta / length;
  for (double d = 0; d < length; d += dash + gap) {
    canvas.drawLine(
      from + unit * d,
      from + unit * math.min(d + dash, length),
      paint,
    );
  }
}
