use std::path::Path;

use segul_core::report::paths::resolve_portable_path;
use segul_core::report::stats::{
    ReportStatistics, TreeDistanceStats, TreeInferStats, TreeSummaryStats, ValueHistogram,
};
use segul_core::report::{RunReport, TaskKind};

/// Loads a tree `report.json` for the interactive tree report.
pub struct TreeReportServices {
    pub path: String,
}

impl Default for TreeReportServices {
    fn default() -> Self {
        Self::new()
    }
}

impl TreeReportServices {
    pub fn new() -> TreeReportServices {
        TreeReportServices {
            path: String::new(),
        }
    }

    pub fn load(&self) -> anyhow::Result<TreeReportData> {
        let path = Path::new(&self.path);
        let report = RunReport::from_path(path)?;
        let output_dir = path.parent().unwrap_or(Path::new("."));
        let tree_paths = report
            .outputs
            .files
            .iter()
            .filter(|f| f.role == "tree")
            .map(|f| {
                resolve_portable_path(output_dir, &f.path)
                    .to_string_lossy()
                    .into_owned()
            })
            .collect();
        let mut data = TreeReportData {
            kind: report.kind.to_string(),
            kind_label: report.kind.label().to_string(),
            tree_paths,
            summary: None,
            infer: None,
            distance: None,
        };
        match (report.kind, report.typed_statistics()?) {
            (TaskKind::TreeSummary, Some(ReportStatistics::TreeSummary(stats))) => {
                data.summary = Some(TreeSummaryReportData::from(&stats));
            }
            (TaskKind::TreeInfer, Some(ReportStatistics::TreeInfer(stats))) => {
                data.infer = Some(TreeInferReportData::from(&stats));
            }
            (TaskKind::TreeDistance, Some(ReportStatistics::TreeDistance(stats))) => {
                data.distance = Some(TreeDistanceReportData::from(&stats));
            }
            (kind, _) => anyhow::bail!("{kind} report has no tree statistics to show."),
        }
        Ok(data)
    }
}

// Counts are sent as f64 so Dart charts can use them directly. Missing
// statistics are sent as NaN, so each column crosses the bridge as one
// typed list.

/// One of `summary`, `infer`, or `distance` is set, matching `kind`.
pub struct TreeReportData {
    /// Task, such as `tree.summary`.
    pub kind: String,
    pub kind_label: String,
    /// Trees the run wrote, resolved from the report's folder.
    pub tree_paths: Vec<String>,
    pub summary: Option<TreeSummaryReportData>,
    pub infer: Option<TreeInferReportData>,
    pub distance: Option<TreeDistanceReportData>,
}

/// Counts in bins of equal width, the first starting at `start`.
pub struct HistogramData {
    pub start: f64,
    pub bin_width: f64,
    pub counts: Vec<f64>,
}

impl From<&ValueHistogram> for HistogramData {
    fn from(histogram: &ValueHistogram) -> Self {
        HistogramData {
            start: histogram.start,
            bin_width: histogram.bin_width,
            counts: histogram.counts.iter().map(|&c| c as f64).collect(),
        }
    }
}

pub struct TreeSummaryReportData {
    pub method: String,
    pub files: f64,
    pub trees_read: f64,
    pub trees_burned_in: f64,
    pub trees_summarized: f64,
    pub unique_topologies: f64,
    pub credible_set_95: Option<f64>,
    pub map_frequency: Option<f64>,
    pub ntax: f64,
    pub union_ntax: f64,
    pub rooted: bool,
    pub internal_nodes: f64,
    pub mean_support: Option<f64>,
    pub median_support: Option<f64>,
    pub tree_length: Option<f64>,
    pub tree_height: Option<f64>,
    pub mcc_log_score: Option<f64>,
    /// File names, with trees per file in the same order.
    pub file_names: Vec<String>,
    pub file_read: Vec<f64>,
    pub file_burned_in: Vec<f64>,
    pub file_retained: Vec<f64>,
    /// Support of the summary tree's internal nodes, from 0 to 1.
    pub support: Option<HistogramData>,
    /// Most frequent topologies in rank order, as shares of trees.
    pub topology_frequency: Vec<f64>,
    pub topology_cumulative: Vec<f64>,
}

