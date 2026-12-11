//! Compare two open trees for the tree viewer: lines between linked tips,
//! clades the trees group differently, and where moved clades sit in the
//! other tree.
//!
//! The comparison is done by SEGUL's `compare` module, shared with
//! `segul view tree --compare`. Nodes are passed to Dart as their index in
//! each tree, as in `tree_view`.

use std::path::Path;

use flutter_rust_bridge::frb;
use segul_core::core::tree::compare::{
    count_crossings, untangle, visible_y, CladeStatus, Side, TipAssociation, TipLink,
    TreeComparison,
};
use segul_core::parser::tree::Tree;

use super::tree_view::TreeHandle;

/// How to compare two trees.
pub struct TreeCompareOptions {
    /// A `.csv` or `.tsv` with a header and two columns, a tip of each tree.
    /// None links tips with the same name.
    pub association_path: Option<String>,
    /// Rotate clades of both trees so lines between tips cross less.
    pub untangle: bool,
}

/// How a clade differs from the other tree.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeCladeStatus {
    /// The other tree lacks the clade but has nothing against it.
    Unresolved,
    /// The other tree groups these tips differently.
    Conflict,
}

/// A clade that differs from the other tree.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TreeNodeStatus {
    pub node: u32,
    pub status: TreeCladeStatus,
}

/// A line between a tip of the left tree and a tip of the right tree.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TreeTipLink {
    pub left: u32,
    pub right: u32,
}

/// A clade and the node it sits next to in the other tree, both in the
/// same tree.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TreeConflictArc {
    pub from: u32,
    pub to: u32,
    pub tips: u32,
}

/// How two trees compare.
#[derive(Debug, Clone)]
pub struct TreeCompareData {
    pub links: Vec<TreeTipLink>,
    /// Clades of the left tree that differ; others are shared.
    pub left_status: Vec<TreeNodeStatus>,
    pub right_status: Vec<TreeNodeStatus>,
    pub left_arcs: Vec<TreeConflictArc>,
    pub right_arcs: Vec<TreeConflictArc>,
    /// Splits found in only one tree, and in both trees together.
    pub rf: u32,
    pub rf_total: u32,
    pub crossings: u32,
    /// Groups of linked tips compared as one taxon.
    pub units: u32,
    /// Links whose names are not tips.
    pub unmatched: u32,
    pub unlinked_left: u32,
    pub unlinked_right: u32,
}

/// Compares `left` and `right`, untangling both when asked. Untangling
/// moves rows but keeps node numbers.
pub fn compare_trees(
    left: &mut TreeHandle,
    right: &mut TreeHandle,
    options: TreeCompareOptions,
) -> anyhow::Result<TreeCompareData> {
    let assoc = match &options.association_path {
        Some(path) => TipAssociation::from_file(Path::new(path))?,
        None => TipAssociation::identical(left.view().tree(), right.view().tree()),
    };
    let comparison = TreeComparison::new(left.view().tree(), right.view().tree(), &assoc)?;
    let crossings = if options.untangle {
        untangle(left.view_mut(), right.view_mut(), comparison.links())
    } else {
        count_crossings(left.view(), right.view(), comparison.links())
    };
    let (rf, rf_total) = comparison.rf();
    Ok(TreeCompareData {
        links: comparison
            .links()
            .iter()
            .map(|l| TreeTipLink {
                left: to_u32(l.left.index()),
                right: to_u32(l.right.index()),
            })
            .collect(),
        left_status: statuses(&comparison, Side::Left),
        right_status: statuses(&comparison, Side::Right),
        left_arcs: arcs(&comparison, Side::Left),
        right_arcs: arcs(&comparison, Side::Right),
        rf: to_u32(rf),
        rf_total: to_u32(rf_total),
        crossings: to_u32(crossings),
        units: to_u32(comparison.units()),
        unmatched: to_u32(comparison.unmatched()),
        unlinked_left: to_u32(comparison.unlinked(Side::Left)),
        unlinked_right: to_u32(comparison.unlinked(Side::Right)),
    })
}

/// Lines in `links` that cross, after folding or rotating either tree.
#[frb(sync)]
pub fn count_link_crossings(left: &TreeHandle, right: &TreeHandle, links: Vec<TreeTipLink>) -> u32 {
    let links = to_links(left.view().tree(), right.view().tree(), &links);
    to_u32(count_crossings(left.view(), right.view(), &links))
}

