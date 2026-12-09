use std::path::{Path, PathBuf};
use std::time::Instant;

use segul_core::core::contig::summarize::ContigSummaryHandler;
use segul_core::helper::logger::ContigLogger;
use segul_core::helper::types::ContigFmt;
use segul_core::helper::utils;

use crate::api::progress::RunMonitor;
use crate::api::report::current_report_context;

pub struct ContigServices {
    pub files: Vec<String>,
    pub file_fmt: String,
    pub output_dir: String,
}

impl Default for ContigServices {
    fn default() -> Self {
        Self::new()
    }
}

impl ContigServices {
    pub fn new() -> ContigServices {
        ContigServices {
            files: Vec::new(),
            file_fmt: String::new(),
            output_dir: String::new(),
        }
    }

    /// Summarize contigs. `monitor` reports progress and can cancel the run.
    /// Returns the path of the contig report.
    pub fn summarize(
        &self,
        prefix: Option<String>,
        monitor: &RunMonitor,
    ) -> anyhow::Result<String> {
        let time = Instant::now();
        let input_fmt = self.match_input_fmt();
        let files = self.find_input_files();
        let output_path = Path::new(&self.output_dir);
        let task = "Contig Summary";
        ContigLogger::new(None, &input_fmt, files.len()).log(task);

        let outputs = ContigSummaryHandler::new(&files, &input_fmt, output_path, prefix.as_deref())
            .with_progress(monitor)
            .with_report_context(current_report_context())
            .try_summarize()?;
        let duration = time.elapsed();
        utils::print_execution_time(duration);
        Ok(outputs.report.display().to_string())
    }

    fn match_input_fmt(&self) -> ContigFmt {
        self.file_fmt
            .to_lowercase()
            .parse()
            .expect("Invalid input format")
    }

    fn find_input_files(&self) -> Vec<PathBuf> {
        self.files.iter().map(PathBuf::from).collect()
    }
}
