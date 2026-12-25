//! Highlighted and labeled clades of a tree.

use flutter_rust_bridge::frb;
use segul_core::color::Rgb;
use segul_core::core::tree::figure::place_clade_marks;
use segul_core::core::tree::recipe::{
    CladeBoxReach, CladeLabelAlign, CladeLabelDirection, CladeLabelStyle, CladeMark,
    CladeMarkAlign, CladeMarkKind, SilhouetteSide, SILHOUETTE_SIZE, SILHOUETTE_SIZE_RANGE,
};
use segul_core::core::tree::view::{LayerValue, TreeScale};
use segul_core::parser::tree::NodeId;

use crate::api::silhouette::FigureSilhouette;

use super::{
    to_scale, to_u32, TreeBoxReach, TreeCladeMark, TreeColorBy, TreeHandle, TreeLabelAlign,
    TreeLabelDirection, TreeLayoutScale, TreeMarkAlign, TreeMarkEntry, TreeMarkSpec, TreeMarkStyle,
    TreeMarkTip, TreeNodeMark, TreeSilhouetteSide, TreeTipName,
};

fn to_side(side: TreeSilhouetteSide) -> SilhouetteSide {
    match side {
        TreeSilhouetteSide::Before => SilhouetteSide::Before,
        TreeSilhouetteSide::After => SilhouetteSide::After,
        TreeSilhouetteSide::Above => SilhouetteSide::Above,
        TreeSilhouetteSide::Below => SilhouetteSide::Below,
        TreeSilhouetteSide::Node => SilhouetteSide::Node,
    }
}

fn from_side(side: SilhouetteSide) -> TreeSilhouetteSide {
    match side {
        SilhouetteSide::Before => TreeSilhouetteSide::Before,
        SilhouetteSide::After => TreeSilhouetteSide::After,
        SilhouetteSide::Above => TreeSilhouetteSide::Above,
        SilhouetteSide::Below => TreeSilhouetteSide::Below,
        SilhouetteSide::Node => TreeSilhouetteSide::Node,
    }
}

pub(super) fn to_mark_align(align: TreeMarkAlign) -> CladeMarkAlign {
    match align {
        TreeMarkAlign::Tree => CladeMarkAlign::Tree,
        TreeMarkAlign::Clade => CladeMarkAlign::Clade,
    }
}

// What a mark of `spec` draws.
pub(super) fn mark_kind(spec: &TreeMarkSpec) -> CladeMarkKind {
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
            style: label_style(spec),
        },
        TreeMarkStyle::Silhouette => {
            let (lo, hi) = SILHOUETTE_SIZE_RANGE;
            CladeMarkKind::Silhouette {
                silhouette: spec
                    .silhouette
                    .as_ref()
                    .map(FigureSilhouette::to_core)
                    .unwrap_or_default(),
                side: to_side(spec.side),
                size: spec.size.clamp(lo, hi),
                flip: spec.flip,
                align_to: to_mark_align(spec.align_to),
                opacity: spec.opacity.min(100),
                each_tip: spec.each_tip && !to_side(spec.side).is_at_node(),
            }
        }
    }
}

// Whether `spec` can be drawn: a silhouette needs a drawing SEGUL accepts.
fn is_drawable(spec: &TreeMarkSpec) -> bool {
    spec.style != TreeMarkStyle::Silhouette
        || spec
            .silhouette
            .as_ref()
            .is_some_and(|s| s.to_core().validate().is_ok())
}

// Text size and style, and bar width, of a label of `spec`.
pub(super) fn label_style(spec: &TreeMarkSpec) -> CladeLabelStyle {
    let (lo, hi) = CladeLabelStyle::SIZE_RANGE;
    CladeLabelStyle {
        text_size: spec.text_size.clamp(lo, hi),
        bold: spec.bold,
        italic: spec.italic,
        bar_width: spec.bar_width.clamp(lo, hi),
        shade: spec.shade,
        direction: match spec.direction {
            TreeLabelDirection::Horizontal => CladeLabelDirection::Horizontal,
            TreeLabelDirection::Vertical => CladeLabelDirection::Up,
        },
    }
}

