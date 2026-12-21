//! Edited tip names, and saving trees.

use std::fs;
use std::path::{Path, PathBuf};

use flutter_rust_bridge::frb;
use segul_core::core::tree::view::TreeView;
use segul_core::parser::tree::{ParseOptions, Tree, TreeFmt, TreeReader};
use segul_core::writer::tree::{TreeWriteOptions, TreeWriter};

use super::{has_annotations, to_u32, TreeHandle, TreeSaveFormat};

impl TreeHandle {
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
        // Grouped tips are known by their shown names.
        self.refresh_groups();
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
    /// Saving over an existing file, such as the one it came from, replaces
    /// it only once the new one is written. Fails for a format in neither [`Self::save_formats`] nor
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
        // The save dialog confirms replacing a file, and SEGUL never
        // replaces one, so write beside it and rename over it.
        let is_replace = is_overwrite || target.exists();
        let written = if is_replace {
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
        if is_replace {
            let _ = fs::remove_file(&written);
        }
        let opts = TreeWriteOptions {
            gzip: is_gzip || (is_overwrite && self.is_gzip),
            ..TreeWriteOptions::default()
        };
        if let Err(e) = TreeWriter::new(&written, format.output(), opts).write_trees(&trees) {
            if is_replace {
                let _ = fs::remove_file(&written);
            }
            return Err(e);
        }
        if is_replace {
            fs::rename(&written, &target)?;
        }
        if is_overwrite {
            if let Ok(mut saved) = self.saved_names.lock() {
                saved.clone_from(&self.tip_names);
            }
        }
        Ok(to_u32(trees.len()))
    }

    // The tree as shown, with edited tip names.
    pub(super) fn current_tree(&self) -> Tree {
        let mut tree = self.view.tree().clone();
        if !self.tip_names.is_empty() {
            tree.rename_tips(|label| self.tip_names.get(label).cloned());
        }
        tree
    }

    // Every tree in the file, with the open one as shown.
    pub(super) fn file_trees(&self) -> anyhow::Result<Vec<Tree>> {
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
}

// Whether `a` and `b` name the same file, following links when both exist.
pub(super) fn same_file(a: &Path, b: &Path) -> bool {
    match (fs::canonicalize(a), fs::canonicalize(b)) {
        (Ok(a), Ok(b)) => a == b,
        _ => a == b,
    }
}

#[cfg(test)]
mod test {
    use super::super::test::{fixture, temp_dir, tip_node};
    use super::super::*;
    use super::*;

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
    fn test_save_as_replaces_existing_file() {
        let dir = temp_dir("save-replace");
        let target = dir.join("copy.nwk");
        fs::write(&target, "(Old_tip_one,Old_tip_two);").expect("Failed writing old file");
        let handle = TreeHandle::open(fixture("simple.nwk"), 0).expect("Failed opening tree");
        let target = target.to_string_lossy().into_owned();
        let written = handle
            .save(target.clone(), TreeSaveFormat::Newick, false)
            .expect("Failed saving");
        assert_eq!(written, 1);
        let copy = TreeHandle::open(target, 0).expect("Failed opening copy");
        assert!(copy.find_tips(String::from("Old_tip_one")).is_empty());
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
