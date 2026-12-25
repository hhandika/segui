//! Compare two open trees for the tree viewer: lines between linked tips,
//! clades the trees group differently, and where moved clades sit in the
//! other tree.
//!
//! The comparison is done by SEGUL's `compare` module, shared with
//! `segul view tree --compare`. Nodes are passed to Dart as their index in
//! each tree, as in `tree_view`.

use std::collections::HashMap;
use std::path::{Path, PathBuf};

use anyhow::Context;
use flutter_rust_bridge::frb;
use segul_core::color::Rgb;
use segul_core::core::tree::compare::{
    count_crossings, links_under, matching_node, untangle, visible_y, CladeStatus, LinkStatus,
    Side, TipAssociation, TipLink, TreeComparison,
};
use segul_core::core::tree::tanglegram::{TanglegramLink, TanglegramScene};
use segul_core::parser::tree::{NodeId, Tree};
use segul_core::plot::typst::recipe::RecipeSource;
use serde::{Deserialize, Serialize};

use super::figure::{
    export_tanglegram_scene, tanglegram_scene_size, ExportCancel, FigureOptions, FigureSize,
    TreeFigureSettings,
};
use super::figure_compose::cached_sha256;
use super::tree_view::{TreeFigureRows, TreeHandle, TreeSourceSettings};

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

/// Whether a tip link joins tips the two trees place alike.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeLinkStatus {
    Shared,
    /// A tip sits in a clade that moved in the other tree.
    Moved,
}