impl From<&TreeSummaryStats> for TreeSummaryReportData {
    fn from(stats: &TreeSummaryStats) -> Self {
        let files = &stats.per_file;
        TreeSummaryReportData {
            method: stats.method.clone(),
            files: stats.files as f64,
            trees_read: stats.trees_read as f64,
            trees_burned_in: stats.trees_burned_in as f64,
            trees_summarized: stats.trees_summarized as f64,
            unique_topologies: stats.unique_topologies as f64,
            credible_set_95: stats.credible_set_95_topologies.map(|n| n as f64),
            map_frequency: stats.map_topology_frequency,
            ntax: stats.ntax as f64,
            union_ntax: stats.union_ntax as f64,
            rooted: stats.rooted,
            internal_nodes: stats.summary_internal_nodes as f64,
            mean_support: stats.mean_support,
            median_support: stats.median_support,
            tree_length: stats.tree_length,
            tree_height: stats.tree_height,
            mcc_log_score: stats.mcc_log_score,
            file_names: files.iter().map(|f| file_name(&f.path)).collect(),
            file_read: files.iter().map(|f| f.trees_read as f64).collect(),
            file_burned_in: files.iter().map(|f| f.trees_burned_in as f64).collect(),
            file_retained: files.iter().map(|f| f.trees_retained as f64).collect(),
            support: stats.support_histogram.as_ref().map(HistogramData::from),
            topology_frequency: stats.top_topologies.iter().map(|t| t.frequency).collect(),
            topology_cumulative: stats
                .top_topologies
                .iter()
                .map(|t| t.cumulative_frequency)
                .collect(),
        }
    }
}

/// One value per inferred tree in each column, in the order of `loci`.
pub struct TreeInferReportData {
    pub method: String,
    pub files: f64,
    pub trees_written: f64,
    pub loci: Vec<String>,
    pub ntax: Vec<f64>,
    pub nchar: Vec<f64>,
    /// Parsimony only; NaN otherwise.
    pub parsimony_score: Vec<f64>,
    pub ci: Vec<f64>,
    pub ri: Vec<f64>,
    pub tree_length: Vec<f64>,
    pub bootstrap: Vec<f64>,
    pub undefined_pairs: Vec<f64>,
    pub rooted: Vec<bool>,
}

impl From<&TreeInferStats> for TreeInferReportData {
    fn from(stats: &TreeInferStats) -> Self {
        let entries = &stats.entries;
        TreeInferReportData {
            method: stats.method.clone(),
            files: stats.files as f64,
            trees_written: stats.trees_written as f64,
            loci: entries.iter().map(|e| e.locus.clone()).collect(),
            ntax: entries.iter().map(|e| e.ntax as f64).collect(),
            nchar: entries.iter().map(|e| e.nchar as f64).collect(),
            parsimony_score: entries
                .iter()
                .map(|e| or_nan(e.parsimony_score.map(|s| s as f64)))
                .collect(),
            ci: entries.iter().map(|e| or_nan(e.ci)).collect(),
            ri: entries.iter().map(|e| or_nan(e.ri)).collect(),
            tree_length: entries.iter().map(|e| or_nan(e.tree_length)).collect(),
            bootstrap: entries
                .iter()
                .map(|e| e.bootstrap_replicates as f64)
                .collect(),
            undefined_pairs: entries.iter().map(|e| e.undefined_pairs as f64).collect(),
            rooted: entries.iter().map(|e| e.rooted).collect(),
        }
    }
}