// The settings of `mark`, as the viewer adds them.
pub(super) fn mark_spec(mark: &CladeMark) -> TreeMarkSpec {
    let mut spec = TreeMarkSpec {
        style: TreeMarkStyle::Branches,
        color: mark.color.to_argb(),
        label: String::new(),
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
        size: SILHOUETTE_SIZE,
        flip: false,
        opacity: 100,
        each_tip: false,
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
            style,
        } => {
            spec.style = TreeMarkStyle::Label;
            spec.text_size = style.text_size;
            spec.bold = style.bold;
            spec.italic = style.italic;
            spec.bar_width = style.bar_width;
            spec.shade = style.shade;
            spec.direction = match style.direction {
                CladeLabelDirection::Horizontal => TreeLabelDirection::Horizontal,
                CladeLabelDirection::Up => TreeLabelDirection::Vertical,
            };
            spec.label = text.clone();
            spec.align = match align {
                CladeLabelAlign::Top => TreeLabelAlign::Top,
                CladeLabelAlign::Center => TreeLabelAlign::Center,
                CladeLabelAlign::Bottom => TreeLabelAlign::Bottom,
            };
            spec.align_to = to_align_to(align_to);
        }
        CladeMarkKind::Silhouette {
            silhouette,
            side,
            size,
            flip,
            align_to,
            opacity,
            each_tip,
        } => {
            spec.style = TreeMarkStyle::Silhouette;
            spec.silhouette = Some(FigureSilhouette::from_core(silhouette));
            spec.side = from_side(*side);
            spec.opacity = *opacity;
            spec.each_tip = *each_tip;
            spec.size = *size;
            spec.flip = *flip;
            spec.align_to = to_align_to(align_to);
        }
    }
    spec
}

// Marks replace earlier ones of the same group on the same tips, so a label
// or silhouette can sit beside a highlight, and a silhouette at a node with
// those beside the names.
#[derive(PartialEq, Eq)]
enum MarkGroup {
    Highlight,
    Label,
    Silhouette,
    NodeSilhouette,
    TipSilhouettes,
}

impl MarkGroup {
    fn of(mark: &CladeMark) -> Self {
        match mark.kind {
            CladeMarkKind::Branches | CladeMarkKind::Box { .. } => Self::Highlight,
            CladeMarkKind::Label { .. } => Self::Label,
            CladeMarkKind::Silhouette { .. } if mark.is_at_node() => Self::NodeSilhouette,
            CladeMarkKind::Silhouette { .. } if mark.repeats() => Self::TipSilhouettes,
            CladeMarkKind::Silhouette { .. } => Self::Silhouette,
        }
    }
}

pub(super) fn to_label_align(align: TreeLabelAlign) -> CladeLabelAlign {
    match align {
        TreeLabelAlign::Top => CladeLabelAlign::Top,
        TreeLabelAlign::Center => CladeLabelAlign::Center,
        TreeLabelAlign::Bottom => CladeLabelAlign::Bottom,
    }
}

