//! Alignment tasks: concatenate, summarize, split, filter, trim, and convert partitions.

use std::path::{Path, PathBuf};
use std::time::Instant;

use segul_core::core::align::concat::AlignmentConcatenation;
use segul_core::core::align::filter::{AlignmentFiltering, FilteringParameters};
use segul_core::core::align::partition::PartitionConverter;
use segul_core::core::align::split::AlignmentSplitting;
use segul_core::core::align::summarize::AlignmentSummary;
use segul_core::core::align::trim::{AlignmentTrimming, TrimmingParameters};
use segul_core::core::align::unalign::UnalignAlignment;
use segul_core::helper::finder::IDs;
use segul_core::helper::logger::{log_input_partition, AlignSeqLogger};
use segul_core::helper::partition::construct_partition_path;
use segul_core::helper::types::{DataType, InputFmt};
use segul_core::helper::utils;
use segul_core::report::spec::{
    canonical, AlignFilterCriterion, AlignFilterParams, PartitionConvertParams,
};
use segul_core::report::stats::TaskCounts;
use segul_core::report::{write_task_report, TaskKind};

use super::{Partition, Sequence, INPUT_DIRECTORY};
use crate::api::report::current_report_context;

pub struct AlignmentServices {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
}

impl Sequence for AlignmentServices {}

impl Partition for AlignmentServices {}

impl Default for AlignmentServices {
    fn default() -> Self {
        Self::new()
    }
}

