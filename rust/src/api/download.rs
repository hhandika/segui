use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

use flutter_rust_bridge::frb;
use segul_core::core::download::{
    parse_accessions, CancelSignal, CompletedDownload, ConcurrencyProfile, DatabaseSource,
    DownloadCancelled, DownloadConfig, DownloadContent, DownloadJob, DownloadOptions,
    DownloadProgress, DownloadProgressReporter, DownloadRecord, DownloadReport, DownloadStage,
    PageCursor, RecordDownloadStatus, RecordFinder, RecordPage, RecordQuery, RemoteFile,
    SequenceGrouping, SequenceNaming,
};

use crate::frb_generated::StreamSink;

static RUNTIME: OnceLock<tokio::runtime::Runtime> = OnceLock::new();

fn runtime() -> anyhow::Result<&'static tokio::runtime::Runtime> {
    if let Some(rt) = RUNTIME.get() {
        return Ok(rt);
    }
    let rt = tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()?;
    let _ = RUNTIME.set(rt);
    Ok(RUNTIME.get().expect("Runtime initialized"))
}

/// Public sequence archive supported by the downloader.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FrbDatabaseSource {
    GenBank,
    Ena,
}

/// Kind of biological data to download.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FrbDownloadContent {
    Nucleotide,
    Coding,
    Protein,
    Reads,
    Assembly,
}

/// How sequence outputs are grouped into files.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FrbSequenceGrouping {
    SingleFile,
    PerRecord,
}

/// How FASTA sequence headers are formatted.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FrbSequenceNaming {
    SpeciesAccession,
    Accession,
}

/// Current stage of a running download job.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FrbDownloadStage {
    Connecting,
    Downloading,
    Retrying,
    Verifying,
    Decompressing,
    Preparing,
}

/// Per-record download state.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FrbRecordStatus {
    Pending,
    Active,
    Done,
    Failed,
}

/// A remote file belonging to a read run or assembly.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbRemoteFile {
    pub url: String,
    pub bytes: Option<u64>,
    pub md5: Option<String>,
}

/// Selected archive record queued for download.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbDownloadRecord {
    pub source: FrbDatabaseSource,
    pub content: FrbDownloadContent,
    pub accession: String,
    pub organism: String,
    pub title: String,
    pub length: Option<u64>,
    pub codon_start: u32,
    pub gene: String,
    pub files: Vec<FrbRemoteFile>,
}

/// Parallel connection profile for GenBank and ENA downloads.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FrbConcurrencyProfile {
    Auto,
    Conservative,
    Single,
}

/// Output grouping, naming, and gene filter options.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbDownloadOptions {
    pub grouping: FrbSequenceGrouping,
    pub naming: FrbSequenceNaming,
    pub gene: String,
    pub file_name: String,
}

/// Full configuration for starting a download job.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbDownloadRequest {
    pub records: Vec<FrbDownloadRecord>,
    pub options: FrbDownloadOptions,
    pub ncbi_api_key: Option<String>,
    pub concurrency: FrbConcurrencyProfile,
    pub max_connections: Option<u32>,
    pub trims_to_frame: bool,
    pub root_dir: String,
    pub taken_names: Vec<String>,
}

/// Key-status pair for a record in a progress snapshot.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbRecordStatusEntry {
    pub key: String,
    pub status: FrbRecordStatus,
}

/// Live progress snapshot streamed from Rust to Dart.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbDownloadProgress {
    pub done: u32,
    pub total: u32,
    pub bytes: u64,
    pub bytes_total: u64,
    pub bytes_per_second: Option<u64>,
    pub stage: FrbDownloadStage,
    pub retry_attempt: Option<u32>,
    pub retry_max: Option<u32>,
    pub statuses: Vec<FrbRecordStatusEntry>,
}

/// Failure detail for one record.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbDownloadFailure {
    pub record_key: String,
    pub accession: String,
    pub reason: String,
}

/// Outcome of a download run.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbDownloadReport {
    pub completed: u32,
    pub failures: Vec<FrbDownloadFailure>,
}

/// Committed output files and inferred SEGUL data type.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbCompletedDownload {
    pub files: Vec<String>,
    pub data_type: Option<String>,
}

