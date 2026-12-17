use std::path::{Path, PathBuf};
use std::time::Instant;

use segul_core::core::tree::convert::TreeConversion;
use segul_core::core::tree::distance::{
    parse_metric_selection, TreeDistance, TreeDistanceOptions, TreeMatrixDiagonal,
};
use segul_core::core::tree::estimate::{
    BranchSwap, GapMode, ParsimonyBranchLengths, ParsimonyOptions, ParsimonySearch, RootingMethod,
    TreeEstimateOptions, TreeEstimation, TreeMethod,
};
use segul_core::core::tree::rename::{TipRename, TreeRenameParameters, TreeRenaming};
use segul_core::core::tree::summary::{
    BranchLengthStrategy, BurninSpec, MccScoring, RootedMode, SummaryMethod, SupportFormat,
    SupportPlacement, TreeSubsample, TreeSummarization, TreeSummaryOptions,
};
use segul_core::helper::logger::AlignSeqLogger;
use segul_core::helper::types::{DataType, InputFmt};
use segul_core::helper::utils;
use segul_core::parser::delimited;
use segul_core::parser::tree::{ParseOptions, TreeFmt, TreeOutputFmt};
use segul_core::stats::distance::{DistanceModel, MatrixTriangle};
use segul_core::writer::tree::TreeWriteOptions;

use crate::api::progress::RunMonitor;
use crate::api::report::current_report_context;

pub struct TreeConversionServices {
    pub input_files: Vec<String>,
    // auto, newick, enewick, nexus, phyloxml, or nexml
    pub input_fmt: String,
    pub output_dir: String,
    // newick, enewick, nexus, phyloxml, or nexml
    pub output_fmt: String,
    // Write NEXUS trees without a TRANSLATE block.
    pub no_translate: bool,
    // Drop bracket annotations and comments.
    pub strip_annotations: bool,
    pub gzip: bool,
}

impl Default for TreeConversionServices {
    fn default() -> Self {
        Self::new()
    }
}

impl TreeConversionServices {
    pub fn new() -> TreeConversionServices {
        TreeConversionServices {
            input_files: Vec::new(),
            input_fmt: String::from("auto"),
            output_dir: String::new(),
            output_fmt: String::from("newick"),
            no_translate: false,
            strip_annotations: false,
            gzip: false,
        }
    }

    /// Convert tree files. `monitor` reports progress and can cancel the run.
    /// Returns the path of the JSON report.
    pub fn convert(&self, monitor: &RunMonitor) -> anyhow::Result<String> {
        let time = Instant::now();
        let input_files: Vec<PathBuf> = self.input_files.iter().map(PathBuf::from).collect();
        if input_files.is_empty() {
            anyhow::bail!("No input files");
        }
        let input_fmt = self
            .input_fmt
            .parse::<TreeFmt>()
            .map_err(anyhow::Error::msg)?;
        let output_fmt = self
            .output_fmt
            .parse::<TreeOutputFmt>()
            .map_err(anyhow::Error::msg)?;
        log::info!(
            "{:18}: {}",
            "File counts",
            utils::fmt_num(&input_files.len())
        );
        log::info!("{:18}: {}", "Input format", input_fmt);
        log::info!("{:18}: {}\n", "Task", "Tree format conversion");
        let parse_opts = ParseOptions {
            parse_annotations: !self.strip_annotations,
            ..Default::default()
        };
        let write_opts = TreeWriteOptions {
            use_translate: !self.no_translate,
            write_annotations: !self.strip_annotations,
            gzip: self.gzip,
            ..Default::default()
        };
        let output_path = Path::new(&self.output_dir);
        std::fs::create_dir_all(output_path)?;
        let written = TreeConversion::new(&input_fmt, &output_fmt)
            .with_parse_options(parse_opts)
            .with_write_options(write_opts)
            .with_progress(monitor)
            .with_report_context(current_report_context())
            .convert_with_report(&input_files, output_path)?;
        utils::print_execution_time(time.elapsed());
        Ok(written.path.display().to_string())
    }
}

/// How to rename tips. Mirrors `SequenceRenamingParams`.
pub enum TreeRenamingParams {
    // Path to a CSV or TSV file of old and new names.
    RenameId(String),
    RemoveStr(String),
    // Pattern, and whether to remove all matches.
    RemoveRegex(String, bool),
    ReplaceStr(String, String),
    // Pattern, replacement, and whether to replace all matches.
    ReplaceRegex(String, String, bool),
}

