//! Open MAF files for the block browser.
//!
//! Opening a file indexes its alignment blocks via SEGUL's `MafView`,
//! shared with the `segul view maf` terminal viewer; blocks are read one
//! at a time on request, so large files never cross the bridge whole.

use std::path::Path;

use flutter_rust_bridge::frb;
use segul_core::core::maf::view::{
    MafBlock as CoreMafBlock, MafBlockSummary as CoreMafBlockSummary, MafContext as CoreMafContext,
    MafEmptyRow as CoreMafEmptyRow, MafOverview as CoreMafOverview,
    MafOverviewBin as CoreMafOverviewBin, MafRow as CoreMafRow, MafView,
};

/// Blocks, species, and reference of an open MAF file.
pub struct MafFileSummary {
    pub block_count: u32,
    /// Species in the order they first appear.
    pub species: Vec<String>,
    /// The reference sequence when every block shares one, such as
    /// `hg38.chr22`.
    pub reference: Option<String>,
    /// All reference sequences in the order they first appear.
    pub references: Vec<String>,
    /// Length of [reference], or zero when blocks have several references.
    pub reference_length: u64,
    /// Reference bases covered by blocks.
    pub aligned_bases: u64,
    /// Highest number of sequences present in any single block.
    pub max_sequences: u32,
}

/// Where a block sits on its reference, and its size.
pub struct MafBlockSummary {
    /// Zero-based block number in file order.
    pub index: u32,
    pub score: Option<f64>,
    /// Source name of the block's first sequence.
    pub reference: String,
    /// Zero-based start and exclusive end on the reference strand given.
    pub start: u64,
    pub end: u64,
    pub is_reverse: bool,
    /// Sequences in the block.
    pub sequence_count: u32,
    /// Alignment columns.
    pub columns: u32,
}

/// One `s` line of a block.
pub struct MafRow {
    pub source: String,
    pub species: String,
    pub start: u64,
    pub size: u64,
    pub is_reverse: bool,
    pub source_size: u64,
    pub text: Vec<u8>,
}

/// One `i` line: how a sequence joins the blocks before and after.
pub struct MafContext {
    pub source: String,
    pub left_status: String,
    pub left_count: u64,
    pub right_status: String,
    pub right_count: u64,
}

/// One `e` line: a species with no bases in the block.
pub struct MafEmptyRow {
    pub source: String,
    pub species: String,
    pub start: u64,
    pub size: u64,
    pub is_reverse: bool,
    pub source_size: u64,
    /// `C`, `I`, `M`, `n` or `T`, as written in the file.
    pub status: String,
}

/// A block read from the file.
pub struct MafBlock {
    pub index: u32,
    pub score: Option<f64>,
    pub columns: u32,
    pub rows: Vec<MafRow>,
    pub contexts: Vec<MafContext>,
    pub empty_rows: Vec<MafEmptyRow>,
}

/// Blocks grouped into one bar of the overview.
pub struct MafOverviewBin {
    /// First block in the bin, or the nearest one after an empty bin.
    pub first_block: u32,
    pub block_count: u32,
    pub min_score: Option<f64>,
    pub max_score: Option<f64>,
    pub max_sequences: u32,
    pub aligned_bases: u64,
    pub gap_fraction: f64,
    pub reverse_blocks: u32,
}

/// Blocks along the reference, or in file order when blocks have several
/// references.
pub struct MafOverview {
    pub is_by_position: bool,
    /// Zero-based start and exclusive end of the reference stretch the
    /// blocks cover, when [is_by_position].
    pub start: u64,
    pub end: u64,
    pub min_score: Option<f64>,
    pub max_score: Option<f64>,
    pub bins: Vec<MafOverviewBin>,
}

/// An open MAF file. Blocks are read on request.
#[frb(opaque)]
pub struct MafHandle {
    view: MafView,
}

impl MafHandle {
    /// Indexes the blocks of a MAF file, plain, gzipped, or BGZF-compressed.
    pub fn open(path: String) -> anyhow::Result<MafHandle> {
        Ok(Self {
            view: MafView::open(Path::new(&path))?,
        })
    }

    /// Returns whether `path` holds at least one valid MAF block without
    /// indexing the whole file.
    pub fn has_block(path: String) -> anyhow::Result<bool> {
        MafView::has_block(Path::new(&path))
    }

    #[frb(sync)]
    pub fn summary(&self) -> MafFileSummary {
        MafFileSummary {
            block_count: to_u32(self.view.block_count()),
            species: self.view.species().to_vec(),
            reference: self.view.reference().map(str::to_string),
            references: self.view.references().to_vec(),
            reference_length: self.view.reference_length().unwrap_or(0),
            aligned_bases: self.view.aligned_bases(),
            max_sequences: to_u32(self.view.max_sequences()),
        }
    }