/// Terms of a record search. Empty terms are left out.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbRecordQuery {
    pub content: FrbDownloadContent,
    pub organism: String,
    pub gene: String,
    pub keyword: String,
    pub min_length: Option<u32>,
    pub max_length: Option<u32>,
    pub ref_seq_only: bool,
}

/// Position of the next page of a search.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbPageCursor {
    pub offset: i64,
    pub total: i64,
    pub web_env: Option<String>,
    pub query_key: Option<String>,
    pub tax_id: Option<i64>,
}

/// Records found by a search or a lookup.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FrbRecordPage {
    pub records: Vec<FrbDownloadRecord>,
    pub total: i64,
    pub missing: Vec<String>,
    pub next: Option<FrbPageCursor>,
}

/// Stops the requests of one search.
pub struct SearchToken {
    signal: CancelSignal,
}

impl SearchToken {
    #[frb(sync)]
    pub fn new() -> SearchToken {
        SearchToken {
            signal: CancelSignal::new(),
        }
    }

    #[frb(sync)]
    pub fn cancel(&self) {
        self.signal.cancel();
    }
}

impl Default for SearchToken {
    fn default() -> Self {
        Self::new()
    }
}

/// Searches GenBank and ENA with `segul-core`.
pub struct DatabaseFinder {
    inner: RecordFinder,
}

impl DatabaseFinder {
    #[frb(sync)]
    pub fn new(ncbi_api_key: Option<String>) -> anyhow::Result<DatabaseFinder> {
        let config = DownloadConfig {
            ncbi_api_key,
            ..Default::default()
        };
        Ok(DatabaseFinder {
            inner: RecordFinder::new(config)?,
        })
    }

    /// Finds one page of records.
    pub fn search(
        &self,
        source: FrbDatabaseSource,
        query: FrbRecordQuery,
        after: Option<FrbPageCursor>,
        token: &SearchToken,
    ) -> anyhow::Result<FrbRecordPage> {
        let after = after.map(PageCursor::from);
        let finder = self.inner.with_cancel(token.signal.clone());
        let page = runtime()?.block_on(finder.search(
            source.into(),
            &RecordQuery::from(query),
            after.as_ref(),
        ));
        page.map(FrbRecordPage::from).map_err(mark_cancelled)
    }

    /// Finds the accessions in pasted `text`.
    pub fn look_up(
        &self,
        source: FrbDatabaseSource,
        content: FrbDownloadContent,
        text: String,
        token: &SearchToken,
    ) -> anyhow::Result<FrbRecordPage> {
        let accessions = parse_accessions(&text);
        if accessions.is_empty() {
            anyhow::bail!("Enter one or more accessions.");
        }
        let finder = self.inner.with_cancel(token.signal.clone());
        let page = runtime()?.block_on(finder.look_up(source.into(), content.into(), &accessions));
        page.map(FrbRecordPage::from).map_err(mark_cancelled)
    }

    /// Scientific names that start like `name`.
    pub fn suggest_organisms(
        &self,
        source: FrbDatabaseSource,
        name: String,
        token: &SearchToken,
    ) -> anyhow::Result<Vec<String>> {
        let finder = self.inner.with_cancel(token.signal.clone());
        runtime()?
            .block_on(finder.suggest_organisms(source.into(), &name))
            .map_err(mark_cancelled)
    }
}

/// Lets Dart tell a stopped request from a failed one.
fn mark_cancelled(err: anyhow::Error) -> anyhow::Error {
    if err.downcast_ref::<DownloadCancelled>().is_some() {
        anyhow::anyhow!("CANCELLED")
    } else {
        err
    }
}

struct MonitorInner {
    sink: Mutex<Option<StreamSink<FrbDownloadProgress>>>,
    snapshot: Mutex<Option<FrbDownloadProgress>>,
    cancelled: AtomicBool,
}

impl DownloadProgressReporter for MonitorInner {
    fn on_progress(&self, progress: DownloadProgress) {
        let mapped = FrbDownloadProgress::from(progress);
        if let Ok(mut snap) = self.snapshot.lock() {
            *snap = Some(mapped.clone());
        }
        if let Ok(sink) = self.sink.lock() {
            if let Some(sink) = sink.as_ref() {
                let _ = sink.add(mapped);
            }
        }
    }

    fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::Relaxed)
    }
}