impl AlignmentServices {
    pub fn new() -> AlignmentServices {
        AlignmentServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
        }
    }

    /// Returns the path of the JSON report.
    pub fn concat_alignment(
        &self,
        prefix: String,
        out_fmt_str: String,
        partition_fmt: String,
    ) -> String {
        let time = Instant::now();
        let output_dir = Path::new(&self.output_dir);
        let output_prefix = Path::new(&prefix);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let mut input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let output_fmt = self.match_output_fmt(&out_fmt_str);
        self.check_file_count(input_files.len());
        let partition_fmt = self.match_partition_fmt(&partition_fmt);
        let task = "Alignment Concatenation";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let prefix_name = output_prefix.file_name().and_then(|s| s.to_str());
        let mut concat = AlignmentConcatenation::new(
            &input_fmt,
            output_dir,
            &output_fmt,
            &partition_fmt,
            output_prefix,
        )
        .with_report_context(current_report_context());
        let written = concat
            .concat_with_report(&mut input_files, &datatype, prefix_name)
            .expect("Failed writing concatenation report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        written.path.display().to_string()
    }

    /// Returns the path of the JSON report, which the app opens as the
    /// interactive alignment report.
    pub fn summarize_alignment(&self, output_prefix: String, interval: usize) -> String {
        let time = Instant::now();
        let output_path = PathBuf::from(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let task = "Alignment Summary";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let mut summary = AlignmentSummary::new(&input_fmt, &output_path, interval, &datatype)
            .with_report_context(current_report_context());
        let outputs = summary.summarize_all(&input_files, Some(output_prefix).as_deref());
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        outputs.report.display().to_string()
    }

    /// Write the combined summary plus a taxon summary for each locus.
    /// Returns the path of the JSON report.
    pub fn summarize_alignment_per_locus(
        &self,
        output_prefix: Option<String>,
        interval: usize,
    ) -> String {
        let time = Instant::now();
        let output_path = PathBuf::from(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let task = "Per Locus Alignment Summary";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let mut summary = AlignmentSummary::new(&input_fmt, &output_path, interval, &datatype)
            .with_report_context(current_report_context());
        let outputs = summary
            .summarize_per_locus(&input_files, output_prefix.as_deref())
            .expect("Failed writing per-locus summary");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        outputs.report.display().to_string()
    }
}

pub struct SplitAlignmentServices {
    pub input_file: String,
    pub input_fmt: String,
    pub datatype: String,
    // Input partition path
    pub input_partition: Option<String>,
    pub input_partition_fmt: String,
    pub output_dir: String,
    // Output file prefix
    pub prefix: Option<String>,
    pub output_fmt: String,
    pub is_uncheck: bool,
}

impl Sequence for SplitAlignmentServices {}

impl Partition for SplitAlignmentServices {}

impl Default for SplitAlignmentServices {
    fn default() -> Self {
        Self::new()
    }
}

impl SplitAlignmentServices {
    pub fn new() -> SplitAlignmentServices {
        SplitAlignmentServices {
            input_file: String::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            input_partition: None,
            input_partition_fmt: String::new(),
            output_dir: String::new(),
            prefix: None,
            output_fmt: String::new(),
            is_uncheck: false,
        }
    }

    /// Returns the path of the JSON report.
    pub fn split_alignment(&self) -> anyhow::Result<String> {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_path = Path::new(&self.input_file);
        let partition_fmt = self.match_partition_fmt(&self.input_partition_fmt);
        let output_fmt = self.match_output_fmt(&self.output_fmt);
        let task = "Alignment Splitting";
        AlignSeqLogger::new(None, &input_fmt, &datatype, 1).log(task);
        let input_partition_path = self.generate_input_partition_path();
        let split =
            AlignmentSplitting::new(input_path, &datatype, &input_fmt, output_path, &output_fmt)
                .with_report_context(current_report_context());
        let written = split.try_split_with_report(
            &input_partition_path,
            &partition_fmt,
            &self.prefix,
            self.is_uncheck,
        )?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
    }

    // Assume the partition in the input file if none supplied.
    pub(super) fn generate_input_partition_path(&self) -> PathBuf {
        match &self.input_partition {
            Some(path) => PathBuf::from(path),
            None => PathBuf::from(&self.input_file),
        }
    }
}

pub enum FilteringParams {
    MinTax(f64),
    AlnLen(usize),
    MaxAlnLen(usize),
    ParsInf(usize),
    MaxParsInf(usize),
    PercInf(f64),
    // Maximum proportion of missing data (0.0 - 1.0)
    MissingData(f64),
    TaxonAll(Vec<String>),
    None,
}

pub struct FilteringServices {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    pub is_concat: bool,
    pub params: FilteringParams,
    pub output_fmt: Option<String>,
    // Prefix when user wants to
    // concatenate the results
    pub prefix: Option<String>,
    // Output partition format
    pub partition_fmt: Option<String>,
}

impl Sequence for FilteringServices {}

impl Partition for FilteringServices {}

impl Default for FilteringServices {
    fn default() -> Self {
        Self::new()
    }
}

impl FilteringServices {
    pub fn new() -> FilteringServices {
        FilteringServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            params: FilteringParams::None,
            is_concat: false,
            output_fmt: None,
            prefix: None,
            partition_fmt: None,
        }
    }

    /// Returns the path of the JSON report.
    pub fn filter(&self) -> String {
        let time = Instant::now();
        let output_path = PathBuf::from(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files =
            self.find_input_input_files(&self.input_files, INPUT_DIRECTORY, &input_fmt);
        self.check_file_count(input_files.len());
        let task = "Alignment Filtering";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let params = self.match_parameters(&input_files, &input_fmt, &datatype);
        let criterion = match (&self.params, &params) {
            (FilteringParams::MinTax(percent), FilteringParameters::MinTax(min_taxa)) => {
                AlignFilterCriterion::MinTaxPercent {
                    percent: *percent,
                    resolved_min_taxa: Some(*min_taxa),
                }
            }
            (_, FilteringParameters::MinLen(min_len)) => {
                AlignFilterCriterion::MinLen { min_len: *min_len }
            }
            (_, FilteringParameters::MaxLen(max_len)) => {
                AlignFilterCriterion::MaxLen { max_len: *max_len }
            }
            (_, FilteringParameters::MinParsInf(min_pars_inf)) => {
                AlignFilterCriterion::MinParsInf {
                    min_pars_inf: *min_pars_inf,
                }
            }
            (_, FilteringParameters::MaxParsInf(max_pars_inf)) => {
                AlignFilterCriterion::MaxParsInf {
                    max_pars_inf: *max_pars_inf,
                }
            }
            (_, FilteringParameters::MissingData(max_missing)) => {
                AlignFilterCriterion::MissingData {
                    max_missing: *max_missing,
                }
            }
            (_, FilteringParameters::PercInf(percent_inf)) => AlignFilterCriterion::PercentInf {
                percent_inf: *percent_inf,
                resolved_min_pinf: None,
            },
            (_, FilteringParameters::TaxonAll(taxa)) => {
                AlignFilterCriterion::TaxonAll { taxa: taxa.clone() }
            }
            _ => unreachable!("Invalid params"),
        };
        let mut filter =
            AlignmentFiltering::new(&input_files, &input_fmt, &datatype, &output_path, &params)
                .with_report_context(current_report_context());

        let written = if self.is_concat {
            let output_fmt =
                self.match_output_fmt(self.output_fmt.as_ref().expect("No output format"));
            let partition_fmt =
                self.match_partition_fmt(self.partition_fmt.as_ref().expect("No partition format"));

            let prefix = Path::new(self.prefix.as_ref().expect("No prefix"));
            let prefix_name = prefix
                .file_name()
                .and_then(|s| s.to_str())
                .map(str::to_string);
            let report_params = AlignFilterParams {
                input_format: canonical::input_fmt(&input_fmt).to_string(),
                datatype: canonical::datatype(&datatype).to_string(),
                criterion,
                concat: true,
                output_format: Some(canonical::output_fmt(&output_fmt).to_string()),
                partition_format: Some(canonical::partition_fmt(&partition_fmt).to_string()),
                prefix: prefix_name,
            };
            filter.set_concat(&output_fmt, &partition_fmt, prefix);
            filter
                .filter_with_report(report_params, &[])
                .expect("Failed writing alignment filter report")
        } else {
            let report_params = AlignFilterParams {
                input_format: canonical::input_fmt(&input_fmt).to_string(),
                datatype: canonical::datatype(&datatype).to_string(),
                criterion,
                concat: false,
                output_format: None,
                partition_format: None,
                prefix: None,
            };
            filter
                .filter_with_report(report_params, &[])
                .expect("Failed writing alignment filter report")
        };

        let duration = time.elapsed();
        utils::print_execution_time(duration);
        written.path.display().to_string()
    }

    pub(super) fn match_parameters(
        &self,
        input_files: &[PathBuf],
        input_fmt: &InputFmt,
        datatype: &DataType,
    ) -> FilteringParameters {
        self.log_info();
        match &self.params {
            FilteringParams::MinTax(percent) => {
                let taxon_count = IDs::new(input_files, input_fmt, datatype).id_unique().len();
                let min_taxa = self.count_min_tax(*percent, taxon_count);
                log::info!("{:18}: {}%", "Percent", percent * 100.0);
                log::info!("{:18}: {}\n", "Min tax", min_taxa);
                FilteringParameters::MinTax(min_taxa)
            }
            FilteringParams::AlnLen(len) => {
                log::info!("{:18}: {} bp\n", "Min aln len", len);
                FilteringParameters::MinLen(*len)
            }
            FilteringParams::MaxAlnLen(len) => {
                log::info!("{:18}: {} bp\n", "Max aln len", len);
                FilteringParameters::MaxLen(*len)
            }
            FilteringParams::ParsInf(inf) => {
                log::info!("{:18}: {}\n", "Min pars. inf", inf);
                FilteringParameters::MinParsInf(*inf)
            }
            FilteringParams::MaxParsInf(inf) => {
                log::info!("{:18}: {}\n", "Max pars. inf", inf);
                FilteringParameters::MaxParsInf(*inf)
            }
            FilteringParams::MissingData(prop) => {
                log::info!("{:18}: {}%\n", "Max missing data", prop * 100.0);
                FilteringParameters::MissingData(*prop)
            }
            FilteringParams::PercInf(perc_inf) => {
                log::info!("{:18}: {}%\n", "% pars. inf", perc_inf * 100.0);
                FilteringParameters::PercInf(*perc_inf)
            }
            FilteringParams::TaxonAll(taxon_id) => {
                log::info!("{:18}: {} taxa\n", "Taxon id", taxon_id.len());
                FilteringParameters::TaxonAll(taxon_id.to_vec())
            }
            FilteringParams::None => unreachable!("Invalid params"),
        }
    }

    pub(super) fn count_min_tax(&self, percent: f64, taxon_count: usize) -> usize {
        (percent * taxon_count as f64).floor() as usize
    }

    pub(super) fn log_info(&self) {
        log::info!("{}", "Params");
    }
}

pub struct PartitionServices {
    pub input_files: Vec<String>,
    pub input_part_fmt: String,
    pub output: String,
    pub output_part_fmt: String,
    pub datatype: String,
    pub is_uncheck: bool,
}

impl Sequence for PartitionServices {}

impl Partition for PartitionServices {}

impl Default for PartitionServices {
    fn default() -> Self {
        Self::new()
    }
}

impl PartitionServices {
    pub fn new() -> PartitionServices {
        PartitionServices {
            input_files: Vec::new(),
            input_part_fmt: String::new(),
            output: String::new(),
            output_part_fmt: String::new(),
            datatype: String::new(),
            is_uncheck: false,
        }
    }

    /// Returns the path of the JSON report, or none without input files.
    pub fn convert_partition(&self) -> anyhow::Result<Option<String>> {
        let time = Instant::now();
        let input_dir = None::<PathBuf>;
        let output = Path::new(&self.output);
        let input_fmt = self.match_partition_fmt(&self.input_part_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let out_part_fmt = self.match_partition_fmt(&self.output_part_fmt);

        log_input_partition(input_dir.as_deref(), self.input_files.len());
        let primary_inputs: Vec<PathBuf> = self.input_files.iter().map(PathBuf::from).collect();
        let mut outputs: Vec<(&str, PathBuf)> = Vec::with_capacity(primary_inputs.len());
        for input in &primary_inputs {
            log_input_partition(Some(input), self.input_files.len());
            let file_stem = self.extract_partition_fname(input);
            let output_path = self.create_final_output_path(output, &file_stem);
            let final_path = construct_partition_path(&output_path, &out_part_fmt);
            let converter = PartitionConverter::new(input, &input_fmt, &final_path, &out_part_fmt);
            converter.try_convert(&datatype, self.is_uncheck)?;
            outputs.push(("partition", final_path));
        }
        let mut report = None;
        if !primary_inputs.is_empty() {
            let report_params = PartitionConvertParams {
                datatype: canonical::datatype(&datatype).to_string(),
                input_partition_format: canonical::partition_fmt(&input_fmt).to_string(),
                output_partition_format: canonical::partition_fmt(&out_part_fmt).to_string(),
                skip_checking: self.is_uncheck,
            };
            let counts = TaskCounts {
                files_read: primary_inputs.len(),
                files_written: outputs.len(),
                items_processed: Some(outputs.len()),
                items_skipped: None,
            };
            let (path, _) = write_task_report(
                &current_report_context(),
                TaskKind::PartitionConvert,
                &primary_inputs,
                Vec::new(),
                &report_params,
                output,
                outputs,
                Some(&counts),
                None,
            )?;
            report = Some(path.display().to_string());
        }
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(report)
    }

    pub(super) fn extract_partition_fname(&self, input: &Path) -> String {
        input
            .file_stem()
            .expect("No input file stem")
            .to_str()
            .expect("Invalid input file stem")
            .to_string()
    }

    pub(super) fn create_final_output_path(&self, output: &Path, file_stem: &str) -> PathBuf {
        output.join(file_stem)
    }
}

// Holder for FRB generated code.
// The same as FilteringParams.
pub enum TrimmingParams {
    // Maximum proportion of missing data per site (0.0 - 1.0)
    MissingData(f64),
    // Minimum parsimony informative count per site
    ParsInf(usize),
    None,
}

pub struct AlignmentTrimmingServices {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    pub output_fmt: String,
    pub params: TrimmingParams,
}

impl Sequence for AlignmentTrimmingServices {}

impl Default for AlignmentTrimmingServices {
    fn default() -> Self {
        Self::new()
    }
}

impl AlignmentTrimmingServices {
    pub fn new() -> AlignmentTrimmingServices {
        AlignmentTrimmingServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            output_fmt: String::new(),
            params: TrimmingParams::None,
        }
    }

    /// Returns the path of the JSON report.
    pub fn trim(&self) -> String {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let output_fmt = self.match_output_fmt(&self.output_fmt);
        let task = "Alignment Trimming";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let params = self.match_params();
        let trim = AlignmentTrimming::new(
            &input_files,
            &input_fmt,
            &datatype,
            output_path,
            &output_fmt,
            &params,
        )
        .with_report_context(current_report_context());
        let written = trim
            .trim_with_report()
            .expect("Failed writing alignment trimming report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        written.path.display().to_string()
    }

    pub(super) fn match_params(&self) -> TrimmingParameters {
        log::info!("{}", "Params");
        match &self.params {
            TrimmingParams::MissingData(prop) => {
                log::info!("{:18}: {}%\n", "Max missing data", prop * 100.0);
                TrimmingParameters::MissingData(*prop)
            }
            TrimmingParams::ParsInf(count) => {
                log::info!("{:18}: {}\n", "Min pars. inf", count);
                TrimmingParameters::ParsInf(*count)
            }
            TrimmingParams::None => panic!("No trimming parameter selected"),
        }
    }
}

pub struct UnalignmentServices {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    // fasta or fasta-int
    pub output_fmt: String,
}

impl Sequence for UnalignmentServices {}

impl Default for UnalignmentServices {
    fn default() -> Self {
        Self::new()
    }
}

impl UnalignmentServices {
    pub fn new() -> UnalignmentServices {
        UnalignmentServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            output_fmt: String::new(),
        }
    }

    /// Returns the path of the JSON report.
    pub fn unalign(&self) -> String {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let output_fmt = self.match_fasta_output_fmt(&self.output_fmt);
        let task = "Alignment Unalignment";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let unalign = UnalignAlignment::new(
            &input_files,
            &input_fmt,
            &datatype,
            output_path,
            &output_fmt,
        )
        .with_report_context(current_report_context());
        let written = unalign
            .unalign_with_report()
            .expect("Failed writing unalignment report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        written.path.display().to_string()
    }
}