    /// Up to `count` block summaries from block `start`.
    #[frb(sync)]
    pub fn block_summaries(&self, start: u32, count: u32) -> Vec<MafBlockSummary> {
        self.view
            .block_summaries(start as usize, count as usize)
            .into_iter()
            .map(to_block_summary)
            .collect()
    }

    /// Reads block `index` from the file.
    pub fn block(&self, index: u32) -> anyhow::Result<MafBlock> {
        self.view.block(index as usize).map(to_block)
    }

    /// Blocks grouped into `bins` bars for the overview strip.
    #[frb(sync)]
    pub fn overview(&self, bins: u32) -> MafOverview {
        to_overview(self.view.overview(bins as usize))
    }

    /// Share of blocks in each species bin and overview bin that include
    /// those species, row-major in `0.0..=1.0`.
    pub fn species_grid(&self, species_bins: u32, site_bins: u32) -> Vec<f32> {
        self.view
            .species_grid(species_bins as usize, site_bins as usize)
    }

    /// The block holding `position` on the reference, or the nearest block
    /// after it. With `reference`, only blocks on that sequence count (exact
    /// or short name after species dot).
    #[frb(sync)]
    pub fn find_block(&self, reference: Option<String>, position: u64) -> Option<u32> {
        self.view
            .find_block(reference.as_deref(), position)
            .map(to_u32)
    }
}

fn to_block_summary(summary: CoreMafBlockSummary) -> MafBlockSummary {
    MafBlockSummary {
        index: to_u32(summary.index),
        score: summary.score,
        reference: summary.reference,
        start: summary.start,
        end: summary.end,
        is_reverse: summary.is_reverse,
        sequence_count: to_u32(summary.sequence_count),
        columns: to_u32(summary.columns),
    }
}

fn to_block(block: CoreMafBlock) -> MafBlock {
    MafBlock {
        index: to_u32(block.index),
        score: block.score,
        columns: to_u32(block.columns),
        rows: block.rows.into_iter().map(to_row).collect(),
        contexts: block.contexts.into_iter().map(to_context).collect(),
        empty_rows: block.empty_rows.into_iter().map(to_empty_row).collect(),
    }
}

fn to_row(row: CoreMafRow) -> MafRow {
    MafRow {
        source: row.source,
        species: row.species,
        start: row.start,
        size: row.size,
        is_reverse: row.is_reverse,
        source_size: row.source_size,
        text: row.text,
    }
}

fn to_context(context: CoreMafContext) -> MafContext {
    MafContext {
        source: context.source,
        left_status: context.left_status,
        left_count: context.left_count,
        right_status: context.right_status,
        right_count: context.right_count,
    }
}

fn to_empty_row(row: CoreMafEmptyRow) -> MafEmptyRow {
    MafEmptyRow {
        source: row.source,
        species: row.species,
        start: row.start,
        size: row.size,
        is_reverse: row.is_reverse,
        source_size: row.source_size,
        status: row.status,
    }
}

fn to_overview(overview: CoreMafOverview) -> MafOverview {
    MafOverview {
        is_by_position: overview.is_by_position,
        start: overview.start,
        end: overview.end,
        min_score: overview.min_score,
        max_score: overview.max_score,
        bins: overview.bins.into_iter().map(to_overview_bin).collect(),
    }
}

fn to_overview_bin(bin: CoreMafOverviewBin) -> MafOverviewBin {
    MafOverviewBin {
        first_block: to_u32(bin.first_block),
        block_count: to_u32(bin.block_count),
        min_score: bin.min_score,
        max_score: bin.max_score,
        max_sequences: to_u32(bin.max_sequences),
        aligned_bases: bin.aligned_bases,
        gap_fraction: bin.gap_fraction,
        reverse_blocks: to_u32(bin.reverse_blocks),
    }
}

fn to_u32(value: usize) -> u32 {
    u32::try_from(value).unwrap_or(u32::MAX)
}

#[cfg(test)]
mod test {
    use std::fs;
    use std::io::Write;
    use std::path::PathBuf;

    use flate2::write::GzEncoder;
    use flate2::Compression;

    use super::*;