/// Streams progress updates from [`DatabaseDownloadJob`] and supports cancellation.
pub struct DownloadMonitor {
    inner: Arc<MonitorInner>,
}

impl DownloadMonitor {
    #[frb(sync)]
    pub fn new() -> DownloadMonitor {
        DownloadMonitor {
            inner: Arc::new(MonitorInner {
                sink: Mutex::new(None),
                snapshot: Mutex::new(None),
                cancelled: AtomicBool::new(false),
            }),
        }
    }

    /// Subscribes `sink` to live progress updates, replaying the latest snapshot if present.
    pub fn subscribe(&self, sink: StreamSink<FrbDownloadProgress>) {
        if let Ok(snap) = self.inner.snapshot.lock() {
            if let Some(latest) = snap.as_ref() {
                let _ = sink.add(latest.clone());
            }
        }
        if let Ok(mut current) = self.inner.sink.lock() {
            *current = Some(sink);
        }
    }

    /// Requests cancellation of the active download job.
    #[frb(sync)]
    pub fn cancel(&self) {
        self.inner.cancelled.store(true, Ordering::Relaxed);
    }

    #[frb(sync)]
    pub fn is_cancelled(&self) -> bool {
        self.inner.is_cancelled()
    }

    /// Closes the progress stream once the job has returned.
    #[frb(sync)]
    pub fn close(&self) {
        if let Ok(mut sink) = self.inner.sink.lock() {
            sink.take();
        }
    }

    #[frb(ignore)]
    pub(crate) fn reporter(&self) -> Arc<dyn DownloadProgressReporter> {
        Arc::clone(&self.inner) as Arc<dyn DownloadProgressReporter>
    }
}

impl Default for DownloadMonitor {
    fn default() -> Self {
        Self::new()
    }
}

/// Staged GenBank and ENA download job backed by `segul-core`.
pub struct DatabaseDownloadJob {
    inner: Mutex<Option<DownloadJob>>,
}

impl DatabaseDownloadJob {
    #[frb(sync)]
    pub fn new(request: FrbDownloadRequest) -> anyhow::Result<DatabaseDownloadJob> {
        let records = request
            .records
            .into_iter()
            .map(DownloadRecord::from)
            .collect();
        let options = DownloadOptions::from(request.options);
        let concurrency = match request.concurrency {
            FrbConcurrencyProfile::Single => ConcurrencyProfile::Max(1),
            FrbConcurrencyProfile::Conservative => ConcurrencyProfile::Conservative,
            FrbConcurrencyProfile::Auto => request
                .max_connections
                .map(|n| ConcurrencyProfile::Max(n as usize))
                .unwrap_or(ConcurrencyProfile::Auto),
        };
        let config = DownloadConfig {
            ncbi_api_key: request.ncbi_api_key,
            concurrency,
            ..Default::default()
        };
        let taken_names: HashSet<String> = request
            .taken_names
            .into_iter()
            .map(|n| n.to_lowercase())
            .collect();
        let job = DownloadJob::new(
            records,
            options,
            config,
            request.trims_to_frame,
            PathBuf::from(request.root_dir),
            taken_names,
        )?;
        Ok(DatabaseDownloadJob {
            inner: Mutex::new(Some(job)),
        })
    }

    /// Runs or retries pending downloads and streams progress through `monitor`.
    pub fn run(&self, monitor: &DownloadMonitor) -> anyhow::Result<FrbDownloadReport> {
        let mut guard = self
            .inner
            .lock()
            .map_err(|_| anyhow::anyhow!("Download job lock poisoned"))?;
        let job = guard
            .as_mut()
            .ok_or_else(|| anyhow::anyhow!("Download job has already finished"))?;
        let rt = runtime()?;
        let reporter = monitor.reporter();
        match rt.block_on(job.run(Some(reporter))) {
            Ok(report) => Ok(FrbDownloadReport::from(report)),
            Err(err) => Err(mark_cancelled(err)),
        }
    }

    /// Commits staged files and `sources.tsv` into their final download directory.
    pub fn commit(&self) -> anyhow::Result<FrbCompletedDownload> {
        let mut guard = self
            .inner
            .lock()
            .map_err(|_| anyhow::anyhow!("Download job lock poisoned"))?;
        let job = guard
            .as_mut()
            .ok_or_else(|| anyhow::anyhow!("Download job has already finished"))?;
        let completed = job.commit()?;
        Ok(FrbCompletedDownload::from(completed))
    }

