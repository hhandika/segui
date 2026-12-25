//! Rows, overviews, and other parts of a tree that viewers draw.

use std::collections::HashMap;

use flutter_rust_bridge::frb;
use segul_core::core::tree::figure::{place_clade_marks, CladePlacement};
use segul_core::core::tree::overview::{overview_plot, OverviewKind};
use segul_core::core::tree::recipe::{CladeMarkKind, SilhouetteSide};
use segul_core::core::tree::shape::{shape_layout, TreeShape};
use segul_core::core::tree::view::{tip_values_vary, LayerValue, Segment};

use super::{
    to_scale, to_u32, TreeBranch, TreeColorBy, TreeConnector, TreeHandle, TreeLayerValue,
    TreeLayoutScale, TreeNameTip, TreeNodeInfo, TreeOverviewKind, TreeOverviewPlot, TreeRowItem,
    TreeRowPage, TreeShapeKind, TreeShapePoint, TreeSpan, TreeTipSpan,
};

// The name on a row, with its length and the group of names that start past
// the same silhouettes.
struct NameRow {
    row: usize,
    tip: TreeNameTip,
    len: usize,
    past: usize,
}

// Names of a tree, from the farthest tip in.
pub(super) struct NameRows(Vec<NameRow>);

impl NameRows {
    // Names on rows `top_y` to `bottom_y` that may end farthest right: a name
    // is left out when another reaches as far across and is as long. Folded
    // clades, drawn after a wedge, are always kept, and names past a
    // silhouette are only compared with names past the same ones.
    pub(super) fn frontier(&self, top_y: f64, bottom_y: f64) -> Vec<TreeNameTip> {
        let first = top_y.max(0.0).ceil() as usize;
        let last = bottom_y.max(0.0).floor() as usize;
        let mut longest: HashMap<usize, usize> = HashMap::new();
        self.0
            .iter()
            .filter(|name| (first..=last).contains(&name.row))
            .filter(|name| {
                if name.tip.is_folded {
                    return true;
                }
                let keep = longest.get(&name.past).is_none_or(|l| name.len > *l);
                if keep {
                    longest.insert(name.past, name.len);
                }
                keep
            })
            .map(|name| name.tip.clone())
            .collect()
    }
}

impl TreeHandle {
    /// `label` as shown, in italic and regular runs.
    #[frb(sync)]
    pub fn tip_spans(&self, label: String) -> Vec<TreeTipSpan> {
        self.shown_spans(&label)
            .into_iter()
            .map(|span| TreeTipSpan {
                text: span.text,
                is_italic: span.is_italic,
            })
            .collect()
    }

    /// Rows in the current layout.
    #[frb(sync)]
    pub fn row_count(&self) -> u32 {
        to_u32(self.view.row_count())
    }

    /// Branches, connectors, tips, and layer marks crossing rows
    /// `first..first + count`. `layers` lists the shown layers in order;
    /// `bar_layer` draws its intervals as node bars. Values get `decimals`
    /// digits, or picked ones when none.
    #[allow(clippy::too_many_arguments)]
    pub fn rows(
        &self,
        first: u32,
        count: u32,
        scale: TreeLayoutScale,
        layers: Vec<u32>,
        color: Option<TreeColorBy>,
        bar_layer: Option<u32>,
        decimals: Option<u32>,
    ) -> TreeRowPage {
        let decimals = decimals.map(|d| d as usize);
        let view = &self.view;
        let tree = view.tree();
        let scale = to_scale(scale);
        let segments = view.segments(first as usize, count as usize, scale);
        let mut page = TreeRowPage {
            first,
            count,
            branches: Vec::new(),
            connectors: Vec::new(),
            items: Vec::new(),
            marks: Vec::new(),
        };
        for segment in segments {
            match segment {
                Segment::Branch {
                    node,
                    row,
                    y,
                    from,
                    to,
                } => {
                    if let Some(mark) =
                        self.mark(node, &layers, color.as_ref(), bar_layer, scale, decimals)
                    {
                        page.marks.push(mark);
                    }
                    page.branches.push(TreeBranch {
                        node: to_u32(node.index()),
                        row: to_u32(row),
                        y,
                        parent_y: tree.parent(node).and_then(|p| view.y(p)),
                        from,
                        to,
                        is_root: tree.is_root(node),
                    });
                }
                Segment::Connector {
                    node,
                    x,
                    top,
                    bottom,
                    top_y,
                    bottom_y,
                } => page.connectors.push(TreeConnector {
                    node: to_u32(node.index()),
                    x,
                    top: to_u32(top),
                    bottom: to_u32(bottom),
                    top_y,
                    bottom_y,
                }),
            }
        }
        let end = (first as usize + count as usize).min(view.row_count());
        let mut last = None;
        for row in (first as usize)..end {
            let node = view.row_node(row);
            // A folded clade is on every row its tips take.
            if last.replace(node) == Some(node) {
                continue;
            }
            let fold = view.fold_span(node);
            page.items.push(TreeRowItem {
                row: to_u32(view.row_of(node).unwrap_or(row)),
                node: to_u32(node.index()),
                x: view.x(node, scale),
                label: self.shown_label(node).unwrap_or_default().to_string(),
                is_folded: view.is_folded(node),
                tips: to_u32(view.tips_below(node)),
                fold_top: fold.map(|(top, _)| top),
                fold_bottom: fold.map(|(_, bottom)| bottom),
            });
        }
        page
    }

