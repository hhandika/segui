//! Figures of a tree, and the settings that redraw them.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::Path;

use anyhow::Context;
use flutter_rust_bridge::frb;
use segul_core::core::tree::figure::{
    LabelSpan, SceneBar, SceneBranch, SceneConnector, SceneNodeLabel, SceneSymbol, SceneTip,
    TreeScene,
};
use segul_core::core::tree::recipe::{CladeMark, TreeRooting, TreeViewState};
use segul_core::parser::tree::NodeId;
use segul_core::plot::typst::recipe::RecipeSource;

use super::{
    to_scale, to_u32, TreeFigureRows, TreeHandle, TreeLayoutScale, TreeNodeMark, TreeRestoredView,
    TreeSourceSettings, TreeSupportClass,
};
use crate::api::figure::{
    export_tree_scene, tree_scene_size, ExportCancel, FigureOptions, FigureSize, ReleaseMemory,
    TreeFigureSettings,
};
use crate::api::figure_compose::cached_sha256;

impl TreeHandle {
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
        let mut tip_groups = self.tip_groups().cloned();
        if let Some(groups) = &mut tip_groups {
            for tip in &mut groups.tips {
                if let Some(name) = saved.get(tip) {
                    tip.clone_from(name);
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
            tip_groups,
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
        self.refresh_symbols();
        self.tip_names = settings.tip_names.into_iter().collect();
        self.marks = settings.marks;
        self.set_tip_groups(settings.tip_groups);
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
        handle.refresh_symbols();
        if let Some(format) = &settings.tip_format {
            handle.set_tip_format(format.clone())?;
        }
        handle.tip_names = settings.tip_names.clone().into_iter().collect();
        handle.marks = settings.marks.clone();
        handle.set_tip_groups(settings.tip_groups.clone());
        handle.refresh_tip_varies();
        // A clade drawn alone shows inside folded ones; its own folds stay.
        if let Some(tips) = &settings.clade {
            let id = handle.find_clade(tips)?;
            handle.view.reveal(id);
        }
        Ok(handle)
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

    // Everything the viewer draws, for a figure.
    pub(super) fn figure_scene(&self, rows: TreeFigureRows) -> TreeScene {
        self.scene_of(rows, None)
    }

    // The scene of the clade of `top` alone, moved to the first row and to
    // where the root of a tree sits. A folded clade keeps the branch above it,
    // as nothing else gives the figure a width.
    pub(super) fn clade_scene(&self, rows: TreeFigureRows, top: NodeId) -> TreeScene {
        let view = &self.view;
        let scale = to_scale(rows.scale);
        let mut scene = self.scene_of(rows, Some(top));
        let x_top = view.x(top, scale);
        let is_folded = view.is_folded(top);
        let dx = match view.tree().parent(top) {
            Some(parent) if is_folded => view.x(parent, scale),
            _ => x_top,
        };
        let dy = view.row_span(top).map_or(0, |(first, _)| first) as f64;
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
            if let Some((top, bottom)) = &mut tip.fold_span {
                *top -= dy;
                *bottom -= dy;
            }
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
        scene.row_count = view.tips_below(top);
        let rows = scene.row_count.max(1) as f64;
        for item in &mut scene.silhouettes {
            item.top_y -= dy;
            item.bottom_y -= dy;
            // Kept on the rows of the clade, as on those of a tree.
            let height = (item.draw_bottom - item.draw_top).min(rows);
            let middle = (item.top_y + item.bottom_y) / 2.0;
            item.draw_top = (middle - height / 2.0).clamp(-0.5, rows - 0.5 - height);
            item.draw_bottom = item.draw_top + height;
        }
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
    pub(super) fn clade_nodes(&self, top: NodeId) -> Vec<NodeId> {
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
    pub(super) fn find_clade(&self, tips: &[String]) -> anyhow::Result<NodeId> {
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
    pub(super) fn clade_name(&self, id: NodeId) -> String {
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
    pub(super) fn scene_of(&self, rows: TreeFigureRows, top: Option<NodeId>) -> TreeScene {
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
                self.shown_spans(&item.label)
                    .into_iter()
                    .map(|span| LabelSpan {
                        text: span.text,
                        italic: span.is_italic,
                    })
                    .collect()
            };
            let id = self.node(item.node);
            let y = id.and_then(|id| view.y(id)).unwrap_or(item.row as f64);
            scene.tips.push(SceneTip {
                y,
                x: item.x,
                label,
                folded_tips: item.is_folded.then_some(item.tips as usize),
                fold_span: id.and_then(|id| view.fold_span(id)),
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
}

#[cfg(test)]
pub(super) mod test {
    use std::fs;

    use super::super::test::{fixture, plain_rows, spec, temp_dir, tip_format, tip_node};
    use super::super::*;
    use super::*;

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
        // The fold keeps the rows of its two tips.
        assert_eq!(scene.tips.len(), scene.row_count - 1);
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

    pub(in crate::api::tree_view) fn figure_settings() -> TreeFigureSettings {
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
    fn test_restore_tip_groups() {
        let open =
            || TreeHandle::open(fixture("shared_names.nwk"), 0).expect("Failed opening tree");
        let spans = |handle: &TreeHandle, label: &str| -> String {
            handle
                .tip_spans(label.to_string())
                .into_iter()
                .map(|s| s.text)
                .collect()
        };
        let tip = "Crocidura_nigripes_FMNH_218704";
        let mut handle = open();
        let group = TreeGroupSpec {
            words: 2,
            pattern: String::new(),
            abbreviate: true,
            hide_shared: true,
            mark: spec(TreeMarkStyle::Label, ""),
        };
        handle
            .group_tips(Vec::new(), group)
            .expect("Failed grouping");
        // Rerooting keeps the labels on their tips.
        handle
            .root_on(tip_node(&handle, tip))
            .expect("Failed rerooting");
        assert!(handle.has_tip_groups());
        assert_eq!(spans(&handle, tip), "FMNH_218704");
        handle.set_tip_groups_hidden(false);
        let settings = source_settings_json(&handle);

        // A figure opened again keeps the shared text shown.
        let mut again = open();
        again
            .restore_figure(settings.to_string())
            .expect("Failed restoring");
        assert!(again.has_tip_groups());
        assert!(!again.tip_groups_hidden());
        assert_eq!(spans(&again, tip), tip);

        // A figure without groups leaves none behind.
        let mut plain = open();
        let plain_settings = source_settings_json(&plain);
        plain
            .group_tips(
                Vec::new(),
                TreeGroupSpec {
                    words: 2,
                    pattern: String::new(),
                    abbreviate: false,
                    hide_shared: true,
                    mark: spec(TreeMarkStyle::Label, ""),
                },
            )
            .expect("Failed grouping");
        plain
            .restore_figure(plain_settings.to_string())
            .expect("Failed restoring");
        assert!(!plain.has_tip_groups());
        assert!(!plain.tip_groups_hidden());
        assert_eq!(spans(&plain, tip), tip);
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
        assert_eq!(scene.row_count, tips.len());
        assert_eq!(scene.tips.len(), 1);
        assert_eq!(scene.tips[0].folded_tips, Some(tips.len()));
        let (top, bottom) = scene.tips[0].fold_span.expect("Failed finding the fold");
        assert!(top >= 0.0 && bottom <= (tips.len() - 1) as f64);
        assert_eq!(scene.tips[0].y, (top + bottom) / 2.0);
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
}
