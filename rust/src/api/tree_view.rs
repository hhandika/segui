//! Open tree files for the tree viewer.
//!
//! The tree stays in Rust. The viewer asks for the rows in view, so large
//! trees never cross the bridge whole. Layout is done by SEGUL's `TreeView`,
//! shared with the `segul view tree` terminal viewer; this module adapts it
//! to the bridge.
//!
//! Nodes are passed to Dart as their index in the tree.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use anyhow::Context;
use flutter_rust_bridge::frb;
use segul_core::color::Rgb;
use segul_core::core::tree::collapse::CollapseRule;
use segul_core::core::tree::figure::{
    place_clade_marks, LabelSpan, SceneBar, SceneBranch, SceneConnector, SceneNodeLabel,
    SceneSymbol, SceneTip, TreeScene,
};
use segul_core::core::tree::overview::{overview_kinds, overview_plot, OverviewKind};
use segul_core::core::tree::recipe::{
    CladeBoxReach, CladeLabelAlign, CladeMark, CladeMarkAlign, CladeMarkKind, TreeRooting,
    TreeViewState,
};
use segul_core::core::tree::shape::{shape_layout, TreeShape};
use segul_core::core::tree::support::{
    node_support, support_sources, SupportClass, SupportClassifier, SupportParts, SupportScheme,
    SupportSource,
};
use segul_core::core::tree::tip_label::{ItalicRule, TipFormat, TipRename};
use segul_core::core::tree::view::{
    annotation_keys, count_trees, support_layers, tip_values_vary, AnnotationLayer,
    BranchLengthLayer, Ladder, LayerValue, Segment, TreeLayer, TreeScale, TreeView,
};
use segul_core::parser::tree::{
    NodeId, ParseOptions, Rootedness, Tree, TreeFmt, TreeOutputFmt, TreeReader,
};
use segul_core::plot::typst::recipe::RecipeSource;
use segul_core::writer::tree::{TreeWriteOptions, TreeWriter};
use serde::{Deserialize, Serialize};

use crate::api::figure::{
    export_tree_scene, tree_scene_size, ExportCancel, FigureOptions, FigureSize, ReleaseMemory,
    TreeFigureSettings,
};
use crate::api::figure_compose::cached_sha256;
use crate::api::tree_load::{source_format, TreeLoadProgress};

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
    /// Ranges for the legend, such as `≥70` and `50–70`.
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

/// Which tip names a clade bar, or a box past the names, lines up after.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeMarkAlign {
    /// The longest name of the whole tree, so marks line up.
    Tree,
    /// The longest name of the marked rows.
    Clade,
}

/// A mark to add to selected clades.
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
    /// The tip's name; for a folded clade, its label without the count.
    pub label: String,
    pub is_folded: bool,
    /// Tips in a folded clade; zero for a tip.
    pub tips: u32,
}

/// A highlighted or labeled clade, placed on the rows as shown.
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
    /// Bar column of a label, counted outward from the tip names.
    pub column: u32,
    /// Nodes whose branches a branch highlight colors; empty for others.
    pub nodes: Vec<u32>,
    /// Names on the mark's rows that may end farthest right, for labels
    /// and boxes; empty for branch highlights.
    pub name_tips: Vec<TreeNameTip>,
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
}

/// The error of an invalid tip format, such as a bad regex, or none.
#[frb(sync)]
pub fn tip_format_error(format: TreeTipFormat) -> Option<String> {
    to_tip_format(format).err().map(|e| format!("{e:#}"))
}

fn to_mark_align(align: TreeMarkAlign) -> CladeMarkAlign {
    match align {
        TreeMarkAlign::Tree => CladeMarkAlign::Tree,
        TreeMarkAlign::Clade => CladeMarkAlign::Clade,
    }
}

// What a mark of `spec` draws.
fn mark_kind(spec: &TreeMarkSpec) -> CladeMarkKind {
    match spec.style {
        TreeMarkStyle::Branches => CladeMarkKind::Branches,
        TreeMarkStyle::Box => CladeMarkKind::Box {
            reach: match spec.reach {
                TreeBoxReach::Tips => CladeBoxReach::Tips,
                TreeBoxReach::Names => CladeBoxReach::Names,
            },
            radius: spec.radius.min(100),
            align_to: to_mark_align(spec.align_to),
        },
        TreeMarkStyle::Label => CladeMarkKind::Label {
            text: spec.label.trim().to_string(),
            align: to_label_align(spec.align),
            align_to: to_mark_align(spec.align_to),
        },
    }
}

// The settings of `mark`, as the viewer adds them.
fn mark_spec(mark: &CladeMark) -> TreeMarkSpec {
    let mut spec = TreeMarkSpec {
        style: TreeMarkStyle::Branches,
        color: mark.color.to_argb(),
        label: String::new(),
        reach: TreeBoxReach::Names,
        radius: 0,
        align: TreeLabelAlign::Center,
        align_to: TreeMarkAlign::Clade,
    };
    let to_align_to = |align: &CladeMarkAlign| match align {
        CladeMarkAlign::Tree => TreeMarkAlign::Tree,
        CladeMarkAlign::Clade => TreeMarkAlign::Clade,
    };
    match &mark.kind {
        CladeMarkKind::Branches => {}
        CladeMarkKind::Box {
            reach,
            radius,
            align_to,
        } => {
            spec.style = TreeMarkStyle::Box;
            spec.reach = match reach {
                CladeBoxReach::Tips => TreeBoxReach::Tips,
                CladeBoxReach::Names => TreeBoxReach::Names,
            };
            spec.radius = *radius;
            spec.align_to = to_align_to(align_to);
        }
        CladeMarkKind::Label {
            text,
            align,
            align_to,
        } => {
            spec.style = TreeMarkStyle::Label;
            spec.label = text.clone();
            spec.align = match align {
                CladeLabelAlign::Top => TreeLabelAlign::Top,
                CladeLabelAlign::Center => TreeLabelAlign::Center,
                CladeLabelAlign::Bottom => TreeLabelAlign::Bottom,
            };
            spec.align_to = to_align_to(align_to);
        }
    }
    spec
}

