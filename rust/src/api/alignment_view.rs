//! Open sequence files for the alignment viewer.
//!
//! The residues stay in Rust. The viewer reads small tiles of the parts in
//! view, so large files never cross the bridge whole. Reading is done by
//! SEGUL's `AlignmentView`, shared with the `segul view align` terminal
//! viewer; this module adapts it to the bridge.

use std::path::Path;
use std::sync::{Arc, Mutex};

use flutter_rust_bridge::frb;
use rayon::prelude::*;
use segul_core::core::align::trim::{site_stats, SiteRecord};
use segul_core::core::align::view::{
    AlignmentTotals as Totals, AlignmentView, CodonFrame, PartitionTrack, WindowStat,
};
use segul_core::helper::partition::infer_partition_fmt;
use segul_core::helper::types::{DataType, GeneticCodes, InputFmt, OutputFmt, PartitionFmt};
use segul_core::parser::partition::PartitionParser;
use segul_core::report::stats::TrimSiteStats;

use crate::api::sequence::alignment::TrimmingSettings;

/// Names and shape of an open alignment.
pub struct AlignmentSummary {
    pub names: Vec<String>,
    /// Residues in each row.
    pub lengths: Vec<u32>,
    /// Longest sequence length.
    pub length: u32,
    /// Whether every sequence has the same length.
    pub is_aligned: bool,
    /// Whether the sequences are DNA rather than amino acids.
    pub is_dna: bool,
}

/// Statistics of a run of sites, such as a window or partition.
pub struct AlignmentWindowStat {
    /// Zero-based first site and exclusive last site.
    pub start: u32,
    pub end: u32,
    /// Share of cells that are gaps, missing data, or past a sequence's end.
    pub gap_fraction: f64,
    /// Share of sites with more than one residue, ignoring gaps and ambiguity
    /// codes.
    pub variable_fraction: f64,
    /// Share of parsimony-informative sites.
    pub informative_fraction: f64,
    /// Mean Shannon entropy of the sites, in bits.
    pub mean_entropy: f64,
    /// Share of G and C among the bases. None for amino acids and where there
    /// are no bases.
    pub gc_fraction: Option<f64>,
    /// Share of residues that are ambiguity codes, such as N or X.
    pub ambiguous_fraction: f64,
}

/// Statistics of a whole alignment.
pub struct AlignmentTotals {
    pub gap_fraction: f64,
    pub variable_fraction: f64,
    pub informative_fraction: f64,
    /// Share of sites where every taxon has data.
    pub complete_fraction: f64,
    /// Mean Shannon entropy of the sites, in bits.
    pub mean_entropy: f64,
    /// Share of G and C among the bases. None for amino acids.
    pub gc_fraction: Option<f64>,
    /// Share of residues that are ambiguity codes, such as N or X.
    pub ambiguous_fraction: f64,
}

/// A band of sites in a concatenated alignment: one partition, or codon
/// position subsets of a gene that interleave.
pub struct AlignmentPartition {
    pub name: String,
    /// Zero-based first site and exclusive last site.
    pub start: u32,
    pub end: u32,
    /// Names of the subsets sharing the band; empty for a single partition.
    pub subsets: Vec<String>,
    /// Substitution model, when the partition file gives one.
    pub model: Option<String>,
}

/// Partitions found for an alignment.
pub struct AlignmentPartitions {
    /// File the partitions were read from.
    pub source: String,
    /// Whether they came from the alignment file itself.
    pub is_embedded: bool,
    /// Bands in site order.
    pub partitions: Vec<AlignmentPartition>,
}

/// How codons lie over the sites of a DNA alignment.
pub struct AlignmentCodonSettings {
    /// NCBI genetic code number, such as `1` or `2`.
    pub table: String,
    /// Reading frame: 0, 1, or 2 sites after each start.
    pub frame: u32,
    /// Whether frames start again at each partition.
    pub use_partitions: bool,
}

/// Translated residues of a tile.
pub struct AlignmentCodonTile {
    /// Amino acid of the codon covering each site, row after row. `~` marks
    /// sites outside a whole codon, `!` codons mixing gaps and bases, and 0
    /// cells past a row's end.
    pub codes: Vec<u8>,
    /// Position of each site in its codon (0, 1, or 2), or 3 outside one.
    pub phases: Vec<u8>,
}

/// Stop codons in one reading frame.
pub struct AlignmentStopSummary {
    /// Stops in each row.
    pub per_row: Vec<u32>,
    pub total: u32,
    /// Stops in each of the three frames.
    pub per_frame: Vec<u32>,
}

/// Where a stop codon is: a row and its codon's first site.
pub struct AlignmentStop {
    pub row: u32,
    pub site: u32,
}

/// Sites `start..end`, zero-based.
pub struct AlignmentSiteSpan {
    pub start: u32,
    pub end: u32,
}

/// The alignment after an edit, undo, redo, or save.
pub struct AlignmentEditState {
    pub summary: AlignmentSummary,
    /// Partitions moved onto the sites left after edits.
    pub partitions: Option<AlignmentPartitions>,
    pub can_undo: bool,
    pub can_redo: bool,
    /// Whether the alignment differs from the file.
    pub is_edited: bool,
    /// Rows or sites the edit changed; zero when it changed nothing.
    pub changed: u32,
}

