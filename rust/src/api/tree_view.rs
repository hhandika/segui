//! Open tree files for the tree viewer.
//!
//! The tree stays in Rust. The viewer asks for the rows in view, so large
//! trees never cross the bridge whole. Layout is done by SEGUL's `TreeView`,
//! shared with the `segul view tree` terminal viewer; this module adapts it
//! to the bridge.
//!
//! Nodes are passed to Dart as their index in the tree.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use flutter_rust_bridge::frb;
use segul_core::core::tree::collapse::CollapseRule;
use segul_core::core::tree::overview::overview_kinds;
use segul_core::core::tree::recipe::{CladeMark, TreeViewState};
use segul_core::core::tree::support::SupportClassifier;
use segul_core::core::tree::tip_group::TipGroupRule;
use segul_core::core::tree::tip_label::{ItalicRule, TipFormat, TipRename};
use segul_core::core::tree::view::{
    annotation_keys, count_trees, support_layers, AnnotationLayer, BranchLengthLayer, Ladder,
    TreeLayer, TreeScale, TreeView,
};
use segul_core::parser::tree::{NodeId, Rootedness, Tree, TreeFmt, TreeOutputFmt};
use serde::{Deserialize, Serialize};

use crate::api::figure::TreeFigureSettings;
use crate::api::silhouette::FigureSilhouette;
use crate::api::tree_load::{source_format, TreeLoadProgress};

mod figure;
mod groups;
mod marks;
mod rows;
mod save;
mod support;

use rows::from_overview;
use support::has_support;

/// How the viewer places nodes across.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TreeLayoutScale {
    /// Distance from the root along branch lengths.
    Lengths,
    /// Node ages from `height` annotations, such as BEAST time trees.
    Heights,
    /// Equal steps per node, with tips aligned on the right.
    Cladogram,
}

/// File formats the viewer saves trees in.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeSaveFormat {
    Newick,
    ExtendedNewick,
    Nexus,
    PhyloXml,
    NeXml,
}

impl TreeSaveFormat {
    fn output(self) -> TreeOutputFmt {
        match self {
            Self::Newick => TreeOutputFmt::Newick,
            Self::ExtendedNewick => TreeOutputFmt::ExtendedNewick,
            Self::Nexus => TreeOutputFmt::Nexus,
            Self::PhyloXml => TreeOutputFmt::PhyloXml,
            Self::NeXml => TreeOutputFmt::NeXml,
        }
    }

    fn from_source(fmt: TreeFmt) -> Self {
        match fmt {
            TreeFmt::ExtendedNewick => Self::ExtendedNewick,
            TreeFmt::Nexus => Self::Nexus,
            TreeFmt::PhyloXml => Self::PhyloXml,
            TreeFmt::NeXml => Self::NeXml,
            TreeFmt::Newick | TreeFmt::Auto => Self::Newick,
        }
    }

    // File extensions of the format, without the dot or `.gz`.
    fn extensions(self) -> &'static [&'static str] {
        match self {
            Self::Newick => &[
                "nwk", "newick", "tre", "tree", "treefile", "contree", "trees",
            ],
            Self::ExtendedNewick => &["enwk", "nwk", "newick", "tre", "tree"],
            Self::Nexus => &["nex", "nexus", "nxs", "trees", "tre"],
            Self::PhyloXml => &["phyloxml", "xml"],
            Self::NeXml => &["nexml", "xml"],
        }
    }
}

/// Order of sister clades.
pub enum TreeLadder {
    /// As in the file.
    FileOrder,
    /// Larger clades first.
    LargerFirst,
    /// Smaller clades first.
    SmallerFirst,
}

/// What the overview plots.
pub enum TreeOverviewKind {
    /// Mean tip depth along the rows.
    Profile,
    /// Lineages through time, on a log scale.
    Lineages,
    /// Density of tip distances from the root.
    TipDepths,
    /// Histogram of branch lengths.
    BranchLengths,
    /// Histogram of support values.
    Support,
    /// Density of node ages in time trees.
    NodeAges,
}

/// An overview ready to draw: bar heights from 0 to 1 over `lo..hi`.
pub struct TreeOverviewPlot {
    pub bars: Vec<f64>,
    /// Internal branches for branch lengths, on the same scale; empty
    /// otherwise.
    pub second: Vec<f64>,
    pub lo: f64,
    pub hi: f64,
    pub note: String,
    /// What the bars measure, for the y-axis; empty for the profile.
    pub y_label: String,
    /// Value at the top of the bars.
    pub y_hi: f64,
    /// Bars are on a log scale.
    pub y_log: bool,
    /// `lo..hi` are the tree's positions, so the plot lines up with it.
    pub aligns: bool,
}

/// Cutoffs that sort node support into strong and weak.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TreeSupportPreset {
    /// Standard bootstrap: strong at 70 or more, weak at 50 or more.
    Bootstrap,
    /// Ultrafast bootstrap: strong at 95 or more, weak at 70 or more.
    UfBoot,
    /// Posterior probabilities: strong at 0.95 or more, weak at 0.5 or more.
    Posterior,
    /// IQ-TREE `SH-aLRT/UFboot` labels: strong when both pass, weak when one
    /// does.
    AlrtUfBoot,
    /// Custom weak and strong cutoffs, on the tree's own scale.
    Custom,
}

/// Support class of an internal node, drawn as a filled (strong) or open
/// (weak) symbol.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeSupportClass {
    Strong,
    Weak,
}