/// Height in rows of each node, or of the folded clade hiding it. Unknown
/// nodes get -1.
#[frb(sync)]
pub fn node_ys(handle: &TreeHandle, nodes: Vec<u32>) -> Vec<f64> {
    let view = handle.view();
    nodes
        .iter()
        .map(|&n| match view.tree().node_id(n as usize) {
            Some(id) => visible_y(view, id),
            None => -1.0,
        })
        .collect()
}

fn statuses(comparison: &TreeComparison, side: Side) -> Vec<TreeNodeStatus> {
    comparison
        .statuses(side)
        .iter()
        .enumerate()
        .filter_map(|(node, status)| {
            let status = match status {
                CladeStatus::Shared => return None,
                CladeStatus::Unresolved => TreeCladeStatus::Unresolved,
                CladeStatus::Conflict => TreeCladeStatus::Conflict,
            };
            Some(TreeNodeStatus {
                node: to_u32(node),
                status,
            })
        })
        .collect()
}

fn arcs(comparison: &TreeComparison, side: Side) -> Vec<TreeConflictArc> {
    comparison
        .conflict_links(side)
        .iter()
        .map(|link| TreeConflictArc {
            from: to_u32(link.from.index()),
            to: to_u32(link.to.index()),
            tips: to_u32(link.tips),
        })
        .collect()
}

fn to_links(left: &Tree, right: &Tree, links: &[TreeTipLink]) -> Vec<TipLink> {
    links
        .iter()
        .filter_map(|l| {
            Some(TipLink {
                left: left.node_id(l.left as usize)?,
                right: right.node_id(l.right as usize)?,
            })
        })
        .collect()
}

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

    fn options(association_path: Option<String>, untangle: bool) -> TreeCompareOptions {
        TreeCompareOptions {
            association_path,
            untangle,
        }
    }

    #[test]
    fn test_compare_same_names() {
        let mut left = TreeHandle::open(fixture("compare_left.nwk"), 0).unwrap();
        let mut right = TreeHandle::open(fixture("compare_right.nwk"), 0).unwrap();
        let data = compare_trees(&mut left, &mut right, options(None, false)).unwrap();
        assert_eq!(data.links.len(), 6);
        assert_eq!((data.rf, data.rf_total), (4, 6));
        assert_eq!(data.left_arcs.len(), 1);
        assert_eq!(data.right_arcs.len(), 1);
        assert!(data
            .left_status
            .iter()
            .any(|s| s.status == TreeCladeStatus::Conflict));
        let crossings = count_link_crossings(&left, &right, data.links.clone());
        assert_eq!(crossings, data.crossings);
    }

    #[test]
    fn test_compare_untangle_and_ys() {
        let mut left = TreeHandle::open(fixture("compare_left.nwk"), 0).unwrap();
        let mut right = TreeHandle::open(fixture("compare_right.nwk"), 0).unwrap();
        let before = compare_trees(&mut left, &mut right, options(None, false)).unwrap();
        let after = compare_trees(&mut left, &mut right, options(None, true)).unwrap();
        assert!(after.crossings <= before.crossings);
        let tips: Vec<u32> = after.links.iter().map(|l| l.left).collect();
        let ys = node_ys(&left, tips);
        assert!(ys.iter().all(|y| *y >= 0.0));
        assert_eq!(node_ys(&left, vec![u32::MAX]), vec![-1.0]);
    }

    #[test]
    fn test_compare_associations() {
        let mut hosts = TreeHandle::open(fixture("host_parasite_hosts.nwk"), 0).unwrap();
        let mut parasites = TreeHandle::open(fixture("host_parasite_parasites.nwk"), 0).unwrap();
        let path = Some(fixture("host_parasite.csv"));
        let data = compare_trees(&mut hosts, &mut parasites, options(path, true)).unwrap();
        assert_eq!(data.links.len(), 5);
        assert_eq!(data.units, 4);
        assert_eq!(data.unmatched, 1);
        assert_eq!(data.unlinked_left, 1);
    }

    #[test]
    fn test_compare_without_links_fails() {
        let mut left = TreeHandle::open(fixture("compare_left.nwk"), 0).unwrap();
        let mut hosts = TreeHandle::open(fixture("host_parasite_hosts.nwk"), 0).unwrap();
        assert!(compare_trees(&mut left, &mut hosts, options(None, false)).is_err());
    }
}
