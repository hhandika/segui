//! Open tree files for the tree viewer.
//!
//! The tree stays in Rust. The viewer asks for the rows in view, so large
//! trees never cross the bridge whole. Layout is done by SEGUL's `TreeView`,
//! shared with the `segul view tree` terminal viewer; this module adapts it
//! to the bridge.
//!
//! Nodes are passed to Dart as their index in the tree.

use std::path::Path;

use flutter_rust_bridge::frb;
use segul_core::core::tree::view::{
    annotation_keys, count_trees, read_tree_at, AnnotationLayer, BranchLengthLayer, LayerValue,
    Segment, SupportLayer, TreeLayer, TreeScale, TreeView,
};
use segul_core::parser::tree::{NodeId, Rootedness, TreeFmt};

/// Shape of an open tree.
pub struct TreeSummary {
    pub tips: u32,
    /// Rows in the current layout: one per tip or folded clade.
    pub rows: u32,
    pub has_lengths: bool,
    /// `rooted`, `unrooted`, or `unknown`, as the file marks it.
    pub rootedness: String,
    /// Tree name from the file, if any.
    pub name: Option<String>,
    /// Whether the tree is an Extended Newick network.
    pub is_network: bool,
    /// Layer names: support, branch lengths, then annotation keys.
    pub layers: Vec<String>,
    /// Smallest and largest distance from the root along branch lengths.
    pub length_min: f64,
    pub length_max: f64,
    /// Deepest node level, the width of the cladogram.
    pub cladogram_max: f64,
}

/// Horizontal branch on `row` from the parent (`from`) to the node (`to`).
pub struct TreeBranch {
    pub node: u32,
    pub row: u32,
    pub from: f64,
    pub to: f64,
    pub is_root: bool,
}

/// Vertical line joining the children of `node`, from its first child's
/// row to its last child's row. Rows may lie outside the page.
pub struct TreeConnector {
    pub node: u32,
    pub x: f64,
    pub top: u32,
    pub bottom: u32,
}

/// A tip or folded clade and its row.
pub struct TreeRowItem {
    pub row: u32,
    pub node: u32,
    pub x: f64,
    pub label: String,
    pub is_folded: bool,
    /// Tips in the clade; 1 for a tip.
    pub tips: u32,
}

/// Layer text and branch color of a node in a page.
pub struct TreeNodeMark {
    pub node: u32,
    /// Values of the shown layers, joined by slashes.
    pub text: Option<String>,
    /// Branch color position from 0 to 1.
    pub color: Option<f64>,
}

/// Layer whose numbers color the branches, with its value range.
pub struct TreeColorBy {
    pub layer: u32,
    pub min: f64,
    pub max: f64,
}

/// Everything needed to draw rows `first..first + count`.
pub struct TreeRowPage {
    pub first: u32,
    pub count: u32,
    pub branches: Vec<TreeBranch>,
    pub connectors: Vec<TreeConnector>,
    pub items: Vec<TreeRowItem>,
    pub marks: Vec<TreeNodeMark>,
}

/// A layer value of a node.
pub struct TreeLayerValue {
    pub name: String,
    pub value: String,
}

/// Details of one node, for the status bar and navigation.
pub struct TreeNodeInfo {
    pub node: u32,
    pub label: Option<String>,
    pub is_leaf: bool,
    pub is_root: bool,
    pub is_folded: bool,
    pub tips: u32,
    /// Row of the node, or none inside a folded clade.
    pub row: Option<u32>,
    pub parent: Option<u32>,
    pub first_child: Option<u32>,
    /// Extended Newick hybrid tag, such as `#H1`.
    pub hybrid: Option<String>,
    pub values: Vec<TreeLayerValue>,
}

/// An internal node named in the file.
pub struct TreeClade {
    pub node: u32,
    pub name: String,
    pub tips: u32,
}

/// An open tree. Rows are laid out on request.
#[frb(opaque)]
pub struct TreeHandle {
    view: TreeView,
    layers: Vec<Box<dyn TreeLayer>>,
}

impl TreeHandle {
    /// Opens tree `index` (zero-based) of a Newick, NEXUS, PhyloXML, or
    /// NeXML file, detecting the format from the contents.
    pub fn open(path: String, index: u32) -> anyhow::Result<TreeHandle> {
        let tree = read_tree_at(Path::new(&path), TreeFmt::Auto, index as usize)?;
        if tree.is_empty() {
            anyhow::bail!("Failed finding a tree in {path}");
        }
        let mut layers: Vec<Box<dyn TreeLayer>> =
            vec![Box::new(SupportLayer), Box::new(BranchLengthLayer)];
        for key in annotation_keys(&tree) {
            layers.push(Box::new(AnnotationLayer::new(&key)));
        }
        Ok(TreeHandle {
            view: TreeView::new(tree),
            layers,
        })
    }