/// A line between linked tips, drawn in `color` (`0xAARRGGBB`) or the
/// figure's line color, and `width` times as wide as other lines.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct TreeLinkPaint {
    pub left: u32,
    pub right: u32,
    pub color: Option<u32>,
    pub width: Option<f64>,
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
    /// Whether each link joins tips in moved clades, in link order.
    pub link_status: Vec<TreeLinkStatus>,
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
        link_status: comparison
            .link_status(left.view().tree(), right.view().tree())
            .into_iter()
            .map(|s| match s {
                LinkStatus::Shared => TreeLinkStatus::Shared,
                LinkStatus::Moved => TreeLinkStatus::Moved,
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

/// Node of `to` to root on with the branch above `node` of `from`, so both
/// trees share a root, or none when no branch of `to` splits off the same
/// linked tips. `from_is_left` says which side `from` is in `links`.
#[frb(sync)]
pub fn matching_root(
    from: &TreeHandle,
    to: &TreeHandle,
    links: Vec<TreeTipLink>,
    from_is_left: bool,
    node: u32,
) -> Option<u32> {
    let (left, right) = if from_is_left { (from, to) } else { (to, from) };
    let links = to_links(left.view().tree(), right.view().tree(), &links);
    let side = if from_is_left {
        Side::Left
    } else {
        Side::Right
    };
    let id = from.view().tree().node_id(node as usize)?;
    matching_node(from.view().tree(), to.view().tree(), &links, side, id)
        .map(|found| to_u32(found.index()))
}

/// Indexes into `links` of the links whose tip in `handle` is `node` or
/// below it. `is_left` says which side `handle` is in `links`.
#[frb(sync)]
pub fn links_below(
    handle: &TreeHandle,
    links: Vec<TreeTipLink>,
    is_left: bool,
    node: u32,
) -> Vec<u32> {
    let tree = handle.view().tree();
    let Some(id) = tree.node_id(node as usize) else {
        return Vec::new();
    };
    let side = if is_left { Side::Left } else { Side::Right };
    // Only this tree's side is read, so the other side may be any node.
    let links: Vec<TipLink> = links
        .iter()
        .filter_map(|l| {
            let tip = tree.node_id(if is_left { l.left } else { l.right } as usize)?;
            Some(TipLink {
                left: tip,
                right: tip,
            })
        })
        .collect();
    links_under(tree, &links, side, id)
        .into_iter()
        .map(to_u32)
        .collect()
}

/// Exports both trees as shown, with lines between linked tips, as a
/// figure at `path`. Each tree is drawn with its own rows, as
/// [`TreeHandle::export_figure`] draws one. With `export_id`,
/// [`crate::api::figure::cancel_figure_export`] stops it.
#[allow(clippy::too_many_arguments)]
pub fn export_tanglegram(
    left: &TreeHandle,
    right: &TreeHandle,
    left_rows: TreeFigureRows,
    right_rows: TreeFigureRows,
    links: Vec<TreeLinkPaint>,
    path: String,
    settings: TreeFigureSettings,
    options: FigureOptions,
    export_id: Option<u32>,
) -> anyhow::Result<()> {
    let cancel = ExportCancel::new(export_id);
    let scene = tanglegram_scene(left, right, left_rows, right_rows, &links);
    export_tanglegram_scene(&scene, settings, &options, Path::new(&path), &cancel)
}

/// Size of the figure [`export_tanglegram`] draws, sized to its content.
pub fn tanglegram_size(
    left: &TreeHandle,
    right: &TreeHandle,
    left_rows: TreeFigureRows,
    right_rows: TreeFigureRows,
    links: Vec<TreeLinkPaint>,
    settings: TreeFigureSettings,
) -> anyhow::Result<FigureSize> {
    let scene = tanglegram_scene(left, right, left_rows, right_rows, &links);
    tanglegram_scene_size(&scene, settings)
}

/// Both trees and their lines as shown, as a figure source in JSON for the
/// figure composer. The arguments match [`export_tanglegram`], with the
/// options the trees were compared with, to compare them again.
#[allow(clippy::too_many_arguments)]
pub fn tanglegram_figure_source(
    left: &TreeHandle,
    right: &TreeHandle,
    left_rows: TreeFigureRows,
    right_rows: TreeFigureRows,
    links: Vec<TreeLinkPaint>,
    settings: TreeFigureSettings,
    options: TreeCompareOptions,
) -> anyhow::Result<String> {
    let left_path = left.path();
    let right_path = right.path();
    let name = |path: &Path| {
        path.file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_default()
    };
    let tip = |handle: &TreeHandle, node: u32| {
        let tree = handle.view().tree();
        let id = tree.node_id(node as usize)?;
        tree.label(id).map(|label| handle.saved_name(label))
    };
    let state = TanglegramSourceSettings {
        left: left.source_settings(left_rows, settings.clone()),
        right: right.source_settings(right_rows, settings),
        // Kept beside the left tree's folder, so the pair moves together.
        right_path: left_path
            .parent()
            .and_then(|dir| right_path.strip_prefix(dir).ok())
            .map_or_else(|| right_path.to_path_buf(), Path::to_path_buf),
        right_sha256: cached_sha256(right_path).ok(),
        links: links
            .iter()
            .filter_map(|l| {
                Some(TanglegramSourceLink {
                    left: tip(left, l.left)?,
                    right: tip(right, l.right)?,
                    color: l.color.map(Rgb::from_argb),
                    width: l.width,
                })
            })
            .collect(),
        association_path: options.association_path.map(PathBuf::from),
        untangle: options.untangle,
    };
    let mut source = RecipeSource::new(TANGLEGRAM_SOURCE, left_path);
    source.sha256 = cached_sha256(left_path).ok();
    source.name = Some(format!("{} · {}", name(left_path), name(right_path)));
    source.settings = serde_json::to_value(&state)?;
    Ok(serde_json::to_string(&source)?)
}

/// Figure source kind of a tanglegram.
pub(crate) const TANGLEGRAM_SOURCE: &str = "tanglegram";

/// Settings of a tanglegram figure source, whose path is the left tree.
#[frb(ignore)]
#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct TanglegramSourceSettings {
    pub left: TreeSourceSettings,
    pub right: TreeSourceSettings,
    /// The right tree file, relative to the left tree's folder when inside
    /// it.
    pub right_path: PathBuf,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub right_sha256: Option<String>,
    pub links: Vec<TanglegramSourceLink>,
    /// The table that linked the tips; none links tips with the same name.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub association_path: Option<PathBuf>,
    /// Whether the trees were untangled.
    #[serde(default = "default_untangle")]
    pub untangle: bool,
}

// Trees are untangled unless turned off.
fn default_untangle() -> bool {
    true
}

/// A line between tips, named as in their files.
#[frb(ignore)]
#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct TanglegramSourceLink {
    pub left: String,
    pub right: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub color: Option<Rgb>,
    /// Times the width of other lines; none is 1.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub width: Option<f64>,
}