pub struct TreeRenamingServices {
    pub input_files: Vec<String>,
    // auto, newick, enewick, nexus, phyloxml, or nexml
    pub input_fmt: String,
    pub output_dir: String,
    // newick, enewick, nexus, phyloxml, or nexml
    pub output_fmt: String,
    pub params: TreeRenamingParams,
    // Write NEXUS trees without a TRANSLATE block.
    pub no_translate: bool,
    // Drop bracket annotations and comments.
    pub strip_annotations: bool,
    pub gzip: bool,
}

impl TreeRenamingServices {
    pub fn new(params: TreeRenamingParams) -> TreeRenamingServices {
        TreeRenamingServices {
            input_files: Vec::new(),
            input_fmt: String::from("auto"),
            output_dir: String::new(),
            output_fmt: String::from("newick"),
            params,
            no_translate: false,
            strip_annotations: false,
            gzip: false,
        }
    }

    /// Rename tree tips. `monitor` reports progress and can cancel the run.
    /// Returns the path of the JSON report.
    pub fn rename(&self, monitor: &RunMonitor) -> anyhow::Result<String> {
        let time = Instant::now();
        let input_files: Vec<PathBuf> = self.input_files.iter().map(PathBuf::from).collect();
        if input_files.is_empty() {
            anyhow::bail!("No input files");
        }
        let input_fmt = self
            .input_fmt
            .parse::<TreeFmt>()
            .map_err(anyhow::Error::msg)?;
        let output_fmt = self
            .output_fmt
            .parse::<TreeOutputFmt>()
            .map_err(anyhow::Error::msg)?;
        let (opts, auxiliary) = self.rename_parameters()?;
        log::info!(
            "{:18}: {}",
            "File counts",
            utils::fmt_num(&input_files.len())
        );
        log::info!("{:18}: {}", "Input format", input_fmt);
        log::info!("{:18}: {}\n", "Task", "Tree tip renaming");
        let parse_opts = ParseOptions {
            parse_annotations: !self.strip_annotations,
            ..Default::default()
        };
        let write_opts = TreeWriteOptions {
            use_translate: !self.no_translate,
            write_annotations: !self.strip_annotations,
            gzip: self.gzip,
            ..Default::default()
        };
        let output_path = Path::new(&self.output_dir);
        std::fs::create_dir_all(output_path)?;
        let written = TreeRenaming::new(&input_fmt, &output_fmt, output_path, &opts)
            .with_parse_options(parse_opts)
            .with_write_options(write_opts)
            .with_progress(monitor)
            .with_report_context(current_report_context())
            .rename_with_report(&input_files, false, &auxiliary)?;
        utils::print_execution_time(time.elapsed());
        Ok(written.path.display().to_string())
    }

    fn rename_parameters(&self) -> anyhow::Result<(TreeRenameParameters, Vec<(String, PathBuf)>)> {
        let rule = |rule| Ok((TreeRenameParameters::Rule(rule), Vec::new()));
        match &self.params {
            TreeRenamingParams::RenameId(path) => {
                let path = PathBuf::from(path);
                let names = delimited::try_parse_delimited_text(&path)?;
                Ok((
                    TreeRenameParameters::Map(names),
                    vec![(String::from("rename_map"), path)],
                ))
            }
            TreeRenamingParams::RemoveStr(text) => rule(TipRename::Remove(text.clone())),
            TreeRenamingParams::RemoveRegex(re, all) => {
                rule(TipRename::RemoveRegex(re.clone(), *all))
            }
            TreeRenamingParams::ReplaceStr(from, to) => {
                rule(TipRename::Replace(from.clone(), to.clone()))
            }
            TreeRenamingParams::ReplaceRegex(from, to, all) => {
                rule(TipRename::ReplaceRegex(from.clone(), to.clone(), *all))
            }
        }
    }
}