    /// Names on every row that may end farthest right on `scale`, to find
    /// where the tree's names end.
    #[frb(sync)]
    pub fn tip_name_frontier(&self, scale: TreeLayoutScale) -> Vec<TreeNameTip> {
        let places = place_clade_marks(&self.view, to_scale(scale), &self.marks);
        self.name_rows(scale, &places)
            .frontier(f64::NEG_INFINITY, f64::INFINITY)
    }

    // Names of every row, to find which may end farthest right. `places` are
    // the marks of the tree, as silhouettes before the names move them over.
    pub(super) fn name_rows(&self, scale: TreeLayoutScale, places: &[CladePlacement]) -> NameRows {
        let view = &self.view;
        let scale = to_scale(scale);
        let rows = view.row_count();
        // Marks before the name of each row.
        let mut before: HashMap<usize, Vec<usize>> = HashMap::new();
        for place in places {
            let is_before = matches!(
                self.marks[place.index].kind,
                CladeMarkKind::Silhouette {
                    side: SilhouetteSide::Before,
                    ..
                }
            );
            if is_before {
                let (first, last) = (place.top_y.ceil(), place.bottom_y.floor());
                for row in first.max(0.0) as usize..=last.max(first).max(0.0) as usize {
                    before.entry(row).or_default().push(place.index);
                }
            }
        }
        let mut groups: HashMap<&[usize], usize> = HashMap::new();
        let mut names: Vec<NameRow> = (0..rows)
            .map(|row| (row, view.row_node(row)))
            // A folded clade is on every row its tips take.
            .filter(|&(row, node)| row == 0 || view.row_node(row - 1) != node)
            .map(|(row, node)| {
                let is_folded = view.is_folded(node);
                let raw = self.shown_label(node).unwrap_or_default();
                let label = if is_folded {
                    raw.to_string()
                } else {
                    self.tip_format.display(raw).to_string()
                };
                let len = label.chars().count();
                let past = before.get(&row).map_or(&[][..], Vec::as_slice);
                let next = groups.len();
                NameRow {
                    row,
                    len,
                    past: *groups.entry(past).or_insert(next),
                    tip: TreeNameTip {
                        x: view.x(node, scale),
                        y: view.y(node).unwrap_or_default(),
                        label,
                        is_folded,
                        tips: if is_folded {
                            to_u32(view.tips_below(node))
                        } else {
                            0
                        },
                        fold_height: view
                            .fold_span(node)
                            .map_or(0.0, |(top, bottom)| bottom - top),
                    },
                }
            })
            .collect();
        names.sort_by(|a, b| b.tip.x.total_cmp(&a.tip.x).then(b.len.cmp(&a.len)));
        NameRows(names)
    }