/// Support symbol settings of an open tree, for controls and the legend.
pub struct TreeSupportInfo {
    /// Whether any internal node has a support value.
    pub has_support: bool,
    /// Whether support values are between 0 and 1.
    pub is_fraction: bool,
    /// Weak and strong cutoffs on the tree's scale, to start custom ones.
    pub weak: f64,
    pub strong: f64,
    /// Ranges for the legend, such as `≥70` and `50–70`. The weak one is
    /// empty when no value falls in it.
    pub strong_text: String,
    pub weak_text: String,
    /// Short name of the cutoffs, such as `UFboot`.
    pub label: String,
    /// Names of the values in labels such as IQ-TREE `82.1/99`; one name
    /// for single values.
    pub parts: Vec<String>,
    /// Index and name of the value the cutoffs read, such as `UFboot`.
    pub part_index: u32,
    pub part_name: String,
}

/// A whole-tree shape.
pub enum TreeShapeKind {
    /// Root at the top, tips along the bottom.
    Vertical,
    /// Root in the middle, tips around a circle or fan.
    Circular,
    /// Equal-angle layout without a root direction.
    Unrooted,
}

/// A node placed in a whole-tree shape, in tree units.
pub struct TreeShapePoint {
    pub node: u32,
    /// Index of the parent point; none for the root.
    pub parent: Option<u32>,
    pub x: f64,
    pub y: f64,
    /// Direction in radians, of the tip (circular) or branch (unrooted).
    pub angle: f64,
    /// Distance from the root, the radius in circular trees.
    pub depth: f64,
    /// Angles of the first and last child, which an arc joins, in circular
    /// trees.
    pub arc_from: Option<f64>,
    pub arc_to: Option<f64>,
    /// A tip or folded clade.
    pub is_leaf: bool,
    /// Support class when symbols are on.
    pub support: Option<TreeSupportClass>,
}

/// Positions across that node bars reach.
pub struct TreeSpan {
    pub from: f64,
    pub to: f64,
}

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
    /// Leading layers holding support: one, or one per value in labels such
    /// as IQ-TREE `82.1/99`.
    pub support_layers: u32,
    /// Smallest and largest distance from the root along branch lengths.
    pub length_min: f64,
    pub length_max: f64,
    /// Deepest node level, the width of the cladogram.
    pub cladogram_max: f64,
    /// Whether the viewer rooted the tree somewhere other than the file.
    pub is_rerooted: bool,
    /// Tip name with the most characters, for sizing the name column.
    pub longest_tip: String,
    /// Whether every internal node has a `height`, for the Heights scale.
    pub has_heights: bool,
    /// Root age in the Heights scale, for reading ages off the axis.
    pub height_top: f64,
    /// Layers with intervals, such as 95% HPDs, that can draw node bars.
    pub bar_layers: Vec<u32>,
    /// Overview plots the tree has data for.
    pub overviews: Vec<TreeOverviewKind>,
    /// Weak branches collapsed into polytomies.
    pub collapsed: u32,
    /// Cutoff weak branches are collapsed below, on the tree's scale.
    pub collapse_cutoff: Option<f64>,
}

/// Horizontal branch on `row` from the parent (`from`) to the node (`to`).
pub struct TreeBranch {
    pub node: u32,
    pub row: u32,
    /// Exact height in rows: internal nodes sit midway between their first
    /// and last child, so they may fall between rows.
    pub y: f64,
    /// Exact height of the parent in rows, for slanted and curved branches;
    /// none for the root.
    pub parent_y: Option<f64>,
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
    /// Exact heights of the first and last child, in rows.
    pub top_y: f64,
    pub bottom_y: f64,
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
    /// Heights in rows between which a folded clade is drawn: those of its
    /// first and last child.
    pub fold_top: Option<f64>,
    pub fold_bottom: Option<f64>,
}

/// Layer text and branch color of a node in a page.
pub struct TreeNodeMark {
    pub node: u32,
    /// Values of the shown layers, joined by slashes.
    pub text: Option<String>,
    /// Branch color position from 0 to 1.
    pub color: Option<f64>,
    /// Node bar span across, in scale units, such as a 95% HPD.
    pub bar_from: Option<f64>,
    pub bar_to: Option<f64>,
    /// Support class when symbols are on.
    pub support: Option<TreeSupportClass>,
}

/// Layer whose numbers color the branches, with its value range.
#[derive(Debug, Clone, Serialize, Deserialize)]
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

/// Which rows, layers, and marks a figure draws, as in [`TreeHandle::rows`].
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TreeFigureRows {
    pub scale: TreeLayoutScale,
    pub layers: Vec<u32>,
    pub color: Option<TreeColorBy>,
    pub bar_layer: Option<u32>,
    pub decimals: Option<u32>,
}

/// What [`TreeHandle::restore_figure`] brought back for the viewer to show.
pub struct TreeRestoredView {
    /// Support below which branches are collapsed.
    pub collapse: Option<f64>,
    /// Rows and layers as drawn, or none when support is read elsewhere.
    pub rows: Option<TreeFigureRows>,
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
    /// Exact height of the node in rows, or none inside a folded clade.
    pub y: Option<f64>,
    pub parent: Option<u32>,
    pub first_child: Option<u32>,
    /// Extended Newick hybrid tag, such as `#H1`.
    pub hybrid: Option<String>,
    pub values: Vec<TreeLayerValue>,
    /// First and last row its tips take, or none inside a folded clade.
    pub first_row: Option<u32>,
    pub last_row: Option<u32>,
}