impl TanglegramSourceSettings {
    /// The right tree file of a tanglegram whose left tree is `left_path`.
    pub(crate) fn right_path(&self, left_path: &Path) -> PathBuf {
        match left_path.parent() {
            Some(dir) if self.right_path.is_relative() => dir.join(&self.right_path),
            _ => self.right_path.clone(),
        }
    }

    /// Opens both trees, sets them up as recorded, and lays out the lines.
    pub(crate) fn scene(&self, left_path: &Path) -> anyhow::Result<TanglegramScene> {
        let right_path = self.right_path(left_path);
        if !right_path.is_file() {
            anyhow::bail!("Failed finding {}", right_path.display());
        }
        let left = TreeHandle::from_figure_settings(left_path, &self.left)
            .context("Failed opening the left tree")?;
        let right = TreeHandle::from_figure_settings(&right_path, &self.right)
            .context("Failed opening the right tree")?;
        let left_tips = tip_ids(left.view().tree());
        let right_tips = tip_ids(right.view().tree());
        let links = self
            .links
            .iter()
            .filter_map(|l| {
                Some(TanglegramLink {
                    left_y: visible_y(left.view(), *left_tips.get(l.left.as_str())?),
                    right_y: visible_y(right.view(), *right_tips.get(l.right.as_str())?),
                    color: l.color,
                    width: l.width,
                })
            })
            .collect();
        Ok(TanglegramScene {
            left: left.scene(self.left.rows.clone()),
            right: right.scene(self.right.rows.clone()),
            links,
        })
    }
}

// Tips by name; the first of repeated names wins.
fn tip_ids(tree: &Tree) -> HashMap<&str, NodeId> {
    let mut ids = HashMap::new();
    for id in tree.leaves() {
        if let Some(name) = tree.label(id) {
            ids.entry(name).or_insert(id);
        }
    }
    ids
}