    /// Smallest and largest number in layer `layer`, or none without numbers.
    pub fn layer_range(&self, layer: u32) -> Option<TreeColorBy> {
        let source = self.layers.get(layer as usize)?;
        let tree = self.view.tree();
        let (mut min, mut max) = (f64::INFINITY, f64::NEG_INFINITY);
        for id in tree.preorder() {
            if let Some(LayerValue::Number(v)) = source.value(tree, id) {
                min = min.min(v);
                max = max.max(v);
            }
        }
        (min <= max).then_some(TreeColorBy { layer, min, max })
    }

    /// Positions across that the node bars of `layer` reach in `scale`.
    #[frb(sync)]
    pub fn bar_extent(&self, layer: u32, scale: TreeLayoutScale) -> Option<TreeSpan> {
        let layer = self.layers.get(layer as usize)?;
        self.view
            .interval_extent(layer.as_ref(), to_scale(scale))
            .map(|(from, to)| TreeSpan { from, to })
    }

    /// Overview `kind` in `bins` bars, with positions along `scale`.
    pub fn overview_plot(
        &self,
        kind: TreeOverviewKind,
        bins: u32,
        scale: TreeLayoutScale,
    ) -> TreeOverviewPlot {
        let (kind, scale) = (to_overview(kind), to_scale(scale));
        let plot = overview_plot(&self.view, kind, bins as usize, scale);
        TreeOverviewPlot {
            bars: plot.bars,
            second: plot.second,
            lo: plot.lo,
            hi: plot.hi,
            note: plot.note,
            y_label: plot.y_label,
            y_hi: plot.y_hi,
            y_log: plot.y_log,
            aligns: kind.aligns_with(scale),
        }
    }

    /// Every visible node placed in a whole-tree `shape`. `open_angle` in
    /// degrees sets how far a circular tree goes around. Fails for trees
    /// with too many rows; fold clades to draw them.
    pub fn shape_layout(
        &self,
        shape: TreeShapeKind,
        scale: TreeLayoutScale,
        open_angle: f64,
    ) -> anyhow::Result<Vec<TreeShapePoint>> {
        let shape = match shape {
            TreeShapeKind::Vertical => TreeShape::Vertical,
            TreeShapeKind::Circular => TreeShape::Circular,
            TreeShapeKind::Unrooted => TreeShape::Unrooted,
        };
        let layout = shape_layout(&self.view, to_scale(scale), shape, open_angle)?;
        Ok(layout
            .points
            .into_iter()
            .map(|p| TreeShapePoint {
                node: to_u32(p.node.index()),
                parent: p.parent.map(to_u32),
                x: p.x,
                y: p.y,
                angle: p.angle,
                depth: p.depth,
                arc_from: p.child_angles.map(|a| a.0),
                arc_to: p.child_angles.map(|a| a.1),
                is_leaf: p.is_leaf,
                support: self.support_class(p.node),
            })
            .collect())
    }

    /// Tip or folded clade on `row`.
    #[frb(sync)]
    pub fn row_node(&self, row: u32) -> Option<u32> {
        ((row as usize) < self.view.row_count())
            .then(|| to_u32(self.view.row_node(row as usize).index()))
    }

    /// Details of `node`, with values to `decimals` digits, or picked ones.
    #[frb(sync)]
    pub fn node_info(&self, node: u32, decimals: Option<u32>) -> Option<TreeNodeInfo> {
        let decimals = decimals.map(|d| d as usize);
        let id = self.node(node)?;
        let view = &self.view;
        let tree = view.tree();
        let values = self
            .layers
            .iter()
            .filter_map(|l| {
                l.value(tree, id).map(|v| TreeLayerValue {
                    name: l.name().to_string(),
                    value: v.format(decimals),
                })
            })
            .collect();
        Some(TreeNodeInfo {
            node,
            label: self.shown_label(id).map(str::to_string),
            is_leaf: tree.is_leaf(id),
            is_root: tree.is_root(id),
            is_folded: view.is_folded(id),
            tips: to_u32(view.tips_below(id)),
            row: view.row_of(id).map(to_u32),
            y: view.y(id),
            first_row: view.row_span(id).map(|(first, _)| to_u32(first)),
            last_row: view.row_span(id).map(|(_, last)| to_u32(last)),
            parent: tree.parent(id).map(|p| to_u32(p.index())),
            first_child: tree.first_child(id).map(|c| to_u32(c.index())),
            hybrid: tree.hybrid_info(id).map(|h| h.tag.clone()),
            values,
        })
    }

