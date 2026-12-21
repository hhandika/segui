//! Labels for runs of tips that share the start of their names, and tip
//! names shown without that shared text.

use std::collections::HashSet;

use flutter_rust_bridge::frb;
use segul_core::color::Rgb;
use segul_core::core::tree::recipe::{CladeMark, CladeMarkKind};
use segul_core::core::tree::tip_group::{label_text, tip_runs, TipGroupRule};
use segul_core::core::tree::tip_label::TipSpan;
use segul_core::parser::tree::NodeId;

use super::marks::{label_style, to_label_align, to_mark_align};
use super::{to_u32, TipGroups, TreeGroupSpec, TreeHandle};

impl TreeHandle {
    /// Labels each run of neighboring tips below `nodes`, or in the whole
    /// tree with none, that share text by `spec`, replacing labels an
    /// earlier grouping left on those tips. Returns how many groups were
    /// labeled. Fails on an invalid pattern.
    #[frb(sync)]
    pub fn group_tips(&mut self, nodes: Vec<u32>, spec: TreeGroupSpec) -> anyhow::Result<u32> {
        let rule = TipGroupRule::new(spec.words as usize, Some(&spec.pattern))?;
        let ids: Vec<NodeId> = nodes.into_iter().filter_map(|n| self.node(n)).collect();
        let scope = (!ids.is_empty()).then_some(ids.as_slice());
        let runs = tip_runs(&self.view, &rule, &self.tip_format, scope);
        let scope_tips: HashSet<String> = match scope {
            Some(ids) => ids
                .iter()
                .flat_map(|&id| {
                    CladeMark::capture(&self.view, id, CladeMarkKind::Branches, Rgb::new(0, 0, 0))
                        .tips
                })
                .collect(),
            None => self.all_tips(),
        };
        // Labels of an earlier grouping in scope give way to the new ones.
        let mut grouped: HashSet<String> = self
            .tip_groups
            .take()
            .map(|groups| groups.tips.into_iter().collect())
            .unwrap_or_default();
        self.marks.retain(|m| {
            !(m.is_label()
                && m.tips
                    .iter()
                    .all(|t| scope_tips.contains(t) && grouped.contains(t)))
        });
        grouped.retain(|t| !scope_tips.contains(t));
        let color = Rgb::from_argb(spec.mark.color);
        let style = label_style(&spec.mark);
        for run in &runs {
            let mark = CladeMark {
                tips: run.tips.clone(),
                kind: CladeMarkKind::Label {
                    text: label_text(&run.key, spec.abbreviate),
                    align: to_label_align(spec.mark.align),
                    align_to: to_mark_align(spec.mark.align_to),
                    style,
                },
                color,
            };
            self.marks.retain(|m| m.tips != mark.tips || !m.is_label());
            self.marks.push(mark);
            grouped.extend(run.tips.iter().cloned());
        }
        let mut tips: Vec<String> = grouped.into_iter().collect();
        tips.sort();
        self.tip_groups = Some(TipGroups {
            words: spec.words.max(1),
            pattern: spec.pattern,
            hide: spec.hide_shared,
            tips,
        });
        self.refresh_groups();
        Ok(to_u32(runs.len()))
    }

    /// Whether some tips are grouped under a label.
    #[frb(sync)]
    pub fn has_tip_groups(&self) -> bool {
        !self.grouped_labels.is_empty()
    }

    /// Whether grouped tips leave their shared text off.
    #[frb(sync)]
    pub fn tip_groups_hidden(&self) -> bool {
        self.tip_groups.as_ref().is_some_and(|g| g.hide)
    }

    /// Leaves the shared text off grouped tips when `hidden` is set.
    #[frb(sync)]
    pub fn set_tip_groups_hidden(&mut self, hidden: bool) {
        if let Some(groups) = &mut self.tip_groups {
            groups.hide = hidden;
        }
    }

    /// Tip `label` as shown in runs: without its shared text when it is
    /// grouped and the text is hidden.
    pub(super) fn shown_spans(&self, label: &str) -> Vec<TipSpan> {
        let spans = self.tip_format.spans(label);
        let Some(rule) = &self.group_rule else {
            return spans;
        };
        if !self.tip_groups_hidden() || !self.grouped_labels.contains(label) {
            return spans;
        }
        let display = self.tip_format.display(label);
        match rule.rest_start(&display) {
            Some(start) => trim_spans(spans, start),
            None => spans,
        }
    }