    #[frb(sync)]
    pub fn summary(&self) -> TreeSummary {
        let view = &self.view;
        let (length_min, length_max) = view.x_range(TreeScale::Length);
        let rootedness = match view.rootedness() {
            Rootedness::Rooted => "rooted",
            Rootedness::Unrooted => "unrooted",
            Rootedness::Unknown => "unknown",
        };
        TreeSummary {
            tips: to_u32(view.tip_count()),
            rows: to_u32(view.row_count()),
            has_lengths: view.has_lengths(),
            rootedness: rootedness.to_string(),
            name: view.tree().metadata.name.clone(),
            is_network: view.tree().is_network(),
            layers: self.layers.iter().map(|l| l.name().to_string()).collect(),
            length_min,
            length_max,
            cladogram_max: view.x_range(TreeScale::Cladogram).1,
        }
    }

    /// Rows in the current layout.
    #[frb(sync)]
    pub fn row_count(&self) -> u32 {
        to_u32(self.view.row_count())
    }

    /// Branches, connectors, tips, and layer marks crossing rows
    /// `first..first + count`. `layers` lists the shown layers in order.
    pub fn rows(
        &self,
        first: u32,
        count: u32,
        cladogram: bool,
        layers: Vec<u32>,
        color: Option<TreeColorBy>,
    ) -> TreeRowPage {
        let view = &self.view;
        let tree = view.tree();
        let scale = to_scale(cladogram);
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
                    from,
                    to,
                } => {
                    if let Some(mark) = self.mark(node, &layers, color.as_ref()) {
                        page.marks.push(mark);
                    }
                    page.branches.push(TreeBranch {
                        node: to_u32(node.index()),
                        row: to_u32(row),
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
                } => page.connectors.push(TreeConnector {
                    node: to_u32(node.index()),
                    x,
                    top: to_u32(top),
                    bottom: to_u32(bottom),
                }),
            }
        }
        let end = (first as usize + count as usize).min(view.row_count());
        for row in (first as usize)..end {
            let node = view.row_node(row);
            page.items.push(TreeRowItem {
                row: to_u32(row),
                node: to_u32(node.index()),
                x: view.x(node, scale),
                label: view.label(node).unwrap_or_default().to_string(),
                is_folded: view.is_folded(node),
                tips: to_u32(view.tips_below(node)),
            });
        }
        page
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

    /// Folds or unfolds the clade of `node`. Returns whether anything changed.
    #[frb(sync)]
    pub fn toggle_fold(&mut self, node: u32) -> bool {
        match self.node(node) {
            Some(id) => self.view.toggle_fold(id),
            None => false,
        }
    }

    #[frb(sync)]
    pub fn unfold_all(&mut self) {
        self.view.unfold_all();
    }

    /// Unfolds the clades hiding `node` and returns its row.
    #[frb(sync)]
    pub fn reveal(&mut self, node: u32) -> Option<u32> {
        let id = self.node(node)?;
        self.view.reveal(id);
        self.view.row_of(id).map(to_u32)
    }

    /// Tip or folded clade on `row`.
    #[frb(sync)]
    pub fn row_node(&self, row: u32) -> Option<u32> {
        ((row as usize) < self.view.row_count())
            .then(|| to_u32(self.view.row_node(row as usize).index()))
    }

    #[frb(sync)]
    pub fn node_info(&self, node: u32) -> Option<TreeNodeInfo> {
        let id = self.node(node)?;
        let view = &self.view;
        let tree = view.tree();
        let values = self
            .layers
            .iter()
            .filter_map(|l| {
                l.value(tree, id).map(|v| TreeLayerValue {
                    name: l.name().to_string(),
                    value: v.to_string(),
                })
            })
            .collect();
        Some(TreeNodeInfo {
            node,
            label: view.label(id).map(str::to_string),
            is_leaf: tree.is_leaf(id),
            is_root: tree.is_root(id),
            is_folded: view.is_folded(id),
            tips: to_u32(view.tips_below(id)),
            row: view.row_of(id).map(to_u32),
            parent: tree.parent(id).map(|p| to_u32(p.index())),
            first_child: tree.first_child(id).map(|c| to_u32(c.index())),
            hybrid: tree.hybrid_info(id).map(|h| h.tag.clone()),
            values,
        })
    }

    /// Mean tip distance from the root for `bins` runs of rows, from 0 to 1.
    pub fn overview(&self, bins: u32, cladogram: bool) -> Vec<f64> {
        self.view.overview(bins as usize, to_scale(cladogram))
    }

    /// Tips whose names contain `query`, ignoring case, in row order.
    pub fn find_tips(&self, query: String) -> Vec<u32> {
        self.view
            .find_tips(&query)
            .into_iter()
            .map(|id| to_u32(id.index()))
            .collect()
    }