pub struct TreeInferenceServices {
    pub input_files: Vec<String>,
    // auto, fasta, nexus, or phylip
    pub input_fmt: String,
    // dna or aa
    pub datatype: String,
    pub output_dir: String,
    // Summary and report file prefix.
    pub prefix: Option<String>,
    // nj, bionj, upgma, or parsimony
    pub method: String,
    // Distance model: p, jc69, k2p, tn93, or poisson
    pub model: String,
    // Parsimony search: auto, exact, or heuristic
    pub search: String,
    // Parsimony branch swapping: none, nni, spr, or tbr
    pub swap: String,
    // Random addition replicates for heuristic parsimony search.
    pub replicates: usize,
    // Parsimony gap handling: missing or fifth
    pub gap_mode: String,
    // Parsimony branch lengths: acctran, deltran, or none
    pub branch_lengths: String,
    // Bootstrap replicates. Zero skips bootstrapping.
    pub bootstrap: usize,
    pub seed: u64,
    // none, midpoint, or outgroup
    pub rooting: String,
    // Outgroup taxa when rooting is outgroup.
    pub outgroup: Vec<String>,
    // newick, enewick, nexus, phyloxml, or nexml
    pub output_fmt: String,
    // Write all trees to one file.
    pub single_file: bool,
    // Write NEXUS trees without a TRANSLATE block.
    pub no_translate: bool,
    pub gzip: bool,
}

impl Default for TreeInferenceServices {
    fn default() -> Self {
        Self::new()
    }
}

impl TreeInferenceServices {
    pub fn new() -> TreeInferenceServices {
        let parsimony = ParsimonyOptions::default();
        TreeInferenceServices {
            input_files: Vec::new(),
            input_fmt: String::from("auto"),
            datatype: String::from("dna"),
            output_dir: String::new(),
            prefix: None,
            method: String::from("nj"),
            model: String::from("jc69"),
            search: parsimony.search.to_string(),
            swap: parsimony.swap.to_string(),
            replicates: parsimony.replicates,
            gap_mode: parsimony.gap_mode.to_string(),
            branch_lengths: parsimony.branch_lengths.to_string(),
            bootstrap: 0,
            seed: parsimony.seed,
            rooting: String::from("none"),
            outgroup: Vec::new(),
            output_fmt: String::from("newick"),
            single_file: false,
            no_translate: false,
            gzip: false,
        }
    }

    /// Infer one tree per alignment. `monitor` reports progress and can cancel the run.
    /// Returns the path of the JSON report, if one was written.
    pub fn infer(&self, monitor: &RunMonitor) -> anyhow::Result<Option<String>> {
        let time = Instant::now();
        let input_files: Vec<PathBuf> = self.input_files.iter().map(PathBuf::from).collect();
        if input_files.is_empty() {
            anyhow::bail!("No input files");
        }
        let input_fmt = parse::<InputFmt>(&self.input_fmt.to_lowercase())?;
        let datatype = parse::<DataType>(&self.datatype.to_lowercase())?;
        let options = self.options()?;
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len())
            .log("Phylogenetic tree inference");
        let output_path = Path::new(&self.output_dir);
        let (files, _) = TreeEstimation::new(&input_fmt, &datatype, options)
            .with_progress(monitor)
            .with_report_context(current_report_context())
            .estimate_with_report(&input_files, output_path, self.prefix.as_deref())?;
        utils::print_execution_time(time.elapsed());
        Ok(files.report.map(|path| path.display().to_string()))
    }

    fn options(&self) -> anyhow::Result<TreeEstimateOptions> {
        let seed = self.seed;
        let rooting = rooting_method(&self.rooting, &self.outgroup)?;
        let write_opts = TreeWriteOptions {
            use_translate: !self.no_translate,
            gzip: self.gzip,
            ..Default::default()
        };
        Ok(TreeEstimateOptions {
            method: parse::<TreeMethod>(&self.method)?,
            model: parse::<DistanceModel>(&self.model)?,
            parsimony: ParsimonyOptions {
                search: parse::<ParsimonySearch>(&self.search)?,
                swap: parse::<BranchSwap>(&self.swap)?,
                replicates: self.replicates.max(1),
                gap_mode: parse::<GapMode>(&self.gap_mode)?,
                branch_lengths: parse::<ParsimonyBranchLengths>(&self.branch_lengths)?,
                seed,
            },
            bootstrap: self.bootstrap,
            seed,
            rooting,
            output_fmt: parse::<TreeOutputFmt>(&self.output_fmt)?,
            single_file: self.single_file,
            write_opts,
        })
    }
}