/// An internal node named in the file.
pub struct TreeClade {
    pub node: u32,
    pub name: String,
    pub tips: u32,
}

/// Which part of tip names is italic.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TreeItalicRule {
    Off,
    /// A leading genus and species, such as *Rattus rattus*.
    GenusSpecies,
    /// Genus, species, and subspecies.
    WithSubspecies,
    /// The first `italic_words` words.
    FirstWords,
    /// Text matching `italic_pattern`.
    Pattern,
}

/// How tip names are shown. The tree keeps its names.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TreeTipFormat {
    /// Text or regex to find; empty leaves names as they are.
    pub find: String,
    /// Replacement, with `$1` style captures for a regex; empty removes.
    pub replace: String,
    pub is_regex: bool,
    /// A regex replaces every match, not only the first.
    pub is_all: bool,
    /// Shows underscores as spaces.
    pub spaces: bool,
    pub italic: TreeItalicRule,
    pub italic_words: u32,
    pub italic_pattern: String,
}

/// A run of tip name text in one style.
pub struct TreeTipSpan {
    pub text: String,
    pub is_italic: bool,
}

/// Support symbol settings as set on a [`TreeHandle`].
#[frb(ignore)]
#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub(crate) struct TreeSymbols {
    preset: TreeSupportPreset,
    weak: f64,
    strong: f64,
    part_index: Option<u32>,
}

/// How a clade mark shows its clade.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeMarkStyle {
    /// Branches of the clade in the mark color.
    Branches,
    /// A shaded box behind the clade.
    Box,
    /// A bar beside the tip names, with a label.
    Label,
    /// A silhouette beside the tip names.
    Silhouette,
}

/// Where a silhouette sits: beside the tip names, or at the marked node.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeSilhouetteSide {
    /// Between the tips and their names, which move over.
    Before,
    After,
    /// On top of the branch leading to the node, ending at the node.
    Above,
    /// Under the branch leading to the node, ending at the node.
    Below,
    /// Centered on the node.
    Node,
}

/// How far right a clade box reaches.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeBoxReach {
    /// To the clade's farthest tip.
    Tips,
    /// Past the tip names.
    Names,
}

/// Where a clade bar's label sits along the bar.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeLabelAlign {
    Top,
    Center,
    Bottom,
}

/// Which way the text of a clade label reads.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeLabelDirection {
    Horizontal,
    /// From bottom to top along the bar, when the text fits it.
    Vertical,
}

/// Which tip names a clade bar, or a box past the names, lines up after.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeMarkAlign {
    /// The longest name of the whole tree, so marks line up.
    Tree,
    /// The longest name of the marked rows.
    Clade,
}

/// A mark to add to selected clades.
#[frb]
#[derive(Debug, Clone)]
pub struct TreeMarkSpec {
    pub style: TreeMarkStyle,
    /// Color as `0xAARRGGBB`.
    pub color: u32,
    /// Text after the bar of a label.
    pub label: String,
    pub reach: TreeBoxReach,
    /// Box corner rounding, in percent of half its shorter side.
    pub radius: u8,
    pub align: TreeLabelAlign,
    pub align_to: TreeMarkAlign,
    /// Label text size in percent of the tip names.
    pub text_size: u16,
    pub bold: bool,
    pub italic: bool,
    /// Label bar width in percent of the usual bar.
    pub bar_width: u16,
    /// Shades the labeled rows from the tip names out to the label.
    pub shade: bool,
    #[frb(default = "TreeLabelDirection.horizontal")]
    pub direction: TreeLabelDirection,
    /// The drawing of a silhouette; none for other marks.
    pub silhouette: Option<FigureSilhouette>,
    #[frb(default = "TreeSilhouetteSide.after")]
    pub side: TreeSilhouetteSide,
    /// Silhouette height in percent of a row.
    #[frb(default = 200)]
    pub size: u16,
    /// Whether the silhouette faces the other side.
    #[frb(default = false)]
    pub flip: bool,
    /// Silhouette opacity in percent.
    #[frb(default = 100)]
    pub opacity: u8,
    /// Repeats the silhouette beside every marked tip, at most a row tall.
    #[frb(default = false)]
    pub each_tip: bool,
}

/// Labels for runs of neighboring tips that share the start of their
/// names, such as a species beside its vouchers.
#[derive(Debug, Clone)]
pub struct TreeGroupSpec {
    /// Words of a name the group shares.
    pub words: u32,
    /// Regex whose first capture group is the shared text; empty uses
    /// `words`.
    pub pattern: String,
    /// Shows the first word as its initial, such as `C. nigripes`.
    pub abbreviate: bool,
    /// Leaves the shared text off the tip names.
    pub hide_shared: bool,
    /// How each label looks; its text comes from the names.
    pub mark: TreeMarkSpec,
}

/// Tips grouped under labels of shared text, and how to find that text.
#[frb(ignore)]
#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct TipGroups {
    pub words: u32,
    #[serde(default)]
    pub pattern: String,
    pub hide: bool,
    /// Grouped tips, named as in the file.
    pub tips: Vec<String>,
}

/// A mark on the selected clades, with its settings, for editing.
#[derive(Debug, Clone)]
pub struct TreeMarkEntry {
    /// Index of the mark, for [`TreeHandle::update_clade_mark`].
    pub index: u32,
    pub spec: TreeMarkSpec,
    /// Number of marked tips.
    pub tips: u32,
}

