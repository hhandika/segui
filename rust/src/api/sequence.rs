use std::path::{Path, PathBuf};
use std::time::Instant;

use flutter_rust_bridge::frb;
use segul_core::core::align::concat::AlignmentConcatenation;
use segul_core::core::align::convert::AlignmentConversion;
use segul_core::core::align::distance::group::SampleGrouping;
use segul_core::core::align::distance::{AlignmentDistance, MatrixDiagonal, MatrixTriangle};
use segul_core::core::align::filter::{AlignmentFiltering, FilteringParameters};
use segul_core::core::align::partition::PartitionConverter;
use segul_core::core::align::split::AlignmentSplitting;
use segul_core::core::align::summarize::AlignmentSummary;
use segul_core::core::align::trim::{AlignmentTrimming, TrimmingParameters};
use segul_core::core::align::unalign::UnalignAlignment;
use segul_core::core::sequence::addition::SequenceAddition;
use segul_core::core::sequence::extract::{self, SeqExtractionParameters};
use segul_core::core::sequence::filter::{SeqFilteringParameters, SequenceFiltering};
use segul_core::core::sequence::id::SequenceID;
use segul_core::core::sequence::remove::{self, SeqRemovalParameters};
use segul_core::core::sequence::rename::{self, SeqRenamingParameters};
use segul_core::core::sequence::translate::SequenceTranslation;
use segul_core::core::sequence::transpose::SequenceTranspose;
use segul_core::helper::finder::{IDs, SeqFileFinder};
use segul_core::helper::logger::{log_input_partition, AlignSeqLogger};
use segul_core::helper::partition::construct_partition_path;
use segul_core::helper::types::{DataType, GeneticCodes, InputFmt};
use segul_core::helper::types::{OutputFmt, PartitionFmt};
use segul_core::helper::{alphabet, utils};
use segul_core::parser::{delimited, txt};
use segul_core::report::paths::to_posix_string;
use segul_core::report::spec::{
    canonical, AlignFilterCriterion, AlignFilterParams, DistanceGroupingSpec,
    PartitionConvertParams, SequenceExtractParams, SequenceRenameParams,
};
use segul_core::report::stats::TaskCounts;
use segul_core::report::{write_task_report, TaskKind};
use segul_core::stats::distance::DistanceModel;

use crate::api::compute::current_compute_backend;
use crate::api::report::current_report_context;

const INPUT_DIRECTORY: Option<&str> = None;

pub fn show_dna_uppercase() -> String {
    alphabet::DNA_STR_UPPERCASE.to_string()
}

trait Sequence {
    #[frb(ignore)]
    fn match_datatype(&self, datatype: &str) -> DataType {
        datatype
            .to_lowercase()
            .parse::<DataType>()
            .expect("Invalid data type")
    }

    #[frb(ignore)]
    fn match_input_fmt(&self, input_fmt: &str) -> InputFmt {
        input_fmt
            .to_lowercase()
            .parse()
            .expect("Invalid input format")
    }

    #[frb(ignore)]
    fn match_output_fmt(&self, out_fmt_str: &str) -> OutputFmt {
        out_fmt_str
            .to_lowercase()
            .parse()
            .expect("Invalid output format")
    }

    // For tasks that only write unaligned FASTA output.
    #[frb(ignore)]
    fn match_fasta_output_fmt(&self, out_fmt_str: &str) -> OutputFmt {
        match self.match_output_fmt(out_fmt_str) {
            fmt @ (OutputFmt::Fasta | OutputFmt::FastaInt) => fmt,
            _ => panic!("Only FASTA output is supported for this task"),
        }
    }

    #[frb(ignore)]
    fn find_input_input_files(
        &self,
        input_files: &[String],
        dir: Option<&str>,
        input_fmt: &InputFmt,
    ) -> Vec<PathBuf> {
        if input_files.is_empty() {
            match dir {
                Some(ref path) => {
                    let path = Path::new(&path);
                    SeqFileFinder::new(path).find(&input_fmt)
                }
                None => panic!("No input input_files found"),
            }
        } else {
            input_files.iter().map(PathBuf::from).collect()
        }
    }

    #[frb(ignore)]
    fn check_file_count(&self, file_count: usize) {
        if file_count < 2 {
            panic!("At least two input_files are required for the analysis");
        }
    }
}

trait Partition {
    #[frb(ignore)]
    fn match_partition_fmt(&self, partition_fmt: &str) -> PartitionFmt {
        partition_fmt
            .to_lowercase()
            .parse()
            .expect("Invalid partition format")
    }
}

pub struct TranslationServices {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    pub output_fmt: String,
    pub table: String,
    pub reading_frame: usize,
}

impl Sequence for TranslationServices {}

impl Default for TranslationServices {
    fn default() -> Self {
        Self::new()
    }
}