    /// Discards staged files and resets the job.
    pub fn discard(&self) -> anyhow::Result<()> {
        let mut guard = self
            .inner
            .lock()
            .map_err(|_| anyhow::anyhow!("Download job lock poisoned"))?;
        if let Some(job) = guard.as_mut() {
            job.discard();
        }
        Ok(())
    }
}

impl From<FrbDatabaseSource> for DatabaseSource {
    fn from(value: FrbDatabaseSource) -> Self {
        match value {
            FrbDatabaseSource::GenBank => Self::GenBank,
            FrbDatabaseSource::Ena => Self::Ena,
        }
    }
}

impl From<FrbDownloadContent> for DownloadContent {
    fn from(value: FrbDownloadContent) -> Self {
        match value {
            FrbDownloadContent::Nucleotide => Self::Nucleotide,
            FrbDownloadContent::Coding => Self::Coding,
            FrbDownloadContent::Protein => Self::Protein,
            FrbDownloadContent::Reads => Self::Reads,
            FrbDownloadContent::Assembly => Self::Assembly,
        }
    }
}

impl From<FrbSequenceGrouping> for SequenceGrouping {
    fn from(value: FrbSequenceGrouping) -> Self {
        match value {
            FrbSequenceGrouping::SingleFile => Self::SingleFile,
            FrbSequenceGrouping::PerRecord => Self::PerRecord,
        }
    }
}

impl From<FrbSequenceNaming> for SequenceNaming {
    fn from(value: FrbSequenceNaming) -> Self {
        match value {
            FrbSequenceNaming::SpeciesAccession => Self::SpeciesAccession,
            FrbSequenceNaming::Accession => Self::Accession,
        }
    }
}

impl From<DownloadStage> for FrbDownloadStage {
    fn from(value: DownloadStage) -> Self {
        match value {
            DownloadStage::Connecting => Self::Connecting,
            DownloadStage::Downloading => Self::Downloading,
            DownloadStage::Retrying => Self::Retrying,
            DownloadStage::Verifying => Self::Verifying,
            DownloadStage::Decompressing => Self::Decompressing,
            DownloadStage::Preparing => Self::Preparing,
        }
    }
}

impl From<RecordDownloadStatus> for FrbRecordStatus {
    fn from(value: RecordDownloadStatus) -> Self {
        match value {
            RecordDownloadStatus::Pending => Self::Pending,
            RecordDownloadStatus::Active => Self::Active,
            RecordDownloadStatus::Done => Self::Done,
            RecordDownloadStatus::Failed => Self::Failed,
        }
    }
}

impl From<FrbRemoteFile> for RemoteFile {
    fn from(value: FrbRemoteFile) -> Self {
        Self {
            url: value.url,
            bytes: value.bytes,
            md5: value.md5,
        }
    }
}

impl From<FrbDownloadRecord> for DownloadRecord {
    fn from(value: FrbDownloadRecord) -> Self {
        Self {
            source: value.source.into(),
            content: value.content.into(),
            accession: value.accession,
            organism: value.organism,
            title: value.title,
            length: value.length,
            codon_start: value.codon_start,
            gene: value.gene,
            files: value.files.into_iter().map(Into::into).collect(),
        }
    }
}

impl From<FrbDownloadOptions> for DownloadOptions {
    fn from(value: FrbDownloadOptions) -> Self {
        Self {
            grouping: Some(value.grouping.into()),
            naming: Some(value.naming.into()),
            gene: value.gene,
            file_name: value.file_name,
        }
    }
}

impl From<DownloadProgress> for FrbDownloadProgress {
    fn from(value: DownloadProgress) -> Self {
        Self {
            done: value.done,
            total: value.total,
            bytes: value.bytes,
            bytes_total: value.bytes_total,
            bytes_per_second: value.bytes_per_second,
            stage: value.stage.into(),
            retry_attempt: value.retry_attempt,
            retry_max: value.retry_max,
            statuses: value
                .statuses
                .into_iter()
                .map(|(key, status)| FrbRecordStatusEntry {
                    key,
                    status: status.into(),
                })
                .collect(),
        }
    }
}