/// A row's tip name as shown, to find where names end on screen.
#[derive(Debug, Clone, PartialEq)]
pub struct TreeNameTip {
    /// Position of the tip across.
    pub x: f64,
    /// Height of the tip in rows.
    pub y: f64,
    /// The tip's name; for a folded clade, its label without the count.
    pub label: String,
    pub is_folded: bool,
    /// Tips in a folded clade; zero for a tip.
    pub tips: u32,
    /// Height in rows of a folded clade as drawn; zero for a tip.
    pub fold_height: f64,
}

/// A tip, or the folded clade it is in, that a silhouette marks.
#[derive(Debug, Clone, PartialEq)]
pub struct TreeMarkTip {
    pub node: u32,
    /// Position across, and height in rows.
    pub x: f64,
    pub y: f64,
    /// Rows a folded clade reaches over; none for a tip.
    pub fold_height: Option<f64>,
}

/// A tip and its name as shown.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TreeTipName {
    pub node: u32,
    pub name: String,
}

/// A highlighted or labeled clade, placed on the rows as shown.
#[frb]
pub struct TreeCladeMark {
    /// The marked node; for a label, the common ancestor of its tips.
    pub node: u32,
    pub style: TreeMarkStyle,
    /// Text after the bar of a label; empty for highlights.
    pub label: String,
    /// Color as `0xAARRGGBB`.
    pub color: u32,
    /// Position of the marked node across.
    pub x: f64,
    /// Position of the clade's farthest tip across.
    pub tips_x: f64,
    pub reach: TreeBoxReach,
    pub radius: u8,
    pub align: TreeLabelAlign,
    pub align_to: TreeMarkAlign,
    /// Heights in rows of the clade's first and last row.
    pub top_y: f64,
    pub bottom_y: f64,
    /// Column of a label or silhouette, counted outward from the tip
    /// names. Silhouettes before the names count their own, from the tips.
    pub column: u32,
    /// Label text size in percent of the tip names.
    pub text_size: u16,
    pub bold: bool,
    pub italic: bool,
    /// Label bar width in percent of the usual bar.
    pub bar_width: u16,
    /// Shades the labeled rows from the tip names out to the label.
    pub shade: bool,
    #[frb(default = "TreeLabelDirection.horizontal")]
    pub direction: TreeLabelDirection,
    /// Position across of the leftmost marked tip, where a shade starts;
    /// the marked node's for other marks.
    pub names_x: f64,
    /// Nodes whose branches a branch highlight colors; empty for others.
    pub nodes: Vec<u32>,
    /// Names on the mark's rows that may end farthest right, for labels,
    /// boxes, and silhouettes; empty for branch highlights.
    pub name_tips: Vec<TreeNameTip>,
    /// The drawing of a silhouette; none for other marks.
    pub silhouette: Option<FigureSilhouette>,
    #[frb(default = "TreeSilhouetteSide.after")]
    pub side: TreeSilhouetteSide,
    #[frb(default = false)]
    pub flip: bool,
    /// Silhouette opacity in percent.
    #[frb(default = 100)]
    pub opacity: u8,
    /// Silhouette height in percent of a row, as asked for.
    #[frb(default = 200)]
    pub size: u16,
    /// Whether the silhouette repeats beside each of `tips`.
    #[frb(default = false)]
    pub each_tip: bool,
    /// Height of the marked node in rows.
    #[frb(default = 0.0)]
    pub node_y: f64,
    /// Tips and folded clades a silhouette marks, from the top row down;
    /// empty for other marks.
    #[frb(default = "const []")]
    pub tips: Vec<TreeMarkTip>,
    /// Width of the silhouette divided by its height.
    #[frb(default = 1.0)]
    pub ratio: f64,
    /// Edges of the silhouette in rows, where a row reaches half above and
    /// half below its height; of the first one when it repeats.
    #[frb(default = 0.0)]
    pub draw_top: f64,
    #[frb(default = 0.0)]
    pub draw_bottom: f64,
}

/// Settings of a tree figure source: how the tree is opened, shown, and
/// drawn.
#[frb(ignore)]
#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct TreeSourceSettings {
    pub tree_index: usize,
    pub view: TreeViewState,
    #[serde(default)]
    pub support_names: Vec<String>,
    #[serde(default)]
    pub tip_format: Option<TreeTipFormat>,
    #[serde(default)]
    pub symbols: Option<TreeSymbols>,
    /// Tip names edited by hand, keyed by the name in the file.
    #[serde(default)]
    pub tip_names: BTreeMap<String, String>,
    pub rows: TreeFigureRows,
    pub figure: TreeFigureSettings,
    /// Highlighted and labeled clades.
    #[serde(default)]
    pub marks: Vec<CladeMark>,
    /// Tips of the clade drawn alone; none draws the whole tree.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub clade: Option<Vec<String>>,
    /// Tips grouped under labels of their shared text.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub tip_groups: Option<TipGroups>,
}

/// The error of an invalid group pattern, such as a bad regex, or none.
#[frb(sync)]
pub fn tip_group_error(pattern: String) -> Option<String> {
    TipGroupRule::new(2, Some(&pattern))
        .err()
        .map(|e| format!("{e:#}"))
}

/// The error of an invalid tip format, such as a bad regex, or none.
#[frb(sync)]
pub fn tip_format_error(format: TreeTipFormat) -> Option<String> {
    to_tip_format(format).err().map(|e| format!("{e:#}"))
}