    /// Mean tip distance from the root for `bins` runs of rows, from 0 to 1.
    pub fn overview(&self, bins: u32, scale: TreeLayoutScale) -> Vec<f64> {
        self.view.overview(bins as usize, to_scale(scale))
    }

    // Layers with intervals anywhere in the tree.
    pub(super) fn bar_layers(&self) -> Vec<u32> {
        let tree = self.view.tree();
        (0..self.layers.len())
            .filter(|&i| {
                tree.preorder()
                    .any(|id| matches!(self.layers[i].value(tree, id), Some(LayerValue::Range(..))))
            })
            .map(to_u32)
            .collect()
    }

    pub(super) fn refresh_tip_varies(&mut self) {
        let tree = self.view.tree();
        self.tip_varies = self
            .layers
            .iter()
            .map(|layer| tip_values_vary(layer.as_ref(), tree))
            .collect();
    }
}

pub(super) fn to_overview(kind: TreeOverviewKind) -> OverviewKind {
    match kind {
        TreeOverviewKind::Profile => OverviewKind::Profile,
        TreeOverviewKind::Lineages => OverviewKind::Lineages,
        TreeOverviewKind::TipDepths => OverviewKind::TipDepths,
        TreeOverviewKind::BranchLengths => OverviewKind::BranchLengths,
        TreeOverviewKind::Support => OverviewKind::Support,
        TreeOverviewKind::NodeAges => OverviewKind::NodeAges,
    }
}

pub(super) fn from_overview(kind: OverviewKind) -> TreeOverviewKind {
    match kind {
        OverviewKind::Profile => TreeOverviewKind::Profile,
        OverviewKind::Lineages => TreeOverviewKind::Lineages,
        OverviewKind::TipDepths => TreeOverviewKind::TipDepths,
        OverviewKind::BranchLengths => TreeOverviewKind::BranchLengths,
        OverviewKind::Support => TreeOverviewKind::Support,
        OverviewKind::NodeAges => TreeOverviewKind::NodeAges,
    }
}

#[cfg(test)]
mod test {
    use super::super::test::fixture;
    use super::super::*;

    #[test]
    fn test_tip_name_frontier() {
        let handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let names = handle.tip_name_frontier(TreeLayoutScale::Lengths);
        assert!(!names.is_empty());
        // The farthest tip leads, and each name after it is longer.
        for pair in names.windows(2) {
            assert!(pair[0].x >= pair[1].x);
            assert!(pair[0].label.chars().count() < pair[1].label.chars().count());
        }
        let longest = handle.summary().longest_tip;
        // Of names as long, only the farthest is kept.
        let len = longest.chars().count();
        assert!(names.iter().any(|n| n.label.chars().count() == len));
    }

    #[test]
    fn test_open_and_rows() {
        let handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let summary = handle.summary();
        assert_eq!(summary.tips, 5);
        assert_eq!(summary.rows, 5);
        assert!(summary.has_lengths);
        assert_eq!(summary.layers, ["Support", "Lengths"]);
        assert_eq!(summary.longest_tip.len(), "Taxon_A".len());
        assert!((summary.length_max - 0.9).abs() < 1e-9);

        let page = handle.rows(0, 5, TreeLayoutScale::Lengths, vec![0], None, None, None);
        assert_eq!(page.items.len(), 5);
        assert_eq!(page.items[0].label, "Taxon_A");
        // Every node has a branch: five tips, two clades, and the root.
        assert_eq!(page.branches.len(), 8);
        assert!(page.branches.iter().any(|b| b.is_root));
        // The clade of A and B sits between their rows.
        let clade = handle
            .node_info(page.items[0].node, None)
            .unwrap()
            .parent
            .unwrap();
        assert_eq!(handle.node_info(clade, None).unwrap().y, Some(0.5));
        let texts: Vec<&str> = page
            .marks
            .iter()
            .filter_map(|m| m.text.as_deref())
            .collect();
        assert_eq!(texts.len(), 2);
        assert!(texts.contains(&"98"));
    }

