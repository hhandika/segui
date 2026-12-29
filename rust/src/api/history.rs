//! Run history and time estimates.

use std::fs;
use std::path::PathBuf;
use std::sync::{PoisonError, RwLock};

use flutter_rust_bridge::frb;
use segul_core::report::history::{TimeQuery, HISTORY_FILE_NAME};
use segul_core::report::HistoryStore;

use crate::api::report::current_report_context;

struct HistoryConfig {
    store: Option<HistoryStore>,
    is_enabled: bool,
}

/// Nothing is recorded until the app sets where to.
static HISTORY_CONFIG: RwLock<HistoryConfig> = RwLock::new(HistoryConfig {
    store: None,
    is_enabled: false,
});

/// Time of a run, from past runs of the same task on similar input sizes.
pub struct RunTimeEstimate {
    pub typical_ms: u64,
    pub low_ms: u64,
    pub high_ms: u64,
    /// Past runs used.
    pub runs: usize,
}

/// A completed run.
pub struct RunHistoryEntry {
    /// When the run finished, in UTC.
    pub timestamp_utc: String,
    /// Task kind, such as `align.summary`.
    pub kind: String,
    /// App that ran the task, such as `segul-cli`.
    pub frontend: String,
    pub report_path: String,
    /// False when the report was moved or deleted.
    pub has_report: bool,
    /// Run time with checksums and report writing.
    pub total_ms: u64,
    pub input_files: usize,
    pub input_bytes: u64,
}

/// Turn the run history on or off. Computers share it with the SEGUL command
/// line, unless the app is sandboxed. Phones keep it in `app_dir`.
pub fn set_history_config(is_enabled: bool, app_dir: String) {
    let dir = shared_data_dir().unwrap_or_else(|| PathBuf::from(app_dir));
    set_history_store(HistoryStore::new(dir.join(HISTORY_FILE_NAME)), is_enabled);
}

/// List past runs, newest first, even when recording is off.
pub fn list_history() -> anyhow::Result<Vec<RunHistoryEntry>> {
    let Some(store) = history_store() else {
        return Ok(Vec::new());
    };
    Ok(store
        .list()?
        .into_iter()
        .map(|record| RunHistoryEntry {
            timestamp_utc: record.timestamp_utc,
            kind: record.kind.to_string(),
            frontend: record.frontend.name,
            has_report: record.report_path.is_file(),
            report_path: record.report_path.display().to_string(),
            total_ms: record.total_ms,
            input_files: record.input_files,
            input_bytes: record.input_bytes,
        })
        .collect())
}

/// Clear past runs and return how many there were. Keeps their reports.
pub fn clear_history() -> anyhow::Result<usize> {
    history_store().map_or(Ok(0), |store| store.clear())
}

/// Estimate the time of task `kind` on `files` with the current checksum
/// mode. None when the history is off or has too few similar runs.
pub fn estimate_run_time(
    kind: String,
    files: Vec<String>,
) -> anyhow::Result<Option<RunTimeEstimate>> {
    let ctx = current_report_context();
    let Some(store) = ctx.history else {
        return Ok(None);
    };
    let query = TimeQuery {
        kind: kind.parse().map_err(anyhow::Error::msg)?,
        input_bytes: files
            .iter()
            .filter_map(|file| fs::metadata(file).ok())
            .map(|meta| meta.len())
            .sum(),
        settings_hash: None,
        threads: rayon::current_num_threads(),
        checksum_mode: ctx.checksum_mode,
        gpu: false,
    };
    Ok(store.estimate(&query)?.map(|estimate| RunTimeEstimate {
        typical_ms: estimate.typical_ms,
        low_ms: estimate.low_ms,
        high_ms: estimate.high_ms,
        runs: estimate.runs,
    }))
}

/// Where to record runs, or none when the history is off.
#[frb(ignore)]
pub(crate) fn active_history() -> Option<HistoryStore> {
    let config = HISTORY_CONFIG
        .read()
        .unwrap_or_else(PoisonError::into_inner);
    config.store.clone().filter(|_| config.is_enabled)
}

