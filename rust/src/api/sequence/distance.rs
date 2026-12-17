//! Pairwise distances between samples, and their groups.

use std::path::{Path, PathBuf};
use std::time::Instant;

use flutter_rust_bridge::frb;
use segul_core::core::align::distance::group::SampleGrouping;
use segul_core::core::align::distance::{AlignmentDistance, MatrixDiagonal, MatrixTriangle};
use segul_core::helper::finder::IDs;
use segul_core::helper::logger::AlignSeqLogger;
use segul_core::helper::types::{DataType, InputFmt};
use segul_core::helper::utils;
use segul_core::report::paths::to_posix_string;
use segul_core::report::spec::DistanceGroupingSpec;
use segul_core::stats::distance::DistanceModel;

use super::Sequence;
use crate::api::report::current_report_context;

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
        let outputs = handle.try_compute(&input_files, self.prefix.as_deref())?;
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
    pub(super) fn match_grouping(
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
    pub(super) fn find_ids(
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

    pub(super) fn match_model(&self) -> anyhow::Result<DistanceModel> {
        self.model
            .to_lowercase()
            .parse::<DistanceModel>()
            .map_err(|e| anyhow::anyhow!("Invalid distance model: {}", e))
    }
}

pub(super) fn no_groups_detected() -> anyhow::Error {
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