/// Sequence file formats the viewer reads when the extension does not say.
pub enum AlignmentFileFormat {
    Fasta,
    Nexus,
    Phylip,
}

impl AlignmentFileFormat {
    fn input_fmt(&self) -> InputFmt {
        match self {
            AlignmentFileFormat::Fasta => InputFmt::Fasta,
            AlignmentFileFormat::Nexus => InputFmt::Nexus,
            AlignmentFileFormat::Phylip => InputFmt::Phylip,
        }
    }
}

/// Sites that trimming would remove, and the alignment before and after.
pub struct AlignmentTrimPreview {
    /// Runs of removed sites, in order.
    pub removed: Vec<AlignmentSiteSpan>,
    pub before: AlignmentTrimTotals,
    pub after: AlignmentTrimTotals,
}

pub struct AlignmentTrimTotals {
    pub sites: u32,
    /// Parsimony informative sites.
    pub informative: u32,
    /// Share of gaps and missing data, from 0 to 1.
    pub missing: f64,
}

impl From<&TrimSiteStats> for AlignmentTrimTotals {
    fn from(stats: &TrimSiteStats) -> Self {
        Self {
            sites: to_u32(stats.sites),
            informative: to_u32(stats.informative),
            missing: stats.prop_missing(),
        }
    }
}

/// An open sequence file. Residues are read on request.
#[frb(opaque)]
pub struct AlignmentHandle {
    view: AlignmentView,
    // Partitions on the sites shown, after edits.
    track: Option<PartitionTrack>,
    // Partitions as read for the file, before edits.
    source_track: Option<PartitionTrack>,
    partition_error: Option<String>,
    // Content of every site, kept while trimming settings change.
    trim_sites: Mutex<Option<Arc<Vec<SiteRecord>>>>,
}

impl AlignmentHandle {
    /// Opens FASTA, NEXUS, or PHYLIP, inferring the format from the extension.
    pub fn open(path: String) -> anyhow::Result<AlignmentHandle> {
        Self::open_with(Path::new(&path), &InputFmt::Auto)
    }

    /// Opens a sequence file in [format], whatever its extension.
    pub fn open_as(path: String, format: AlignmentFileFormat) -> anyhow::Result<AlignmentHandle> {
        Self::open_with(Path::new(&path), &format.input_fmt())
    }

    /// Partitions from a NEXUS sets block in the file or a `<name>_partition`
    /// file next to it, or none.
    #[frb(sync)]
    pub fn partitions(&self) -> Option<AlignmentPartitions> {
        self.track.as_ref().map(to_partitions)
    }

    /// Reads partitions from a NEXUS or RAxML partition file at `path`,
    /// replacing any found before. Returns none, keeping the old ones, when
    /// no partition falls within the alignment.
    pub fn load_partitions(&mut self, path: String) -> anyhow::Result<Option<AlignmentPartitions>> {
        let path = Path::new(&path);
        let fmt = infer_partition_fmt(path)?;
        let partitions = PartitionParser::new(path, &fmt, true).try_parse()?;
        let Some(track) =
            PartitionTrack::new(path.to_path_buf(), false, partitions, self.view.length())
        else {
            return Ok(None);
        };
        self.source_track = Some(track);
        self.partition_error = None;
        self.follow_edits();
        Ok(self.partitions())
    }

    /// Gap and variable-site shares of every partition band, in band order,
    /// for sorting the partition list.
    pub fn partition_stats(&self) -> Vec<AlignmentWindowStat> {
        let Some(track) = self.track.as_ref() else {
            return Vec::new();
        };
        track
            .blocks
            .par_iter()
            .map(|block| to_stat(self.view.range_stats(block.start, block.end)))
            .collect()
    }

    /// Why the partition file could not be read, when it exists but fails.
    #[frb(sync)]
    pub fn partition_error(&self) -> Option<String> {
        self.partition_error.clone()
    }

    /// Name of the partition holding `site`, naming the exact codon subset.
    #[frb(sync)]
    pub fn partition_at(&self, site: u32) -> Option<String> {
        let track = self.track.as_ref()?;
        let index = track.partition_at(site as usize)?;
        Some(track.partitions[index].gene.clone())
    }

    /// Gap and variable-site shares of sites `start..end`, such as one
    /// partition.
    pub fn range_stats(&self, start: u32, end: u32) -> AlignmentWindowStat {
        to_stat(self.view.range_stats(start as usize, end as usize))
    }

    #[frb(sync)]
    pub fn summary(&self) -> AlignmentSummary {
        let summary = self.view.summary();
        AlignmentSummary {
            names: summary.names,
            lengths: summary.lengths.into_iter().map(to_u32).collect(),
            length: to_u32(summary.length),
            is_aligned: summary.is_aligned,
            is_dna: summary.is_dna,
        }
    }

    /// Residues of `row_count` rows from `row_start`, `site_count` sites each
    /// from `site_start`, row after row. Cells past a row's end are zero.
    pub fn tile(
        &self,
        row_start: u32,
        row_count: u32,
        site_start: u32,
        site_count: u32,
    ) -> Vec<u8> {
        self.view.tile(
            row_start as usize,
            row_count as usize,
            site_start as usize,
            site_count as usize,
        )
    }