fn history_store() -> Option<HistoryStore> {
    let config = HISTORY_CONFIG
        .read()
        .unwrap_or_else(PoisonError::into_inner);
    config.store.clone()
}

fn set_history_store(store: HistoryStore, is_enabled: bool) {
    let mut config = HISTORY_CONFIG
        .write()
        .unwrap_or_else(PoisonError::into_inner);
    config.store = Some(store);
    config.is_enabled = is_enabled;
}

#[cfg(not(any(target_os = "android", target_os = "ios")))]
fn shared_data_dir() -> Option<PathBuf> {
    dirs::data_local_dir().map(|dir| dir.join("segul"))
}

#[cfg(any(target_os = "android", target_os = "ios"))]
fn shared_data_dir() -> Option<PathBuf> {
    None
}

#[cfg(test)]
mod tests {
    use std::path::Path;

    use super::*;
    use crate::api::sequence::alignment::PartitionServices;

    fn convert(dir: &Path, name: &str) {
        let mut services = PartitionServices::new();
        services.input_files = vec![dir.join("input.txt").display().to_string()];
        services.input_part_fmt = String::from("RAxML");
        services.output_part_fmt = String::from("NEXUS");
        services.output = dir.join(name).display().to_string();
        services.datatype = String::from("DNA");
        fs::create_dir_all(dir.join(name)).unwrap();
        services.convert_partition().unwrap();
    }

    // One test, because the configuration is shared by the process.
    #[test]
    fn test_history_records_estimates_and_clears() {
        let dir = std::env::temp_dir().join(format!("segui-history-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let text: String = (0..5_000)
            .map(|i| format!("DNA, locus_{i} = {}-{}\n", i * 10 + 1, (i + 1) * 10))
            .collect();
        let input = dir.join("input.txt");
        fs::write(&input, text).unwrap();
        let kind = String::from("partition.convert");
        let files = vec![input.display().to_string()];
        let store = HistoryStore::new(dir.join("history").join(HISTORY_FILE_NAME));
        let is_ours = |store: &HistoryStore| {
            let runs = store.list().unwrap();
            runs.iter()
                .filter(|r| r.report_path.starts_with(&dir))
                .count()
        };

        set_history_store(store.clone(), false);
        convert(&dir, "off");
        assert_eq!(is_ours(&store), 0);
        assert!(estimate_run_time(kind.clone(), files.clone())
            .unwrap()
            .is_none());

        set_history_store(store.clone(), true);
        for i in 0..3 {
            convert(&dir, &format!("on_{i}"));
        }
        assert_eq!(is_ours(&store), 3);
        let runs = store.list().unwrap();
        let mut ours = runs.iter().filter(|r| r.report_path.starts_with(&dir));
        assert!(ours.all(|r| r.task_ms > 0));
        fs::remove_file(dir.join("on_0").join("report.json")).unwrap();
        let listed: Vec<RunHistoryEntry> = list_history()
            .unwrap()
            .into_iter()
            .filter(|run| Path::new(&run.report_path).starts_with(&dir))
            .collect();
        let has_reports: Vec<bool> = listed.iter().map(|run| run.has_report).collect();
        assert_eq!(has_reports, [true, true, false]);
        assert_eq!(listed[0].kind, kind);
        assert_eq!(listed[0].frontend, "segui");
        assert_eq!(listed[0].input_files, 1);
        let estimate = estimate_run_time(kind, files).unwrap().unwrap();
        assert_eq!(estimate.runs, 3);
        assert!(estimate.low_ms <= estimate.typical_ms);
        assert!(estimate.typical_ms <= estimate.high_ms);

        assert!(clear_history().unwrap() >= 3);
        assert_eq!(is_ours(&store), 0);
        set_history_store(store, false);
        fs::remove_dir_all(&dir).unwrap();
    }
}