    /// Rebuilds the rule and the grouped names after groups, marks, or tip
    /// names change. Tips stay grouped only while a label covers them.
    pub(super) fn refresh_groups(&mut self) {
        self.grouped_labels.clear();
        let Some(groups) = &self.tip_groups else {
            self.group_rule = None;
            return;
        };
        self.group_rule = TipGroupRule::new(groups.words as usize, Some(&groups.pattern)).ok();
        let grouped: HashSet<&str> = groups.tips.iter().map(String::as_str).collect();
        let labeled: HashSet<&str> = self
            .marks
            .iter()
            .filter(|m| m.is_label())
            .flat_map(|m| m.tips.iter().map(String::as_str))
            .filter(|t| grouped.contains(t))
            .collect();
        let tree = self.view.tree();
        let shown: HashSet<String> = tree
            .leaves()
            .filter(|&id| tree.label(id).is_some_and(|l| labeled.contains(l)))
            .filter_map(|id| self.shown_label(id).map(str::to_string))
            .collect();
        self.grouped_labels = shown;
    }

    /// Grouping as recorded in a figure; none removes it.
    pub(super) fn set_tip_groups(&mut self, groups: Option<TipGroups>) {
        self.tip_groups = groups;
        self.refresh_groups();
    }

    pub(super) fn tip_groups(&self) -> Option<&TipGroups> {
        self.tip_groups.as_ref()
    }

    fn all_tips(&self) -> HashSet<String> {
        let tree = self.view.tree();
        tree.leaves()
            .filter_map(|id| tree.label(id).map(str::to_string))
            .collect()
    }
}

// `spans` without their first `start` bytes of text.
fn trim_spans(spans: Vec<TipSpan>, start: usize) -> Vec<TipSpan> {
    let mut skip = start;
    let mut out = Vec::with_capacity(spans.len());
    for span in spans {
        if skip >= span.text.len() {
            skip -= span.text.len();
            continue;
        }
        let text = span.text[skip..].to_string();
        skip = 0;
        out.push(TipSpan {
            text,
            is_italic: span.is_italic,
        });
    }
    out
}

#[cfg(test)]
mod test {
    use super::super::test::{fixture, spec};
    use super::super::*;
    use super::*;

    fn handle() -> TreeHandle {
        TreeHandle::open(fixture("shared_names.nwk"), 0).expect("Failed opening tree")
    }

    fn group(hide: bool) -> TreeGroupSpec {
        TreeGroupSpec {
            words: 2,
            pattern: String::new(),
            abbreviate: true,
            hide_shared: hide,
            mark: TreeMarkSpec {
                shade: true,
                ..spec(TreeMarkStyle::Label, "")
            },
        }
    }

    fn shown(handle: &TreeHandle, label: &str) -> String {
        handle
            .tip_spans(label.to_string())
            .into_iter()
            .map(|s| s.text)
            .collect()
    }

    #[test]
    fn test_group_tips_labels_runs() {
        let mut handle = handle();
        assert_eq!(handle.group_tips(Vec::new(), group(true)).unwrap(), 4);
        let mut labels: Vec<String> = handle
            .marks
            .iter()
            .filter_map(|m| match &m.kind {
                CladeMarkKind::Label { text, style, .. } => {
                    assert!(style.shade);
                    Some(text.clone())
                }
                _ => None,
            })
            .collect();
        labels.sort();
        assert_eq!(
            labels,
            ["C. nigripes", "C. ordinaria", "C. solita", "C. solita"]
        );
        assert!(handle.has_tip_groups());
        assert_eq!(
            shown(&handle, "Crocidura_nigripes_FMNH_218704"),
            "FMNH_218704"
        );
        handle.set_tip_groups_hidden(false);
        assert_eq!(
            shown(&handle, "Crocidura_nigripes_FMNH_218704"),
            "Crocidura_nigripes_FMNH_218704"
        );
    }

    #[test]
    fn test_group_tips_again_replaces_labels() {
        let mut handle = handle();
        handle.group_tips(Vec::new(), group(true)).unwrap();
        handle.group_tips(Vec::new(), group(true)).unwrap();
        assert_eq!(handle.clade_mark_count(), 4);
    }

    #[test]
    fn test_removed_label_shows_full_names() {
        let mut handle = handle();
        handle.group_tips(Vec::new(), group(true)).unwrap();
        handle.clear_clade_marks();
        assert!(!handle.has_tip_groups());
        assert_eq!(
            shown(&handle, "Crocidura_nigripes_FMNH_218704"),
            "Crocidura_nigripes_FMNH_218704"
        );
    }

    #[test]
    fn test_trim_spans_across_runs() {
        let spans = vec![
            TipSpan {
                text: "Mus musculus".to_string(),
                is_italic: true,
            },
            TipSpan {
                text: " X1".to_string(),
                is_italic: false,
            },
        ];
        let trimmed = trim_spans(spans, 13);
        assert_eq!(trimmed.len(), 1);
        assert_eq!(trimmed[0].text, "X1");
        assert!(!trimmed[0].is_italic);
    }
}