fn to_tip_format(format: TreeTipFormat) -> anyhow::Result<TipFormat> {
    let TreeTipFormat {
        find,
        replace,
        is_regex,
        is_all,
        spaces,
        italic,
        italic_words,
        italic_pattern,
    } = format;
    let rename = match (find.is_empty(), is_regex, replace.is_empty()) {
        (true, _, _) => TipRename::None,
        (_, true, true) => TipRename::RemoveRegex(find, is_all),
        (_, true, false) => TipRename::ReplaceRegex(find, replace, is_all),
        (_, false, true) => TipRename::Remove(find),
        (_, false, false) => TipRename::Replace(find, replace),
    };
    let italic = match italic {
        TreeItalicRule::Off => ItalicRule::Off,
        TreeItalicRule::GenusSpecies => ItalicRule::GenusSpecies,
        TreeItalicRule::WithSubspecies => ItalicRule::WithSubspecies,
        TreeItalicRule::FirstWords => ItalicRule::FirstWords(italic_words as usize),
        TreeItalicRule::Pattern if italic_pattern.is_empty() => ItalicRule::Off,
        TreeItalicRule::Pattern => ItalicRule::Pattern(italic_pattern),
    };
    TipFormat::new(rename, spaces, italic)
}

/// An open tree. Rows are laid out on request.
#[frb(opaque)]
pub struct TreeHandle {
    view: TreeView,
    layers: Vec<Box<dyn TreeLayer>>,
    // Per layer, whether tips differ; others are left off tip labels.
    tip_varies: Vec<bool>,
    tip_format: TipFormat,
    // The tip format and symbol settings as set, to record in figures.
    tip_format_input: Option<TreeTipFormat>,
    symbols_input: Option<TreeSymbols>,
    // Support cutoffs when symbols are on, and whether nodes have support.
    symbols: Option<SupportClassifier>,
    has_support: bool,
    // Names for the values in support labels; empty keeps the guess.
    support_names: Vec<String>,
    // Leading layers holding support.
    support_count: usize,
    // Tip names edited by hand, keyed by the name in the file.
    tip_names: HashMap<String, String>,
    // Edited names the file holds since the tree was saved over it.
    saved_names: Mutex<HashMap<String, String>>,
    // Highlighted and labeled clades, named by their tips.
    marks: Vec<CladeMark>,
    // Tips grouped under labels of shared text, the rule that finds it,
    // and the shown names of grouped tips still under a label.
    tip_groups: Option<TipGroups>,
    group_rule: Option<TipGroupRule>,
    grouped_labels: HashSet<String>,
    // Where the tree came from, to save it back.
    path: PathBuf,
    index: usize,
    source_fmt: TreeSaveFormat,
    is_gzip: bool,
}

impl TreeHandle {
    /// Opens tree `index` (zero-based) of a Newick, NEXUS, PhyloXML, or
    /// NeXML file, detecting the format from the contents.
    pub fn open(path: String, index: u32) -> anyhow::Result<TreeHandle> {
        Self::open_with_progress(path, index, &TreeLoadProgress::new())
    }