pub struct TreeSummaryServices {
    pub input_files: Vec<String>,
    // auto, newick, enewick, nexus, phyloxml, or nexml
    pub input_fmt: String,
    pub output_dir: String,
    // Output file prefix. Defaults to tree_summary.
    pub prefix: Option<String>,
    // mcc, mrc, mre, strict, map, or target
    pub method: String,
    // Tree to annotate when method is target.
    pub target_tree: Option<String>,
    // Trees to discard per file: a count, a percentage like 10%, or a fraction.
    pub burnin: String,
    // Minimum clade frequency for consensus methods. None uses the method default.
    pub min_clade_prob: Option<f64>,
    // auto, rooted, or unrooted
    pub rooted_mode: String,
    // log-product or sum
    pub mcc_scoring: String,
    // mean, median, ca, keep, or none
    pub branch_lengths: String,
    // proportion or percent
    pub support_format: String,
    // auto, annotation, label, or both
    pub support_placement: String,
    // HPD interval level in [0, 1). Zero skips HPD intervals.
    pub hpd_level: f64,
    // Summarize BEAST, FigTree, and NHX annotations.
    pub summarize_annotations: bool,
    // Allow trees with different taxa.
    pub allow_partial_taxa: bool,
    // none, midpoint, or outgroup
    pub rooting: String,
    // Outgroup taxa when rooting is outgroup.
    pub outgroup: Vec<String>,
    // newick, enewick, nexus, phyloxml, or nexml
    pub output_fmt: String,
    // Write NEXUS trees without a TRANSLATE block.
    pub no_translate: bool,
    // Drop bracket annotations and comments from the output tree.
    pub strip_annotations: bool,
    pub gzip: bool,
}

impl Default for TreeSummaryServices {
    fn default() -> Self {
        Self::new()
    }
}

impl TreeSummaryServices {
    pub fn new() -> TreeSummaryServices {
        let options = TreeSummaryOptions::default();
        TreeSummaryServices {
            input_files: Vec::new(),
            input_fmt: String::from("auto"),
            output_dir: String::new(),
            prefix: None,
            method: options.method.to_string(),
            target_tree: None,
            burnin: options.burnin.to_string(),
            min_clade_prob: None,
            rooted_mode: options.rooted_mode.to_string(),
            mcc_scoring: options.mcc_scoring.to_string(),
            branch_lengths: options.branch_lengths.to_string(),
            support_format: options.support_format.to_string(),
            support_placement: options.support_placement.to_string(),
            hpd_level: options.hpd_level,
            summarize_annotations: options.summarize_annotations,
            allow_partial_taxa: options.allow_partial_taxa,
            rooting: String::from("none"),
            outgroup: Vec::new(),
            output_fmt: String::from("newick"),
            no_translate: false,
            strip_annotations: false,
            gzip: false,
        }
    }

    /// Summarize tree files into one summary tree with clade and topology
    /// tables. `monitor` reports progress and can cancel the run.
    /// Returns the path of the JSON report, if one was written.
    pub fn summarize(&self, monitor: &RunMonitor) -> anyhow::Result<Option<String>> {
        let time = Instant::now();
        let input_files: Vec<PathBuf> = self.input_files.iter().map(PathBuf::from).collect();
        if input_files.is_empty() {
            anyhow::bail!("No input files");
        }
        let input_fmt = parse::<TreeFmt>(&self.input_fmt)?;
        let options = self.options()?;
        log::info!(
            "{:18}: {}",
            "File counts",
            utils::fmt_num(&input_files.len())
        );
        log::info!("{:18}: {}", "Input format", input_fmt);
        log::info!("{:18}: {}", "Summary method", options.method);
        log::info!("{:18}: {}\n", "Task", "Phylogenetic tree summary");
        let output_path = Path::new(&self.output_dir);
        std::fs::create_dir_all(output_path)?;
        let (files, _) = TreeSummarization::new(&input_fmt, options)
            .with_progress(monitor)
            .with_report_context(current_report_context())
            .summarize_with_report(&input_files, output_path, self.prefix.as_deref())?;
        utils::print_execution_time(time.elapsed());
        Ok(files.report.map(|path| path.display().to_string()))
    }