impl TranslationServices {
    pub fn new() -> TranslationServices {
        TranslationServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            output_fmt: String::new(),
            table: String::new(),
            reading_frame: 1,
        }
    }

    pub fn translate_sequence(&self) {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files =
            self.find_input_input_files(&self.input_files, INPUT_DIRECTORY, &input_fmt);
        let output_fmt = self.match_output_fmt(&self.output_fmt);
        let translation_table = self.match_translation_table(&self.table);
        let task = "Sequence Translation";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let translate =
            SequenceTranslation::new(&input_fmt, &translation_table, &datatype, &output_fmt)
                .with_report_context(current_report_context());
        translate
            .translate_with_report(&input_files, self.reading_frame, output_path)
            .expect("Failed writing sequence translation report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }

    // Detect the reading frame of each file automatically.
    // Ignores the `reading_frame` field.
    pub fn translate_sequence_auto_frame(&self) {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files =
            self.find_input_input_files(&self.input_files, INPUT_DIRECTORY, &input_fmt);
        let output_fmt = self.match_output_fmt(&self.output_fmt);
        let translation_table = self.match_translation_table(&self.table);
        let task = "Sequence Translation (auto reading frame)";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let translate =
            SequenceTranslation::new(&input_fmt, &translation_table, &datatype, &output_fmt)
                .with_report_context(current_report_context());
        translate
            .translate_all_autoframe_with_report(&input_files, output_path)
            .expect("Failed writing sequence translation report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }

    fn match_translation_table(&self, table: &str) -> GeneticCodes {
        table
            .parse::<GeneticCodes>()
            .expect("Invalid translation table")
    }
}

pub struct SequenceConversionServices {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    pub output_fmt: String,
    pub sort: bool,
}

impl Sequence for SequenceConversionServices {}

impl Default for SequenceConversionServices {
    fn default() -> Self {
        Self::new()
    }
}

impl SequenceConversionServices {
    pub fn new() -> SequenceConversionServices {
        SequenceConversionServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            output_fmt: String::new(),
            sort: false,
        }
    }

    pub fn convert_sequence(&self) {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files =
            self.find_input_input_files(&self.input_files, INPUT_DIRECTORY, &input_fmt);
        let output_fmt = self.match_output_fmt(&self.output_fmt);
        let task = "Sequence Conversion";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let convert = AlignmentConversion::new(&input_fmt, &output_fmt, &datatype, self.sort)
            .with_report_context(current_report_context());
        convert
            .convert_with_report(&input_files, output_path)
            .expect("Failed writing conversion report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }
}

pub struct IDExtractionServices {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    pub prefix: Option<String>,
    pub is_map: bool,
}

impl Sequence for IDExtractionServices {}

impl Default for IDExtractionServices {
    fn default() -> Self {
        Self::new()
    }
}

impl IDExtractionServices {
    pub fn new() -> IDExtractionServices {
        IDExtractionServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            prefix: None,
            is_map: false,
        }
    }

    pub fn extract_id(&self) {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files =
            self.find_input_input_files(&self.input_files, INPUT_DIRECTORY, &input_fmt);
        let task = "ID Extraction";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let id = SequenceID::new(
            &input_files,
            &input_fmt,
            &datatype,
            output_path,
            self.prefix.as_deref(),
        )
        .with_report_context(current_report_context());
        id.run_with_report(self.is_map)
            .expect("Failed writing sequence ID report");

        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }
}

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

    pub fn concat_alignment(&self, prefix: String, out_fmt_str: String, partition_fmt: String) {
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
        concat
            .concat_with_report(&mut input_files, &datatype, prefix_name)
            .expect("Failed writing concatenation report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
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

    // Write a summary file for each locus instead of a combined summary.
    pub fn summarize_alignment_per_locus(&self, output_prefix: Option<String>) {
        let time = Instant::now();
        let output_path = PathBuf::from(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let task = "Per Locus Alignment Summary";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        // The interval only applies to the combined summary.
        let mut summary = AlignmentSummary::new(&input_fmt, &output_path, 5, &datatype)
            .with_report_context(current_report_context());
        summary
            .summarize_locus_with_report(&input_files, output_prefix.as_deref())
            .expect("Failed writing locus summary report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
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

    pub fn split_alignment(&self) -> anyhow::Result<()> {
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
        split.try_split_with_report(
            &input_partition_path,
            &partition_fmt,
            &self.prefix,
            self.is_uncheck,
        )?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(())
    }

    // Assume the partition in the input file if none supplied.
    fn generate_input_partition_path(&self) -> PathBuf {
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

    pub fn filter(&self) {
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

        if self.is_concat {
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
                .expect("Failed writing alignment filter report");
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
                .expect("Failed writing alignment filter report");
        }

        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }

    fn match_parameters(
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

    fn count_min_tax(&self, percent: f64, taxon_count: usize) -> usize {
        (percent * taxon_count as f64).floor() as usize
    }

    fn log_info(&self) {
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

    pub fn convert_partition(&self) -> anyhow::Result<()> {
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
            write_task_report(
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
        }
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(())
    }

    fn extract_partition_fname(&self, input: &Path) -> String {
        input
            .file_stem()
            .expect("No input file stem")
            .to_str()
            .expect("Invalid input file stem")
            .to_string()
    }

    fn create_final_output_path(&self, output: &Path, file_stem: &str) -> PathBuf {
        output.join(file_stem)
    }
}

pub struct SequenceRemoval {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    pub output_fmt: String,
    pub remove_regex: Option<String>,
    pub remove_list: Option<Vec<String>>,
}

impl Sequence for SequenceRemoval {}

impl Default for SequenceRemoval {
    fn default() -> Self {
        Self::new()
    }
}

impl SequenceRemoval {
    pub fn new() -> SequenceRemoval {
        SequenceRemoval {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            output_fmt: String::new(),
            remove_regex: None,
            remove_list: None,
        }
    }

    pub fn remove_sequence(&self) {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None::<&str>, &input_fmt);
        let output_fmt = self.match_output_fmt(&self.output_fmt);
        let remove_opts = self.match_removal_type();
        let task = "Sequence Removal";

        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let remove_handle = remove::SequenceRemoval::new(
            &input_fmt,
            &datatype,
            output_path,
            &output_fmt,
            &remove_opts,
        )
        .with_report_context(current_report_context());
        remove_handle
            .remove_with_report(&input_files)
            .expect("Failed writing sequence removal report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }

    fn match_removal_type(&self) -> SeqRemovalParameters {
        log::info!("{}", "Params");
        if let Some(regex) = &self.remove_regex {
            log::info!("{:18}: {}\n", "Regex", "Options");
            log::info!("{:18}, {}\n", "Values", regex);
            SeqRemovalParameters::Regex(regex.to_string())
        } else if let Some(list) = &self.remove_list {
            log::info!("{:18}: id", "Options");
            log::info!("{:18}, {:?}", "Values", list);
            SeqRemovalParameters::Id(list.clone())
        } else {
            unimplemented!("Invalid removal type")
        }
    }
}

// Holder for FRB generated code.
// Parse later for rust input.
// The same as FilteringParams
// and SequenceExtractionParams
pub enum SequenceRenamingParams {
    // Tabulated file renaming
    RenameId(String),
    // Remove string
    RemoveStr(String),
    // Remove regex.
    // bool is for any string match
    RemoveRegex(String, bool),
    // Replace String
    ReplaceStr(String, String),
    // Replace regex
    ReplaceRegex(String, String, bool),
    None,
}

pub struct SequenceRenaming {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    pub output_fmt: String,
    pub params: SequenceRenamingParams,
}

impl Sequence for SequenceRenaming {}

impl Default for SequenceRenaming {
    fn default() -> Self {
        Self::new()
    }
}

impl SequenceRenaming {
    pub fn new() -> SequenceRenaming {
        SequenceRenaming {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            output_fmt: String::new(),
            params: SequenceRenamingParams::None,
        }
    }

    pub fn rename_sequence(&self) {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None::<&str>, &input_fmt);
        let output_fmt = self.match_output_fmt(&self.output_fmt);
        let task = "Sequence Renaming";

        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let params = self.match_params();
        let (mode, from, to, all_matches, auxiliary) = match &self.params {
            SequenceRenamingParams::RenameId(path) => (
                String::from("replace_id"),
                None,
                None,
                false,
                vec![(String::from("rename_map"), PathBuf::from(path))],
            ),
            SequenceRenamingParams::RemoveStr(s) => (
                String::from("remove_str"),
                Some(s.clone()),
                None,
                false,
                Vec::new(),
            ),
            SequenceRenamingParams::RemoveRegex(re, all) => (
                String::from("remove_regex"),
                Some(re.clone()),
                None,
                *all,
                Vec::new(),
            ),
            SequenceRenamingParams::ReplaceStr(f, t) => (
                String::from("replace_str"),
                Some(f.clone()),
                Some(t.clone()),
                false,
                Vec::new(),
            ),
            SequenceRenamingParams::ReplaceRegex(f, t, all) => (
                String::from("replace_regex"),
                Some(f.clone()),
                Some(t.clone()),
                *all,
                Vec::new(),
            ),
            SequenceRenamingParams::None => (String::from("none"), None, None, false, Vec::new()),
        };
        let report_params = SequenceRenameParams {
            input_format: canonical::input_fmt(&input_fmt).to_string(),
            datatype: canonical::datatype(&datatype).to_string(),
            output_format: canonical::output_fmt(&output_fmt).to_string(),
            dry_run: false,
            mode,
            from,
            to,
            all_matches,
        };
        let rename_handle =
            rename::SequenceRenaming::new(&input_fmt, &datatype, output_path, &output_fmt, &params)
                .with_report_context(current_report_context());
        rename_handle
            .rename_with_report(&input_files, report_params, &auxiliary)
            .expect("Failed writing sequence renaming report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }

    fn match_params(&self) -> SeqRenamingParameters {
        match &self.params {
            SequenceRenamingParams::RenameId(path) => {
                log::info!("{:18}: {}\n", "Rename id", "Options");
                log::info!("{:18}, {:?}\n", "Path", path);
                let id_list = delimited::parse_delimited_text(Path::new(path));
                SeqRenamingParameters::RnId(id_list)
            }
            SequenceRenamingParams::RemoveStr(remove_str) => {
                log::info!("{:18}: {}\n", "Remove str", "Options");
                log::info!("{:18}, {}\n", "Values", remove_str);
                SeqRenamingParameters::RmStr(remove_str.clone())
            }
            SequenceRenamingParams::RemoveRegex(remove_regex, is_all_matches) => {
                log::info!("{:18}: {}\n", "Remove regex", "Options");
                log::info!("{:18}, {}\n", "Values", remove_regex);
                SeqRenamingParameters::RmRegex(remove_regex.clone(), *is_all_matches)
            }
            SequenceRenamingParams::ReplaceStr(old_str, new_str) => {
                log::info!("{:18}: {}\n", "Replace str", "Options");
                log::info!("{:18}, {}, {}\n", "Values", old_str, new_str);
                SeqRenamingParameters::RpStr(old_str.to_string(), new_str.to_string())
            }
            SequenceRenamingParams::ReplaceRegex(old_regex, new_regex, is_all_match) => {
                log::info!("{:18}: {}\n", "Replace regex", "Options");
                log::info!("{:18}, {}, {}\n", "Values", old_regex, new_regex);
                SeqRenamingParameters::RpRegex(
                    old_regex.to_string(),
                    new_regex.to_string(),
                    *is_all_match,
                )
            }
            SequenceRenamingParams::None => SeqRenamingParameters::None,
        }
    }
}

// A boiler plate to get FRB
// recognized the enum.
pub enum SequenceExtractionParams {
    Id(Vec<String>),
    File(String),
    Regex(String),
    None,
}
pub struct SequenceExtraction {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    pub output_fmt: String,
    pub params: SequenceExtractionParams,
}

impl Sequence for SequenceExtraction {}

impl Default for SequenceExtraction {
    fn default() -> Self {
        Self::new()
    }
}

impl SequenceExtraction {
    pub fn new() -> SequenceExtraction {
        SequenceExtraction {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            output_fmt: String::new(),
            params: SequenceExtractionParams::None,
        }
    }

    pub fn extract(&self) {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None::<&str>, &input_fmt);
        let output_fmt = self.match_output_fmt(&self.output_fmt);
        let task = "Sequence Extraction";

        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let params = self.match_params();
        let (mode, ids, regex, auxiliary) = match (&self.params, &params) {
            (SequenceExtractionParams::Regex(re), _) => {
                (String::from("regex"), None, Some(re.clone()), Vec::new())
            }
            (SequenceExtractionParams::File(file), SeqExtractionParameters::Id(list)) => (
                String::from("id"),
                Some(list.clone()),
                None,
                vec![(String::from("ids"), PathBuf::from(file))],
            ),
            (SequenceExtractionParams::Id(list), _) => {
                (String::from("id"), Some(list.clone()), None, Vec::new())
            }
            _ => (String::from("none"), None, None, Vec::new()),
        };
        let report_params = SequenceExtractParams {
            input_format: canonical::input_fmt(&input_fmt).to_string(),
            datatype: canonical::datatype(&datatype).to_string(),
            output_format: canonical::output_fmt(&output_fmt).to_string(),
            mode,
            ids,
            regex,
        };
        let extract_handle = extract::SequenceExtraction::new(
            &input_fmt,
            &datatype,
            &params,
            output_path,
            &output_fmt,
        )
        .with_report_context(current_report_context());
        extract_handle
            .extract_with_report(&input_files, report_params, &auxiliary)
            .expect("Failed writing sequence extraction report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }

    fn match_params(&self) -> SeqExtractionParameters {
        match &self.params {
            SequenceExtractionParams::Id(id) => {
                log::info!("{:18}: {:?}\n", "Regex", id);
                SeqExtractionParameters::Id(id.to_vec())
            }
            SequenceExtractionParams::Regex(regex) => {
                log::info!("{:18}: {}\n", "Regex", regex);
                SeqExtractionParameters::Regex(regex.to_string())
            }
            SequenceExtractionParams::File(file) => {
                log::info!("{:18}: {}\n", "File", file);
                let ids = self.parse_file(file);
                SeqExtractionParameters::Id(ids)
            }
            SequenceExtractionParams::None => SeqExtractionParameters::None,
        }
    }

    fn parse_file<P: AsRef<Path>>(&self, path: P) -> Vec<String> {
        txt::parse_text_file(path.as_ref())
    }
}

pub struct AlignmentDistanceServices {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    // Distance model: p, jc69, k2p, tn93, or poisson
    pub model: String,
    // Matrix triangle: full, lower, or upper
    pub triangle: String,
    // Matrix diagonal: zero, blank, or na. With grouping, mean or max writes the
    // within-group mean or highest distance on the group matrices.
    // Defaults to zero, and the within-group mean on the group matrices.
    pub diagonal: Option<String>,
    pub prefix: Option<String>,
    // How to group samples for group mean distances
    pub grouping: DistanceGroupingParams,
    // Write pairwise distances and group statistics of all loci as long tables
    pub long_format: bool,
}

impl Sequence for AlignmentDistanceServices {}

impl Default for AlignmentDistanceServices {
    fn default() -> Self {
        Self::new()
    }
}

impl AlignmentDistanceServices {
    pub fn new() -> AlignmentDistanceServices {
        AlignmentDistanceServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            model: String::from("p"),
            triangle: String::from("full"),
            diagonal: None,
            prefix: None,
            grouping: DistanceGroupingParams::None,
            long_format: false,
        }
    }

    /// Returns the path of the JSON report, which the app opens as the
    /// interactive distance report.
    pub fn compute_distance(&self) -> anyhow::Result<String> {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let model = self.match_model()?;
        if !model.is_valid_for(&datatype) {
            anyhow::bail!(
                "The {} model is not valid for {} data. Use p, jc69, k2p, or tn93 for DNA, \
                and p, jc69, or poisson for amino acid.",
                model,
                datatype
            );
        }
        let triangle = self
            .triangle
            .parse::<MatrixTriangle>()
            .map_err(|e| anyhow::anyhow!("Invalid matrix triangle: {}", e))?;
        let diagonal = match self.diagonal.as_deref() {
            Some(d) => Some(
                d.parse::<MatrixDiagonal>()
                    .map_err(|e| anyhow::anyhow!("Invalid matrix diagonal: {}", e))?,
            ),
            None => None,
        };
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let task = "Pairwise Genetic Distance";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let grouping = self.match_grouping(&input_files, &input_fmt, &datatype)?;
        let (requested_spec, resolved_spec) = match &self.grouping {
            DistanceGroupingParams::Delimiter { delimiter, fields } => {
                let spec = DistanceGroupingSpec::Delimiter {
                    delimiter: delimiter.clone(),
                    fields: *fields,
                };
                (Some(spec.clone()), Some(spec))
            }
            DistanceGroupingParams::Regex(pattern) => {
                let spec = DistanceGroupingSpec::Regex {
                    pattern: pattern.clone(),
                };
                (Some(spec.clone()), Some(spec))
            }
            DistanceGroupingParams::MapFile(path) => {
                let spec = DistanceGroupingSpec::MapFile {
                    path: to_posix_string(Path::new(path)),
                };
                (Some(spec.clone()), Some(spec))
            }
            DistanceGroupingParams::Auto => {
                let ids = self.find_ids(&input_files, &input_fmt, &datatype);
                let resolved =
                    SampleGrouping::detect(&ids).map(|s| DistanceGroupingSpec::Delimiter {
                        delimiter: s.delimiter.to_string(),
                        fields: s.fields,
                    });
                (Some(DistanceGroupingSpec::Auto), resolved)
            }
            DistanceGroupingParams::None => (None, None),
        };
        if diagonal.is_some_and(|d| d.requires_grouping()) && grouping.is_none() {
            anyhow::bail!("The mean and max diagonals require grouping.");
        }
        let mut handle = AlignmentDistance::new(&input_fmt, &datatype, &model, output_path)
            .with_compute(current_compute_backend())
            .with_triangle(triangle)
            .with_long_format(self.long_format)
            .with_report_context(current_report_context())
            .with_grouping_specs(requested_spec, resolved_spec);
        if let DistanceGroupingParams::MapFile(path) = &self.grouping {
            handle = handle.with_group_map_path(PathBuf::from(path));
        }
        if let Some(diagonal) = diagonal {
            handle = handle.with_diagonal(diagonal);
        }
        if let Some(grouping) = grouping {
            handle = handle.with_grouping(grouping);
        }
        let outputs = handle.compute(&input_files, self.prefix.as_deref());
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(outputs.report.display().to_string())
    }

    // Assign the samples of the input files to groups without computing distances.
    // With auto grouping, also returns the detected delimiter and field count.
    pub fn preview_groups(&self) -> anyhow::Result<DistanceGroupPreview> {
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let ids = self.find_ids(&input_files, &input_fmt, &datatype);
        let (grouping, suggestion) = match &self.grouping {
            DistanceGroupingParams::Auto => {
                let suggestion = SampleGrouping::detect(&ids).ok_or_else(no_groups_detected)?;
                (suggestion.to_grouping(), Some(suggestion))
            }
            _ => match self.match_grouping(&input_files, &input_fmt, &datatype)? {
                Some(grouping) => (grouping, None),
                None => anyhow::bail!("No grouping method selected"),
            },
        };
        let assignment = grouping.assign(&ids);
        Ok(DistanceGroupPreview {
            delimiter: suggestion.map(|s| s.delimiter.to_string()),
            fields: suggestion.map(|s| s.fields),
            sample_count: ids.len(),
            groups: assignment
                .counts()
                .into_iter()
                .map(|(name, count)| DistanceGroupCount { name, count })
                .collect(),
            unassigned: assignment.unassigned(),
        })
    }

    #[frb(ignore)]
    fn match_grouping(
        &self,
        input_files: &[PathBuf],
        input_fmt: &InputFmt,
        datatype: &DataType,
    ) -> anyhow::Result<Option<SampleGrouping>> {
        let grouping = match &self.grouping {
            DistanceGroupingParams::Delimiter { delimiter, fields } => {
                let mut chars = delimiter.chars();
                match (chars.next(), chars.next()) {
                    (Some(delimiter), None) => SampleGrouping::from_delimiter(delimiter, *fields)?,
                    _ => anyhow::bail!("The group delimiter must be a single character"),
                }
            }
            DistanceGroupingParams::Regex(pattern) => SampleGrouping::from_regex(pattern)?,
            DistanceGroupingParams::MapFile(path) => {
                SampleGrouping::from_map_file(Path::new(path))?
            }
            DistanceGroupingParams::Auto => {
                let ids = self.find_ids(input_files, input_fmt, datatype);
                let suggestion = SampleGrouping::detect(&ids).ok_or_else(no_groups_detected)?;
                log::info!(
                    "Detected groups: split on '{}', keep {} field(s), {} groups\n",
                    suggestion.delimiter,
                    suggestion.fields,
                    suggestion.groups
                );
                suggestion.to_grouping()
            }
            DistanceGroupingParams::None => return Ok(None),
        };
        Ok(Some(grouping))
    }

    #[frb(ignore)]
    fn find_ids(
        &self,
        input_files: &[PathBuf],
        input_fmt: &InputFmt,
        datatype: &DataType,
    ) -> Vec<String> {
        IDs::new(input_files, input_fmt, datatype)
            .id_unique()
            .into_iter()
            .collect()
    }

    fn match_model(&self) -> anyhow::Result<DistanceModel> {
        self.model
            .to_lowercase()
            .parse::<DistanceModel>()
            .map_err(|e| anyhow::anyhow!("Invalid distance model: {}", e))
    }
}

fn no_groups_detected() -> anyhow::Error {
    anyhow::anyhow!(
        "Could not detect groups from sample names. \
        Use a delimiter, a regular expression, or a group file."
    )
}

// How to group samples for group mean distances.
pub enum DistanceGroupingParams {
    // Split sample names on a single-character delimiter and keep the first fields
    Delimiter { delimiter: String, fields: usize },
    // Use the first capture group of the regex, or the whole match
    Regex(String),
    // Path to a CSV/TSV file with a header and sample and group columns
    MapFile(String),
    // Detect the delimiter and field count from sample names
    Auto,
    None,
}

pub struct DistanceGroupCount {
    pub name: String,
    pub count: usize,
}

pub struct DistanceGroupPreview {
    // The detected delimiter and field count, set only for auto grouping
    pub delimiter: Option<String>,
    pub fields: Option<usize>,
    pub sample_count: usize,
    pub groups: Vec<DistanceGroupCount>,
    pub unassigned: Vec<String>,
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

    pub fn trim(&self) {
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
        trim.trim_with_report()
            .expect("Failed writing alignment trimming report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }

    fn match_params(&self) -> TrimmingParameters {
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

    pub fn unalign(&self) {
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
        unalign
            .unalign_with_report()
            .expect("Failed writing unalignment report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }
}

pub struct SequenceAdditionServices {
    // Files that contain the sequences to add
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    // Files that receive the sequences
    pub destination_files: Vec<String>,
    pub destination_fmt: String,
    pub output_dir: String,
    // fasta or fasta-int
    pub output_fmt: String,
    // Only write destination files that receive sequences
    pub is_added_only: bool,
}

impl Sequence for SequenceAdditionServices {}

impl Default for SequenceAdditionServices {
    fn default() -> Self {
        Self::new()
    }
}

impl SequenceAdditionServices {
    pub fn new() -> SequenceAdditionServices {
        SequenceAdditionServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            destination_files: Vec::new(),
            destination_fmt: String::new(),
            output_dir: String::new(),
            output_fmt: String::new(),
            is_added_only: false,
        }
    }

    // Add sequences to destination files with the same name.
    pub fn add_sequence(&self) {
        let time = Instant::now();
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let dest_fmt = self.match_input_fmt(&self.destination_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let dest_files: Vec<PathBuf> = self.destination_files.iter().map(PathBuf::from).collect();
        let output_fmt = self.match_fasta_output_fmt(&self.output_fmt);
        let output_path = Path::new(&self.output_dir);
        let task = "Sequence Addition";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        log::info!("{}", "Destination Files");
        log::info!("{:18}: {}\n", "File counts", dest_files.len());
        let add = SequenceAddition::new(
            &input_files,
            &input_fmt,
            &datatype,
            output_path,
            &output_fmt,
            self.is_added_only,
        )
        .with_report_context(current_report_context());
        add.add_with_report(&dest_files, &dest_fmt, false, false)
            .expect("Failed writing sequence addition report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }

    // Add every input sequence to the first destination file.
    pub fn add_sequence_to_single_file(&self, include_filename: bool) {
        let time = Instant::now();
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let dest_file = match self.destination_files.first() {
            Some(file) => PathBuf::from(file),
            None => panic!("No destination file selected"),
        };
        let output_fmt = self.match_fasta_output_fmt(&self.output_fmt);
        let output_path = Path::new(&self.output_dir);
        let task = "Sequence Addition";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let add = SequenceAddition::new(
            &input_files,
            &input_fmt,
            &datatype,
            output_path,
            &output_fmt,
            self.is_added_only,
        )
        .with_report_context(current_report_context());
        add.add_with_report(&[dest_file], &input_fmt, true, include_filename)
            .expect("Failed writing sequence addition report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }
}

// Holder for FRB generated code.
// The same as FilteringParams.
pub enum SequenceFilteringParams {
    // Minimum sequence length without gaps
    MinLength(usize),
    // Maximum sequence length without gaps
    MaxLength(usize),
    // Maximum proportion of gaps (0.0 - 1.0)
    MaxGap(f64),
    None,
}

pub struct SequenceFilteringServices {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    pub output_fmt: String,
    pub params: SequenceFilteringParams,
}

impl Sequence for SequenceFilteringServices {}

impl Default for SequenceFilteringServices {
    fn default() -> Self {
        Self::new()
    }
}

impl SequenceFilteringServices {
    pub fn new() -> SequenceFilteringServices {
        SequenceFilteringServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            output_fmt: String::new(),
            params: SequenceFilteringParams::None,
        }
    }

    pub fn filter_sequence(&self) {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let output_fmt = self.match_output_fmt(&self.output_fmt);
        let task = "Sequence Filtering";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let params = self.match_params();
        let filter = SequenceFiltering::new(
            &input_files,
            &input_fmt,
            &datatype,
            output_path,
            &output_fmt,
            &params,
        )
        .with_report_context(current_report_context());
        filter
            .filter_with_report()
            .expect("Failed writing sequence filtering report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }

    fn match_params(&self) -> SeqFilteringParameters {
        log::info!("{}", "Params");
        match &self.params {
            SequenceFilteringParams::MinLength(len) => {
                log::info!("{:18}: {}\n", "Minimum length", len);
                SeqFilteringParameters::MinSequenceLength(*len)
            }
            SequenceFilteringParams::MaxLength(len) => {
                log::info!("{:18}: {}\n", "Maximum length", len);
                SeqFilteringParameters::MaxSequenceLength(*len)
            }
            SequenceFilteringParams::MaxGap(prop) => {
                log::info!("{:18}: {}%\n", "Max gaps", prop * 100.0);
                SeqFilteringParameters::PercentMaxGap(*prop)
            }
            SequenceFilteringParams::None => panic!("No filtering parameter selected"),
        }
    }
}

pub struct SequenceTransposeServices {
    pub input_files: Vec<String>,
    pub input_fmt: String,
    pub datatype: String,
    pub output_dir: String,
    // fasta or fasta-int
    pub output_fmt: String,
}

impl Sequence for SequenceTransposeServices {}

impl Default for SequenceTransposeServices {
    fn default() -> Self {
        Self::new()
    }
}

impl SequenceTransposeServices {
    pub fn new() -> SequenceTransposeServices {
        SequenceTransposeServices {
            input_files: Vec::new(),
            input_fmt: String::new(),
            datatype: String::new(),
            output_dir: String::new(),
            output_fmt: String::new(),
        }
    }

    pub fn transpose(&self) {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let output_fmt = self.match_fasta_output_fmt(&self.output_fmt);
        let task = "Sequence Transposition";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        SequenceTranspose::new(&input_fmt, &datatype, output_path, &output_fmt)
            .with_report_context(current_report_context())
            .transpose_with_report(&input_files)
            .expect("Failed writing sequence transposition report");
        let duration = time.elapsed();
        utils::print_execution_time(duration);
    }
}

#[cfg(test)]
mod test {
    use std::fs;

    use super::*;

    fn fixture_dir() -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests")
    }

    fn alignment_files() -> Vec<String> {
        ["gene_1.fas", "gene_2.fas"]
            .iter()
            .map(|name| fixture_dir().join("alignments").join(name))
            .map(|path| path.to_string_lossy().into_owned())
            .collect()
    }

    // A fresh output directory under the system temp directory.
    fn output_dir(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("segui-test-{}", name));
        if dir.exists() {
            fs::remove_dir_all(&dir).expect("Failed removing old test output");
        }
        dir
    }

    fn count_files(dir: &Path) -> usize {
        walk(dir).len()
    }

    fn walk(dir: &Path) -> Vec<PathBuf> {
        let mut files = Vec::new();
        for entry in fs::read_dir(dir).expect("Missing output directory") {
            let path = entry.expect("Invalid directory entry").path();
            if path.is_dir() {
                files.extend(walk(&path));
            } else {
                files.push(path);
            }
        }
        files
    }

    fn clean(dir: &Path) {
        fs::remove_dir_all(dir).expect("Failed removing test output");
    }

    #[test]
    fn test_compute_distance() {
        let output = output_dir("distance");
        let mut services = AlignmentDistanceServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.output_dir = output.to_string_lossy().into_owned();
        services.model = String::from("k2p");
        services.triangle = String::from("lower");
        let report = services.compute_distance().unwrap();
        assert!(count_files(&output) >= 2);
        assert!(Path::new(&report).is_file());
        clean(&output);
    }

    fn grouped_distance_services(grouping: DistanceGroupingParams) -> AlignmentDistanceServices {
        let mut services = AlignmentDistanceServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.grouping = grouping;
        services
    }

    #[test]
    fn test_compute_distance_groups_long() {
        let output = output_dir("distance-groups");
        let mut services =
            grouped_distance_services(DistanceGroupingParams::Regex(String::from("^sample_[ab]")));
        services.output_dir = output.to_string_lossy().into_owned();
        services.long_format = true;
        services.compute_distance().unwrap();
        for name in [
            "distance_group_mean.csv",
            "distance_group_pairs.csv",
            "distance_group_long.csv",
            "distance_pairwise_long.csv",
        ] {
            assert!(output.join(name).is_file(), "Missing {}", name);
        }
        let mean = fs::read_to_string(output.join("distance_group_mean.csv")).unwrap();
        assert!(mean.starts_with(",sample_a,sample_b"));
        let second_line = mean.lines().nth(1).unwrap();
        assert!(second_line.starts_with("sample_a,NA,"), "{}", second_line);
        clean(&output);
    }

    #[test]
    fn test_compute_distance_group_max_diagonal() {
        let output = output_dir("distance-group-max");
        let mut services =
            grouped_distance_services(DistanceGroupingParams::Regex(String::from("^sample_[ab]")));
        services.output_dir = output.to_string_lossy().into_owned();
        services.diagonal = Some(String::from("max"));
        services.compute_distance().unwrap();
        let mean = fs::read_to_string(output.join("distance_group_mean.csv")).unwrap();
        let second_line = mean.lines().nth(1).unwrap();
        assert!(second_line.starts_with("sample_a,NA,"), "{}", second_line);
        clean(&output);
    }

    #[test]
    fn test_compute_distance_group_diagonal_without_groups() {
        let mut services = AlignmentDistanceServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.output_dir = output_dir("distance-mean").to_string_lossy().into_owned();
        services.diagonal = Some(String::from("mean"));
        let err = services.compute_distance().unwrap_err();
        assert!(err.to_string().contains("require grouping"));
    }

    #[test]
    fn test_preview_distance_groups() {
        let services = grouped_distance_services(DistanceGroupingParams::Delimiter {
            delimiter: String::from("_"),
            fields: 2,
        });
        let preview = services.preview_groups().unwrap();
        assert_eq!(preview.sample_count, preview.groups.len());
        assert_eq!(preview.groups[0].name, "sample_a");
        assert!(preview.unassigned.is_empty());
        assert_eq!(preview.delimiter, None);

        let services =
            grouped_distance_services(DistanceGroupingParams::Regex(String::from("^sample_a")));
        let preview = services.preview_groups().unwrap();
        assert_eq!(preview.groups.len(), 1);
        assert_eq!(preview.unassigned.len(), preview.sample_count - 1);
    }

    #[test]
    fn test_preview_distance_groups_errors() {
        // All fixture samples share the same prefix, so no grouping is detected.
        let auto = grouped_distance_services(DistanceGroupingParams::Auto);
        assert!(auto.preview_groups().is_err());
        let delimiter = grouped_distance_services(DistanceGroupingParams::Delimiter {
            delimiter: String::from("__"),
            fields: 1,
        });
        assert!(delimiter.preview_groups().is_err());
        let regex = grouped_distance_services(DistanceGroupingParams::Regex(String::from("(")));
        assert!(regex.preview_groups().is_err());
        let none = grouped_distance_services(DistanceGroupingParams::None);
        assert!(none.preview_groups().is_err());
    }

    #[test]
    fn test_distance_rejects_aa_model_for_dna() {
        let mut services = AlignmentDistanceServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.model = String::from("poisson");
        let err = services.compute_distance().unwrap_err();
        assert!(err.to_string().contains("not valid for"));
    }

    #[test]
    fn test_trim_alignment() {
        let output = output_dir("trim");
        let mut services = AlignmentTrimmingServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.output_dir = output.to_string_lossy().into_owned();
        services.output_fmt = String::from("fasta");
        services.params = TrimmingParams::MissingData(0.2);
        services.trim();
        // Two trimmed alignments, a trimming summary, and report.json.
        assert_eq!(count_files(&output), 4);
        assert!(output.join("report.json").is_file());
        clean(&output);
    }

    #[test]
    fn test_unalign() {
        let output = output_dir("unalign");
        let mut services = UnalignmentServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.output_dir = output.to_string_lossy().into_owned();
        services.output_fmt = String::from("fasta");
        services.unalign();
        let files: Vec<PathBuf> = walk(&output)
            .into_iter()
            .filter(|f| f.extension().and_then(|e| e.to_str()) == Some("fas"))
            .collect();
        assert_eq!(files.len(), 2);
        assert!(output.join("report.json").is_file());
        let content: String = files
            .iter()
            .map(|file| fs::read_to_string(file).expect("Failed reading output"))
            .collect();
        assert!(!content.contains('-'));
        clean(&output);
    }

    #[test]
    #[should_panic(expected = "Only FASTA output")]
    fn test_unalign_rejects_nexus_output() {
        let mut services = UnalignmentServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.output_fmt = String::from("nexus");
        services.unalign();
    }

    #[test]
    fn test_filter_sequence() {
        let output = output_dir("sequence-filter");
        let mut services = SequenceFilteringServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.output_dir = output.to_string_lossy().into_owned();
        services.output_fmt = String::from("fasta");
        services.params = SequenceFilteringParams::MaxGap(0.2);
        services.filter_sequence();
        let content: String = walk(&output)
            .into_iter()
            .filter(|f| f.extension().and_then(|e| e.to_str()) == Some("fas"))
            .map(|file| fs::read_to_string(file).expect("Failed reading output"))
            .collect();
        // sample_c and sample_d have more than 20% gaps.
        assert!(content.contains("sample_a"));
        assert!(!content.contains("sample_c"));
        assert!(!content.contains("sample_d"));
        assert!(output.join("report.json").is_file());
        clean(&output);
    }

    #[test]
    fn test_transpose() {
        let output = output_dir("transpose");
        let mut services = SequenceTransposeServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.output_dir = output.to_string_lossy().into_owned();
        services.output_fmt = String::from("fasta");
        services.transpose();
        // One file per sample (sample_a..sample_d) plus report.json.
        assert_eq!(count_files(&output), 5);
        assert!(output.join("report.json").is_file());
        clean(&output);
    }

    #[test]
    fn test_add_sequence() {
        let output = output_dir("add");
        let destination = fixture_dir().join("destination").join("gene_1.fas");
        let mut services = SequenceAdditionServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.destination_files = vec![destination.to_string_lossy().into_owned()];
        services.destination_fmt = String::from("fasta");
        services.output_dir = output.to_string_lossy().into_owned();
        services.output_fmt = String::from("fasta");
        services.is_added_only = true;
        services.add_sequence();
        let files: Vec<PathBuf> = walk(&output)
            .into_iter()
            .filter(|f| f.extension().and_then(|e| e.to_str()) == Some("fas"))
            .collect();
        assert_eq!(files.len(), 1);
        assert!(output.join("report.json").is_file());
        let content = fs::read_to_string(&files[0]).expect("Failed reading output");
        assert!(content.contains("sample_x"));
        assert!(content.contains("sample_a"));
        clean(&output);
    }

    #[test]
    fn test_filter_alignment_max_length() {
        let output = output_dir("filter-max-len");
        let mut services = FilteringServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.output_dir = output.to_string_lossy().into_owned();
        services.params = FilteringParams::MaxAlnLen(12);
        services.filter();
        let files: Vec<PathBuf> = walk(&output)
            .into_iter()
            .filter(|f| f.extension().and_then(|e| e.to_str()) == Some("fas"))
            .collect();
        // Only gene_2 (12 bp) is at most 12 bp long.
        assert_eq!(files.len(), 1);
        assert!(files[0].to_string_lossy().contains("gene_2"));
        assert!(output.join("report.json").is_file());
        clean(&output);
    }
}