    /// Opens tree `index` like [`TreeHandle::open`], reporting to
    /// `progress` as the file is read and the tree laid out.
    pub fn open_with_progress(
        path: String,
        index: u32,
        progress: &TreeLoadProgress,
    ) -> anyhow::Result<TreeHandle> {
        let tree = progress.read_tree(Path::new(&path), index as usize)?;
        progress.start_building();
        if tree.is_empty() {
            anyhow::bail!("Failed finding a tree in {path}");
        }
        let (fmt, is_gzip) = source_format(Path::new(&path))?;
        // Plain Newick with hybrid tags is Extended Newick.
        let source_fmt = match TreeSaveFormat::from_source(fmt) {
            TreeSaveFormat::Newick if tree.is_network() => TreeSaveFormat::ExtendedNewick,
            other => other,
        };
        let (layers, support_count) = tree_layers(&tree, None);
        let has_support = has_support(&tree);
        let mut view = TreeView::new(tree);
        // Folding a clade moves nothing else in the tree.
        view.set_keeps_folded_rows(true);
        let mut handle = TreeHandle {
            view,
            layers,
            tip_varies: Vec::new(),
            tip_format: TipFormat::default(),
            tip_format_input: None,
            symbols_input: None,
            symbols: None,
            has_support,
            support_names: Vec::new(),
            support_count,
            tip_names: HashMap::new(),
            saved_names: Mutex::new(HashMap::new()),
            marks: Vec::new(),
            tip_groups: None,
            group_rule: None,
            grouped_labels: HashSet::new(),
            path: PathBuf::from(&path),
            index: index as usize,
            source_fmt,
            is_gzip,
        };
        handle.refresh_tip_varies();
        Ok(handle)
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
            support_layers: to_u32(self.support_count),
            length_min,
            length_max,
            cladogram_max: view.x_range(TreeScale::Cladogram).1,
            is_rerooted: view.is_rerooted(),
            has_heights: view.has_heights(),
            height_top: view.age_at(0.0),
            bar_layers: self.bar_layers(),
            overviews: overview_kinds(view)
                .into_iter()
                .map(from_overview)
                .collect(),
            longest_tip: view
                .tree()
                .leaves()
                .filter_map(|id| self.shown_label(id))
                .map(|label| self.tip_format.display(label))
                .max_by_key(|name| name.chars().count())
                .unwrap_or_default()
                .into_owned(),
            collapsed: to_u32(view.collapsed_count()),
            collapse_cutoff: view.collapse_rule().map(|rule| rule.cutoff()),
        }
    }

    /// Shows tip names with `format`. Fails on an invalid regex, keeping
    /// the last format.
    #[frb(sync)]
    pub fn set_tip_format(&mut self, format: TreeTipFormat) -> anyhow::Result<()> {
        self.tip_format = to_tip_format(format.clone())?;
        self.tip_format_input = Some(format);
        Ok(())
    }

    /// The file the tree was read from.
    pub(crate) fn path(&self) -> &Path {
        &self.path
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

    /// Roots on the middle of the branch above `node`, unfolding every
    /// clade. Returns the new number of `node`.
    #[frb(sync)]
    pub fn root_on(&mut self, node: u32) -> anyhow::Result<u32> {
        let id = self
            .node(node)
            .ok_or_else(|| anyhow::anyhow!("Failed finding node {node}"))?;
        let moved = self.view.root_on(id)?;
        self.refresh_tip_varies();
        Ok(to_u32(moved.index()))
    }

    /// Roots at the middle of the longest path between two tips. Returns
    /// the new root.
    #[frb(sync)]
    pub fn root_at_midpoint(&mut self) -> anyhow::Result<u32> {
        let root = self.view.root_at_midpoint()?;
        self.refresh_tip_varies();
        Ok(to_u32(root.index()))
    }

    /// Collapses branches with support below `cutoff` into polytomies, or
    /// brings them back with none. Reads the value the symbols use, or
    /// UFboot or the first with symbols off. Rooting applies first, clades
    /// unfold, and node numbers change. Returns the new number of `node`.
    #[frb(sync)]
    pub fn set_collapse(&mut self, cutoff: Option<f64>, node: u32) -> anyhow::Result<u32> {
        let source = self.node(node).map(|id| self.view.source_id(id));
        let rule = cutoff.map(|cutoff| {
            let rule = CollapseRule::new(cutoff);
            match &self.symbols {
                Some(symbols) => rule.with_part_index(symbols.part()),
                None => rule,
            }
        });
        self.view.set_collapse(rule)?;
        self.refresh_symbols();
        self.refresh_tip_varies();
        let id = source.map_or_else(|| self.view.tree().root(), |id| self.view.collapsed_id(id));
        Ok(to_u32(id.index()))
    }

    /// Goes back to the root from the file. Returns the root.
    #[frb(sync)]
    pub fn restore_root(&mut self) -> u32 {
        self.view.restore_root();
        self.refresh_tip_varies();
        to_u32(self.view.tree().root().index())
    }

    /// Orders sister clades by size, or back to the file order. Node
    /// numbers stay.
    #[frb(sync)]
    pub fn ladderize(&mut self, order: TreeLadder) {
        self.view.ladderize(match order {
            TreeLadder::FileOrder => Ladder::None,
            TreeLadder::LargerFirst => Ladder::Decreasing,
            TreeLadder::SmallerFirst => Ladder::Increasing,
        });
    }

    /// Reverses the order of the clades below `node`, swapping them when
    /// there are two. Returns whether anything changed: tips have nothing to
    /// rotate. Node numbers stay; ladderizing again drops rotations.
    #[frb(sync)]
    pub fn rotate(&mut self, node: u32) -> bool {
        match self.node(node) {
            Some(id) => self.view.rotate(id),
            None => false,
        }
    }

    /// Tips whose names, as edited, contain `query`, ignoring case, in row
    /// order.
    pub fn find_tips(&self, query: String) -> Vec<u32> {
        if self.tip_names.is_empty() {
            return self
                .view
                .find_tips(&query)
                .into_iter()
                .map(|id| to_u32(id.index()))
                .collect();
        }
        if query.is_empty() {
            return Vec::new();
        }
        let query = query.to_lowercase();
        self.view
            .tree()
            .leaves()
            .filter(|&id| {
                self.shown_label(id)
                    .is_some_and(|name| name.to_lowercase().contains(&query))
            })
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

    // Label of `id` as shown: a tip's edited name, or the file's label.
    fn shown_label(&self, id: NodeId) -> Option<&str> {
        let label = self.view.label(id)?;
        if !self.tip_names.is_empty() && self.view.tree().is_leaf(id) {
            if let Some(name) = self.tip_names.get(label) {
                return Some(name);
            }
        }
        Some(label)
    }

    fn node(&self, node: u32) -> Option<NodeId> {
        self.view.tree().node_id(node as usize)
    }

    // The laid out tree, for comparing two open trees.
    pub(crate) fn view(&self) -> &TreeView {
        &self.view
    }

    pub(crate) fn view_mut(&mut self) -> &mut TreeView {
        &mut self.view
    }
}

/// Trees in a file, counted without building them.
pub fn count_tree_file(path: String) -> anyhow::Result<u32> {
    Ok(to_u32(count_trees(Path::new(&path), TreeFmt::Auto)?))
}

fn to_scale(scale: TreeLayoutScale) -> TreeScale {
    match scale {
        TreeLayoutScale::Lengths => TreeScale::Length,
        TreeLayoutScale::Heights => TreeScale::Height,
        TreeLayoutScale::Cladogram => TreeScale::Cladogram,
    }
}

// Dart receives 32-bit counts; larger values are capped rather than wrapped.
fn to_u32(value: usize) -> u32 {
    u32::try_from(value).unwrap_or(u32::MAX)
}

// Layers of `tree`: support (one per value in labels such as `82.1/99`,
// named by `names`), branch lengths, then each value key. Returns them with
// how many are support.
fn tree_layers(tree: &Tree, names: Option<&[String]>) -> (Vec<Box<dyn TreeLayer>>, usize) {
    let mut layers = support_layers(tree, names);
    let support_count = layers.len();
    layers.push(Box::new(BranchLengthLayer));
    for key in annotation_keys(tree) {
        layers.push(Box::new(AnnotationLayer::new(&key)));
    }
    (layers, support_count)
}

// Whether any node or branch of `tree` carries annotations.
fn has_annotations(tree: &Tree) -> bool {
    tree.preorder()
        .any(|id| !tree.node_annotations(id).is_empty() || !tree.branch_annotations(id).is_empty())
}

#[cfg(test)]
mod test {
    use super::*;
    use std::fs;

    pub(super) fn fixture(name: &str) -> String {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests")
            .join("trees")
            .join(name)
            .to_string_lossy()
            .into_owned()
    }

    pub(super) fn tip_format(find: &str, replace: &str, is_regex: bool) -> TreeTipFormat {
        TreeTipFormat {
            find: find.to_string(),
            replace: replace.to_string(),
            is_regex,
            is_all: true,
            spaces: true,
            italic: TreeItalicRule::GenusSpecies,
            italic_words: 2,
            italic_pattern: String::new(),
        }
    }

    #[test]
    fn test_tip_format() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        handle
            .set_tip_format(tip_format(r"^Taxon_(\w)$", "Rattus_rattus_$1", true))
            .expect("Failed setting tip format");
        let spans = handle.tip_spans(String::from("Taxon_A"));
        assert_eq!(spans.len(), 2);
        assert_eq!(spans[0].text, "Rattus rattus");
        assert!(spans[0].is_italic);
        assert_eq!(spans[1].text, " A");
        assert_eq!(handle.summary().longest_tip.len(), "Rattus rattus A".len());

        let bad = tip_format("(", "", true);
        assert!(tip_format_error(tip_format("(", "", true)).is_some());
        assert!(handle.set_tip_format(bad).is_err());
        // The last good format stays.
        assert_eq!(handle.tip_spans(String::from("Taxon_B"))[1].text, " B");
        assert!(tip_format_error(tip_format("Taxon", "", false)).is_none());
    }

    // The formats the Rename button sends: plain text, or a regex.
    #[test]
    fn test_tip_rename_text_or_regex() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let mut shown = |find: &str, replace: &str, is_regex: bool| {
            let mut format = tip_format(find, replace, is_regex);
            format.spaces = false;
            format.italic = TreeItalicRule::Off;
            handle
                .set_tip_format(format)
                .expect("Failed setting tip format");
            handle
                .tip_spans(String::from("Taxon_A.1-b"))
                .into_iter()
                .map(|s| s.text)
                .collect()
        };
        let text: String = shown("-", " ", false);
        assert_eq!(text, "Taxon_A.1 b");
        let dot: String = shown(".", "", false);
        assert_eq!(dot, "Taxon_A1-b");
        let regex: String = shown(r"^(\w+)_(\w)", "$2 $1", true);
        assert_eq!(regex, "A Taxon.1-b");
        let removed: String = shown(r"\d", "", true);
        assert_eq!(removed, "Taxon_A.-b");
    }

    // The examples in the tree viewer guide, as the Rename button sends them.
    #[test]
    fn test_tip_rename_guide_examples() {
        let examples = [
            ("-", "_", false, "Rattus-rattus", "Rattus_rattus"),
            (
                "_",
                " ",
                false,
                "Rattus_rattus_jalorensis",
                "Rattus rattus jalorensis",
            ),
            (r"_\d+$", "", true, "Rattus_rattus_123", "Rattus_rattus"),
            (
                r"\|.*$",
                "",
                true,
                "Rattus_rattus|MZ123456",
                "Rattus_rattus",
            ),
            (
                r"^[A-Z]+\d+_",
                "",
                true,
                "FMNH12345_Rattus_rattus",
                "Rattus_rattus",
            ),
            (
                r"^([^_]+)_([^_]+).*$",
                "${1}_$2",
                true,
                "Rattus_rattus_FMNH12345",
                "Rattus_rattus",
            ),
            (
                r"^([^_]+)_([^_]+)",
                "${2}_$1",
                true,
                "Rattus_rattus",
                "rattus_Rattus",
            ),
            (r"^(\w)[a-z]+_", "$1._", true, "Rattus_rattus", "R._rattus"),
            (
                r"_?\(.*?\)",
                "",
                true,
                "Rattus_rattus_(FMNH12345)",
                "Rattus_rattus",
            ),
            (r"(?i)_cf\.", "", true, "Rattus_CF._rattus", "Rattus_rattus"),
        ];
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        for (find, replace, is_regex, label, expected) in examples {
            let mut format = tip_format(find, replace, is_regex);
            format.spaces = false;
            format.italic = TreeItalicRule::Off;
            handle
                .set_tip_format(format)
                .expect("Failed setting tip format");
            let shown: String = handle
                .tip_spans(label.to_string())
                .into_iter()
                .map(|s| s.text)
                .collect();
            assert_eq!(shown, expected, "{find} on {label}");
        }
    }

    pub(super) fn spec(style: TreeMarkStyle, label: &str) -> TreeMarkSpec {
        TreeMarkSpec {
            style,
            color: 0xFFD9_5F02,
            label: label.to_string(),
            reach: TreeBoxReach::Names,
            radius: 0,
            align: TreeLabelAlign::Center,
            align_to: TreeMarkAlign::Clade,
            text_size: 100,
            bold: false,
            italic: false,
            bar_width: 100,
            shade: false,
            direction: TreeLabelDirection::Horizontal,
            silhouette: None,
            side: TreeSilhouetteSide::After,
            size: 200,
            flip: false,
            opacity: 100,
            each_tip: false,
        }
    }

    #[test]
    fn test_fold_and_navigate() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let tip = handle.row_node(0).unwrap();
        let info = handle.node_info(tip, None).unwrap();
        assert!(info.is_leaf);
        assert_eq!(info.values[0].name, "Lengths");
        let clade = info.parent.unwrap();
        assert!(handle.toggle_fold(clade));
        assert_eq!(handle.row_count(), 5);
        let fold = handle.node_info(clade, None).unwrap();
        assert!(fold.is_folded);
        assert_eq!((fold.first_row, fold.last_row), (Some(0), Some(1)));
        let page = handle.rows(0, 5, TreeLayoutScale::Lengths, vec![], None, None, None);
        assert_eq!(page.items.len(), 4);
        assert_eq!(page.items[0].fold_top, Some(0.0));
        assert_eq!(page.items[0].fold_bottom, Some(1.0));
        assert_eq!(handle.node_info(tip, None).unwrap().row, None);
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
    fn test_reroot() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        assert!(!handle.summary().is_rerooted);
        let tip = handle.row_node(4).unwrap();
        let moved = handle.root_on(tip).expect("Failed rerooting");
        let info = handle.node_info(moved, None).unwrap();
        assert_eq!(info.label.as_deref(), Some("Taxon_E"));
        assert!(
            handle
                .node_info(info.parent.unwrap(), None)
                .unwrap()
                .is_root
        );
        assert!(handle.summary().is_rerooted);
        assert!(handle.root_at_midpoint().is_ok());
        let root = handle.restore_root();
        assert!(handle.node_info(root, None).unwrap().is_root);
        assert!(!handle.summary().is_rerooted);
        assert!(handle.root_on(root).is_err());
    }

    #[test]
    fn test_find_color_and_count() {
        let handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        assert_eq!(handle.find_tips(String::from("taxon_d")).len(), 1);
        let range = handle
            .layer_range(0)
            .expect("Failed finding support values");
        assert_eq!((range.min, range.max), (85.0, 98.0));
        let page = handle.rows(
            0,
            5,
            TreeLayoutScale::Cladogram,
            Vec::new(),
            Some(range),
            None,
            None,
        );
        assert!(page.marks.iter().any(|m| m.color == Some(1.0)));
        assert!(handle.named_clades().is_empty());
        assert_eq!(handle.overview(5, TreeLayoutScale::Cladogram).len(), 5);
        assert_eq!(count_tree_file(fixture("simple_trees.nex")).unwrap(), 2);
        assert!(TreeHandle::open(fixture("simple.nwk"), 1).is_err());
    }

    #[test]
    fn test_collapse() {
        let mut handle = TreeHandle::open(fixture("support.nwk"), 0).expect("Failed opening tree");
        let tip = handle.row_node(2).unwrap();
        // UFboot 80 and 50 are below 95.
        let moved = handle
            .set_collapse(Some(95.0), tip)
            .expect("Failed collapsing");
        let summary = handle.summary();
        assert_eq!(summary.collapsed, 2);
        assert_eq!(summary.collapse_cutoff, Some(95.0));
        assert_eq!(summary.tips, 7);
        let info = handle.node_info(moved, None).unwrap();
        assert_eq!(info.label.as_deref(), Some("C"));
        // Support plots and cutoffs still read every value.
        assert!(summary
            .overviews
            .iter()
            .any(|k| matches!(k, TreeOverviewKind::Support)));
        let info = handle.support_info(Some(TreeSupportPreset::UfBoot), 0.0, 0.0, None);
        assert!(!info.is_fraction);

        // Symbols pick the value: SH-aLRT 70 and 60 are below 80.
        handle
            .set_support_symbols(Some(TreeSupportPreset::Custom), 50.0, 80.0, Some(0))
            .expect("Failed setting custom cutoffs");
        handle
            .set_collapse(Some(80.0), moved)
            .expect("Failed collapsing");
        assert_eq!(handle.summary().collapsed, 2);
        assert!(handle.root_at_midpoint().is_ok());
        assert_eq!(handle.summary().collapsed, 2);
        handle.restore_root();

        let root = handle.set_collapse(None, 9999).expect("Failed restoring");
        assert!(handle.node_info(root, None).unwrap().is_root);
        assert_eq!(handle.summary().collapsed, 0);
        assert_eq!(handle.summary().collapse_cutoff, None);
    }

    // A fresh folder for files a test writes, removed by the caller.
    pub(super) fn temp_dir(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("segui-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).expect("Failed creating temp dir");
        dir
    }

    pub(super) fn tip_node(handle: &TreeHandle, name: &str) -> u32 {
        handle.find_tips(name.to_string())[0]
    }

    // Rows of a figure that draws the first layer.
    pub(super) fn plain_rows() -> TreeFigureRows {
        TreeFigureRows {
            scale: TreeLayoutScale::Lengths,
            layers: vec![0],
            color: None,
            bar_layer: None,
            decimals: None,
        }
    }
}