    /// Internal nodes with a name that is not a number.
    pub fn named_clades(&self) -> Vec<TreeClade> {
        self.view
            .named_clades()
            .into_iter()
            .map(|id| TreeClade {
                node: to_u32(id.index()),
                name: self.view.label(id).unwrap_or_default().to_string(),
                tips: to_u32(self.view.tips_below(id)),
            })
            .collect()
    }

    /// The subtree of `node` in Newick format.
    pub fn subtree_newick(&self, node: u32) -> Option<String> {
        self.node(node).map(|id| self.view.subtree_newick(id))
    }

    fn node(&self, node: u32) -> Option<NodeId> {
        self.view.tree().node_id(node as usize)
    }

    fn mark(
        &self,
        id: NodeId,
        layers: &[u32],
        color: Option<&TreeColorBy>,
    ) -> Option<TreeNodeMark> {
        let tree = self.view.tree();
        let values: Vec<String> = layers
            .iter()
            .filter_map(|&i| self.layers.get(i as usize))
            .filter_map(|l| l.value(tree, id))
            .map(|v| v.to_string())
            .collect();
        let text = (!values.is_empty()).then(|| values.join("/"));
        let color =
            color.and_then(
                |c| match self.layers.get(c.layer as usize)?.value(tree, id)? {
                    LayerValue::Number(v) if c.max > c.min => Some((v - c.min) / (c.max - c.min)),
                    LayerValue::Number(_) => Some(1.0),
                    LayerValue::Text(_) => None,
                },
            );
        (text.is_some() || color.is_some()).then(|| TreeNodeMark {
            node: to_u32(id.index()),
            text,
            color,
        })
    }
}

/// Trees in a file, counted without building them.
pub fn count_tree_file(path: String) -> anyhow::Result<u32> {
    Ok(to_u32(count_trees(Path::new(&path), TreeFmt::Auto)?))
}

fn to_scale(cladogram: bool) -> TreeScale {
    if cladogram {
        TreeScale::Cladogram
    } else {
        TreeScale::Length
    }
}

// Dart receives 32-bit counts; larger values are capped rather than wrapped.
fn to_u32(value: usize) -> u32 {
    u32::try_from(value).unwrap_or(u32::MAX)
}

#[cfg(test)]
mod test {
    use super::*;

    fn fixture(name: &str) -> String {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests")
            .join("trees")
            .join(name)
            .to_string_lossy()
            .into_owned()
    }

    #[test]
    fn test_open_and_rows() {
        let handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let summary = handle.summary();
        assert_eq!(summary.tips, 5);
        assert_eq!(summary.rows, 5);
        assert!(summary.has_lengths);
        assert_eq!(summary.layers, ["Support", "Lengths"]);
        assert!((summary.length_max - 0.9).abs() < 1e-9);

        let page = handle.rows(0, 5, false, vec![0], None);
        assert_eq!(page.items.len(), 5);
        assert_eq!(page.items[0].label, "Taxon_A");
        // Every node has a branch: five tips, two clades, and the root.
        assert_eq!(page.branches.len(), 8);
        assert!(page.branches.iter().any(|b| b.is_root));
        let texts: Vec<&str> = page
            .marks
            .iter()
            .filter_map(|m| m.text.as_deref())
            .collect();
        assert_eq!(texts.len(), 2);
        assert!(texts.contains(&"98"));
    }

    #[test]
    fn test_fold_and_navigate() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let tip = handle.row_node(0).unwrap();
        let info = handle.node_info(tip).unwrap();
        assert!(info.is_leaf);
        assert_eq!(info.values[0].name, "Lengths");
        let clade = info.parent.unwrap();
        assert!(handle.toggle_fold(clade));
        assert_eq!(handle.row_count(), 4);
        assert!(handle.node_info(clade).unwrap().is_folded);
        assert_eq!(handle.node_info(tip).unwrap().row, None);
        assert_eq!(handle.reveal(tip), Some(0));
        assert!(!handle.toggle_fold(999));
        handle.toggle_fold(clade);
        handle.unfold_all();
        assert_eq!(handle.row_count(), 5);
        assert_eq!(
            handle.subtree_newick(clade).as_deref(),
            Some("(Taxon_A:0.12,Taxon_B:0.34)98;")
        );
    }

    #[test]
    fn test_find_color_and_count() {
        let handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        assert_eq!(handle.find_tips(String::from("taxon_d")).len(), 1);
        let range = handle
            .layer_range(0)
            .expect("Failed finding support values");
        assert_eq!((range.min, range.max), (85.0, 98.0));
        let page = handle.rows(0, 5, true, Vec::new(), Some(range));
        assert!(page.marks.iter().any(|m| m.color == Some(1.0)));
        assert!(handle.named_clades().is_empty());
        assert_eq!(handle.overview(5, true).len(), 5);
        assert_eq!(count_tree_file(fixture("simple_trees.nex")).unwrap(), 2);
        assert!(TreeHandle::open(fixture("simple.nwk"), 1).is_err());
    }
}