    /// Residues of `rows` at `width` evenly spaced sites, row after row, for
    /// the overview. Cells past a row's end are zero.
    pub fn sample(&self, rows: Vec<u32>, width: u32) -> Vec<u8> {
        let rows: Vec<usize> = rows.into_iter().map(|r| r as usize).collect();
        self.view.sample(&rows, width as usize)
    }

    /// Gap and variable-site shares of up to `count` windows of `window_size`
    /// sites, from window `first`. Only the sites of those windows are read;
    /// their counts are kept, so later calls and other window sizes reuse them.
    pub fn window_stats(
        &self,
        window_size: u32,
        first: u32,
        count: u32,
    ) -> Vec<AlignmentWindowStat> {
        self.view
            .window_stats(window_size as usize, first as usize, count as usize)
            .into_iter()
            .map(to_stat)
            .collect()
    }

    /// Statistics of the whole alignment split into `bins` even runs of
    /// sites, for the overview graphs. Counts are shared with `window_stats`.
    pub fn site_profile(&self, bins: u32) -> Vec<AlignmentWindowStat> {
        self.view
            .site_profile(bins as usize)
            .into_iter()
            .map(to_stat)
            .collect()
    }

    /// Statistics of the whole alignment. Counts are shared with
    /// `site_profile`.
    pub fn totals(&self) -> AlignmentTotals {
        to_totals(self.view.totals())
    }

    /// Share of cells with data in each taxon bin and site bin, bin row after
    /// bin row, for the missing-data overview. Bins are capped at the taxa
    /// and sites there are.
    pub fn occupancy_grid(&self, row_bins: u32, site_bins: u32) -> Vec<f32> {
        self.view
            .occupancy_grid(row_bins as usize, site_bins as usize)
            .to_vec()
    }

    /// One-based position of `site` in `row` without gaps, or none on a gap.
    #[frb(sync)]
    pub fn ungapped_position(&self, row: u32, site: u32) -> Option<u32> {
        self.view
            .ungapped_position(row as usize, site as usize)
            .map(to_u32)
    }

    /// Translated residues of a tile laid out like [`AlignmentHandle::tile`].
    pub fn codon_tile(
        &self,
        row_start: u32,
        row_count: u32,
        site_start: u32,
        site_count: u32,
        settings: AlignmentCodonSettings,
    ) -> anyhow::Result<AlignmentCodonTile> {
        let frame = self.codon_frame(&settings)?;
        let tile = self.view.codon_tile(
            row_start as usize,
            row_count as usize,
            site_start as usize,
            site_count as usize,
            &frame,
        );
        Ok(AlignmentCodonTile {
            codes: tile.codes,
            phases: tile.phases,
        })
    }

    /// Stop codons per row and in total, with totals for all three frames.
    /// The first call for a genetic code scans the alignment once.
    pub fn stop_summary(
        &self,
        settings: AlignmentCodonSettings,
    ) -> anyhow::Result<AlignmentStopSummary> {
        let summary = self.view.stop_summary(&self.codon_frame(&settings)?);
        Ok(AlignmentStopSummary {
            per_row: summary.per_row.into_iter().map(to_u32).collect(),
            total: to_u32(summary.total),
            per_frame: summary.per_frame.into_iter().map(to_u32).collect(),
        })
    }

    /// Stop codons in `bins` even runs of sites, for the overview.
    pub fn stop_profile(
        &self,
        settings: AlignmentCodonSettings,
        bins: u32,
    ) -> anyhow::Result<Vec<u32>> {
        let frame = self.codon_frame(&settings)?;
        let profile = self.view.stop_profile(&frame, bins as usize);
        Ok(profile.into_iter().map(to_u32).collect())
    }

    /// Nearest stop codon after (or, with `forward` false, before) `row` at
    /// `site`, going site by site and, within a codon, row by row. When
    /// `inclusive` is true, a codon starting at `(row, site)` counts.
    pub fn next_stop(
        &self,
        settings: AlignmentCodonSettings,
        row: u32,
        site: u32,
        forward: bool,
        inclusive: bool,
    ) -> anyhow::Result<Option<AlignmentStop>> {
        let frame = self.codon_frame(&settings)?;
        let stop = self
            .view
            .find_stop(&frame, row as usize, site as usize, forward, inclusive);
        Ok(stop.map(|(row, site)| AlignmentStop {
            row: to_u32(row),
            site: to_u32(site),
        }))
    }

    /// Rows in FASTA format, in alignment order.
    pub fn fasta(&self, rows: Vec<u32>) -> String {
        let rows: Vec<usize> = rows.into_iter().map(|r| r as usize).collect();
        self.view.fasta(&rows)
    }
}

/// Editing and saving.
impl AlignmentHandle {
    /// The alignment as it stands, with what can be undone and saved.
    #[frb(sync)]
    pub fn edit_state(&self) -> AlignmentEditState {
        self.state(0)
    }

    /// Deletes `rows`; at least one must stay.
    pub fn delete_rows(&mut self, rows: Vec<u32>) -> anyhow::Result<AlignmentEditState> {
        let rows: Vec<usize> = rows.into_iter().map(|r| r as usize).collect();
        let deleted = self.view.delete_rows(&rows)?;
        Ok(self.edited(deleted))
    }