    fn fixture() -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests")
            .join("simple.maf")
    }

    fn temp_file(name: &str, content: &[u8]) -> PathBuf {
        let dir = std::env::temp_dir().join("segui-test-maf-view");
        fs::create_dir_all(&dir).expect("Failed creating test dir");
        let path = dir.join(name);
        fs::write(&path, content).expect("Failed writing test file");
        path
    }

    #[test]
    fn test_index_blocks() {
        let path = fixture().to_string_lossy().into_owned();
        assert!(MafHandle::has_block(path.clone()).unwrap());
        let handle = MafHandle::open(path).unwrap();
        let summary = handle.summary();
        assert_eq!(summary.block_count, 3);
        assert_eq!(summary.species, ["hg18", "panTro1", "baboon", "mm4", "rn3"]);
        assert_eq!(summary.reference.as_deref(), Some("hg18.chr7"));
        assert_eq!(summary.references, ["hg18.chr7"]);
        assert_eq!(summary.reference_length, 158545518);
        assert_eq!(summary.max_sequences, 5);
        let blocks = handle.block_summaries(0, 10);
        assert_eq!(blocks.len(), 3);
        assert_eq!(blocks[0].score, Some(23262.0));
        assert_eq!(blocks[0].start, 27578828);
        assert_eq!(blocks[0].end, 27578828 + 38);
        assert_eq!(blocks[0].sequence_count, 5);
        assert_eq!(blocks[1].columns, 6);
    }

    #[test]
    fn test_read_block() {
        let handle = MafHandle::open(fixture().to_string_lossy().into_owned()).unwrap();
        let block = handle.block(1).unwrap();
        assert_eq!(block.score, Some(5062.0));
        assert_eq!(block.rows.len(), 5);
        assert_eq!(block.rows[4].species, "rn3");
        assert_eq!(block.rows[4].text, b"taagga");
        assert!(handle.block(3).is_err());
    }

    #[test]
    fn test_read_context_and_empty_lines() {
        let maf = b"##maf version=1\n\
            a score=10\n\
            s hg38.chr1 100 4 + 1000 ACGT\n\
            s mm39.chr2 200 4 - 2000 AC-T\n\
            i mm39.chr2 C 0 I 12\n\
            e rn7.chr3   50 30 + 3000 I\n\
            \n\
            a score=-2.5e1\n\
            s hg38.chr2 104 3 + 1000 GGA\n";
        let path = temp_file("context.maf", maf);
        let handle = MafHandle::open(path.to_string_lossy().into_owned()).unwrap();
        let block = handle.block(0).unwrap();
        assert_eq!(block.contexts.len(), 1);
        assert_eq!(block.contexts[0].right_count, 12);
        assert_eq!(block.empty_rows.len(), 1);
        assert_eq!(block.empty_rows[0].species, "rn7");
        assert_eq!(block.empty_rows[0].size, 30);
        assert_eq!(block.empty_rows[0].status, "I");
        assert!(block.rows[1].is_reverse);
        assert_eq!(handle.block(1).unwrap().score, Some(-25.0));
        assert_eq!(handle.find_block(None, 105), Some(1));
        assert_eq!(handle.find_block(Some("chr2".to_string()), 105), Some(1));
        assert_eq!(handle.find_block(None, 0), Some(0));
        assert_eq!(handle.find_block(None, 500), None);
        assert_eq!(handle.find_block(Some("mm39.chr9".to_string()), 105), None);
    }

    #[test]
    fn test_read_gzipped() {
        let mut encoder = GzEncoder::new(Vec::new(), Compression::default());
        encoder.write_all(&fs::read(fixture()).unwrap()).unwrap();
        let path = temp_file("simple.maf.gz", &encoder.finish().unwrap());
        let handle = MafHandle::open(path.to_string_lossy().into_owned()).unwrap();
        assert_eq!(handle.summary().block_count, 3);
        assert_eq!(handle.block(2).unwrap().rows[0].start, 27707221);
    }

    #[test]
    fn test_overview_bins_and_species_grid() {
        let handle = MafHandle::open(fixture().to_string_lossy().into_owned()).unwrap();
        let overview = handle.overview(4);
        assert!(overview.is_by_position);
        assert_eq!(overview.start, 27578828);
        assert_eq!(overview.end, 27707221 + 13);
        assert_eq!(overview.bins.len(), 4);
        assert_eq!(overview.bins[0].block_count, 1);
        let grid = handle.species_grid(5, 4);
        assert_eq!(grid.len(), 20);
        assert!(overview.bins.iter().all(|b| b.first_block < 3));
    }

    #[test]
    fn test_rejects_non_maf() {
        let path = temp_file("not.maf", b">a\nACGT\n");
        let path_str = path.to_string_lossy().into_owned();
        assert!(!MafHandle::has_block(path_str.clone()).unwrap());
        assert!(MafHandle::open(path_str).is_err());
    }
}