    fn options(&self) -> anyhow::Result<TreeSummaryOptions> {
        let target_tree = self
            .target_tree
            .as_deref()
            .map(str::trim)
            .filter(|path| !path.is_empty())
            .map(PathBuf::from);
        Ok(TreeSummaryOptions {
            method: parse::<SummaryMethod>(&self.method)?,
            target_tree,
            burnin: parse::<BurninSpec>(&self.burnin)?,
            min_clade_prob: self.min_clade_prob,
            rooted_mode: parse::<RootedMode>(&self.rooted_mode)?,
            mcc_scoring: parse::<MccScoring>(&self.mcc_scoring)?,
            branch_lengths: parse::<BranchLengthStrategy>(&self.branch_lengths)?,
            support_format: parse::<SupportFormat>(&self.support_format)?,
            support_placement: parse::<SupportPlacement>(&self.support_placement)?,
            hpd_level: self.hpd_level,
            summarize_annotations: self.summarize_annotations,
            allow_partial_taxa: self.allow_partial_taxa,
            rooting: rooting_method(&self.rooting, &self.outgroup)?,
            output_fmt: parse::<TreeOutputFmt>(&self.output_fmt)?,
            write_opts: TreeWriteOptions {
                use_translate: !self.no_translate,
                write_annotations: !self.strip_annotations,
                gzip: self.gzip,
                ..Default::default()
            },
        })
    }
}

pub struct TreeDistanceServices {
    pub input_files: Vec<String>,
    // auto, newick, enewick, nexus, phyloxml, or nexml
    pub input_fmt: String,
    pub output_dir: String,
    // Output file prefix. Defaults to tree_distance.
    pub prefix: Option<String>,
    // rf, nrf, wrf, kf, or all
    pub metrics: Vec<String>,
    // Compare every input tree against this tree.
    pub target_tree: Option<String>,
    // Compare input trees against the trees in these files.
    pub against_files: Vec<String>,
    // Trees to discard per file: a count, a percentage like 10%, or a fraction.
    pub burnin: String,
    // Trees to keep per file after burn-in: none, thin:<n> (every n-th tree),
    // or sample:<n> (n evenly spaced trees).
    pub subsample: String,
    // auto, rooted, or unrooted
    pub rooted_mode: String,
    // Prune each pair of trees to their shared taxa.
    pub allow_partial_taxa: bool,
    // full, lower, or upper
    pub triangle: String,
    // zero, blank, or na
    pub diagonal: String,
    // Also write every pairwise distance as a long table.
    pub long_format: bool,
}

impl Default for TreeDistanceServices {
    fn default() -> Self {
        Self::new()
    }
}

impl TreeDistanceServices {
    pub fn new() -> TreeDistanceServices {
        TreeDistanceServices {
            input_files: Vec::new(),
            input_fmt: String::from("auto"),
            output_dir: String::new(),
            prefix: None,
            metrics: vec![String::from("rf")],
            target_tree: None,
            against_files: Vec::new(),
            burnin: String::from("0"),
            subsample: String::from("none"),
            rooted_mode: String::from("auto"),
            allow_partial_taxa: false,
            triangle: String::from("full"),
            diagonal: String::from("zero"),
            long_format: false,
        }
    }

    /// Compute pairwise distances between trees. `monitor` reports progress
    /// and can cancel the run.
    /// Returns the path of the JSON report, if one was written.
    pub fn compute(&self, monitor: &RunMonitor) -> anyhow::Result<Option<String>> {
        let time = Instant::now();
        let input_files: Vec<PathBuf> = self.input_files.iter().map(PathBuf::from).collect();
        if input_files.is_empty() {
            anyhow::bail!("No input files");
        }
        let input_fmt = parse::<TreeFmt>(&self.input_fmt)?;
        let options = self.options()?;
        let metrics: Vec<&str> = options.metrics.iter().map(|m| m.label()).collect();
        log::info!(
            "{:18}: {}",
            "File counts",
            utils::fmt_num(&input_files.len())
        );
        log::info!("{:18}: {}", "Input format", input_fmt);
        log::info!("{:18}: {}", "Metrics", metrics.join(", "));
        log::info!("{:18}: {}\n", "Task", "Phylogenetic tree distance");
        let output_path = Path::new(&self.output_dir);
        std::fs::create_dir_all(output_path)?;
        let (files, _) = TreeDistance::new(&input_fmt, options)
            .with_progress(monitor)
            .with_report_context(current_report_context())
            .compute_with_report(&input_files, output_path, self.prefix.as_deref())?;
        utils::print_execution_time(time.elapsed());
        Ok(files.report.map(|path| path.display().to_string()))
    }

