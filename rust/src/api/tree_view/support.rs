//! Support values and symbols of a tree.

use flutter_rust_bridge::frb;
use segul_core::core::tree::support::{
    node_support, support_sources, SupportClass, SupportClassifier, SupportParts, SupportScheme,
    SupportSource,
};
use segul_core::core::tree::view::support_layers;
use segul_core::parser::tree::{NodeId, Tree};

use super::{
    to_u32, tree_layers, TreeHandle, TreeSupportClass, TreeSupportInfo, TreeSupportPreset,
    TreeSymbols,
};

impl TreeHandle {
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

    // `scheme` on this tree's support values, with the names given and
    // custom cutoffs on value `part`.
    pub(super) fn classifier(&self, scheme: SupportScheme, part: Option<u32>) -> SupportClassifier {
        // Collapsed branches still count, so values keep their scale.
        let parts = SupportParts::detect(self.view.source_tree()).with_names(&self.support_names);
        SupportClassifier::with_parts(scheme, parts).with_part(part.unwrap_or(0) as usize)
    }

    // Support class of `id` when symbols are on.
    pub(super) fn support_class(&self, id: NodeId) -> Option<TreeSupportClass> {
        let classifier = self.symbols.as_ref()?;
        classifier
            .classify(self.view.tree(), id)
            .map(|class| match class {
                SupportClass::Strong => TreeSupportClass::Strong,
                SupportClass::Weak => TreeSupportClass::Weak,
            })
    }
}

pub(super) fn to_scheme(
    preset: TreeSupportPreset,
    weak: f64,
    strong: f64,
) -> anyhow::Result<SupportScheme> {
    Ok(match preset {
        TreeSupportPreset::Bootstrap => SupportScheme::Bootstrap,
        TreeSupportPreset::UfBoot => SupportScheme::UfBoot,
        TreeSupportPreset::Posterior => SupportScheme::Posterior,
        TreeSupportPreset::AlrtUfBoot => SupportScheme::AlrtUfBoot,
        TreeSupportPreset::Custom => SupportScheme::custom(weak, strong)?,
    })
}

// Whether any internal node of `tree` has support.
pub(super) fn has_support(tree: &Tree) -> bool {
    tree.preorder().any(|id| !node_support(tree, id).is_empty())
}

#[cfg(test)]
mod test {
    use super::super::test::fixture;
    use super::super::*;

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
}