impl TreeHandle {
    /// Marks the clades of `nodes` as `spec` says. A branch or box
    /// highlight replaces an earlier highlight of a clade. A label draws
    /// one bar over the tips of all `nodes`, replacing an earlier label of
    /// the same tips, and so does a silhouette beside the names. One at a
    /// node is added to each clade. One that repeats takes the place of
    /// others that repeat on its tips. Returns how many marks were added;
    /// none when a silhouette cannot be drawn.
    #[frb(sync)]
    pub fn add_clade_marks(&mut self, nodes: Vec<u32>, spec: TreeMarkSpec) -> u32 {
        let ids: Vec<NodeId> = nodes.into_iter().filter_map(|n| self.node(n)).collect();
        if ids.is_empty() || !is_drawable(&spec) {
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
            )
            .with_label_style(label_style(&spec))],
            TreeMarkStyle::Silhouette if !to_side(spec.side).is_at_node() => {
                vec![CladeMark::capture_all(
                    &self.view,
                    &ids,
                    mark_kind(&spec),
                    color,
                )]
            }
            _ => {
                let kind = mark_kind(&spec);
                ids.iter()
                    .map(|&id| CladeMark::capture(&self.view, id, kind.clone(), color))
                    .collect()
            }
        };
        let added = marks.len();
        for mark in marks {
            let group = MarkGroup::of(&mark);
            if group == MarkGroup::TipSilhouettes {
                self.clear_tip_silhouettes(&mark.tips);
            }
            self.marks
                .retain(|m| m.tips != mark.tips || MarkGroup::of(m) != group);
            self.marks.push(mark);
        }
        self.refresh_groups();
        to_u32(added)
    }

    /// Removes the marks on the clades of `nodes`: highlights of those
    /// clades, and labels and silhouettes whose tips all lie in them.
    /// Returns how many.
    #[frb(sync)]
    pub fn remove_clade_marks(&mut self, nodes: Vec<u32>) -> u32 {
        let on = self.marks_on(&nodes);
        let mut index = 0;
        self.marks.retain(|_| {
            let keep = !on.contains(&index);
            index += 1;
            keep
        });
        self.refresh_groups();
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
        self.refresh_groups();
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
        let tree = self.view.tree();
        let tip_ids: std::collections::HashMap<&str, NodeId> = tree
            .leaves()
            .filter_map(|id| tree.label(id).map(|l| (l, id)))
            .collect();
        let places = place_clade_marks(&self.view, to_scale(scale), &self.marks);
        let names = self.name_rows(scale, &places);
        // A mark that repeats is one mark here, with all its tips.
        let mut last = None;
        places
            .into_iter()
            .filter(|place| last.replace(place.index) != Some(place.index))
            .map(|place| {
                let mark = &self.marks[place.index];
                let spec = mark_spec(mark);
                // Shades start at the leftmost tip shown of the label.
                let names_x = mark
                    .tips
                    .iter()
                    .filter_map(|t| tip_ids.get(t.as_str()).copied())
                    .filter(|&id| self.view.y(id).is_some())
                    .map(|id| self.view.x(id, to_scale(scale)))
                    .fold(f64::INFINITY, f64::min);
                let names_x = if names_x.is_finite() {
                    names_x
                } else {
                    place.x
                };
                let (nodes, name_tips) = if spec.style == TreeMarkStyle::Branches {
                    let nodes = place.nodes.iter().map(|id| to_u32(id.index())).collect();
                    (nodes, Vec::new())
                } else {
                    let name_tips = match (spec.style, spec.side) {
                        // Drawings after the names may reach past their rows.
                        (TreeMarkStyle::Silhouette, TreeSilhouetteSide::After) => {
                            let (top_y, bottom_y) = place.name_rows();
                            names.frontier(top_y, bottom_y)
                        }
                        // Drawings on each tip or at the node pass no others.
                        (TreeMarkStyle::Silhouette, side)
                            if mark.repeats() || to_side(side).is_at_node() =>
                        {
                            Vec::new()
                        }
                        _ => names.frontier(place.top_y, place.bottom_y),
                    };
                    (Vec::new(), name_tips)
                };
                let tips = if mark.is_silhouette() {
                    mark.shown_tips(&self.view)
                        .into_iter()
                        .map(|id| TreeMarkTip {
                            node: to_u32(id.index()),
                            x: self.view.x(id, to_scale(scale)),
                            y: self.view.y(id).unwrap_or_default(),
                            fold_height: self.view.is_folded(id).then(|| {
                                let span = self.view.fold_span(id);
                                span.map_or(0.0, |(top, bottom)| bottom - top)
                            }),
                        })
                        .collect()
                } else {
                    Vec::new()
                };
                let (top_y, bottom_y) = place.mark_rows;
                let node_y = self.view.y(place.node).unwrap_or((top_y + bottom_y) / 2.0);
                let ratio = mark
                    .silhouette()
                    .and_then(|s| s.aspect_ratio().ok())
                    .unwrap_or(1.0);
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
                    top_y,
                    bottom_y,
                    column: to_u32(place.column),
                    text_size: spec.text_size,
                    bold: spec.bold,
                    italic: spec.italic,
                    bar_width: spec.bar_width,
                    shade: spec.shade,
                    direction: spec.direction,
                    names_x,
                    nodes,
                    name_tips,
                    silhouette: spec.silhouette,
                    side: spec.side,
                    flip: spec.flip,
                    opacity: spec.opacity,
                    size: spec.size,
                    each_tip: mark.repeats(),
                    node_y,
                    tips,
                    ratio,
                    draw_top: place.draw_top,
                    draw_bottom: place.draw_bottom,
                }
            })
            .collect()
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
    /// Refuses another style, an index out of range, or a silhouette at a
    /// node when its tips form no clade. Returns whether the mark changed.
    #[frb(sync)]
    pub fn update_clade_mark(&mut self, index: u32, spec: TreeMarkSpec) -> bool {
        let Some(mark) = self.marks.get_mut(index as usize) else {
            return false;
        };
        if mark_spec(mark).style != spec.style || !is_drawable(&spec) {
            return false;
        }
        let changed = CladeMark {
            tips: mark.tips.clone(),
            kind: mark_kind(&spec),
            color: Rgb::from_argb(spec.color),
        };
        if changed.is_at_node() && changed.node(&self.view).is_none() {
            return false;
        }
        *mark = changed;
        true
    }

    /// Whether the silhouette at `index` marks one clade, so it can sit at
    /// its node.
    #[frb(sync)]
    pub fn clade_mark_has_node(&self, index: u32) -> bool {
        self.marks.get(index as usize).is_some_and(|mark| {
            let clade = CladeMark {
                kind: CladeMarkKind::Branches,
                ..mark.clone()
            };
            mark.tips.len() > 1 && clade.node(&self.view).is_some()
        })
    }

    /// Tips of the clades of `nodes` with their names as shown, from the top
    /// row down, each once.
    #[frb(sync)]
    pub fn tip_names_under(&self, nodes: Vec<u32>) -> Vec<TreeTipName> {
        let tree = self.view.tree();
        let mut seen = std::collections::HashSet::new();
        let mut names = Vec::new();
        for id in nodes.into_iter().filter_map(|n| self.node(n)) {
            let mut stack = vec![id];
            while let Some(id) = stack.pop() {
                if tree.is_leaf(id) {
                    if seen.insert(id) {
                        names.push(TreeTipName {
                            node: to_u32(id.index()),
                            name: self.shown_label(id).unwrap_or_default().to_string(),
                        });
                    }
                    continue;
                }
                let start = stack.len();
                stack.extend(tree.children(id));
                stack[start..].reverse();
            }
        }
        names
    }

    /// Silhouettes marking the tree, for their credits.
    #[frb(sync)]
    pub fn silhouettes(&self) -> Vec<FigureSilhouette> {
        self.marks
            .iter()
            .filter_map(CladeMark::silhouette)
            .map(FigureSilhouette::from_core)
            .collect()
    }

    // Takes `tips` out of the silhouettes that repeat beside their tips.
    fn clear_tip_silhouettes(&mut self, tips: &[String]) {
        let taken: std::collections::HashSet<&str> = tips.iter().map(String::as_str).collect();
        self.marks.retain_mut(|mark| {
            if mark.repeats() {
                mark.tips.retain(|tip| !taken.contains(tip.as_str()));
            }
            !mark.tips.is_empty()
        });
    }

    // Indexes of the marks on the clades of `nodes`: highlights of those
    // clades, and labels and silhouettes whose tips all lie in them.
    pub(super) fn marks_on(&self, nodes: &[u32]) -> Vec<usize> {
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
                if m.is_label() || m.is_silhouette() {
                    !m.tips.is_empty() && m.tips.iter().all(|t| tips.contains(t))
                } else {
                    m.node(&self.view).is_some_and(|id| ids.contains(&id))
                }
            })
            .map(|(i, _)| i)
            .collect()
    }

    pub(super) fn mark(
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
}