    #[test]
    fn test_heights_bars_and_tip_values() {
        let handle = TreeHandle::open(fixture("time_tree.nwk"), 0).expect("Failed opening tree");
        let summary = handle.summary();
        assert!(summary.has_heights);
        assert_eq!(summary.height_top, 3.0);
        let hpd = summary
            .layers
            .iter()
            .position(|l| l == "height_95%_HPD")
            .unwrap() as u32;
        let height = summary.layers.iter().position(|l| l == "height").unwrap() as u32;
        assert_eq!(summary.bar_layers, [hpd]);
        let page = handle.rows(
            0,
            3,
            TreeLayoutScale::Heights,
            vec![height],
            None,
            Some(hpd),
            None,
        );
        let clade = handle
            .node_info(page.items[0].node, None)
            .unwrap()
            .parent
            .unwrap();
        let mark = page.marks.iter().find(|m| m.node == clade).unwrap();
        // Ages 0.8 to 1.4 sit 1.6 to 2.2 from the root at age 3.
        assert!((mark.bar_from.unwrap() - 1.6).abs() < 1e-9);
        assert!((mark.bar_to.unwrap() - 2.2).abs() < 1e-9);
        // Every tip is at height 0, so tips get no height label.
        let tip = page.items[0].node;
        assert!(page.marks.iter().all(|m| m.node != tip || m.text.is_none()));
    }

    #[test]
    fn test_value_decimals() {
        let handle = TreeHandle::open(fixture("time_tree.nwk"), 0).expect("Failed opening tree");
        let layers = handle.summary().layers;
        let hpd = layers.iter().position(|l| l == "height_95%_HPD").unwrap() as u32;
        let page = handle.rows(
            0,
            3,
            TreeLayoutScale::Heights,
            vec![hpd],
            None,
            None,
            Some(2),
        );
        let texts: Vec<&str> = page
            .marks
            .iter()
            .filter_map(|m| m.text.as_deref())
            .collect();
        assert!(texts.contains(&"{0.80,1.40}"));
        let clade = handle
            .node_info(page.items[0].node, None)
            .unwrap()
            .parent
            .unwrap();
        let info = handle.node_info(clade, Some(1)).unwrap();
        assert!(info.values.iter().any(|v| v.value == "{0.8,1.4}"));
    }

    #[test]
    fn test_ladder_extent_plots_and_shapes() {
        let mut handle =
            TreeHandle::open(fixture("time_tree.nwk"), 0).expect("Failed opening tree");
        let summary = handle.summary();
        assert!(summary.overviews.len() >= 5);
        let hpd = summary
            .layers
            .iter()
            .position(|l| l == "height_95%_HPD")
            .unwrap() as u32;
        let span = handle.bar_extent(hpd, TreeLayoutScale::Heights).unwrap();
        // The root's HPD reaches age 3.6, left of the root at 0.
        assert!((span.from - -0.6).abs() < 1e-9);

        let first = handle.row_node(0).unwrap();
        // The clade of A and B comes first in the file; C is smaller.
        handle.ladderize(TreeLadder::SmallerFirst);
        assert_ne!(handle.row_node(0), Some(first));
        handle.ladderize(TreeLadder::FileOrder);
        assert_eq!(handle.row_node(0), Some(first));
        // Nothing to restore, so this gives the root.
        let root = handle.restore_root();
        assert!(handle.rotate(root));
        assert_ne!(handle.row_node(0), Some(first));
        assert!(!handle.rotate(first));
        handle.ladderize(TreeLadder::FileOrder);
        assert_eq!(handle.row_node(0), Some(first));

        let plot = handle.overview_plot(TreeOverviewKind::NodeAges, 8, TreeLayoutScale::Heights);
        assert_eq!(plot.bars.len(), 8);
        assert!(plot.aligns);
        assert_eq!((plot.lo, plot.hi), (0.0, 3.0));

        let fan = handle
            .shape_layout(TreeShapeKind::Circular, TreeLayoutScale::Heights, 180.0)
            .unwrap();
        assert_eq!(fan.len(), 5);
        assert!(fan[0].parent.is_none() && fan[0].arc_from.is_some());
    }
}