fn to_label_align(align: TreeLabelAlign) -> CladeLabelAlign {
    match align {
        TreeLabelAlign::Top => CladeLabelAlign::Top,
        TreeLabelAlign::Center => CladeLabelAlign::Center,
        TreeLabelAlign::Bottom => CladeLabelAlign::Bottom,
    }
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
        let mut handle = TreeHandle {
            view: TreeView::new(tree),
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

    /// Marks node support with `preset` cutoffs, or turns symbols off with
    /// none. `weak` and `strong` are custom cutoffs on value `part_index`
    /// (the first when none); fails when weak is above strong, keeping the
    /// last cutoffs.
    #[frb(sync)]
    pub fn set_support_symbols(
        &mut self,
        preset: Option<TreeSupportPreset>,
        weak: f64,
        strong: f64,
        part_index: Option<u32>,
    ) -> anyhow::Result<()> {
        let Some(preset) = preset else {
            self.symbols = None;
            self.symbols_input = None;
            return Ok(());
        };
        let scheme = to_scheme(preset, weak, strong)?;
        self.symbols = Some(self.classifier(scheme, part_index));
        self.symbols_input = Some(TreeSymbols {
            preset,
            weak,
            strong,
            part_index,
        });
        Ok(())
    }

    /// Support settings for `preset` (or bootstrap when none), with
    /// `weak`, `strong`, and `part_index` for custom cutoffs.
    #[frb(sync)]
    pub fn support_info(
        &self,
        preset: Option<TreeSupportPreset>,
        weak: f64,
        strong: f64,
        part_index: Option<u32>,
    ) -> TreeSupportInfo {
        let scheme = preset
            .and_then(|p| to_scheme(p, weak, strong).ok())
            .unwrap_or(SupportScheme::Bootstrap);
        let classifier = self.classifier(scheme, part_index);
        let (weak, strong) = classifier.tree_cutoffs();
        let mut text = scheme.cutoff_text().into_iter();
        let mut next = || text.next().map(|(_, t)| t).unwrap_or_default();
        TreeSupportInfo {
            has_support: self.has_support,
            is_fraction: classifier.is_fraction(),
            weak,
            strong,
            strong_text: next(),
            weak_text: next(),
            label: scheme.label().to_string(),
            parts: classifier.parts().names().to_vec(),
            part_index: to_u32(classifier.part()),
            part_name: classifier.part_name(),
        }
    }

    /// Names the values in support labels such as IQ-TREE `82.1/99`, in
    /// order; empty names keep the guessed ones. Layer indices stay.
    #[frb(sync)]
    pub fn set_support_names(&mut self, names: Vec<String>) {
        self.support_names = names;
        let tree = self.view.source_tree();
        let names = (!self.support_names.is_empty()).then_some(self.support_names.as_slice());
        let renamed = support_layers(tree, names);
        if renamed.len() == self.support_count {
            self.layers.splice(0..self.support_count, renamed);
        }
        if let Some(symbols) = &self.symbols {
            let part = Some(to_u32(symbols.part()));
            self.symbols = Some(self.classifier(symbols.scheme, part));
        }
        self.refresh_tip_varies();
    }

    /// Where support can be read: `auto`, then `node-label` when internal
    /// labels hold numbers, then each value key with numbers, such as IQ-TREE
    /// `label`, `gCF`, or `sCF`.
    #[frb(sync)]
    pub fn support_sources(&self) -> Vec<String> {
        std::iter::once(SupportSource::Auto)
            .chain(support_sources(self.view.source_tree()))
            .map(|source| source.to_string())
            .collect()
    }

    /// Where support is read from now, one of [`TreeHandle::support_sources`].
    #[frb(sync)]
    pub fn support_source(&self) -> String {
        self.view.support_source().to_string()
    }

    /// Reads support from `source`, one of [`TreeHandle::support_sources`].
    /// Layers are listed again, and a collapse by support is redone, so node
    /// numbers can change; returns the new number of `node`. Fails when the
    /// new values cannot collapse the tree, which is then shown whole.
    #[frb(sync)]
    pub fn set_support_source(&mut self, source: String, node: u32) -> anyhow::Result<u32> {
        let kept = self.node(node).map(|id| self.view.source_id(id));
        let source = source.parse::<SupportSource>().unwrap_or_default();
        let result = self.view.set_support_source(source);
        let names = (!self.support_names.is_empty()).then_some(self.support_names.as_slice());
        let (layers, support_count) = tree_layers(self.view.tree(), names);
        self.layers = layers;
        self.support_count = support_count;
        self.has_support = has_support(self.view.source_tree());
        if let Some(symbols) = &self.symbols {
            let part = Some(to_u32(symbols.part()));
            self.symbols = Some(self.classifier(symbols.scheme, part));
        }
        self.refresh_tip_varies();
        result?;
        let id = kept.map_or_else(|| self.view.tree().root(), |id| self.view.collapsed_id(id));
        Ok(to_u32(id.index()))
    }

    /// `label` as shown, in italic and regular runs.
    #[frb(sync)]
    pub fn tip_spans(&self, label: String) -> Vec<TreeTipSpan> {
        self.tip_format
            .spans(&label)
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
        for row in (first as usize)..end {
            let node = view.row_node(row);
            page.items.push(TreeRowItem {
                row: to_u32(row),
                node: to_u32(node.index()),
                x: view.x(node, scale),
                label: self.shown_label(node).unwrap_or_default().to_string(),
                is_folded: view.is_folded(node),
                tips: to_u32(view.tips_below(node)),
            });
        }
        page
    }

    /// The tree as shown, as a figure source in JSON: the file, its
    /// checksum, and every setting that draws it again. The row arguments
    /// match [`TreeHandle::rows`]. `clade` holds the tips of a clade to draw
    /// alone, as [`TreeHandle::clade_tips`] lists them.
    pub fn figure_source(
        &self,
        rows: TreeFigureRows,
        settings: TreeFigureSettings,
        clade: Option<Vec<String>>,
    ) -> anyhow::Result<String> {
        let mut state = self.source_settings(rows, settings);
        let clade_name = match &clade {
            Some(tips) => Some(self.clade_name(self.find_clade(tips)?)),
            None => None,
        };
        state.clade = clade.map(|tips| tips.iter().map(|t| self.saved_name(t)).collect());
        let mut source = RecipeSource::new("tree", &self.path);
        source.sha256 = cached_sha256(&self.path).ok();
        source.name = self
            .path
            .file_name()
            .map(|name| name.to_string_lossy().into_owned())
            .map(|name| match clade_name {
                Some(clade) => format!("{name} · {clade}"),
                None => name,
            });
        source.settings = serde_json::to_value(&state)?;
        Ok(serde_json::to_string(&source)?)
    }

    /// Every setting that draws the tree as shown again.
    pub(crate) fn source_settings(
        &self,
        rows: TreeFigureRows,
        settings: TreeFigureSettings,
    ) -> TreeSourceSettings {
        let mut view = TreeViewState::capture(&self.view);
        let mut marks = self.marks.clone();
        let mut tip_names: BTreeMap<String, String> = self.tip_names.clone().into_iter().collect();
        // The file may hold edited names by now, and names its tips by them.
        let saved = self
            .saved_names
            .lock()
            .map_or_else(|_| HashMap::new(), |s| s.clone());
        if !saved.is_empty() {
            let rename = |tips: &mut Vec<String>| {
                for tip in tips {
                    if let Some(name) = saved.get(tip) {
                        tip.clone_from(name);
                    }
                }
            };
            rename(&mut view.tip_order);
            view.folded.iter_mut().for_each(rename);
            if let TreeRooting::Outgroup { tips } = &mut view.rooting {
                rename(tips);
            }
            marks.iter_mut().for_each(|mark| rename(&mut mark.tips));
            for (label, name) in &saved {
                match tip_names.remove(label) {
                    Some(shown) if shown == *name => {}
                    shown => {
                        tip_names.insert(name.clone(), shown.unwrap_or_else(|| label.clone()));
                    }
                }
            }
        }
        TreeSourceSettings {
            tree_index: self.index,
            view,
            support_names: self.support_names.clone(),
            tip_format: self.tip_format_input.clone(),
            symbols: self.symbols_input,
            tip_names,
            rows,
            figure: settings,
            marks,
            clade: None,
        }
    }

    /// Name of the tip `label` in the file as it is now.
    pub(crate) fn saved_name(&self, label: &str) -> String {
        self.saved_names
            .lock()
            .ok()
            .and_then(|saved| saved.get(label).cloned())
            .unwrap_or_else(|| label.to_string())
    }

    /// Shows the tree as a figure drew it: its root, clade order, folded
    /// and marked clades, collapsed branches, and edited tip names.
    /// `settings` are those of a tree figure source, in JSON. The support
    /// source, tip format, and symbols stay as set.
    #[frb(sync)]
    pub fn restore_figure(&mut self, settings: String) -> anyhow::Result<TreeRestoredView> {
        let settings: TreeSourceSettings =
            serde_json::from_str(&settings).context("Failed reading the tree settings")?;
        let source = settings.view.support_source.clone();
        let is_same_source = source.as_deref().unwrap_or("auto") == self.support_source();
        let mut view = settings.view;
        view.support_source = None;
        if !is_same_source {
            view.collapse = None;
        }
        view.apply(&mut self.view)?;
        self.tip_names = settings.tip_names.into_iter().collect();
        self.marks = settings.marks;
        self.refresh_tip_varies();
        Ok(TreeRestoredView {
            collapse: view.collapse.map(|c| c.cutoff),
            // Layers are numbered by the support source.
            rows: is_same_source.then_some(settings.rows),
        })
    }

    /// Names in the file of the tips below `node`, to draw its clade alone.
    /// Empty for tips and clades with unnamed tips.
    #[frb(sync)]
    pub fn clade_tips(&self, node: u32) -> Vec<String> {
        let tree = self.view.tree();
        let Some(id) = self.node(node).filter(|&id| !tree.is_leaf(id)) else {
            return Vec::new();
        };
        self.clade_nodes(id)
            .into_iter()
            .filter(|&id| tree.is_leaf(id))
            .map(|id| tree.label(id).map(str::to_string))
            .collect::<Option<Vec<String>>>()
            .unwrap_or_default()
    }

    /// The file the tree was read from.
    pub(crate) fn path(&self) -> &Path {
        &self.path
    }

    /// Opens the tree at `path` and sets it up as `settings` recorded.
    pub(crate) fn from_figure_settings(
        path: &Path,
        settings: &TreeSourceSettings,
    ) -> anyhow::Result<TreeHandle> {
        let path = path.to_string_lossy().into_owned();
        let mut handle = Self::open(path, to_u32(settings.tree_index))?;
        if !settings.support_names.is_empty() {
            handle.set_support_names(settings.support_names.clone());
        }
        if let Some(source) = &settings.view.support_source {
            handle.set_support_source(source.clone(), 0)?;
        }
        if let Some(symbols) = settings.symbols {
            handle.set_support_symbols(
                Some(symbols.preset),
                symbols.weak,
                symbols.strong,
                symbols.part_index,
            )?;
        }
        settings.view.apply(&mut handle.view)?;
        if let Some(format) = &settings.tip_format {
            handle.set_tip_format(format.clone())?;
        }
        handle.tip_names = settings.tip_names.clone().into_iter().collect();
        handle.marks = settings.marks.clone();
        handle.refresh_tip_varies();
        // A clade drawn alone shows inside folded ones; its own folds stay.
        if let Some(tips) = &settings.clade {
            let id = handle.find_clade(tips)?;
            handle.view.reveal(id);
        }
        Ok(handle)
    }

    /// Marks the clades of `nodes` as `spec` says. A branch or box
    /// highlight replaces an earlier highlight of a clade. A label draws
    /// one bar over the tips of all `nodes`, replacing an earlier label of
    /// the same tips. Returns how many marks were added.
    #[frb(sync)]
    pub fn add_clade_marks(&mut self, nodes: Vec<u32>, spec: TreeMarkSpec) -> u32 {
        let ids: Vec<NodeId> = nodes.into_iter().filter_map(|n| self.node(n)).collect();
        if ids.is_empty() {
            return 0;
        }
        let color = Rgb::from_argb(spec.color);
        let marks: Vec<CladeMark> = match spec.style {
            TreeMarkStyle::Label => vec![CladeMark::capture_label(
                &self.view,
                &ids,
                spec.label.trim().to_string(),
                to_label_align(spec.align),
                to_mark_align(spec.align_to),
                color,
            )],
            _ => {
                let kind = mark_kind(&spec);
                ids.iter()
                    .map(|&id| CladeMark::capture(&self.view, id, kind.clone(), color))
                    .collect()
            }
        };
        let added = marks.len();
        for mark in marks {
            let is_label = mark.is_label();
            self.marks
                .retain(|m| m.tips != mark.tips || m.is_label() != is_label);
            self.marks.push(mark);
        }
        to_u32(added)
    }

    /// Removes the marks on the clades of `nodes`: highlights of those
    /// clades, and labels whose tips all lie in them. Returns how many.
    #[frb(sync)]
    pub fn remove_clade_marks(&mut self, nodes: Vec<u32>) -> u32 {
        let on = self.marks_on(&nodes);
        let mut index = 0;
        self.marks.retain(|_| {
            let keep = !on.contains(&index);
            index += 1;
            keep
        });
        to_u32(on.len())
    }

    /// How many marks [`Self::remove_clade_marks`] would remove for `nodes`.
    #[frb(sync)]
    pub fn clade_mark_count_on(&self, nodes: Vec<u32>) -> u32 {
        to_u32(self.marks_on(&nodes).len())
    }

    /// Removes every mark.
    #[frb(sync)]
    pub fn clear_clade_marks(&mut self) {
        self.marks.clear();
    }

    /// How many clades are marked, shown or not.
    #[frb(sync)]
    pub fn clade_mark_count(&self) -> u32 {
        to_u32(self.marks.len())
    }

    /// Marked clades placed on the rows as shown on `scale`, leaving out
    /// clades hidden in folded clades or split by rerooting.
    #[frb(sync)]
    pub fn clade_marks(&self, scale: TreeLayoutScale) -> Vec<TreeCladeMark> {
        place_clade_marks(&self.view, to_scale(scale), &self.marks)
            .into_iter()
            .map(|place| {
                let mark = &self.marks[place.index];
                let spec = mark_spec(mark);
                let (nodes, name_tips) = if spec.style == TreeMarkStyle::Branches {
                    let nodes = place.nodes.iter().map(|id| to_u32(id.index())).collect();
                    (nodes, Vec::new())
                } else {
                    (
                        Vec::new(),
                        self.name_frontier(scale, place.top_y, place.bottom_y),
                    )
                };
                TreeCladeMark {
                    node: to_u32(place.node.index()),
                    style: spec.style,
                    label: spec.label,
                    color: spec.color,
                    x: place.x,
                    tips_x: place.tips_x,
                    reach: spec.reach,
                    radius: spec.radius,
                    align: spec.align,
                    align_to: spec.align_to,
                    top_y: place.top_y,
                    bottom_y: place.bottom_y,
                    column: to_u32(place.column),
                    nodes,
                    name_tips,
                }
            })
            .collect()
    }

    /// Names on every row that may end farthest right on `scale`, to find
    /// where the tree's names end.
    #[frb(sync)]
    pub fn tip_name_frontier(&self, scale: TreeLayoutScale) -> Vec<TreeNameTip> {
        self.name_frontier(scale, f64::NEG_INFINITY, f64::INFINITY)
    }

    /// The marks on the clades of `nodes`, as
    /// [`Self::remove_clade_marks`] finds them, with their settings.
    #[frb(sync)]
    pub fn clade_marks_on(&self, nodes: Vec<u32>) -> Vec<TreeMarkEntry> {
        self.marks_on(&nodes)
            .into_iter()
            .map(|index| {
                let mark = &self.marks[index];
                TreeMarkEntry {
                    index: to_u32(index),
                    spec: mark_spec(mark),
                    tips: to_u32(mark.tips.len()),
                }
            })
            .collect()
    }

    /// Changes the settings of the mark at `index`, keeping its tips.
    /// Refuses another style or an index out of range. Returns whether
    /// the mark changed.
    #[frb(sync)]
    pub fn update_clade_mark(&mut self, index: u32, spec: TreeMarkSpec) -> bool {
        let Some(mark) = self.marks.get_mut(index as usize) else {
            return false;
        };
        if mark_spec(mark).style != spec.style {
            return false;
        }
        mark.kind = mark_kind(&spec);
        mark.color = Rgb::from_argb(spec.color);
        true
    }

    // Names on rows `top_y` to `bottom_y` that may end farthest right:
    // a name is left out when another reaches as far across and is as
    // long. Folded clades, drawn after a wedge, are always kept.
    fn name_frontier(&self, scale: TreeLayoutScale, top_y: f64, bottom_y: f64) -> Vec<TreeNameTip> {
        let view = &self.view;
        let scale = to_scale(scale);
        let first = top_y.max(0.0).ceil() as usize;
        let end = if bottom_y.is_finite() {
            (bottom_y.max(0.0).floor() as usize + 1).min(view.row_count())
        } else {
            view.row_count()
        };
        let mut names: Vec<(TreeNameTip, usize)> = (first..end)
            .map(|row| {
                let node = view.row_node(row);
                let is_folded = view.is_folded(node);
                let raw = self.shown_label(node).unwrap_or_default();
                let label = if is_folded {
                    raw.to_string()
                } else {
                    self.tip_format.display(raw).to_string()
                };
                let len = label.chars().count();
                let tip = TreeNameTip {
                    x: view.x(node, scale),
                    label,
                    is_folded,
                    tips: if is_folded {
                        to_u32(view.tips_below(node))
                    } else {
                        0
                    },
                };
                (tip, len)
            })
            .collect();
        names.sort_by(|a, b| b.0.x.total_cmp(&a.0.x).then(b.1.cmp(&a.1)));
        let mut longest = None;
        names
            .into_iter()
            .filter(|(tip, len)| {
                if tip.is_folded {
                    return true;
                }
                let keep = longest.is_none_or(|l| *len > l);
                if keep {
                    longest = Some(*len);
                }
                keep
            })
            .map(|(tip, _)| tip)
            .collect()
    }

    // Indexes of the marks on the clades of `nodes`: highlights of those
    // clades, and labels whose tips all lie in them.
    fn marks_on(&self, nodes: &[u32]) -> Vec<usize> {
        let ids: Vec<NodeId> = nodes.iter().filter_map(|&n| self.node(n)).collect();
        let tips: std::collections::HashSet<String> = ids
            .iter()
            .flat_map(|&id| {
                CladeMark::capture(&self.view, id, CladeMarkKind::Branches, Rgb::new(0, 0, 0)).tips
            })
            .collect();
        self.marks
            .iter()
            .enumerate()
            .filter(|(_, m)| {
                if m.is_label() {
                    !m.tips.is_empty() && m.tips.iter().all(|t| tips.contains(t))
                } else {
                    m.node(&self.view).is_some_and(|id| ids.contains(&id))
                }
            })
            .map(|(i, _)| i)
            .collect()
    }

    /// What a figure of the tree as shown draws.
    pub(crate) fn scene(&self, rows: TreeFigureRows) -> TreeScene {
        self.figure_scene(rows)
    }

    /// What the figure source of `settings` draws: the tree, or one clade.
    pub(crate) fn source_scene(&self, settings: &TreeSourceSettings) -> anyhow::Result<TreeScene> {
        let rows = settings.rows.clone();
        Ok(match &settings.clade {
            Some(tips) => self.clade_scene(rows, self.find_clade(tips)?),
            None => self.figure_scene(rows),
        })
    }

    /// Exports the tree as shown, every row, as a figure at
    /// `path`. The row arguments match [`TreeHandle::rows`]. With
    /// `export_id`, [`crate::api::figure::cancel_figure_export`] stops it.
    pub fn export_figure(
        &self,
        path: String,
        rows: TreeFigureRows,
        settings: TreeFigureSettings,
        options: FigureOptions,
        export_id: Option<u32>,
    ) -> anyhow::Result<()> {
        let cancel = ExportCancel::new(export_id);
        let scene = self.figure_scene(rows);
        export_tree_scene(&scene, settings, &options, Path::new(&path), &cancel)
    }

    /// Size of the figure [`TreeHandle::export_figure`] draws, sized to its
    /// content, to check a PNG export before drawing it.
    pub fn figure_size(
        &self,
        rows: TreeFigureRows,
        settings: TreeFigureSettings,
    ) -> anyhow::Result<FigureSize> {
        let _release = ReleaseMemory;
        tree_scene_size(&self.figure_scene(rows), settings)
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

    /// The subtree of `node` in Newick format, with edited tip names.
    pub fn subtree_newick(&self, node: u32) -> Option<String> {
        let id = self.node(node)?;
        if self.tip_names.is_empty() {
            return Some(self.view.subtree_newick(id));
        }
        // Renaming keeps node numbers, so `id` points to the same clade.
        Some(TreeView::new(self.current_tree()).subtree_newick(id))
    }

    /// Shows `name` for the tip `node`, or its name from the file again
    /// with `None`, an empty name, or the file's name. Returns false for
    /// internal nodes and tips without a name, which cannot be edited.
    #[frb(sync)]
    pub fn set_tip_name(&mut self, node: u32, name: Option<String>) -> bool {
        let Some(label) = self.file_tip_name(node) else {
            return false;
        };
        match name.map(|n| n.trim().to_string()) {
            Some(name) if !name.is_empty() && name != label => {
                self.tip_names.insert(label, name);
            }
            _ => {
                self.tip_names.remove(&label);
            }
        }
        true
    }

    /// Name of the tip `node` in the file, or `None` for internal nodes and
    /// tips without a name.
    #[frb(sync)]
    pub fn file_tip_name(&self, node: u32) -> Option<String> {
        let id = self.node(node)?;
        let view = &self.view;
        if !view.tree().is_leaf(id) {
            return None;
        }
        view.label(id).filter(|l| !l.is_empty()).map(str::to_string)
    }

    /// Number of tips with an edited name.
    #[frb(sync)]
    pub fn edited_tip_count(&self) -> u32 {
        to_u32(self.tip_names.len())
    }

    /// Format of the file the tree came from.
    #[frb(sync)]
    pub fn source_format(&self) -> TreeSaveFormat {
        self.source_fmt
    }

    /// Formats that hold this tree without losing parts of it, the file's
    /// own first: networks only fit Extended Newick, and annotations such as
    /// BEAST `[&height=...]` only fit the Newick family and NEXUS.
    #[frb(sync)]
    pub fn save_formats(&self) -> Vec<TreeSaveFormat> {
        let tree = self.view.tree();
        let mut formats = if tree.is_network() {
            vec![TreeSaveFormat::ExtendedNewick]
        } else if has_annotations(tree) {
            vec![
                TreeSaveFormat::Newick,
                TreeSaveFormat::ExtendedNewick,
                TreeSaveFormat::Nexus,
            ]
        } else {
            vec![
                TreeSaveFormat::Newick,
                TreeSaveFormat::ExtendedNewick,
                TreeSaveFormat::Nexus,
                TreeSaveFormat::PhyloXml,
                TreeSaveFormat::NeXml,
            ]
        };
        if let Some(at) = formats.iter().position(|&f| f == self.source_fmt) {
            let own = formats.remove(at);
            formats.insert(0, own);
        }
        formats
    }

    /// Writes the tree as shown, with its root, clade order, collapsed
    /// branches, and edited tip names, to `path` in `format`. With
    /// `all_trees`, the file's other trees are written too, in place.
    /// Saving over the file it came from replaces it only once the new one
    /// is written. Fails for a format in neither [`Self::save_formats`] nor
    /// the extension of `path`. Returns the trees written.
    pub fn save(
        &self,
        path: String,
        format: TreeSaveFormat,
        all_trees: bool,
    ) -> anyhow::Result<u32> {
        let target = PathBuf::from(&path);
        if !self.save_formats().contains(&format) {
            anyhow::bail!("This tree cannot be saved in this format");
        }
        let (stem, is_gzip) = match target.extension().and_then(|e| e.to_str()) {
            Some(ext) if ext.eq_ignore_ascii_case("gz") => (target.with_extension(""), true),
            _ => (target.clone(), false),
        };
        let ext = stem
            .extension()
            .and_then(|e| e.to_str())
            .map(str::to_lowercase)
            .unwrap_or_default();
        if !format.extensions().contains(&ext.as_str()) {
            anyhow::bail!("Use a .{} file for this format", format.extensions()[0]);
        }
        let trees = if all_trees {
            self.file_trees()?
        } else {
            vec![self.current_tree()]
        };
        let is_overwrite = same_file(&target, &self.path);
        let written = if is_overwrite {
            target.with_file_name(format!(
                ".{}.segui-save",
                target
                    .file_name()
                    .and_then(|n| n.to_str())
                    .unwrap_or("tree")
            ))
        } else {
            target.clone()
        };
        let opts = TreeWriteOptions {
            gzip: is_gzip || (is_overwrite && self.is_gzip),
            ..TreeWriteOptions::default()
        };
        if let Err(e) = TreeWriter::new(&written, format.output(), opts).write_trees(&trees) {
            if is_overwrite {
                let _ = fs::remove_file(&written);
            }
            return Err(e);
        }
        if is_overwrite {
            fs::rename(&written, &target)?;
            if let Ok(mut saved) = self.saved_names.lock() {
                saved.clone_from(&self.tip_names);
            }
        }
        Ok(to_u32(trees.len()))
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

    // The tree as shown, with edited tip names.
    fn current_tree(&self) -> Tree {
        let mut tree = self.view.tree().clone();
        if !self.tip_names.is_empty() {
            tree.rename_tips(|label| self.tip_names.get(label).cloned());
        }
        tree
    }

    // Every tree in the file, with the open one as shown.
    fn file_trees(&self) -> anyhow::Result<Vec<Tree>> {
        let reader = TreeReader::open(&self.path, TreeFmt::Auto, ParseOptions::default())?;
        let mut trees = Vec::new();
        for (i, tree) in reader.enumerate() {
            let tree = tree?;
            trees.push(if i == self.index {
                self.current_tree()
            } else {
                tree
            });
        }
        if trees.len() <= self.index {
            anyhow::bail!("Failed finding tree {} in the file", self.index + 1);
        }
        Ok(trees)
    }

    // Everything the viewer draws, for a figure.
    fn figure_scene(&self, rows: TreeFigureRows) -> TreeScene {
        self.scene_of(rows, None)
    }

    // The scene of the clade of `top` alone, moved to the first row and to
    // where the root of a tree sits. A folded clade keeps the branch above it,
    // as nothing else gives the figure a width.
    fn clade_scene(&self, rows: TreeFigureRows, top: NodeId) -> TreeScene {
        let view = &self.view;
        let scale = to_scale(rows.scale);
        let mut scene = self.scene_of(rows, Some(top));
        let x_top = view.x(top, scale);
        let is_folded = view.is_folded(top);
        let dx = match view.tree().parent(top) {
            Some(parent) if is_folded => view.x(parent, scale),
            _ => x_top,
        };
        let dy = self
            .clade_nodes(top)
            .into_iter()
            .filter_map(|id| view.row_of(id))
            .min()
            .unwrap_or(0) as f64;
        let y_top = view.y(top);
        // The branch above the clade belongs to the rest of the tree.
        let is_stem = |b: &SceneBranch| !is_folded && Some(b.y) == y_top && b.to == x_top;
        let move_branch = |b: &mut SceneBranch| {
            if is_stem(b) {
                b.from = b.to;
            }
            b.y -= dy;
            b.from -= dx;
            b.to -= dx;
        };
        let move_connector = |c: &mut SceneConnector| {
            c.x -= dx;
            c.top_y -= dy;
            c.bottom_y -= dy;
        };
        scene.branches.iter_mut().for_each(move_branch);
        scene.connectors.iter_mut().for_each(move_connector);
        for highlight in &mut scene.highlights {
            highlight.branches.iter_mut().for_each(move_branch);
            highlight.connectors.iter_mut().for_each(move_connector);
        }
        for tip in &mut scene.tips {
            tip.x -= dx;
            tip.y -= dy;
        }
        for label in &mut scene.node_labels {
            label.x -= dx;
            label.y -= dy;
        }
        for symbol in &mut scene.symbols {
            symbol.x -= dx;
            symbol.y -= dy;
        }
        for bar in &mut scene.bars {
            bar.from -= dx;
            bar.to -= dx;
            bar.y -= dy;
        }
        for clade in &mut scene.clade_boxes {
            clade.x -= dx;
            clade.tips_x -= dx;
            clade.top_y -= dy;
            clade.bottom_y -= dy;
        }
        for bar in &mut scene.clade_bars {
            bar.top_y -= dy;
            bar.bottom_y -= dy;
        }
        scene.row_count = scene.tips.len();
        scene.age_top = scene.age_top.map(|age| age - dx);
        let reach = scene
            .branches
            .iter()
            .map(|b| b.to)
            .chain(scene.bars.iter().flat_map(|b| [b.from, b.to]));
        scene.x_range = reach.fold((0.0f64, 0.0f64), |(lo, hi), x| (lo.min(x), hi.max(x)));
        if scene.x_range.0 == scene.x_range.1 {
            scene.x_range = view.x_range(scale);
        }
        scene
    }

    // Nodes of the clade of `top`, parents first.
    fn clade_nodes(&self, top: NodeId) -> Vec<NodeId> {
        let tree = self.view.tree();
        let mut nodes = Vec::new();
        let mut stack = vec![top];
        while let Some(id) = stack.pop() {
            nodes.push(id);
            stack.extend(tree.children(id));
        }
        nodes
    }

    // The node whose tips are exactly `tips`, by their names in the file.
    fn find_clade(&self, tips: &[String]) -> anyhow::Result<NodeId> {
        let tree = self.view.tree();
        let names: HashSet<&str> = tips.iter().map(String::as_str).collect();
        let mut found = vec![0; tree.len()];
        // Children come before parents in postorder.
        for id in tree.postorder() {
            if tree.is_leaf(id) && tree.label(id).is_some_and(|l| names.contains(l)) {
                found[id.index()] = 1;
            }
            if found[id.index()] == tips.len() && self.view.tips_below(id) == tips.len() {
                return Ok(id);
            }
            if let Some(parent) = tree.parent(id) {
                found[parent.index()] += found[id.index()];
            }
        }
        anyhow::bail!("Failed finding the clade in the tree")
    }

    // The clade's own name, or its number of tips.
    fn clade_name(&self, id: NodeId) -> String {
        self.view
            .label(id)
            .filter(|label| label.chars().any(char::is_alphabetic))
            .map_or_else(
                || format!("{} tips", self.view.tips_below(id)),
                str::to_string,
            )
    }

    // Everything the viewer draws, of the whole tree or within the clade of
    // `top`, at its place in the tree.
    fn scene_of(&self, rows: TreeFigureRows, top: Option<NodeId>) -> TreeScene {
        let within: Option<HashSet<u32>> = top.map(|top| {
            self.clade_nodes(top)
                .into_iter()
                .map(|id| to_u32(id.index()))
                .collect()
        });
        let is_within = |node: u32| within.as_ref().is_none_or(|nodes| nodes.contains(&node));
        let view = &self.view;
        let tree = view.tree();
        let scale = to_scale(rows.scale);
        let is_heights = rows.scale == TreeLayoutScale::Heights;
        let page = self.rows(
            0,
            to_u32(view.row_count()),
            rows.scale,
            rows.layers,
            rows.color,
            rows.bar_layer,
            rows.decimals,
        );
        let marks: HashMap<u32, &TreeNodeMark> = page.marks.iter().map(|m| (m.node, m)).collect();
        let mut scene = TreeScene {
            row_count: view.row_count(),
            x_range: view.x_range(scale),
            age_top: (is_heights && view.has_heights()).then(|| view.age_at(0.0)),
            ..TreeScene::default()
        };
        for branch in page.branches.iter().filter(|b| is_within(b.node)) {
            let mark = marks.get(&branch.node);
            scene.branches.push(SceneBranch {
                y: branch.y,
                from: branch.from,
                to: branch.to,
                color: mark.and_then(|m| m.color),
            });
            let Some(mark) = mark else { continue };
            let is_tip = self.node(branch.node).is_some_and(|id| tree.is_leaf(id));
            if let (Some(from), Some(to)) = (mark.bar_from, mark.bar_to) {
                scene.bars.push(SceneBar {
                    y: branch.y,
                    from,
                    to,
                });
            }
            if is_tip {
                continue;
            }
            if let Some(support) = &mark.support {
                scene.symbols.push(SceneSymbol {
                    y: branch.y,
                    x: branch.to,
                    strong: matches!(support, TreeSupportClass::Strong),
                });
            }
            if let Some(text) = mark.text.as_ref().filter(|t| !t.is_empty()) {
                scene.node_labels.push(SceneNodeLabel {
                    y: branch.y,
                    x: branch.to,
                    text: text.clone(),
                });
            }
        }
        // Node bars may reach past the tree, as in the viewer.
        for bar in &scene.bars {
            scene.x_range.0 = scene.x_range.0.min(bar.from.min(bar.to));
            scene.x_range.1 = scene.x_range.1.max(bar.from.max(bar.to));
        }
        scene.connectors = page
            .connectors
            .iter()
            .filter(|c| is_within(c.node))
            .map(|c| SceneConnector {
                x: c.x,
                top_y: c.top_y,
                bottom_y: c.bottom_y,
            })
            .collect();
        for item in page.items.iter().filter(|i| is_within(i.node)) {
            let label = if item.is_folded {
                vec![LabelSpan::plain(item.label.clone())]
            } else {
                self.tip_format
                    .spans(&item.label)
                    .into_iter()
                    .map(|span| LabelSpan {
                        text: span.text,
                        italic: span.is_italic,
                    })
                    .collect()
            };
            let y = self
                .node(item.node)
                .and_then(|id| view.y(id))
                .unwrap_or(item.row as f64);
            scene.tips.push(SceneTip {
                y,
                x: item.x,
                label,
                folded_tips: item.is_folded.then_some(item.tips as usize),
            });
        }
        match top {
            None => scene.add_clade_marks(view, scale, &self.marks),
            Some(top) => {
                let tips: HashSet<&str> = self
                    .clade_nodes(top)
                    .into_iter()
                    .filter(|&id| tree.is_leaf(id))
                    .filter_map(|id| tree.label(id))
                    .collect();
                let marks: Vec<CladeMark> = self
                    .marks
                    .iter()
                    .filter(|m| m.tips.iter().all(|t| tips.contains(t.as_str())))
                    .cloned()
                    .collect();
                scene.add_clade_marks(view, scale, &marks);
            }
        }
        scene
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

    fn mark(
        &self,
        id: NodeId,
        layers: &[u32],
        color: Option<&TreeColorBy>,
        bar_layer: Option<u32>,
        scale: TreeScale,
        decimals: Option<usize>,
    ) -> Option<TreeNodeMark> {
        let tree = self.view.tree();
        let is_tip = tree.is_leaf(id);
        let values: Vec<String> = layers
            .iter()
            // Values the same on every tip say nothing about a tip.
            .filter(|&&i| !is_tip || self.tip_varies.get(i as usize).copied().unwrap_or(true))
            .filter_map(|&i| self.layers.get(i as usize))
            .filter_map(|l| l.value(tree, id))
            .map(|v| v.format(decimals))
            .collect();
        let text = (!values.is_empty()).then(|| values.join("/"));
        let color =
            color.and_then(
                |c| match self.layers.get(c.layer as usize)?.value(tree, id)? {
                    LayerValue::Number(v) if c.max > c.min => Some((v - c.min) / (c.max - c.min)),
                    LayerValue::Number(_) => Some(1.0),
                    LayerValue::Range(..) | LayerValue::Text(_) => None,
                },
            );
        let bar = bar_layer
            .and_then(|i| self.layers.get(i as usize))
            .and_then(|layer| match layer.value(tree, id)? {
                LayerValue::Range(lo, hi) => {
                    self.view.interval_x(id, layer.name(), (lo, hi), scale)
                }
                _ => None,
            });
        let support = self.support_class(id);
        let has_mark = text.is_some() || color.is_some() || bar.is_some() || support.is_some();
        has_mark.then(|| TreeNodeMark {
            node: to_u32(id.index()),
            text,
            color,
            bar_from: bar.map(|b| b.0),
            bar_to: bar.map(|b| b.1),
            support,
        })
    }

    // `scheme` on this tree's support values, with the names given and
    // custom cutoffs on value `part`.
    fn classifier(&self, scheme: SupportScheme, part: Option<u32>) -> SupportClassifier {
        // Collapsed branches still count, so values keep their scale.
        let parts = SupportParts::detect(self.view.source_tree()).with_names(&self.support_names);
        SupportClassifier::with_parts(scheme, parts).with_part(part.unwrap_or(0) as usize)
    }

    // Support class of `id` when symbols are on.
    fn support_class(&self, id: NodeId) -> Option<TreeSupportClass> {
        let classifier = self.symbols.as_ref()?;
        classifier
            .classify(self.view.tree(), id)
            .map(|class| match class {
                SupportClass::Strong => TreeSupportClass::Strong,
                SupportClass::Weak => TreeSupportClass::Weak,
            })
    }

    // Layers with intervals anywhere in the tree.
    fn bar_layers(&self) -> Vec<u32> {
        let tree = self.view.tree();
        (0..self.layers.len())
            .filter(|&i| {
                tree.preorder()
                    .any(|id| matches!(self.layers[i].value(tree, id), Some(LayerValue::Range(..))))
            })
            .map(to_u32)
            .collect()
    }

    fn refresh_tip_varies(&mut self) {
        let tree = self.view.tree();
        self.tip_varies = self
            .layers
            .iter()
            .map(|layer| tip_values_vary(layer.as_ref(), tree))
            .collect();
    }
}

fn to_scheme(preset: TreeSupportPreset, weak: f64, strong: f64) -> anyhow::Result<SupportScheme> {
    Ok(match preset {
        TreeSupportPreset::Bootstrap => SupportScheme::Bootstrap,
        TreeSupportPreset::UfBoot => SupportScheme::UfBoot,
        TreeSupportPreset::Posterior => SupportScheme::Posterior,
        TreeSupportPreset::AlrtUfBoot => SupportScheme::AlrtUfBoot,
        TreeSupportPreset::Custom => SupportScheme::custom(weak, strong)?,
    })
}

/// Trees in a file, counted without building them.
pub fn count_tree_file(path: String) -> anyhow::Result<u32> {
    Ok(to_u32(count_trees(Path::new(&path), TreeFmt::Auto)?))
}

fn to_overview(kind: TreeOverviewKind) -> OverviewKind {
    match kind {
        TreeOverviewKind::Profile => OverviewKind::Profile,
        TreeOverviewKind::Lineages => OverviewKind::Lineages,
        TreeOverviewKind::TipDepths => OverviewKind::TipDepths,
        TreeOverviewKind::BranchLengths => OverviewKind::BranchLengths,
        TreeOverviewKind::Support => OverviewKind::Support,
        TreeOverviewKind::NodeAges => OverviewKind::NodeAges,
    }
}

fn from_overview(kind: OverviewKind) -> TreeOverviewKind {
    match kind {
        OverviewKind::Profile => TreeOverviewKind::Profile,
        OverviewKind::Lineages => TreeOverviewKind::Lineages,
        OverviewKind::TipDepths => TreeOverviewKind::TipDepths,
        OverviewKind::BranchLengths => TreeOverviewKind::BranchLengths,
        OverviewKind::Support => TreeOverviewKind::Support,
        OverviewKind::NodeAges => TreeOverviewKind::NodeAges,
    }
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

// Whether `a` and `b` name the same file, following links when both exist.
fn same_file(a: &Path, b: &Path) -> bool {
    match (fs::canonicalize(a), fs::canonicalize(b)) {
        (Ok(a), Ok(b)) => a == b,
        _ => a == b,
    }
}

// Whether any internal node of `tree` has support.
fn has_support(tree: &Tree) -> bool {
    tree.preorder().any(|id| !node_support(tree, id).is_empty())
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

    fn tip_format(find: &str, replace: &str, is_regex: bool) -> TreeTipFormat {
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

    #[test]
    fn test_figure_scene_matches_rows() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        handle
            .set_tip_format(tip_format(r"^Taxon_(\w)$", "Rattus_rattus_$1", true))
            .expect("Failed setting tip format");
        let clade = handle
            .view
            .tree()
            .parent(handle.view.row_node(0))
            .expect("Failed finding a clade");
        handle.view.toggle_fold(clade);
        let rows = TreeFigureRows {
            scale: TreeLayoutScale::Lengths,
            layers: vec![0],
            color: None,
            bar_layer: None,
            decimals: None,
        };
        let scene = handle.figure_scene(rows);
        assert_eq!(scene.row_count, handle.view.row_count());
        assert_eq!(scene.tips.len(), scene.row_count);
        assert!(scene.tips.iter().any(|t| t.folded_tips.is_some()));
        // Tip names keep the viewer's italics.
        let tip = scene
            .tips
            .iter()
            .find(|t| t.folded_tips.is_none())
            .expect("Failed finding a tip");
        assert!(tip.label[0].italic);
        assert_eq!(tip.label[0].text, "Rattus rattus");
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
        }
    }

    fn spec(style: TreeMarkStyle, label: &str) -> TreeMarkSpec {
        TreeMarkSpec {
            style,
            color: 0xFFD9_5F02,
            label: label.to_string(),
            reach: TreeBoxReach::Names,
            radius: 0,
            align: TreeLabelAlign::Center,
            align_to: TreeMarkAlign::Clade,
        }
    }

    #[test]
    fn test_edit_clade_marks() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let ab = handle
            .node_info(tip_node(&handle, "Taxon_A"), None)
            .and_then(|info| info.parent)
            .expect("Failed finding a clade");
        handle.add_clade_marks(vec![ab], spec(TreeMarkStyle::Label, "Old"));
        let entries = handle.clade_marks_on(vec![ab]);
        assert_eq!(entries.len(), 1);
        assert_eq!(entries[0].spec.label, "Old");
        assert_eq!(entries[0].spec.align_to, TreeMarkAlign::Clade);
        assert_eq!(entries[0].tips, 2);
        let index = entries[0].index;
        // Another style is refused, as is a missing mark.
        assert!(!handle.update_clade_mark(index, spec(TreeMarkStyle::Box, "")));
        assert!(!handle.update_clade_mark(9, spec(TreeMarkStyle::Label, "X")));
        let edited = TreeMarkSpec {
            align: TreeLabelAlign::Top,
            align_to: TreeMarkAlign::Tree,
            color: 0xFF00_0000,
            ..spec(TreeMarkStyle::Label, " New ")
        };
        assert!(handle.update_clade_mark(index, edited));
        let marks = handle.clade_marks(TreeLayoutScale::Lengths);
        assert_eq!(marks.len(), 1);
        assert_eq!(marks[0].label, "New");
        assert_eq!(marks[0].align, TreeLabelAlign::Top);
        assert_eq!(marks[0].align_to, TreeMarkAlign::Tree);
        assert_eq!(marks[0].color, 0xFF00_0000);
        assert!(!marks[0].name_tips.is_empty());

        handle.add_clade_marks(vec![ab], spec(TreeMarkStyle::Box, ""));
        let index = handle
            .clade_marks_on(vec![ab])
            .into_iter()
            .find(|e| e.spec.style == TreeMarkStyle::Box)
            .expect("Failed finding the box")
            .index;
        let boxed = TreeMarkSpec {
            reach: TreeBoxReach::Tips,
            radius: 60,
            ..spec(TreeMarkStyle::Box, "")
        };
        assert!(handle.update_clade_mark(index, boxed));
        let entry = &handle.clade_marks_on(vec![ab])[index as usize];
        assert_eq!(
            (entry.spec.reach, entry.spec.radius),
            (TreeBoxReach::Tips, 60)
        );
    }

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
    fn test_clade_marks() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let parent = |handle: &TreeHandle, tip: &str| {
            handle
                .node_info(tip_node(handle, tip), None)
                .and_then(|info| info.parent)
                .expect("Failed finding a clade")
        };
        let ab = parent(&handle, "Taxon_A");
        let cde = parent(&handle, "Taxon_C");
        let red = 0xFFD9_5F02;
        assert_eq!(
            handle.add_clade_marks(vec![ab], spec(TreeMarkStyle::Branches, "")),
            1
        );
        // A box replaces the branch highlight; a label sits beside it.
        let boxed = TreeMarkSpec {
            reach: TreeBoxReach::Tips,
            radius: 40,
            ..spec(TreeMarkStyle::Box, "")
        };
        handle.add_clade_marks(vec![ab], boxed);
        let label = TreeMarkSpec {
            align: TreeLabelAlign::Bottom,
            ..spec(TreeMarkStyle::Label, " Clade X ")
        };
        // Two clades make one bar.
        assert_eq!(handle.add_clade_marks(vec![ab, cde], label), 1);
        assert_eq!(handle.clade_mark_count(), 2);
        let marks = handle.clade_marks(TreeLayoutScale::Lengths);
        let boxed: Vec<&TreeCladeMark> = marks
            .iter()
            .filter(|m| m.style == TreeMarkStyle::Box)
            .collect();
        assert_eq!(boxed.len(), 1);
        assert_eq!(
            (boxed[0].node, boxed[0].top_y, boxed[0].bottom_y),
            (ab, 0.0, 1.0)
        );
        assert_eq!(boxed[0].color, red);
        assert_eq!((boxed[0].reach, boxed[0].radius), (TreeBoxReach::Tips, 40));
        assert!(boxed[0].tips_x > boxed[0].x);
        let labels: Vec<&TreeCladeMark> = marks
            .iter()
            .filter(|m| m.style == TreeMarkStyle::Label)
            .collect();
        assert_eq!(labels.len(), 1);
        assert_eq!(labels[0].label, "Clade X");
        assert_eq!(labels[0].align, TreeLabelAlign::Bottom);
        assert_eq!(labels[0].top_y, 0.0);
        assert!(labels[0].bottom_y > 1.0);
        // One of the two clades holds only part of the label's tips.
        assert_eq!(handle.clade_mark_count_on(vec![cde]), 0);
        assert_eq!(handle.clade_mark_count_on(vec![ab]), 1);
        assert_eq!(handle.clade_mark_count_on(vec![ab, cde]), 2);

        // Marks follow their clades when the tree is rerooted.
        let tip_e = tip_node(&handle, "Taxon_E");
        handle.root_on(tip_e).expect("Failed rerooting");
        let ab = parent(&handle, "Taxon_A");
        let marks = handle.clade_marks(TreeLayoutScale::Lengths);
        assert!(marks
            .iter()
            .any(|m| m.node == ab && m.style == TreeMarkStyle::Box));

        // Figure sources record the marks, and figures draw them.
        let rows = TreeFigureRows {
            scale: TreeLayoutScale::Lengths,
            layers: vec![0],
            color: None,
            bar_layer: None,
            decimals: None,
        };
        let scene = handle.figure_scene(rows.clone());
        assert_eq!(scene.clade_boxes.len(), 1);
        assert!(!scene.clade_bars.is_empty());
        let json = handle
            .figure_source(rows.clone(), figure_settings(), None)
            .expect("Failed writing the source");
        let source: RecipeSource = serde_json::from_str(&json).expect("Failed reading source");
        let settings: TreeSourceSettings =
            serde_json::from_value(source.settings).expect("Failed reading settings");
        assert_eq!(settings.marks.len(), 2);
        let again = TreeHandle::from_figure_settings(Path::new(&fixture("simple.nwk")), &settings)
            .expect("Failed opening again");
        assert_eq!(again.figure_scene(rows).clade_boxes, scene.clade_boxes);

        // The box goes; the label covers more than this clade.
        assert_eq!(handle.remove_clade_marks(vec![ab]), 1);
        assert_eq!(handle.clade_mark_count(), 1);
        handle.clear_clade_marks();
        assert!(handle.clade_marks(TreeLayoutScale::Lengths).is_empty());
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
    fn test_fold_and_navigate() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let tip = handle.row_node(0).unwrap();
        let info = handle.node_info(tip, None).unwrap();
        assert!(info.is_leaf);
        assert_eq!(info.values[0].name, "Lengths");
        let clade = info.parent.unwrap();
        assert!(handle.toggle_fold(clade));
        assert_eq!(handle.row_count(), 4);
        assert!(handle.node_info(clade, None).unwrap().is_folded);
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

    #[test]
    fn test_support_symbols() {
        let mut handle = TreeHandle::open(fixture("support.nwk"), 0).expect("Failed opening tree");
        let classes = |handle: &TreeHandle| -> Vec<TreeSupportClass> {
            let page = handle.rows(0, 7, TreeLayoutScale::Lengths, Vec::new(), None, None, None);
            page.marks.iter().filter_map(|m| m.support).collect()
        };
        assert!(classes(&handle).is_empty());

        handle
            .set_support_symbols(Some(TreeSupportPreset::AlrtUfBoot), 0.0, 0.0, None)
            .expect("Failed setting symbols");
        let found = classes(&handle);
        assert_eq!(
            found
                .iter()
                .filter(|c| **c == TreeSupportClass::Strong)
                .count(),
            1
        );
        assert_eq!(
            found
                .iter()
                .filter(|c| **c == TreeSupportClass::Weak)
                .count(),
            2
        );
        let shape = handle
            .shape_layout(TreeShapeKind::Circular, TreeLayoutScale::Lengths, 0.0)
            .expect("Failed laying out shape");
        assert_eq!(shape.iter().filter(|p| p.support.is_some()).count(), 3);

        assert!(handle
            .set_support_symbols(Some(TreeSupportPreset::Custom), 90.0, 40.0, None)
            .is_err());
        handle
            .set_support_symbols(Some(TreeSupportPreset::Custom), 40.0, 90.0, Some(1))
            .expect("Failed setting custom cutoffs");
        // UFboot values 99, 96, 80 pass; 50 is above 40 too.
        assert_eq!(classes(&handle).len(), 4);
        handle
            .set_support_symbols(None, 0.0, 0.0, None)
            .expect("Failed turning symbols off");
        assert!(classes(&handle).is_empty());

        let info = handle.support_info(Some(TreeSupportPreset::UfBoot), 0.0, 0.0, None);
        assert!(info.has_support);
        assert!(!info.is_fraction);
        assert_eq!((info.weak, info.strong), (70.0, 95.0));
        assert_eq!(info.strong_text, "≥95");
        assert_eq!(info.weak_text, "70–95");
        assert_eq!(info.label, "UFboot");
        let plain = TreeHandle::open(fixture("bootstrap_unrooted.nwk"), 0).expect("Failed opening");
        assert!(!plain.support_info(None, 0.0, 0.0, None).has_support);
    }

    #[test]
    fn test_support_names() {
        let mut handle =
            TreeHandle::open(fixture("iqtree_abayes.nwk"), 0).expect("Failed opening tree");
        let summary = handle.summary();
        assert_eq!(summary.support_layers, 3);
        assert_eq!(
            &summary.layers[..4],
            ["SH-aLRT", "aBayes", "UFboot", "Lengths"]
        );
        let info = handle.support_info(Some(TreeSupportPreset::Posterior), 0.0, 0.0, None);
        assert_eq!(info.part_name, "aBayes");
        assert!(info.is_fraction);
        assert_eq!((info.weak, info.strong), (0.5, 0.95));

        handle
            .set_support_symbols(Some(TreeSupportPreset::Custom), 0.5, 0.9, Some(1))
            .expect("Failed setting symbols");
        handle.set_support_names(vec![String::from("alrt"), String::from("bayes")]);
        let summary = handle.summary();
        assert_eq!(&summary.layers[..3], ["alrt", "bayes", "UFboot"]);
        let info = handle.support_info(Some(TreeSupportPreset::Custom), 0.5, 0.9, Some(1));
        assert_eq!(info.parts, ["alrt", "bayes", "UFboot"]);
        assert_eq!(info.part_name, "bayes");
        let page = handle.rows(
            0,
            7,
            TreeLayoutScale::Lengths,
            vec![0, 1, 2],
            None,
            None,
            None,
        );
        let ab = page
            .marks
            .iter()
            .find(|m| m.text.as_deref() == Some("82.1/0.97/99"));
        assert_eq!(ab.and_then(|m| m.support), Some(TreeSupportClass::Strong));
        // Support labels are not clade names.
        assert!(handle.named_clades().is_empty());
    }

    #[test]
    fn test_missing_support_value() {
        let handle =
            TreeHandle::open(fixture("support_missing.nwk"), 0).expect("Failed opening tree");
        let summary = handle.summary();
        assert_eq!(&summary.layers[..3], ["SH-aLRT", "aBayes", "UFboot"]);
        let texts = |layer: u32| -> Vec<String> {
            handle
                .rows(
                    0,
                    5,
                    TreeLayoutScale::Lengths,
                    vec![layer],
                    None,
                    None,
                    None,
                )
                .marks
                .into_iter()
                .filter_map(|m| m.text)
                .collect()
        };
        // `82/NA/99` keeps 99 as UFboot instead of moving it to aBayes.
        assert_eq!(texts(2), ["99", "96"]);
        assert_eq!(texts(1), ["0.4"]);
        // Labels with a missing value are not clade names.
        assert!(handle.named_clades().is_empty());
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

    #[test]
    fn test_support_source() {
        let mut handle = TreeHandle::open(fixture("iqtree_concord.cf.tree.nex"), 0)
            .expect("Failed opening tree");
        // IQ-TREE `label` holds the support, so it is not a layer of its own.
        assert!(handle.support_info(None, 50.0, 70.0, None).has_support);
        assert!(!handle.summary().layers.contains(&String::from("label")));
        let sources = handle.support_sources();
        assert_eq!(sources[0], "auto");
        assert!(sources.contains(&String::from("gCF")));
        assert!(sources.contains(&String::from("label")));

        let root = handle.view.tree().root().index() as u32;
        handle
            .set_support_source(String::from("gCF"), root)
            .expect("Failed setting source");
        assert_eq!(handle.support_source(), "gCF");
        assert!(handle.summary().layers.contains(&String::from("label")));

        // Node labels hold no support in this tree.
        handle
            .set_support_source(String::from("node-label"), root)
            .expect("Failed setting source");
        assert!(!handle.support_info(None, 50.0, 70.0, None).has_support);
    }

    // A fresh folder for files a test writes, removed by the caller.
    fn temp_dir(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("segui-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).expect("Failed creating temp dir");
        dir
    }

    fn tip_node(handle: &TreeHandle, name: &str) -> u32 {
        handle.find_tips(name.to_string())[0]
    }

    #[test]
    fn test_edited_tip_names_show_everywhere() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let node = tip_node(&handle, "Taxon_A");
        assert_eq!(handle.file_tip_name(node).as_deref(), Some("Taxon_A"));
        assert!(handle.set_tip_name(node, Some(String::from("Rattus rattus"))));
        let info = handle.node_info(node, None).expect("Failed reading node");
        assert_eq!(info.label.as_deref(), Some("Rattus rattus"));
        assert_eq!(handle.find_tips(String::from("rattus")), vec![node]);
        assert!(handle.find_tips(String::from("Taxon_A")).is_empty());
        let newick = handle.subtree_newick(0).expect("Failed writing subtree");
        assert!(newick.contains("Rattus"), "{newick}");
        assert_eq!(handle.edited_tip_count(), 1);
        // The file's name clears the edit; internal nodes cannot be edited.
        assert!(handle.set_tip_name(node, Some(String::from("Taxon_A"))));
        assert_eq!(handle.edited_tip_count(), 0);
        assert!(!handle.set_tip_name(0, Some(String::from("Root"))));
    }

    // Rows of a figure that draws the first layer.
    fn plain_rows() -> TreeFigureRows {
        TreeFigureRows {
            scale: TreeLayoutScale::Lengths,
            layers: vec![0],
            color: None,
            bar_layer: None,
            decimals: None,
        }
    }

    fn source_settings_json(handle: &TreeHandle) -> serde_json::Value {
        let json = handle
            .figure_source(plain_rows(), figure_settings(), None)
            .expect("Failed writing the source");
        let source: RecipeSource = serde_json::from_str(&json).expect("Failed reading source");
        source.settings
    }

    #[test]
    fn test_restore_figure() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        handle
            .root_on(tip_node(&handle, "Taxon_E"))
            .expect("Failed rerooting");
        let a = tip_node(&handle, "Taxon_A");
        let ab = handle.node_info(a, None).unwrap().parent.unwrap();
        handle.set_tip_name(a, Some(String::from("Renamed")));
        handle.add_clade_marks(vec![ab], spec(TreeMarkStyle::Box, ""));
        handle.toggle_fold(ab);
        let settings = source_settings_json(&handle);

        let mut again = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let restored = again
            .restore_figure(settings.to_string())
            .expect("Failed restoring");
        assert_eq!(restored.rows.expect("Failed keeping rows").layers, vec![0]);
        assert_eq!(restored.collapse, None);
        // Nothing is lost or added by opening a figure again.
        assert_eq!(source_settings_json(&again), settings);
        assert!(again.restore_figure(String::from("{}")).is_err());
    }

    #[test]
    fn test_figure_of_clade() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let c = tip_node(&handle, "Taxon_C");
        let cde = handle.node_info(c, None).unwrap().parent.unwrap();
        let a = tip_node(&handle, "Taxon_A");
        let ab = handle.node_info(a, None).unwrap().parent.unwrap();
        handle.add_clade_marks(vec![ab], spec(TreeMarkStyle::Box, ""));
        handle.add_clade_marks(vec![cde], spec(TreeMarkStyle::Branches, ""));
        let tips = handle.clade_tips(cde);
        assert_eq!(
            tips.len(),
            handle.view.tips_below(handle.node(cde).unwrap())
        );
        assert!(handle.clade_tips(c).is_empty());
        let json = handle
            .figure_source(plain_rows(), figure_settings(), Some(tips.clone()))
            .expect("Failed writing the source");
        let source: RecipeSource = serde_json::from_str(&json).expect("Failed reading source");
        assert_eq!(
            source.name,
            Some(format!("simple.nwk · {} tips", tips.len()))
        );
        let settings: TreeSourceSettings =
            serde_json::from_value(source.settings).expect("Failed reading settings");
        let again = TreeHandle::from_figure_settings(Path::new(&fixture("simple.nwk")), &settings)
            .expect("Failed opening again");
        let scene = again
            .source_scene(&settings)
            .expect("Failed drawing the clade");
        assert_eq!(scene.row_count, tips.len());
        assert_eq!(scene.tips.len(), tips.len());
        let ys: Vec<f64> = scene.tips.iter().map(|t| t.y).collect();
        assert_eq!(ys.iter().copied().fold(f64::MAX, f64::min), 0.0);
        assert_eq!(scene.x_range.0, 0.0);
        let far = scene.tips.iter().map(|t| t.x).fold(0.0, f64::max);
        assert!(far > 0.0 && (scene.x_range.1 - far).abs() < 1e-9);
        assert!(scene.branches.iter().all(|b| b.from >= -1e-9));
        // Marks of other clades stay out.
        assert!(scene.clade_boxes.is_empty());
        assert_eq!(scene.highlights.len(), 1);

        // Folded in the tree, the clade alone is folded too.
        handle.toggle_fold(cde);
        let json = handle
            .figure_source(plain_rows(), figure_settings(), Some(tips.clone()))
            .expect("Failed writing the source");
        let source: RecipeSource = serde_json::from_str(&json).expect("Failed reading source");
        let settings: TreeSourceSettings =
            serde_json::from_value(source.settings).expect("Failed reading settings");
        let again = TreeHandle::from_figure_settings(Path::new(&fixture("simple.nwk")), &settings)
            .expect("Failed opening again");
        let scene = again
            .source_scene(&settings)
            .expect("Failed drawing the folded clade");
        assert_eq!(scene.row_count, 1);
        assert_eq!(scene.tips[0].folded_tips, Some(tips.len()));
        assert_eq!(scene.tips[0].y, 0.0);
        // The branch above gives it a width.
        assert_eq!(scene.branches.len(), 1);
        assert_eq!(scene.x_range, (0.0, scene.tips[0].x));
        assert!(scene.tips[0].x > 0.0);
        let size = tree_scene_size(&scene, figure_settings()).expect("Failed sizing the figure");
        assert!(size.width_pt.is_finite() && size.width_pt > 0.0);

        let missing = Some(vec![String::from("Taxon_A"), String::from("Taxon_E")]);
        assert!(handle
            .figure_source(plain_rows(), figure_settings(), missing)
            .is_err());
    }

    #[test]
    fn test_figure_source_after_overwrite() {
        let dir = temp_dir("source-overwrite");
        let path = dir.join("tree.nwk");
        fs::copy(fixture("simple.nwk"), &path).expect("Failed copying fixture");
        let file = path.to_string_lossy().into_owned();
        let mut handle = TreeHandle::open(file.clone(), 0).expect("Failed opening tree");
        handle
            .root_on(tip_node(&handle, "Taxon_E"))
            .expect("Failed rerooting");
        let a = tip_node(&handle, "Taxon_A");
        for (tip, name) in [("Taxon_A", "Renamed"), ("Taxon_E", "Outgroup")] {
            handle.set_tip_name(tip_node(&handle, tip), Some(String::from(name)));
        }
        let ab = handle.node_info(a, None).unwrap().parent.unwrap();
        handle.toggle_fold(ab);
        handle
            .save(file, TreeSaveFormat::Newick, true)
            .expect("Failed saving");
        // Named again after saving.
        handle.set_tip_name(a, Some(String::from("Renamed twice")));

        // The file now holds the new names, so the figure finds its tips.
        let settings: TreeSourceSettings =
            serde_json::from_value(source_settings_json(&handle)).expect("Failed reading settings");
        let again =
            TreeHandle::from_figure_settings(&path, &settings).expect("Failed opening again");
        assert_eq!(again.row_count(), handle.row_count());
        assert_eq!(again.edited_tip_count(), 1);
        assert!(!again.find_tips(String::from("Renamed twice")).is_empty());
        assert!(!again.find_tips(String::from("Outgroup")).is_empty());
        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn test_save_overwrite_keeps_other_trees() {
        let dir = temp_dir("save-overwrite");
        let path = dir.join("trees.nex");
        fs::copy(fixture("simple_trees.nex"), &path).expect("Failed copying fixture");
        let path = path.to_string_lossy().into_owned();
        let mut handle = TreeHandle::open(path.clone(), 1).expect("Failed opening tree");
        assert_eq!(handle.source_format(), TreeSaveFormat::Nexus);
        let node = tip_node(&handle, "Gorilla");
        handle.set_tip_name(node, Some(String::from("Gorilla_beringei")));
        let written = handle
            .save(path.clone(), TreeSaveFormat::Nexus, true)
            .expect("Failed saving");
        assert_eq!(written, 2);
        assert_eq!(count_tree_file(path.clone()).expect("Failed counting"), 2);
        let first = TreeHandle::open(path.clone(), 0).expect("Failed opening first");
        assert!(!first.find_tips(String::from("Gorilla_gorilla")).is_empty());
        let second = TreeHandle::open(path, 1).expect("Failed opening second");
        assert!(!second
            .find_tips(String::from("Gorilla_beringei"))
            .is_empty());
        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn test_save_checks_format_and_extension() {
        let dir = temp_dir("save-format");
        let handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        assert_eq!(handle.save_formats()[0], TreeSaveFormat::Newick);
        let wrong = dir.join("copy.nwk").to_string_lossy().into_owned();
        assert!(handle.save(wrong, TreeSaveFormat::Nexus, false).is_err());
        let nexus = dir.join("copy.nex").to_string_lossy().into_owned();
        assert_eq!(
            handle
                .save(nexus.clone(), TreeSaveFormat::Nexus, false)
                .ok(),
            Some(1)
        );
        let copy = TreeHandle::open(nexus, 0).expect("Failed opening copy");
        assert_eq!(copy.source_format(), TreeSaveFormat::Nexus);

        // Networks only fit Extended Newick.
        let network = dir.join("network.nwk");
        fs::write(&network, "((A,(B)#H1),(#H1,C));").expect("Failed writing network");
        let handle = TreeHandle::open(network.to_string_lossy().into_owned(), 0)
            .expect("Failed opening network");
        assert_eq!(handle.save_formats(), vec![TreeSaveFormat::ExtendedNewick]);
        let out = dir.join("network.nex").to_string_lossy().into_owned();
        assert!(handle.save(out, TreeSaveFormat::Nexus, false).is_err());
        let _ = fs::remove_dir_all(dir);
    }
}