    fn options(&self) -> anyhow::Result<TreeDistanceOptions> {
        let target_tree = self
            .target_tree
            .as_deref()
            .map(str::trim)
            .filter(|path| !path.is_empty())
            .map(PathBuf::from);
        let against_paths: Vec<PathBuf> = self.against_files.iter().map(PathBuf::from).collect();
        if target_tree.is_some() && !against_paths.is_empty() {
            anyhow::bail!("Choose a target tree or comparison trees, not both");
        }
        Ok(TreeDistanceOptions {
            metrics: parse_metric_selection(&self.metrics.join(","))?,
            target_tree,
            against_paths,
            burnin: parse::<BurninSpec>(&self.burnin)?,
            subsample: parse::<TreeSubsample>(&self.subsample)?,
            rooted_mode: parse::<RootedMode>(&self.rooted_mode)?,
            allow_partial_taxa: self.allow_partial_taxa,
            triangle: parse::<MatrixTriangle>(&self.triangle)?,
            diagonal: parse::<TreeMatrixDiagonal>(&self.diagonal)?,
            long_format: self.long_format,
        })
    }
}

// Rooting from its SEGUL name, with the outgroup taxa when it is `outgroup`.
fn rooting_method(rooting: &str, outgroup: &[String]) -> anyhow::Result<RootingMethod> {
    match rooting {
        "none" => Ok(RootingMethod::None),
        "midpoint" => Ok(RootingMethod::Midpoint),
        "outgroup" => {
            let taxa: Vec<String> = outgroup
                .iter()
                .map(|taxon| taxon.trim().to_string())
                .filter(|taxon| !taxon.is_empty())
                .collect();
            if taxa.is_empty() {
                anyhow::bail!("No outgroup taxa");
            }
            Ok(RootingMethod::Outgroup(taxa))
        }
        other => anyhow::bail!("{} is not a valid rooting method", other),
    }
}

fn parse<T>(value: &str) -> anyhow::Result<T>
where
    T: std::str::FromStr<Err = String>,
{
    value.parse::<T>().map_err(anyhow::Error::msg)
}

#[cfg(test)]
mod test {
    use std::fs;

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