fn tanglegram_scene(
    left: &TreeHandle,
    right: &TreeHandle,
    left_rows: TreeFigureRows,
    right_rows: TreeFigureRows,
    links: &[TreeLinkPaint],
) -> TanglegramScene {
    let y = |handle: &TreeHandle, node: u32| {
        let view = handle.view();
        view.tree()
            .node_id(node as usize)
            .map(|id| visible_y(view, id))
    };
    TanglegramScene {
        left: left.scene(left_rows),
        right: right.scene(right_rows),
        links: links
            .iter()
            .filter_map(|l| {
                Some(TanglegramLink {
                    left_y: y(left, l.left)?,
                    right_y: y(right, l.right)?,
                    color: l.color.map(Rgb::from_argb),
                    width: l.width,
                })
            })
            .collect(),
    }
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

    fn node_named(handle: &TreeHandle, name: &str) -> u32 {
        let tree = handle.view().tree();
        let id = tree
            .leaves()
            .find(|&id| tree.label(id) == Some(name))
            .unwrap();
        to_u32(id.index())
    }

    #[test]
    fn test_link_status_and_links_below() {
        let mut left = TreeHandle::open(fixture("compare_left.nwk"), 0).unwrap();
        let mut right = TreeHandle::open(fixture("compare_right.nwk"), 0).unwrap();
        let data = compare_trees(&mut left, &mut right, options(None, false)).unwrap();
        assert_eq!(data.link_status.len(), data.links.len());
        let moved = data
            .link_status
            .iter()
            .filter(|s| **s == TreeLinkStatus::Moved)
            .count();
        assert_eq!(moved, 1);
        let a = node_named(&left, "A");
        let parent = left
            .view()
            .tree()
            .parent(left.view().tree().node_id(a as usize).unwrap())
            .unwrap();
        let below = links_below(&left, data.links.clone(), true, to_u32(parent.index()));
        assert_eq!(below.len(), 2);
    }

    #[test]
    fn test_matching_root() {
        let mut left = TreeHandle::open(fixture("compare_left.nwk"), 0).unwrap();
        let mut right = TreeHandle::open(fixture("compare_right.nwk"), 0).unwrap();
        let data = compare_trees(&mut left, &mut right, options(None, false)).unwrap();
        let c = node_named(&left, "C");
        let found = matching_root(&left, &right, data.links.clone(), true, c).unwrap();
        assert_eq!(found, node_named(&right, "C"));
        let back = matching_root(&right, &left, data.links.clone(), false, found).unwrap();
        assert_eq!(back, c);
    }

    #[test]
    fn test_export_tanglegram_typst() {
        let mut left = TreeHandle::open(fixture("compare_left.nwk"), 0).unwrap();
        let mut right = TreeHandle::open(fixture("compare_right.nwk"), 0).unwrap();
        let data = compare_trees(&mut left, &mut right, options(None, true)).unwrap();
        let links: Vec<TreeLinkPaint> = data
            .links
            .iter()
            .map(|l| TreeLinkPaint {
                left: l.left,
                right: l.right,
                color: Some(0xFFD95F02),
                width: Some(3.0),
            })
            .collect();
        let dir = std::env::temp_dir().join(format!("segui-tangle-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("tangle.typ");
        export_tanglegram(
            &left,
            &right,
            rows(),
            rows(),
            links,
            path.to_string_lossy().into_owned(),
            figure_settings(),
            FigureOptions {
                format: crate::api::figure::FigureFormat::Typst,
                theme: crate::api::figure::FigureTheme::Light,
                background: None,
                width_mm: None,
                is_archival: false,
                png_scale: 2.0,
            },
            None,
        )
        .unwrap();
        let source = std::fs::read_to_string(&path).unwrap();
        std::fs::remove_dir_all(&dir).ok();
        assert_eq!(source.matches("curve(").count(), 6);
    }

    #[test]
    fn test_source_keeps_line_widths() {
        let mut left = TreeHandle::open(fixture("compare_left.nwk"), 0).unwrap();
        let mut right = TreeHandle::open(fixture("compare_right.nwk"), 0).unwrap();
        let data = compare_trees(&mut left, &mut right, options(None, true)).unwrap();
        let links: Vec<TreeLinkPaint> = data
            .links
            .iter()
            .enumerate()
            .map(|(i, l)| TreeLinkPaint {
                left: l.left,
                right: l.right,
                color: None,
                width: (i == 0).then_some(4.0),
            })
            .collect();
        let json = tanglegram_figure_source(
            &left,
            &right,
            rows(),
            rows(),
            links,
            figure_settings(),
            options(None, true),
        )
        .unwrap();
        // Lines of the usual width leave it out, as older recipes do.
        assert_eq!(json.matches("\"width\":4.0").count(), 1);
        let source: RecipeSource = serde_json::from_str(&json).unwrap();
        let state: TanglegramSourceSettings = serde_json::from_value(source.settings).unwrap();
        let scene = state
            .scene(Path::new(&fixture("compare_left.nwk")))
            .unwrap();
        assert_eq!(scene.links.len(), 6);
        assert_eq!(scene.links[0].width, Some(4.0));
        assert!(scene.links[1..].iter().all(|l| l.width.is_none()));
    }

    fn rows() -> TreeFigureRows {
        TreeFigureRows {
            scale: crate::api::tree_view::TreeLayoutScale::Lengths,
            layers: vec![0],
            color: None,
            bar_layer: None,
            decimals: None,
        }
    }

    fn figure_settings() -> TreeFigureSettings {
        TreeFigureSettings {
            title: None,
            row_height: 20.0,
            branch_width: 1.5,
            tip_font_size: 12.0,
            show_tip_names: true,
            bold_tips: false,
            align_tips: false,
            show_node_labels: true,
            axis: crate::api::figure::TreeFigureAxis::ScaleBar,
            grid: false,
            scale_bar_length: None,
            scale_bar_align: crate::api::figure::TreeFigureScaleBarAlign::default(),
            axis_unit: String::new(),
            axis_label: None,
            axis_decimals: None,
            colormap: None,
            bar_color: None,
            bar_opacity: 0.3,
            bar_thickness: 0.4,
            legend: None,
            timescale: None,
            open_angle: None,
        }
    }
}