impl From<DownloadReport> for FrbDownloadReport {
    fn from(value: DownloadReport) -> Self {
        Self {
            completed: value.completed,
            failures: value
                .failures
                .into_iter()
                .map(|f| FrbDownloadFailure {
                    record_key: f.record_key,
                    accession: f.accession,
                    reason: f.reason,
                })
                .collect(),
        }
    }
}

impl From<CompletedDownload> for FrbCompletedDownload {
    fn from(value: CompletedDownload) -> Self {
        Self {
            files: value
                .files
                .into_iter()
                .map(|p| p.to_string_lossy().into_owned())
                .collect(),
            data_type: value.data_type,
        }
    }
}

impl From<DatabaseSource> for FrbDatabaseSource {
    fn from(value: DatabaseSource) -> Self {
        match value {
            DatabaseSource::GenBank => Self::GenBank,
            DatabaseSource::Ena => Self::Ena,
            DatabaseSource::Ucsc => unreachable!("SEGUI only downloads from GenBank and ENA"),
        }
    }
}

impl From<DownloadContent> for FrbDownloadContent {
    fn from(value: DownloadContent) -> Self {
        match value {
            DownloadContent::Nucleotide => Self::Nucleotide,
            DownloadContent::Coding => Self::Coding,
            DownloadContent::Protein => Self::Protein,
            DownloadContent::Reads => Self::Reads,
            DownloadContent::Assembly => Self::Assembly,
            DownloadContent::Maf => unreachable!("SEGUI does not download MAF"),
        }
    }
}

impl From<DownloadRecord> for FrbDownloadRecord {
    fn from(value: DownloadRecord) -> Self {
        Self {
            source: value.source.into(),
            content: value.content.into(),
            accession: value.accession,
            organism: value.organism,
            title: value.title,
            length: value.length,
            codon_start: value.codon_start,
            gene: value.gene,
            files: value
                .files
                .into_iter()
                .map(|file| FrbRemoteFile {
                    url: file.url,
                    bytes: file.bytes,
                    md5: file.md5,
                })
                .collect(),
        }
    }
}

impl From<FrbRecordQuery> for RecordQuery {
    fn from(value: FrbRecordQuery) -> Self {
        Self {
            content: value.content.into(),
            organism: value.organism,
            gene: value.gene,
            keyword: value.keyword,
            min_length: value.min_length.map(u64::from),
            max_length: value.max_length.map(u64::from),
            refseq_only: value.ref_seq_only,
        }
    }
}

impl From<FrbPageCursor> for PageCursor {
    fn from(value: FrbPageCursor) -> Self {
        Self {
            offset: value.offset.max(0) as u64,
            total: value.total.max(0) as u64,
            web_env: value.web_env,
            query_key: value.query_key,
            tax_id: value.tax_id.map(|id| id.max(0) as u64),
        }
    }
}

impl From<PageCursor> for FrbPageCursor {
    fn from(value: PageCursor) -> Self {
        Self {
            offset: value.offset as i64,
            total: value.total as i64,
            web_env: value.web_env,
            query_key: value.query_key,
            tax_id: value.tax_id.map(|id| id as i64),
        }
    }
}

impl From<RecordPage> for FrbRecordPage {
    fn from(value: RecordPage) -> Self {
        Self {
            records: value
                .records
                .into_iter()
                .map(FrbDownloadRecord::from)
                .collect(),
            total: value.total as i64,
            missing: value.missing,
            next: value.next.map(FrbPageCursor::from),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_monitor_cancel_and_snapshot() {
        let monitor = DownloadMonitor::new();
        assert!(!monitor.is_cancelled());
        monitor.reporter().on_progress(DownloadProgress {
            done: 1,
            total: 2,
            bytes: 100,
            bytes_total: 200,
            bytes_per_second: Some(50),
            stage: DownloadStage::Downloading,
            retry_attempt: None,
            retry_max: None,
            statuses: vec![("nucleotide:U49845".to_string(), RecordDownloadStatus::Done)],
        });
        let snap = monitor.inner.snapshot.lock().unwrap().clone().unwrap();
        assert_eq!(snap.done, 1);
        assert_eq!(snap.bytes_per_second, Some(50));
        assert_eq!(snap.stage, FrbDownloadStage::Downloading);
        monitor.cancel();
        assert!(monitor.is_cancelled());
        monitor.close();
    }
}