    /// Renames `row`; names must not be blank or already used.
    pub fn rename_row(&mut self, row: u32, name: String) -> anyhow::Result<AlignmentEditState> {
        self.view.rename_row(row as usize, &name)?;
        Ok(self.edited(1))
    }

    /// Moves `rows` together by `delta` places, keeping their order. They
    /// land at `first + delta`, kept within the alignment.
    pub fn move_rows(&mut self, rows: Vec<u32>, delta: i32) -> AlignmentEditState {
        let mut rows: Vec<usize> = rows.into_iter().map(|r| r as usize).collect();
        rows.sort_unstable();
        rows.dedup();
        let placed = self.view.move_rows(&rows, delta as isize);
        // Rows already together where they land did not move.
        let is_same = rows.iter().copied().eq(placed.clone());
        self.edited(if is_same { 0 } else { placed.len() })
    }

    /// Deletes `ranges` of sites from every row; at least one must stay.
    pub fn delete_sites(
        &mut self,
        ranges: Vec<AlignmentSiteSpan>,
    ) -> anyhow::Result<AlignmentEditState> {
        let ranges: Vec<(usize, usize)> = ranges
            .iter()
            .map(|r| (r.start as usize, r.end as usize))
            .collect();
        let deleted = self.view.delete_sites(&ranges)?;
        Ok(self.edited(deleted))
    }

    /// Deletes sites that are gaps or missing data in every row.
    pub fn trim_gap_sites(&mut self) -> AlignmentEditState {
        let trimmed = self.view.trim_gap_sites();
        self.edited(trimmed)
    }

    /// Sites that `settings` would remove. Deleting them trims the alignment
    /// as the trimming task does.
    pub fn trim_preview(&self, settings: TrimmingSettings) -> anyhow::Result<AlignmentTrimPreview> {
        let sites = self.trim_sites()?;
        let (ntax, is_dna) = (self.view.rows(), self.view.is_dna());
        // Partitions each start a new reading frame.
        let blocks: Vec<(usize, usize)> = self
            .track
            .iter()
            .flat_map(|track| track.blocks.iter().map(|b| (b.start, b.end)))
            .collect();
        let plan = settings.options().plan(&sites, ntax, is_dna, &blocks)?;
        Ok(AlignmentTrimPreview {
            removed: plan
                .removed
                .iter()
                .map(|r| AlignmentSiteSpan {
                    start: to_u32(r.start),
                    end: to_u32(r.end),
                })
                .collect(),
            before: (&site_stats(sites.iter(), ntax, is_dna)).into(),
            after: (&plan.stats_after(&sites, ntax, is_dna)).into(),
        })
    }

    pub fn undo(&mut self) -> AlignmentEditState {
        let changed = self.view.undo() as usize;
        self.edited(changed)
    }

    pub fn redo(&mut self) -> AlignmentEditState {
        let changed = self.view.redo() as usize;
        self.edited(changed)
    }

    /// Saves the edits over the file in its format, with partitions written
    /// back where they came from, then reopens it. Undo starts again.
    pub fn save(&mut self) -> anyhow::Result<AlignmentEditState> {
        let track = self.view.save(self.source_track.as_ref())?;
        self.source_track = track;
        self.partition_error = None;
        Ok(self.edited(0))
    }

    /// Writes the edited alignment to `path` as `format` (`fasta`,
    /// `fasta-int`, `nexus`, `nexus-int`, `phylip`, or `phylip-int`),
    /// replacing any file there. Partitions are written in
    /// `partition_format` (such as `charset`, which needs NEXUS, `nexus`,
    /// or `raxml`) when given and the alignment has them.
    pub fn save_as(
        &self,
        path: String,
        format: String,
        partition_format: Option<String>,
    ) -> anyhow::Result<()> {
        let output_fmt = format
            .to_lowercase()
            .parse::<OutputFmt>()
            .map_err(|_| anyhow::anyhow!("Invalid output format: {format}"))?;
        let part_fmt = partition_format
            .map(|f| f.to_lowercase().parse::<PartitionFmt>())
            .transpose()
            .map_err(|e| anyhow::anyhow!(e))?;
        let partitions = self.source_track.as_ref().zip(part_fmt.as_ref());
        self.view.save_as(Path::new(&path), &output_fmt, partitions)
    }
}

impl AlignmentHandle {
    // Opens `path` in `input_fmt`, with partitions found beside it.
    fn open_with(path: &Path, input_fmt: &InputFmt) -> anyhow::Result<AlignmentHandle> {
        let view = AlignmentView::open(path, input_fmt, &DataType::Ignore)?;
        // A bad partition file should not keep the alignment from opening.
        let (track, partition_error) = match PartitionTrack::detect(path, view.length()) {
            Ok(track) => (track, None),
            Err(e) => (None, Some(format!("Failed reading partitions: {e}"))),
        };
        Ok(AlignmentHandle {
            view,
            source_track: track.clone(),
            track,
            partition_error,
            trim_sites: Mutex::new(None),
        })
    }

