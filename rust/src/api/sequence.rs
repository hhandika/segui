use std::path::{Path, PathBuf};
use std::time::Instant;

use flutter_rust_bridge::frb;
use segul_core::core::align::convert::AlignmentConversion;
use segul_core::core::sequence::addition::SequenceAddition;
use segul_core::core::sequence::extract::{self, SeqExtractionParameters};
use segul_core::core::sequence::filter::{SeqFilteringParameters, SequenceFiltering};
use segul_core::core::sequence::id::SequenceID;
use segul_core::core::sequence::remove::{self, SeqRemovalParameters};
use segul_core::core::sequence::rename::{self, SeqRenamingParameters};
use segul_core::core::sequence::translate::SequenceTranslation;
use segul_core::core::sequence::transpose::SequenceTranspose;
use segul_core::helper::finder::SeqFileFinder;
use segul_core::helper::logger::AlignSeqLogger;
use segul_core::helper::types::{DataType, GeneticCodes, InputFmt};
use segul_core::helper::types::{OutputFmt, PartitionFmt};
use segul_core::helper::{alphabet, utils};
use segul_core::parser::{delimited, txt};
use segul_core::report::spec::{canonical, SequenceExtractParams, SequenceRenameParams};

use crate::api::report::current_report_context;

pub mod alignment;
pub mod distance;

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

    /// Returns the path of the JSON report.
    pub fn translate_sequence(&self) -> anyhow::Result<String> {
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
        let written =
            translate.translate_with_report(&input_files, self.reading_frame, output_path)?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
    }

    // Detect the reading frame of each file automatically.
    // Ignores the `reading_frame` field.
    /// Returns the path of the JSON report.
    pub fn translate_sequence_auto_frame(&self) -> anyhow::Result<String> {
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
        let written = translate.translate_all_autoframe_with_report(&input_files, output_path)?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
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

    /// Returns the path of the JSON report.
    pub fn convert_sequence(&self) -> anyhow::Result<String> {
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
        let written = convert.convert_with_report(&input_files, output_path)?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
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

    /// Returns the path of the JSON report.
    pub fn extract_id(&self) -> anyhow::Result<String> {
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
        let written = id.run_with_report(self.is_map)?;

        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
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

    /// Returns the path of the JSON report.
    pub fn remove_sequence(&self) -> anyhow::Result<String> {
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
        let written = remove_handle.remove_with_report(&input_files)?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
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

    /// Returns the path of the JSON report.
    pub fn rename_sequence(&self) -> anyhow::Result<String> {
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
        let written = rename_handle.rename_with_report(&input_files, report_params, &auxiliary)?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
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

    /// Returns the path of the JSON report.
    pub fn extract(&self) -> anyhow::Result<String> {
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
        let written =
            extract_handle.extract_with_report(&input_files, report_params, &auxiliary)?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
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
    /// Returns the path of the JSON report.
    pub fn add_sequence(&self) -> anyhow::Result<String> {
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
        let written = add.add_with_report(&dest_files, &dest_fmt, false, false)?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
    }

    // Add every input sequence to the first destination file.
    /// Returns the path of the JSON report.
    pub fn add_sequence_to_single_file(&self, include_filename: bool) -> anyhow::Result<String> {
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
        let written = add.add_with_report(&[dest_file], &input_fmt, true, include_filename)?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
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

    /// Returns the path of the JSON report.
    pub fn filter_sequence(&self) -> anyhow::Result<String> {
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
        let written = filter.filter_with_report()?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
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

    /// Returns the path of the JSON report.
    pub fn transpose(&self) -> anyhow::Result<String> {
        let time = Instant::now();
        let output_path = Path::new(&self.output_dir);
        let input_fmt = self.match_input_fmt(&self.input_fmt);
        let datatype = self.match_datatype(&self.datatype);
        let input_files = self.find_input_input_files(&self.input_files, None, &input_fmt);
        let output_fmt = self.match_fasta_output_fmt(&self.output_fmt);
        let task = "Sequence Transposition";
        AlignSeqLogger::new(None, &input_fmt, &datatype, input_files.len()).log(task);
        let written = SequenceTranspose::new(&input_fmt, &datatype, output_path, &output_fmt)
            .with_report_context(current_report_context())
            .transpose_with_report(&input_files)?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(written.path.display().to_string())
    }
}

#[cfg(test)]
mod test {
    use std::fs;

    use super::alignment::*;
    use super::distance::*;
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
    fn test_summary_rerun_returns_error() {
        let output = output_dir("summary-rerun");
        let mut services = AlignmentServices::new();
        services.input_files = alignment_files();
        services.input_fmt = String::from("fasta");
        services.datatype = String::from("dna");
        services.output_dir = output.to_string_lossy().into_owned();
        let report = services
            .summarize_alignment(String::from("run"), 5)
            .unwrap();
        assert!(Path::new(&report).is_file());
        let err = services
            .summarize_alignment(String::from("run"), 5)
            .unwrap_err();
        assert!(err.to_string().contains("already exists"), "{err}");
        clean(&output);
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
        services.settings.max_missing = Some(0.2);
        services.settings.remove_singletons = true;
        services.trim().unwrap();
        // Two trimmed alignments, a trimming summary, removed sites, and report.json.
        assert_eq!(count_files(&output), 5);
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
        services.unalign().unwrap();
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
        services.unalign().unwrap();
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
        services.filter_sequence().unwrap();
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
        services.transpose().unwrap();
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
        services.add_sequence().unwrap();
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
        services.filter().unwrap();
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
