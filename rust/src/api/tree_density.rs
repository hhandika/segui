//! Density trees for the tree viewer: the trees of one file drawn over each
//! other on shared tip rows.
//!
//! Layout is done by SEGUL's `density_layout`. Points cross the bridge as
//! flat lists, so the viewer draws thousands of trees in a few calls.

use std::path::Path;

use flutter_rust_bridge::frb;
use segul_core::core::tree::density::{
    density_layout, DensityAlign, DensityLayout, DensityOptions, DensityOrder, DensityTree,
};
use segul_core::core::tree::summary::{BurninSpec, TreeSubsample};
use segul_core::parser::tree::TreeFmt;

/// Where density trees line up across.
pub enum TreeDensityAlign {
    /// Tips for time trees, the root for others.
    Auto,
    Tips,
    Root,
}

/// Which tree sets the tip order.
pub enum TreeDensityOrder {
    /// The first tree with the most common topology.
    TopTopology,
    FirstTree,
    /// The most common topology with clades flipped to cross fewer lines.
    FewerCrossings,
}

/// What a density tree holds.
pub struct TreeDensitySummary {
    /// Trees in the file.
    pub total_trees: u32,
    /// Trees left out as burn-in.
    pub burnin_trees: u32,
    /// Trees drawn.
    pub kept_trees: u32,
    /// Largest position across.
    pub x_max: f64,
    /// Whether trees are dated.
    pub is_time: bool,
    /// Whether tips line up on the right.
    pub is_tip_aligned: bool,
    /// Share of drawn trees with each topology, most common first.
    pub topologies: Vec<f64>,
    /// Tip names, one per row from the top.
    pub tips: Vec<String>,
}

/// The trees of a file placed on shared tip rows.
#[frb(opaque)]
pub struct TreeDensityHandle {
    layout: DensityLayout,
}

impl TreeDensityHandle {
    /// Reads the trees in `path`, leaving out the first `burnin_percent`
    /// percent and keeping at most `max_trees` (0 keeps every tree).
    pub fn open(
        path: String,
        burnin_percent: f64,
        max_trees: u32,
        align: TreeDensityAlign,
        order: TreeDensityOrder,
    ) -> anyhow::Result<TreeDensityHandle> {
        let options = DensityOptions {
            burnin: BurninSpec::Fraction((burnin_percent / 100.0).clamp(0.0, 0.99)),
            subsample: TreeSubsample::None,
            max_trees: if max_trees == 0 {
                usize::MAX
            } else {
                max_trees as usize
            },
            align: match align {
                TreeDensityAlign::Auto => DensityAlign::Auto,
                TreeDensityAlign::Tips => DensityAlign::Tips,
                TreeDensityAlign::Root => DensityAlign::Root,
            },
            order: match order {
                TreeDensityOrder::TopTopology => DensityOrder::TopTopology,
                TreeDensityOrder::FirstTree => DensityOrder::FirstTree,
                TreeDensityOrder::FewerCrossings => DensityOrder::FewerCrossings,
            },
        };
        let layout = density_layout(Path::new(&path), TreeFmt::Auto, &options)?;
        Ok(Self { layout })
    }

    #[frb(sync)]
    pub fn summary(&self) -> TreeDensitySummary {
        let layout = &self.layout;
        TreeDensitySummary {
            total_trees: to_u32(layout.total_trees),
            burnin_trees: to_u32(layout.burnin_trees),
            kept_trees: to_u32(layout.trees.len()),
            x_max: layout.x_max,
            is_time: layout.is_time,
            is_tip_aligned: layout.is_tip_aligned,
            topologies: layout.topologies.clone(),
            tips: layout.tips.clone(),
        }
    }

    /// Positions of every tree's nodes as across, row pairs, tree after
    /// tree.
    #[frb(sync)]
    pub fn points(&self) -> Vec<f32> {
        flat_points(&self.layout.trees)
    }

    /// Point index of each node's parent within its tree, or -1 for roots.
    #[frb(sync)]
    pub fn parents(&self) -> Vec<i32> {
        flat_parents(&self.layout.trees)
    }

    /// Where each tree starts in the nodes, with the node count last.
    #[frb(sync)]
    pub fn tree_offsets(&self) -> Vec<u32> {
        let mut offsets = Vec::with_capacity(self.layout.trees.len() + 1);
        let mut start = 0;
        for tree in &self.layout.trees {
            offsets.push(to_u32(start));
            start += tree.points.len();
        }
        offsets.push(to_u32(start));
        offsets
    }

    /// Topology rank of each tree: 0 for the most common.
    #[frb(sync)]
    pub fn topology_ranks(&self) -> Vec<u32> {
        self.layout
            .trees
            .iter()
            .map(|t| to_u32(t.topology))
            .collect()
    }

    /// Positions of the summary tree's nodes, as in [`Self::points`].
    #[frb(sync)]
    pub fn summary_points(&self) -> Vec<f32> {
        flat_points(std::slice::from_ref(&self.layout.summary))
    }

    #[frb(sync)]
    pub fn summary_parents(&self) -> Vec<i32> {
        flat_parents(std::slice::from_ref(&self.layout.summary))
    }

    /// Position in the file of the first drawn tree with topology `rank`.
    #[frb(sync)]
    pub fn first_tree_of(&self, rank: u32) -> Option<u32> {
        self.layout
            .trees
            .iter()
            .find(|t| t.topology == rank as usize)
            .map(|t| to_u32(t.index))
    }
}

fn flat_points(trees: &[DensityTree]) -> Vec<f32> {
    trees
        .iter()
        .flat_map(|t| t.points.iter().flat_map(|&(x, y)| [x, y]))
        .collect()
}

fn flat_parents(trees: &[DensityTree]) -> Vec<i32> {
    trees
        .iter()
        .flat_map(|t| t.parents.iter().map(|&p| i32::try_from(p).unwrap_or(-1)))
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

    #[test]
    fn test_density_flat_lists() {
        let handle = TreeDensityHandle::open(
            fixture("posterior_beast.trees"),
            20.0,
            0,
            TreeDensityAlign::Auto,
            TreeDensityOrder::TopTopology,
        )
        .expect("Failed opening density tree");
        let summary = handle.summary();
        assert_eq!(summary.total_trees, 10);
        assert_eq!(summary.burnin_trees, 2);
        assert_eq!(summary.kept_trees, 8);
        assert_eq!(summary.tips.len(), 4);
        let offsets = handle.tree_offsets();
        assert_eq!(offsets.len(), 9);
        let nodes = *offsets.last().expect("Failed reading offsets") as usize;
        assert_eq!(handle.points().len(), nodes * 2);
        assert_eq!(handle.parents().len(), nodes);
        assert_eq!(handle.parents()[0], -1);
        assert_eq!(handle.topology_ranks().len(), 8);
        assert_eq!(handle.first_tree_of(0), Some(2));
        assert_eq!(handle.summary_points().len(), 14);
    }

    #[test]
    fn test_density_needs_same_tips() {
        let result = TreeDensityHandle::open(
            fixture("gene_trees_partial.nwk"),
            0.0,
            100,
            TreeDensityAlign::Auto,
            TreeDensityOrder::FirstTree,
        );
        assert!(result.is_err());
    }
}