    // Codon layout for `settings`, starting frames at partitions when asked.
    fn codon_frame(&self, settings: &AlignmentCodonSettings) -> anyhow::Result<CodonFrame> {
        let code = settings
            .table
            .parse::<GeneticCodes>()
            .map_err(|e| anyhow::anyhow!(e))?;
        let length = self.view.length();
        let mut anchors = Vec::new();
        if let (Some(track), true) = (&self.track, settings.use_partitions) {
            for block in &track.blocks {
                anchors.push(block.start);
                if block.end < length {
                    anchors.push(block.end);
                }
            }
        }
        Ok(CodonFrame::new(code, settings.frame as usize, &anchors))
    }

    // Moves the file's partitions onto the sites left after edits.
    fn follow_edits(&mut self) {
        self.track = self
            .source_track
            .as_ref()
            .and_then(|track| self.view.edited_partitions(track));
    }

    fn trim_sites(&self) -> anyhow::Result<Arc<Vec<SiteRecord>>> {
        let mut cached = self.trim_sites.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(sites) = &*cached {
            return Ok(Arc::clone(sites));
        }
        let sites = Arc::new(self.view.site_records()?);
        *cached = Some(Arc::clone(&sites));
        Ok(sites)
    }

    fn edited(&mut self, changed: usize) -> AlignmentEditState {
        *self.trim_sites.lock().unwrap_or_else(|e| e.into_inner()) = None;
        self.follow_edits();
        self.state(changed)
    }

    fn state(&self, changed: usize) -> AlignmentEditState {
        AlignmentEditState {
            summary: self.summary(),
            partitions: self.partitions(),
            can_undo: self.view.can_undo(),
            can_redo: self.view.can_redo(),
            is_edited: self.view.is_edited(),
            changed: to_u32(changed),
        }
    }
}

fn to_partitions(track: &PartitionTrack) -> AlignmentPartitions {
    let partitions = track
        .blocks
        .iter()
        .map(|block| {
            let parts: Vec<_> = block
                .partitions
                .iter()
                .map(|&i| &track.partitions[i])
                .collect();
            let (subsets, model) = match parts.as_slice() {
                [only] => (Vec::new(), only.model.clone()),
                _ => (parts.iter().map(|p| p.gene.clone()).collect(), None),
            };
            AlignmentPartition {
                name: block.name.clone(),
                start: to_u32(block.start),
                end: to_u32(block.end),
                subsets,
                model,
            }
        })
        .collect();
    AlignmentPartitions {
        source: track.source.to_string_lossy().into_owned(),
        is_embedded: track.is_embedded,
        partitions,
    }
}

fn to_stat(stat: WindowStat) -> AlignmentWindowStat {
    AlignmentWindowStat {
        start: to_u32(stat.start),
        end: to_u32(stat.end),
        gap_fraction: stat.gap_fraction,
        variable_fraction: stat.variable_fraction,
        informative_fraction: stat.informative_fraction,
        mean_entropy: stat.mean_entropy,
        gc_fraction: stat.gc_fraction,
        ambiguous_fraction: stat.ambiguous_fraction,
    }
}

fn to_totals(totals: Totals) -> AlignmentTotals {
    AlignmentTotals {
        gap_fraction: totals.gap_fraction,
        variable_fraction: totals.variable_fraction,
        informative_fraction: totals.informative_fraction,
        complete_fraction: totals.complete_fraction,
        mean_entropy: totals.mean_entropy,
        gc_fraction: totals.gc_fraction,
        ambiguous_fraction: totals.ambiguous_fraction,
    }
}

// Dart receives 32-bit counts; longer alignments are capped rather than wrapped.
fn to_u32(value: usize) -> u32 {
    u32::try_from(value).unwrap_or(u32::MAX)
}

#[cfg(test)]
mod test {
    use super::*;

    use std::fs;

    fn fixture(name: &str) -> String {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests")
            .join("alignments")
            .join(name)
            .to_string_lossy()
            .into_owned()
    }

    /// A file in a fresh temporary directory, removed when dropped.
    struct TempFile {
        dir: std::path::PathBuf,
        path: String,
    }

    impl TempFile {
        fn new(name: &str, content: &str) -> TempFile {
            let dir = std::env::temp_dir().join(format!(
                "segui-alignment-{}-{}",
                std::process::id(),
                name
            ));
            fs::create_dir_all(&dir).expect("Failed creating a temp dir");
            let path = dir.join(name);
            fs::write(&path, content).expect("Failed writing a temp file");
            TempFile {
                dir,
                path: path.to_string_lossy().into_owned(),
            }
        }
    }