#[cfg(test)]
mod test {
    use segul_core::plot::typst::recipe::RecipeSource;

    use crate::api::silhouette::test::silhouette;

    use super::super::figure::test::figure_settings;
    use super::super::test::{fixture, spec, tip_node};
    use super::super::*;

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
            direction: TreeLabelDirection::Vertical,
            align: TreeLabelAlign::Top,
            align_to: TreeMarkAlign::Tree,
            color: 0xFF00_0000,
            ..spec(TreeMarkStyle::Label, " New ")
        };
        assert!(handle.update_clade_mark(index, edited.clone()));
        let marks = handle.clade_marks(TreeLayoutScale::Lengths);
        assert_eq!(marks.len(), 1);
        assert_eq!(marks[0].label, "New");
        assert_eq!((marks[0].text_size, marks[0].bar_width), (100, 100));
        // Text size and style, and bar width, are kept, sizes in range.
        let styled = TreeMarkSpec {
            text_size: 150,
            bold: true,
            italic: true,
            bar_width: 9000,
            ..spec(TreeMarkStyle::Label, "New")
        };
        assert!(handle.update_clade_mark(index, styled));
        let entry = &handle.clade_marks_on(vec![ab])[0].spec;
        assert_eq!(
            (entry.text_size, entry.bold, entry.italic, entry.bar_width),
            (150, true, true, 400)
        );
        let marks = handle.clade_marks(TreeLayoutScale::Lengths);
        assert_eq!((marks[0].text_size, marks[0].bar_width), (150, 400));
        assert!(handle.update_clade_mark(index, edited));
        let marks = handle.clade_marks(TreeLayoutScale::Lengths);
        assert_eq!(marks[0].align, TreeLabelAlign::Top);
        assert_eq!(marks[0].direction, TreeLabelDirection::Vertical);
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
    fn test_silhouettes() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let parent = |handle: &TreeHandle| {
            handle
                .node_info(tip_node(handle, "Taxon_A"), None)
                .and_then(|info| info.parent)
                .expect("Failed finding a clade")
        };
        let ab = parent(&handle);
        let before = TreeMarkSpec {
            silhouette: Some(silhouette("Rattus")),
            side: TreeSilhouetteSide::Before,
            flip: true,
            ..spec(TreeMarkStyle::Silhouette, "")
        };
        // Marks without a drawing are refused.
        let empty = spec(TreeMarkStyle::Silhouette, "");
        assert_eq!(handle.add_clade_marks(vec![ab], empty.clone()), 0);
        handle.add_clade_marks(vec![ab], spec(TreeMarkStyle::Box, ""));
        handle.add_clade_marks(vec![ab], spec(TreeMarkStyle::Label, "AB"));
        assert_eq!(handle.add_clade_marks(vec![ab], before.clone()), 1);
        // It replaces only an earlier silhouette.
        assert_eq!(handle.add_clade_marks(vec![ab], before.clone()), 1);
        assert_eq!(handle.clade_mark_count(), 3);
        assert_eq!(handle.silhouettes(), vec![silhouette("Rattus")]);

        let on = handle.clade_marks_on(vec![ab]);
        let entry = on
            .iter()
            .find(|e| e.spec.style == TreeMarkStyle::Silhouette)
            .expect("Failed finding the silhouette");
        assert_eq!(entry.spec.side, TreeSilhouetteSide::Before);
        assert!(entry.spec.flip);
        assert!(!handle.update_clade_mark(entry.index, empty));
        let after = TreeMarkSpec {
            side: TreeSilhouetteSide::After,
            size: 9000,
            ..before.clone()
        };

        let shown = |handle: &TreeHandle| {
            handle
                .clade_marks(TreeLayoutScale::Lengths)
                .into_iter()
                .find(|m| m.style == TreeMarkStyle::Silhouette)
                .expect("Failed placing the silhouette")
        };
        let mark = shown(&handle);
        assert_eq!((mark.ratio, mark.column), (2.0, 0));
        assert_eq!((mark.draw_top, mark.draw_bottom), (-0.5, 1.5));
        // Names it moves are compared among themselves.
        let names = handle.tip_name_frontier(TreeLayoutScale::Lengths);
        assert!(names.iter().any(|n| n.y <= 1.0));
        assert!(names.iter().any(|n| n.y > 1.0));

        assert!(handle.update_clade_mark(entry.index, after));
        let mark = shown(&handle);
        assert_eq!(mark.side, TreeSilhouetteSide::After);
        assert_eq!(mark.column, 1);
        assert_eq!(mark.draw_bottom - mark.draw_top, 5.0);

        // It follows its clade and draws again from the figure source.
        let tip_e = tip_node(&handle, "Taxon_E");
        handle.root_on(tip_e).expect("Failed rerooting");
        assert_eq!(shown(&handle).node, parent(&handle));
        let rows = TreeFigureRows {
            scale: TreeLayoutScale::Lengths,
            layers: Vec::new(),
            color: None,
            bar_layer: None,
            decimals: None,
        };
        let scene = handle.figure_scene(rows.clone());
        assert_eq!(scene.silhouettes.len(), 1);
        let ab = parent(&handle);
        let tips = vec!["Taxon_A".to_string(), "Taxon_B".to_string()];
        for clade in [None, Some(tips)] {
            let json = handle
                .figure_source(rows.clone(), figure_settings(), clade.clone())
                .expect("Failed writing the source");
            let source: RecipeSource = serde_json::from_str(&json).expect("Failed reading source");
            let settings: TreeSourceSettings =
                serde_json::from_value(source.settings).expect("Failed reading settings");
            let again =
                TreeHandle::from_figure_settings(Path::new(&fixture("simple.nwk")), &settings)
                    .and_then(|h| h.source_scene(&settings))
                    .expect("Failed opening again");
            let item = &again.silhouettes[0];
            if clade.is_none() {
                assert_eq!(again.silhouettes, scene.silhouettes);
            } else {
                // Kept on the two rows of the clade.
                assert_eq!((item.top_y, item.bottom_y), (0.0, 1.0));
                assert_eq!((item.draw_top, item.draw_bottom), (-0.5, 1.5));
            }
        }
        assert!(handle.remove_clade_marks(vec![ab]) > 0);
        assert!(handle.silhouettes().is_empty());
    }

    #[test]
    fn test_silhouettes_at_nodes_and_tips() {
        let mut handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let parent = |handle: &TreeHandle, tip: &str| {
            handle
                .node_info(tip_node(handle, tip), None)
                .and_then(|info| info.parent)
                .expect("Failed finding a clade")
        };
        let ab = parent(&handle, "Taxon_A");
        let cd = parent(&handle, "Taxon_C");
        let drawn = |side, each_tip| TreeMarkSpec {
            silhouette: Some(silhouette("Rattus")),
            side,
            each_tip,
            opacity: 40,
            ..spec(TreeMarkStyle::Silhouette, "")
        };
        // One at each node, and one mark for all tips, beside each other.
        let nodes = vec![ab, cd];
        let above = drawn(TreeSilhouetteSide::Above, false);
        assert_eq!(handle.add_clade_marks(nodes.clone(), above.clone()), 2);
        let each = drawn(TreeSilhouetteSide::Before, true);
        assert_eq!(handle.add_clade_marks(nodes.clone(), each.clone()), 1);
        let beside = drawn(TreeSilhouetteSide::After, false);
        assert_eq!(handle.add_clade_marks(vec![ab], beside), 1);
        assert_eq!(handle.clade_mark_count(), 4);
        // Another at a node replaces the one there.
        let below = drawn(TreeSilhouetteSide::Below, true);
        assert_eq!(handle.add_clade_marks(vec![ab], below), 1);
        assert_eq!(handle.clade_mark_count(), 4);

        let marks = handle.clade_marks(TreeLayoutScale::Lengths);
        assert_eq!(marks.len(), 4);
        let tips = handle.tip_names_under(nodes.clone());
        assert_eq!(tips[0].name, "Taxon_A");
        let repeated = marks
            .iter()
            .find(|m| m.each_tip)
            .expect("Failed finding the repeated silhouette");
        assert_eq!(repeated.tips.len(), tips.len());
        assert_eq!(repeated.tips[1].y, 1.0);
        assert_eq!(repeated.opacity, 40);
        let at_node = marks
            .iter()
            .find(|m| m.side == TreeSilhouetteSide::Below)
            .expect("Failed finding the silhouette at the node");
        // Drawings at a node never repeat.
        assert!(!at_node.each_tip);
        assert_eq!((at_node.node, at_node.node_y), (ab, 0.5));
        assert!(at_node.draw_top > at_node.node_y);

        // A tip has one repeated drawing; others keep theirs.
        let tip_a = tip_node(&handle, "Taxon_A");
        assert_eq!(handle.add_clade_marks(vec![tip_a], each), 1);
        let shown: Vec<usize> = handle
            .clade_marks(TreeLayoutScale::Lengths)
            .iter()
            .filter(|m| m.each_tip)
            .map(|m| m.tips.len())
            .collect();
        assert_eq!(shown, [tips.len() - 1, 1]);

        // Only marks on one clade can move to its node.
        let entries = handle.clade_marks_on(nodes);
        let entry = |each_tip, side| {
            entries
                .iter()
                .find(|e| e.spec.each_tip == each_tip && e.spec.side == side)
                .map(|e| e.index)
                .expect("Failed finding the mark")
        };
        let split = entry(true, TreeSilhouetteSide::Before);
        assert!(!handle.clade_mark_has_node(split));
        assert!(!handle.update_clade_mark(split, above.clone()));
        let one = entry(false, TreeSilhouetteSide::After);
        assert!(handle.clade_mark_has_node(one));
        assert!(handle.update_clade_mark(one, above));

        // Figures of the tree and of one clade draw them.
        let rows = TreeFigureRows {
            scale: TreeLayoutScale::Lengths,
            layers: Vec::new(),
            color: None,
            bar_layer: None,
            decimals: None,
        };
        let scene = handle.figure_scene(rows.clone());
        assert!(scene.silhouettes.iter().any(|s| s.repeats));
        let id = handle.node(cd).expect("Failed finding the node");
        let clade = handle.clade_scene(rows, id);
        let top = clade
            .silhouettes
            .iter()
            .find(|s| s.side.is_at_node())
            .expect("Failed drawing the clade's silhouette");
        assert_eq!(top.x, 0.0);
        assert!(top.y >= 0.0 && top.draw_top >= -0.5);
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
}