pub struct TreeDistanceReportData {
    /// Comparison, such as `all-vs-all`.
    pub mode: String,
    pub files_a: f64,
    pub files_b: f64,
    pub trees_a: f64,
    pub trees_b: f64,
    pub trees_burned_in: f64,
    pub trees_thinned: f64,
    pub ntax: f64,
    pub union_ntax: f64,
    pub rooted: bool,
    pub allow_partial_taxa: bool,
    pub mean_shared_taxa: Option<f64>,
    pub metrics: Vec<TreeDistanceMetricData>,
}

/// Distances of one metric across tree pairs. Statistics are NaN without
/// defined pairs.
pub struct TreeDistanceMetricData {
    pub metric: String,
    pub pairs: f64,
    pub undefined_pairs: f64,
    pub min: f64,
    pub max: f64,
    pub mean: f64,
    pub median: f64,
    pub sd: f64,
    pub histogram: Option<HistogramData>,
}

impl From<&TreeDistanceStats> for TreeDistanceReportData {
    fn from(stats: &TreeDistanceStats) -> Self {
        TreeDistanceReportData {
            mode: stats.mode.clone(),
            files_a: stats.files_a as f64,
            files_b: stats.files_b as f64,
            trees_a: stats.trees_a as f64,
            trees_b: stats.trees_b as f64,
            trees_burned_in: stats.trees_burned_in as f64,
            trees_thinned: stats.trees_thinned as f64,
            ntax: stats.ntax as f64,
            union_ntax: stats.union_ntax as f64,
            rooted: stats.rooted,
            allow_partial_taxa: stats.allow_partial_taxa,
            mean_shared_taxa: stats.mean_shared_taxa,
            metrics: stats
                .metrics
                .iter()
                .map(|m| TreeDistanceMetricData {
                    metric: m.metric.clone(),
                    pairs: m.pairs as f64,
                    undefined_pairs: m.undefined_pairs as f64,
                    min: or_nan(m.min),
                    max: or_nan(m.max),
                    mean: or_nan(m.mean),
                    median: or_nan(m.median),
                    sd: or_nan(m.sd),
                    histogram: m.histogram.as_ref().map(HistogramData::from),
                })
                .collect(),
        }
    }
}

fn or_nan(value: Option<f64>) -> f64 {
    value.unwrap_or(f64::NAN)
}

/// Last component of a recorded path.
fn file_name(path: &str) -> String {
    Path::new(path)
        .file_name()
        .map_or_else(|| path.to_string(), |n| n.to_string_lossy().into_owned())
}

#[cfg(test)]
mod test {
    use super::*;

    const TESTS: &str = "src/tests";

    fn load(name: &str) -> TreeReportData {
        let services = TreeReportServices {
            path: format!("{TESTS}/{name}"),
        };
        services.load().unwrap()
    }

    #[test]
    fn test_tree_summary() {
        let data = load("tree-summary-report.json");
        assert_eq!(data.kind, "tree.summary");
        let summary = data.summary.unwrap();
        assert_eq!(summary.file_names, vec!["posterior_beast.trees"]);
        assert_eq!(summary.file_retained, vec![8.0]);
        assert_eq!(summary.support.unwrap().counts.len(), 10);
        assert_eq!(summary.topology_frequency.len(), 3);
        assert_eq!(data.tree_paths.len(), 1);
        assert!(data.tree_paths[0].ends_with("tree_summary.nwk"));
    }

    #[test]
    fn test_tree_infer() {
        let data = load("tree-infer-report.json");
        let infer = data.infer.unwrap();
        assert_eq!(infer.loci, vec!["dna_6taxa", "dna_locus2"]);
        assert_eq!(infer.parsimony_score, vec![60.0, 25.0]);
        assert_eq!(data.tree_paths.len(), 2);
    }

    #[test]
    fn test_tree_distance() {
        let data = load("tree-distance-report.json");
        let distance = data.distance.unwrap();
        assert_eq!(distance.metrics.len(), 4);
        let rf = &distance.metrics[0];
        assert_eq!(rf.metric, "rf");
        let total: f64 = rf.histogram.as_ref().unwrap().counts.iter().sum();
        assert_eq!(total, rf.pairs - rf.undefined_pairs);
    }
}