    fn output_dir(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("segui-test-{}", name));
        if dir.exists() {
            fs::remove_dir_all(&dir).expect("Failed removing old test output");
        }
        dir
    }

    fn services(input: &str, output: &Path, output_fmt: &str) -> TreeConversionServices {
        let mut services = TreeConversionServices::new();
        services.input_files = vec![fixture(input)];
        services.output_dir = output.to_string_lossy().into_owned();
        services.output_fmt = String::from(output_fmt);
        services
    }

    #[test]
    fn test_convert_newick_to_nexus() {
        let output = output_dir("tree-nexus");
        services("simple.nwk", &output, "nexus")
            .convert(&RunMonitor::new())
            .unwrap();
        let tree = fs::read_to_string(output.join("simple.nex")).unwrap();
        assert!(tree.to_lowercase().contains("begin trees;"));
        assert!(output.join("report.json").is_file());
        fs::remove_dir_all(&output).unwrap();
    }

    #[test]
    fn test_convert_nexus_to_phyloxml() {
        let output = output_dir("tree-phyloxml");
        services("simple_trees.nex", &output, "phyloxml")
            .convert(&RunMonitor::new())
            .unwrap();
        assert!(output.join("simple_trees.phyloxml").is_file());
        fs::remove_dir_all(&output).unwrap();
    }

    #[test]
    fn test_convert_tree_errors_instead_of_panicking() {
        let output = output_dir("tree-error");
        let mut services = services("simple.nwk", &output, "fasta");
        assert!(services.convert(&RunMonitor::new()).is_err());
        services.output_fmt = String::from("newick");
        services.input_files = vec![fixture("missing.nwk")];
        assert!(services.convert(&RunMonitor::new()).is_err());
        let _ = fs::remove_dir_all(&output);
    }
    fn renaming(input: &str, output: &Path, params: TreeRenamingParams) -> TreeRenamingServices {
        let mut services = TreeRenamingServices::new(params);
        services.input_files = vec![fixture(input)];
        services.output_dir = output.to_string_lossy().into_owned();
        services
    }

    #[test]
    fn test_rename_tree_tips() {
        let output = output_dir("tree-rename");
        let params = TreeRenamingParams::ReplaceRegex("_".into(), " ".into(), true);
        let mut services = renaming("simple_trees.nex", &output, params);
        services.output_fmt = String::from("nexus");
        services.rename(&RunMonitor::new()).unwrap();
        let tree = fs::read_to_string(output.join("simple_trees.nex")).unwrap();
        assert!(tree.contains("'Pan troglodytes'"));
        assert!(output.join("report.json").is_file());
        fs::remove_dir_all(&output).unwrap();
    }

    #[test]
    fn test_rename_tree_errors_instead_of_panicking() {
        let output = output_dir("tree-rename-error");
        let params = TreeRenamingParams::RemoveRegex("(".into(), false);
        assert!(renaming("simple.nwk", &output, params)
            .rename(&RunMonitor::new())
            .is_err());
        let params = TreeRenamingParams::RenameId(fixture("simple.nwk"));
        assert!(renaming("simple.nwk", &output, params)
            .rename(&RunMonitor::new())
            .is_err());
        let missing = TreeRenamingParams::RenameId(fixture("missing_map.csv"));
        assert!(renaming("simple.nwk", &output, missing)
            .rename(&RunMonitor::new())
            .is_err());
        let _ = fs::remove_dir_all(&output);
    }

    fn inference(input: &str, output: &Path, datatype: &str) -> TreeInferenceServices {
        let mut services = TreeInferenceServices::new();
        services.input_files = vec![fixture(input)];
        services.datatype = String::from(datatype);
        services.output_dir = output.to_string_lossy().into_owned();
        services
    }

    #[test]
    fn test_infer_nj_tree() {
        let output = output_dir("tree-infer-nj");
        inference("dna_6taxa.fas", &output, "dna")
            .infer(&RunMonitor::new())
            .unwrap();
        let tree = fs::read_to_string(output.join("dna_6taxa.nwk")).unwrap();
        assert!(tree.trim_end().ends_with(';'));
        assert!(output.join("tree_infer_summary.csv").is_file());
        assert!(output.join("report.json").is_file());
        fs::remove_dir_all(&output).unwrap();
    }

    #[test]
    fn test_infer_parsimony_bootstrap_midpoint() {
        let output = output_dir("tree-infer-mp");
        let mut services = inference("aa_5taxa.fas", &output, "aa");
        services.method = String::from("parsimony");
        services.bootstrap = 10;
        services.rooting = String::from("midpoint");
        services.output_fmt = String::from("nexus");
        services.prefix = Some(String::from("aa"));
        services.infer(&RunMonitor::new()).unwrap();
        assert!(output.join("aa_5taxa.nex").is_file());
        assert!(output.join("aa_summary.csv").is_file());
        fs::remove_dir_all(&output).unwrap();
    }

    #[test]
    fn test_infer_errors_instead_of_panicking() {
        let output = output_dir("tree-infer-error");
        let mut services = inference("aa_5taxa.fas", &output, "aa");
        services.model = String::from("k2p");
        assert!(services.infer(&RunMonitor::new()).is_err());
        services.model = String::from("poisson");
        services.rooting = String::from("outgroup");
        assert!(services.infer(&RunMonitor::new()).is_err());
        services.rooting = String::from("none");
        services.method = String::from("ml");
        assert!(services.infer(&RunMonitor::new()).is_err());
        let _ = fs::remove_dir_all(&output);
    }

    fn summary(input: &str, output: &Path) -> TreeSummaryServices {
        let mut services = TreeSummaryServices::new();
        services.input_files = vec![fixture(input)];
        services.output_dir = output.to_string_lossy().into_owned();
        services
    }

    #[test]
    fn test_summarize_bootstrap_majority_rule() {
        let output = output_dir("tree-summary-mrc");
        let mut services = summary("bootstrap_unrooted.nwk", &output);
        services.method = String::from("mrc");
        services.summarize(&RunMonitor::new()).unwrap();
        let tree = fs::read_to_string(output.join("tree_summary.nwk")).unwrap();
        assert!(tree.trim_end().ends_with(';'));
        assert!(output.join("tree_summary_clades.csv").is_file());
        assert!(output.join("report.json").is_file());
        fs::remove_dir_all(&output).unwrap();
    }

    #[test]
    fn test_summarize_posterior_mcc_with_burnin() {
        let output = output_dir("tree-summary-mcc");
        let mut services = summary("posterior_beast.trees", &output);
        services.burnin = String::from("10%");
        services.branch_lengths = String::from("ca");
        services.output_fmt = String::from("nexus");
        services.prefix = Some(String::from("mcc"));
        services.summarize(&RunMonitor::new()).unwrap();
        assert!(output.join("mcc.nex").is_file());
        assert!(output.join("mcc_topologies.csv").is_file());
        fs::remove_dir_all(&output).unwrap();
    }

    #[test]
    fn test_summarize_target_tree() {
        let output = output_dir("tree-summary-target");
        let mut services = summary("gene_trees_partial.nwk", &output);
        services.method = String::from("target");
        services.target_tree = Some(fixture("species_target.nwk"));
        services.allow_partial_taxa = true;
        services.summarize(&RunMonitor::new()).unwrap();
        assert!(output.join("tree_summary.nwk").is_file());
        fs::remove_dir_all(&output).unwrap();
    }

    #[test]
    fn test_summarize_errors_instead_of_panicking() {
        let output = output_dir("tree-summary-error");
        let mut services = summary("bootstrap_unrooted.nwk", &output);
        services.method = String::from("target");
        assert!(services.summarize(&RunMonitor::new()).is_err());
        services.method = String::from("mrc");
        services.min_clade_prob = Some(0.2);
        assert!(services.summarize(&RunMonitor::new()).is_err());
        services.min_clade_prob = None;
        services.burnin = String::from("lots");
        assert!(services.summarize(&RunMonitor::new()).is_err());
        let _ = fs::remove_dir_all(&output);
    }
    fn distance(input: &str, output: &Path) -> TreeDistanceServices {
        let mut services = TreeDistanceServices::new();
        services.input_files = vec![fixture(input)];
        services.output_dir = output.to_string_lossy().into_owned();
        services
    }

    #[test]
    fn test_tree_distance_all_pairs() {
        let output = output_dir("tree-distance-all");
        let mut services = distance("bootstrap_unrooted.nwk", &output);
        services.metrics = vec![String::from("rf"), String::from("kf")];
        services.long_format = true;
        services.compute(&RunMonitor::new()).unwrap();
        assert!(output.join("tree_distance_summary.csv").is_file());
        assert!(output.join("tree_distance_rf.csv").is_file());
        assert!(output.join("tree_distance_kf.csv").is_file());
        assert!(output.join("tree_distance_pairwise_long.csv").is_file());
        assert!(output.join("report.json").is_file());
        fs::remove_dir_all(&output).unwrap();
    }

    #[test]
    fn test_tree_distance_target() {
        let output = output_dir("tree-distance-target");
        let mut services = distance("gene_trees_partial.nwk", &output);
        services.target_tree = Some(fixture("species_target.nwk"));
        services.allow_partial_taxa = true;
        services.prefix = Some(String::from("dist"));
        services.compute(&RunMonitor::new()).unwrap();
        assert!(output.join("dist_target.csv").is_file());
        fs::remove_dir_all(&output).unwrap();
    }

    #[test]
    fn test_tree_distance_errors_instead_of_panicking() {
        let output = output_dir("tree-distance-error");
        let mut services = distance("bootstrap_unrooted.nwk", &output);
        services.metrics = vec![String::from("ml")];
        assert!(services.compute(&RunMonitor::new()).is_err());
        services.metrics = vec![String::from("rf")];
        services.target_tree = Some(fixture("species_target.nwk"));
        services.against_files = vec![fixture("bootstrap_unrooted.nwk")];
        assert!(services.compute(&RunMonitor::new()).is_err());
        let _ = fs::remove_dir_all(&output);
    }
}
