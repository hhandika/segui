//! Figures of a tree, and the settings that redraw them.

use std::collections::{BTreeMap, HashMap};
use std::path::Path;

use anyhow::Context;
use flutter_rust_bridge::frb;
use segul_core::core::figure::settings::TREE_SOURCE;
use segul_core::core::figure::tree::{clade_nodes, find_clade};
use segul_core::core::tree::figure::TreeScene;
use segul_core::core::tree::recipe::{TreeRooting, TreeViewState};
use segul_core::parser::tree::NodeId;
use segul_core::plot::typst::recipe::RecipeSource;

use super::{to_figure_rows, TreeFigureRows, TreeHandle, TreeRestoredView, TreeSourceSettings};
use crate::api::figure::{
    convert, export_tree_scene, tree_scene_size, ExportCancel, FigureOptions, FigureSize,
    ReleaseMemory, TreeFigureSettings,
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
        let mut state = self.source_settings(rows, &settings)?;
        let clade_name = match &clade {
            Some(tips) => Some(self.clade_name(find_clade(&self.view, tips)?)),
            None => None,
        };
        state.clade = clade.map(|tips| tips.iter().map(|t| self.saved_name(t)).collect());
        let mut source = RecipeSource::new(TREE_SOURCE, &self.path);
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
        settings: &TreeFigureSettings,
    ) -> anyhow::Result<TreeSourceSettings> {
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
        Ok(TreeSourceSettings {
            tree_index: self.index,
            view,
            support_names: self.support_names.clone(),
            tip_format: self.tip_format_input.clone(),
            symbols: self.symbols_input,
            tip_names,
            rows: to_figure_rows(rows),
            figure: convert(settings)?,
            marks,
            clade: None,
            tip_groups,
        })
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
        // Layers are numbered by the support source.
        let rows = is_same_source
            .then(|| convert(&settings.rows))
            .transpose()?;
        Ok(TreeRestoredView {
            collapse: view.collapse.map(|c| c.cutoff),
            rows,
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
        clade_nodes(tree, id)
            .into_iter()
            .filter(|&id| tree.is_leaf(id))
            .map(|id| tree.label(id).map(str::to_string))
            .collect::<Option<Vec<String>>>()
            .unwrap_or_default()
    }

    /// What a figure of the tree as shown draws.
    pub(crate) fn scene(&self, rows: TreeFigureRows) -> TreeScene {
        self.scenery().scene(&to_figure_rows(rows))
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
        let scene = self.scene(rows);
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
        tree_scene_size(&self.scene(rows), settings)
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
}

#[cfg(test)]
pub(super) mod test {
    use std::fs;

    use segul_core::core::figure::tree::FigureTree;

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
        let scene = handle.scene(rows);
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
            open_angle: None,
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
        let scene = FigureTree::open(Path::new(&fixture("simple.nwk")), &settings)
            .and_then(|tree| tree.scene(&settings))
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
        let scene = FigureTree::open(Path::new(&fixture("simple.nwk")), &settings)
            .and_then(|tree| tree.scene(&settings))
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
        let settings = source_settings_json(&handle).to_string();
        let mut again =
            TreeHandle::open(path.to_string_lossy().into_owned(), 0).expect("Failed opening again");
        again.restore_figure(settings).expect("Failed restoring");
        assert_eq!(again.row_count(), handle.row_count());
        assert_eq!(again.edited_tip_count(), 1);
        assert!(!again.find_tips(String::from("Renamed twice")).is_empty());
        assert!(!again.find_tips(String::from("Outgroup")).is_empty());
        let _ = fs::remove_dir_all(dir);
    }
}
