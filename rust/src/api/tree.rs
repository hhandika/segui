use std::path::{Path, PathBuf};
use std::time::Instant;

use segul_core::core::tree::convert::TreeConversion;
use segul_core::core::tree::estimate::{
    BranchSwap, GapMode, ParsimonyBranchLengths, ParsimonyOptions, ParsimonySearch, RootingMethod,
    TreeEstimateOptions, TreeEstimation, TreeMethod,
};
use segul_core::helper::logger::AlignSeqLogger;
use segul_core::helper::types::{DataType, InputFmt};
use segul_core::helper::utils;
use segul_core::parser::tree::{ParseOptions, TreeFmt, TreeOutputFmt};
use segul_core::stats::distance::DistanceModel;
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
    pub fn convert(&self, monitor: &RunMonitor) -> anyhow::Result<()> {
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
        TreeConversion::new(&input_fmt, &output_fmt)
            .with_parse_options(parse_opts)
            .with_write_options(write_opts)
            .with_progress(monitor)
            .with_report_context(current_report_context())
            .convert_with_report(&input_files, output_path)?;
        utils::print_execution_time(time.elapsed());
        Ok(())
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
    pub fn infer(&self, monitor: &RunMonitor) -> anyhow::Result<()> {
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
        TreeEstimation::new(&input_fmt, &datatype, options)
            .with_progress(monitor)
            .with_report_context(current_report_context())
            .estimate_with_report(&input_files, output_path, self.prefix.as_deref())?;
        utils::print_execution_time(time.elapsed());
        Ok(())
    }

    fn options(&self) -> anyhow::Result<TreeEstimateOptions> {
        let seed = self.seed;
        let rooting = match self.rooting.as_str() {
            "none" => RootingMethod::None,
            "midpoint" => RootingMethod::Midpoint,
            "outgroup" => {
                let taxa: Vec<String> = self
                    .outgroup
                    .iter()
                    .map(|taxon| taxon.trim().to_string())
                    .filter(|taxon| !taxon.is_empty())
                    .collect();
                if taxa.is_empty() {
                    anyhow::bail!("No outgroup taxa");
                }
                RootingMethod::Outgroup(taxa)
            }
            other => anyhow::bail!("{} is not a valid rooting method", other),
        };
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
}