    impl Drop for TempFile {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.dir);
        }
    }

    // Keep the file until the handle is dropped; Windows cannot remove a
    // mapped file.
    fn open(name: &str, content: &str) -> (AlignmentHandle, TempFile) {
        let file = TempFile::new(name, content);
        let handle = AlignmentHandle::open(file.path.clone()).expect("Failed opening a temp file");
        (handle, file)
    }

    #[test]
    fn test_open_fasta() {
        let handle = AlignmentHandle::open(fixture("gene_1.fas")).expect("Failed loading fixture");
        let summary = handle.summary();
        assert_eq!(summary.names[0], "sample_a");
        assert_eq!(handle.tile(0, 1, 0, 18), b"ATGCATGC--GTACGTAC".to_vec());
        assert_eq!(summary.lengths, vec![18, 18, 18]);
        assert_eq!(summary.length, 18);
        assert!(summary.is_aligned);
        assert!(summary.is_dna);
    }

    #[test]
    fn test_tile_pads_past_row_end() {
        let (handle, _file) = open("pad.fas", ">a\nACG\nTA\n>b\nAC\n");
        assert_eq!(handle.tile(0, 2, 1, 4), b"CGTAC\0\0\0".to_vec());
        assert_eq!(handle.tile(1, 5, 0, 2), b"AC".to_vec());
    }

    #[test]
    fn test_trim_preview_follows_edits() {
        let (mut handle, _file) = open("trim.fas", ">a\nAC-T\n>b\nAC-T\n>c\nA--T\n>d\nAG-T\n");
        let settings = || TrimmingSettings {
            max_missing: Some(0.0),
            ..Default::default()
        };
        let preview = handle.trim_preview(settings()).unwrap();
        let spans: Vec<(u32, u32)> = preview.removed.iter().map(|r| (r.start, r.end)).collect();
        assert_eq!(spans, vec![(1, 3)]);
        assert_eq!((preview.before.sites, preview.after.sites), (4, 2));
        assert_eq!(preview.after.missing, 0.0);

        handle.delete_sites(preview.removed).unwrap();
        assert!(handle.trim_preview(settings()).unwrap().removed.is_empty());
        handle.undo();
        assert_eq!(handle.trim_preview(settings()).unwrap().removed.len(), 1);
        assert!(handle.trim_preview(TrimmingSettings::default()).is_err());
    }

    #[test]
    fn test_sample() {
        let (handle, _file) = open("sample.fas", ">a\nACGTACGT\n>b\nTT\n");
        assert_eq!(handle.sample(vec![1, 0], 4), b"T\0\0\0AGAG".to_vec());
    }

    #[test]
    fn test_window_stats() {
        let (handle, _file) = open("stats.fas", ">a\nACGT--\n>b\nATGTN-\n>c\nACGA\n");
        // The viewer asks for every window with a count of u32::MAX.
        let stats = handle.window_stats(2, 0, u32::MAX);
        assert_eq!(stats.len(), 3);
        assert_eq!((stats[0].start, stats[0].end), (0, 2));
        assert_eq!(stats[0].variable_fraction, 0.5);
        assert_eq!(stats[2].gap_fraction, 5.0 / 6.0);
        assert!(handle.window_stats(2, 999, 5).is_empty());
    }

    #[test]
    fn test_overview_stats() {
        let (handle, _file) = open("overview.fas", ">a\nAAGT\n>b\nACGT\n>c\nAA--\n>d\nACAA\n");
        let profile = handle.site_profile(2);
        assert_eq!(profile.len(), 2);
        // Site 2 holds A and C in two rows each.
        assert_eq!(profile[0].informative_fraction, 0.5);
        assert_eq!(profile[1].gap_fraction, 0.25);
        // Site 1 is conserved and site 2 evenly split.
        assert_eq!(profile[0].mean_entropy, 0.5);
        assert_eq!(profile[0].gc_fraction, Some(0.25));
        assert_eq!(profile[0].ambiguous_fraction, 0.0);
        let totals = handle.totals();
        assert_eq!(totals.complete_fraction, 0.5);
        assert_eq!(totals.gap_fraction, 0.125);
        let grid = handle.occupancy_grid(2, 2);
        assert_eq!(grid, vec![1.0, 1.0, 1.0, 0.5]);
    }

    #[test]
    fn test_ungapped_position() {
        let (handle, _file) = open("ungapped.fas", ">a\nA--C?G\n");
        let positions: Vec<Option<u32>> = (0..7).map(|s| handle.ungapped_position(0, s)).collect();
        assert_eq!(
            positions,
            vec![Some(1), None, None, Some(2), None, Some(3), None]
        );
    }

    #[test]
    fn test_fasta() {
        let (handle, _file) = open("copy.fas", ">a\nac-t\n>b\nGGCC\n>c\nTTAA\n");
        assert_eq!(handle.fasta(vec![2, 0]), ">a\nAC-T\n>c\nTTAA\n");
    }

    #[test]
    fn test_open_phylip_and_nexus() {
        let (phylip, _file) = open("seq.phy", "2 4\na ACGT\nb AC-T\n");
        assert_eq!(phylip.tile(0, 2, 0, 4), b"ACGTAC-T".to_vec());
        let (nexus, _file) = open(
            "seq.nex",
            "#NEXUS\nbegin data;\ndimensions ntax=2 nchar=4;\n\
             format datatype=dna missing=? gap=- interleave;\nmatrix\n\
             a AC\nb AC\n\na GT\nb -T\n;\nend;\n",
        );
        assert_eq!(nexus.tile(0, 2, 0, 4), b"ACGTAC-T".to_vec());
    }

    #[test]
    fn test_amino_acid_detection() {
        let (handle, _file) = open("aa.fas", ">a\nMKVLEQ-\n>b\nMKILDQW\n");
        assert!(!handle.summary().is_dna);
        assert!(handle.summary().is_aligned);
    }

    #[test]
    fn test_unaligned_length() {
        let (handle, _file) = open("unaligned.fas", ">a\nACGT\n>b\nACGTAC\n");
        assert_eq!(handle.summary().length, 6);
        assert!(!handle.summary().is_aligned);
    }

    #[test]
    fn test_partitions_embedded() {
        let (handle, _file) = open(
            "concat.nex",
            "#NEXUS\nbegin data;\ndimensions ntax=2 nchar=6;\n\
             format datatype=dna missing=? gap=-;\nmatrix\n\
             a ACGTAC\nb ACGTTC\n;\nend;\n\
             begin sets;\ncharset g1 = 1-3;\ncharset g2 = 4-6;\nend;\n",
        );
        let found = handle.partitions().expect("No partitions");
        assert!(found.is_embedded);
        let bands: Vec<(&str, u32, u32)> = found
            .partitions
            .iter()
            .map(|p| (p.name.as_str(), p.start, p.end))
            .collect();
        assert_eq!(bands, vec![("g1", 0, 3), ("g2", 3, 6)]);
        assert_eq!(handle.partition_at(4).as_deref(), Some("g2"));
        assert_eq!(handle.range_stats(3, 6).variable_fraction, 1.0 / 3.0);
    }

    #[test]
    fn test_partitions_codon_sidecar() {
        let file = TempFile::new("cat.fas", ">a\nACGTAC\n>b\nACGTTC\n");
        let sidecar = Path::new(&file.path).with_file_name("cat_partition.txt");
        fs::write(
            &sidecar,
            "DNA, g_Subset1 = 1-6\\3\nDNA, g_Subset2 = 2-6\\3\nDNA, g_Subset3 = 3-6\\3\n",
        )
        .expect("Failed writing partitions");
        let handle = AlignmentHandle::open(file.path.clone()).expect("Failed opening");
        let found = handle.partitions().expect("No partitions");
        assert!(!found.is_embedded);
        assert_eq!(found.partitions.len(), 1);
        assert_eq!(found.partitions[0].name, "g");
        assert_eq!(found.partitions[0].subsets.len(), 3);
        assert_eq!(handle.partition_at(4).as_deref(), Some("g_Subset2"));
    }

    #[test]
    fn test_load_partitions_raxml() {
        let (mut handle, file) = open("loaded.fas", ">a\nACGTAC\n>b\nACGTTC\n");
        assert!(handle.partitions().is_none());
        let part = Path::new(&file.path).with_file_name("genes.txt");
        fs::write(&part, "DNA, g1 = 1-3\nDNA, g2 = 4-6\n").expect("Failed writing partitions");
        let found = handle
            .load_partitions(part.to_string_lossy().into_owned())
            .expect("Failed loading partitions")
            .expect("No partitions");
        assert_eq!(found.partitions.len(), 2);
        assert_eq!(handle.partitions().map(|p| p.partitions.len()), Some(2));
        assert_eq!(handle.partition_at(4).as_deref(), Some("g2"));
        let stats = handle.partition_stats();
        assert_eq!(stats.len(), 2);
        assert_eq!(stats[0].variable_fraction, 0.0);
        assert_eq!(stats[1].variable_fraction, 1.0 / 3.0);
    }

    #[test]
    fn test_load_partitions_nexus() {
        let (mut handle, file) = open("loaded_nex.fas", ">a\nACGTAC\n>b\nACGTTC\n");
        let part = Path::new(&file.path).with_file_name("genes.nex");
        fs::write(
            &part,
            "#nexus\nbegin sets;\ncharset g1 = 1-2;\ncharset g2 = 3-6;\nend;\n",
        )
        .expect("Failed writing partitions");
        let found = handle
            .load_partitions(part.to_string_lossy().into_owned())
            .expect("Failed loading partitions")
            .expect("No partitions");
        let names: Vec<&str> = found.partitions.iter().map(|p| p.name.as_str()).collect();
        assert_eq!(names, vec!["g1", "g2"]);
    }

    #[test]
    fn test_load_partitions_out_of_range() {
        let (mut handle, file) = open("loaded_far.fas", ">a\nACGTAC\n>b\nACGTTC\n");
        let part = Path::new(&file.path).with_file_name("far.txt");
        fs::write(&part, "DNA, g1 = 10-20\n").expect("Failed writing partitions");
        let found = handle
            .load_partitions(part.to_string_lossy().into_owned())
            .expect("Failed loading partitions");
        assert!(found.is_none());
        assert!(handle.partitions().is_none());
        assert!(handle.partition_stats().is_empty());
    }

    #[test]
    fn test_no_partitions() {
        let handle = AlignmentHandle::open(fixture("gene_1.fas")).expect("Failed loading fixture");
        assert!(handle.partitions().is_none());
        assert!(handle.partition_error().is_none());
    }

    #[test]
    fn test_unknown_extension() {
        assert!(AlignmentHandle::open(String::from("seq.txt")).is_err());
    }

    fn codons(table: &str, frame: u32, use_partitions: bool) -> AlignmentCodonSettings {
        AlignmentCodonSettings {
            table: table.to_string(),
            frame,
            use_partitions,
        }
    }

    #[test]
    fn test_codon_tile_and_stops() {
        let content = ">a\nATGTAACTG\n>b\nATGAAACTG\n";
        let (handle, _file) = open("codons.fas", content);
        let tile = handle
            .codon_tile(0, 2, 0, 9, codons("1", 0, true))
            .expect("Failed translating");
        assert_eq!(tile.codes, b"MMM***LLLMMMKKKLLL".to_vec());
        assert_eq!(tile.phases, vec![0, 1, 2, 0, 1, 2, 0, 1, 2]);
        let summary = handle
            .stop_summary(codons("1", 0, true))
            .expect("Failed counting stops");
        assert_eq!(summary.per_row, vec![1, 0]);
        assert_eq!(summary.total, 1);
        assert_eq!(summary.per_frame.len(), 3);
        let stop = handle
            .next_stop(codons("1", 0, true), 0, 0, true, false)
            .expect("Failed finding stops")
            .expect("Missing stop");
        assert_eq!((stop.row, stop.site), (0, 3));
        let inclusive_stop = handle
            .next_stop(codons("1", 0, true), 0, 3, true, true)
            .expect("Failed finding inclusive stops")
            .expect("Missing inclusive stop");
        assert_eq!((inclusive_stop.row, inclusive_stop.site), (0, 3));
        assert_eq!(
            handle
                .stop_profile(codons("1", 0, true), 3)
                .expect("Failed profiling stops")
                .iter()
                .sum::<u32>(),
            1
        );
        assert!(handle.codon_tile(0, 1, 0, 3, codons("7", 0, true)).is_err());
    }

    #[test]
    fn test_edit_and_undo() {
        let content = ">a\nATG---CCC\n>b\nATGC--CCA\n>c\nATGA--CCG\n";
        let (mut handle, _file) = open("edit.fas", content);
        let state = handle.trim_gap_sites();
        assert_eq!(state.changed, 2);
        assert_eq!(state.summary.length, 7);
        assert!(state.is_edited && state.can_undo && !state.can_redo);
        assert_eq!(handle.tile(0, 1, 0, 7), b"ATG-CCC".to_vec());

        let state = handle.delete_rows(vec![1]).expect("Failed deleting a row");
        assert_eq!(state.summary.names, vec!["a", "c"]);
        let state = handle.move_rows(vec![1], -1);
        assert_eq!((state.changed, state.summary.names[0].as_str()), (1, "c"));
        assert_eq!(handle.move_rows(vec![0], -1).changed, 0);
        assert!(handle.rename_row(0, String::from("a")).is_err());
        handle
            .delete_sites(vec![AlignmentSiteSpan { start: 0, end: 3 }])
            .expect("Failed deleting sites");
        assert_eq!(handle.tile(0, 1, 0, 4), b"ACCG".to_vec());

        while handle.edit_state().can_undo {
            handle.undo();
        }
        let state = handle.edit_state();
        assert!(!state.is_edited && state.can_redo);
        assert_eq!(state.summary.length, 9);
    }

    #[test]
    fn test_partitions_follow_edits() {
        let content = "#NEXUS\nbegin data;\ndimensions ntax=2 nchar=6;\n\
            format datatype=dna missing=? gap=-;\nmatrix\na ATG-CA\nb ATG-CC\n;\nend;\n\
            begin sets;\ncharset g1 = 1-3;\ncharset g2 = 4-6;\nend;\n";
        let (mut handle, file) = open("parts.nex", content);
        let state = handle.trim_gap_sites();
        let partitions = state.partitions.expect("Failed keeping partitions");
        let spans: Vec<(u32, u32)> = partitions
            .partitions
            .iter()
            .map(|p| (p.start, p.end))
            .collect();
        assert_eq!(spans, vec![(0, 3), (3, 5)]);

        let copy = Path::new(&file.path).with_file_name("copy.fas");
        handle
            .save_as(
                copy.to_string_lossy().into_owned(),
                String::from("fasta"),
                Some(String::from("raxml")),
            )
            .expect("Failed saving a copy");
        assert_eq!(
            fs::read_to_string(&copy).expect("Failed reading the copy"),
            ">a\nATGCA\n>b\nATGCC\n"
        );
        assert!(copy.with_file_name("copy_partition.txt").exists());
        assert!(handle
            .save_as(
                String::new(),
                String::from("fasta"),
                Some(String::from("bad"))
            )
            .is_err());

        let state = handle.save().expect("Failed saving");
        assert!(!state.is_edited && !state.can_undo);
        assert_eq!(
            state
                .partitions
                .expect("Failed keeping partitions")
                .partitions
                .len(),
            2
        );
        let saved = fs::read_to_string(&file.path).expect("Failed reading the file");
        assert!(saved.contains("dimensions ntax=2 nchar=5;"));
        assert!(saved.contains("charset g2"));
    }

    #[test]
    fn test_open_as_reads_any_extension() {
        let file = TempFile::new("gene.aln", ">a\nACGT\n>b\nAC-T\n");
        assert!(AlignmentHandle::open(file.path.clone()).is_err());
        let handle = AlignmentHandle::open_as(file.path.clone(), AlignmentFileFormat::Fasta)
            .expect("Failed opening as FASTA");
        let summary = handle.summary();
        assert_eq!(summary.names, vec!["a", "b"]);
        assert_eq!(summary.length, 4);
    }

    #[test]
    fn test_open_as_rejects_the_wrong_format() {
        let file = TempFile::new("reads.dat", "@r1\nACGT\n+\nIIII\n");
        assert!(AlignmentHandle::open_as(file.path.clone(), AlignmentFileFormat::Phylip).is_err());
    }
}
