//! Open MAF files for the block browser.
//!
//! Opening a file indexes its alignment blocks: where each starts in the
//! file, its score, and its place on the reference, the first sequence of
//! each block. Blocks are read one at a time on request, so large files
//! never cross the bridge whole. Sequence lines are read by SEGUL's MAF
//! parser.

use std::collections::HashMap;
use std::fs::File;
use std::io::{self, BufRead, BufReader, Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};

use anyhow::{bail, Context};
use flate2::read::MultiGzDecoder;
use flutter_rust_bridge::frb;
use segul_core::helper::types::DnaStrand;
use segul_core::parser::maf::{MafAlignment, MafSequence};

const BUF_SIZE: usize = 1 << 16;

/// Blocks, species, and reference of an open MAF file.
pub struct MafFileSummary {
    pub block_count: u32,
    /// Species in the order they first appear.
    pub species: Vec<String>,
    /// The reference sequence when every block shares one, such as
    /// `hg38.chr22`.
    pub reference: Option<String>,
    /// Length of [reference], or zero when blocks have several references.
    pub reference_length: u64,
    /// Reference bases covered by blocks.
    pub aligned_bases: u64,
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
    pub max_score: Option<f64>,
    pub max_sequences: u32,
}

/// Blocks along the reference, or in file order when blocks have several
/// references.
pub struct MafOverview {
    pub is_by_position: bool,
    /// Zero-based start and exclusive end of the reference stretch the
    /// blocks cover, when [is_by_position].
    pub start: u64,
    pub end: u64,
    pub bins: Vec<MafOverviewBin>,
}

// A block's place in the file and on the reference.
struct BlockEntry {
    offset: u64,
    score: Option<f64>,
    reference: u32,
    start: u64,
    size: u64,
    is_reverse: bool,
    sequence_count: u32,
    columns: u32,
}

/// An open MAF file. Blocks are read on request.
#[frb(opaque)]
pub struct MafHandle {
    path: PathBuf,
    is_gzip: bool,
    blocks: Vec<BlockEntry>,
    species: Vec<String>,
    references: Vec<String>,
    reference_sizes: Vec<u64>,
}

impl MafHandle {
    /// Indexes the blocks of a MAF file, plain or gzipped.
    pub fn open(path: String) -> anyhow::Result<MafHandle> {
        Self::index(Path::new(&path))
    }

    #[frb(sync)]
    pub fn summary(&self) -> MafFileSummary {
        let single = self.references.len() == 1;
        MafFileSummary {
            block_count: self.blocks.len() as u32,
            species: self.species.clone(),
            reference: single.then(|| self.references[0].clone()),
            reference_length: if single { self.reference_sizes[0] } else { 0 },
            aligned_bases: self.blocks.iter().map(|b| b.size).sum(),
        }
    }

    /// Up to `count` block summaries from block `start`.
    #[frb(sync)]
    pub fn block_summaries(&self, start: u32, count: u32) -> Vec<MafBlockSummary> {
        let start = (start as usize).min(self.blocks.len());
        let end = start.saturating_add(count as usize).min(self.blocks.len());
        (start..end).map(|i| self.block_summary(i)).collect()
    }

    /// Reads block `index` from the file.
    pub fn block(&self, index: u32) -> anyhow::Result<MafBlock> {
        let entry = self
            .blocks
            .get(index as usize)
            .with_context(|| format!("Failed finding block {}", index + 1))?;
        let mut reader = self.reader_at(entry.offset)?;
        let block = read_block(&mut reader, index)
            .with_context(|| format!("Failed reading block {}", index + 1))?;
        Ok(block)
    }

    /// Blocks grouped into `bins` bars for the overview strip.
    #[frb(sync)]
    pub fn overview(&self, bins: u32) -> MafOverview {
        let bin_count = bins.max(1) as usize;
        let is_by_position = self.references.len() == 1;
        // The stretch the blocks cover, so blocks on a small part of a long
        // chromosome still spread across the strip.
        let start = self.blocks.iter().map(|b| b.start).min().unwrap_or(0);
        let end = self
            .blocks
            .iter()
            .map(|b| b.start + b.size)
            .max()
            .unwrap_or(0)
            .max(start + 1);
        let mut out: Vec<MafOverviewBin> = (0..bin_count)
            .map(|_| MafOverviewBin {
                first_block: u32::MAX,
                block_count: 0,
                max_score: None,
                max_sequences: 0,
            })
            .collect();
        let total = self.blocks.len().max(1);
        for (i, block) in self.blocks.iter().enumerate() {
            let bin = if is_by_position {
                let offset = block.start.saturating_sub(start).min(end - start - 1);
                (offset as u128 * bin_count as u128 / (end - start) as u128) as usize
            } else {
                i * bin_count / total
            };
            let slot = &mut out[bin.min(bin_count - 1)];
            slot.first_block = slot.first_block.min(i as u32);
            slot.block_count += 1;
            slot.max_sequences = slot.max_sequences.max(block.sequence_count);
            if let Some(score) = block.score {
                slot.max_score = Some(slot.max_score.map_or(score, |m| m.max(score)));
            }
        }
        // Empty bins jump to the next block that has one.
        let mut next = self.blocks.len().saturating_sub(1) as u32;
        for slot in out.iter_mut().rev() {
            if slot.block_count == 0 {
                slot.first_block = next;
            } else {
                next = slot.first_block;
            }
        }
        MafOverview {
            is_by_position,
            start: if is_by_position { start } else { 0 },
            end: if is_by_position { end } else { 0 },
            bins: out,
        }
    }

    /// The block holding `position` on the reference, or the nearest block
    /// after it. With `reference`, only blocks on that sequence count.
    #[frb(sync)]
    pub fn find_block(&self, reference: Option<String>, position: u64) -> Option<u32> {
        let reference_id = match reference {
            Some(name) => Some(self.references.iter().position(|r| *r == name)? as u32),
            None => None,
        };
        let on_reference = |b: &&BlockEntry| reference_id.is_none_or(|id| b.reference == id);
        let mut nearest: Option<(u64, u32)> = None;
        for (i, block) in self.blocks.iter().enumerate() {
            if !on_reference(&block) {
                continue;
            }
            if position >= block.start && position < block.start + block.size {
                return Some(i as u32);
            }
            if block.start > position {
                let distance = block.start - position;
                if nearest.is_none_or(|(d, _)| distance < d) {
                    nearest = Some((distance, i as u32));
                }
            }
        }
        nearest.map(|(_, i)| i)
    }

    fn block_summary(&self, index: usize) -> MafBlockSummary {
        let block = &self.blocks[index];
        MafBlockSummary {
            index: index as u32,
            score: block.score,
            reference: self.references[block.reference as usize].clone(),
            start: block.start,
            end: block.start + block.size,
            is_reverse: block.is_reverse,
            sequence_count: block.sequence_count,
            columns: block.columns,
        }
    }

    fn index(path: &Path) -> anyhow::Result<MafHandle> {
        let mut handle = MafHandle {
            path: path.to_path_buf(),
            is_gzip: is_gzip(path)?,
            blocks: Vec::new(),
            species: Vec::new(),
            references: Vec::new(),
            reference_sizes: Vec::new(),
        };
        let mut reader = handle.reader_at(0)?;
        let mut species_ids: HashMap<String, usize> = HashMap::new();
        let mut reference_ids: HashMap<String, u32> = HashMap::new();
        let mut line = Vec::new();
        let mut offset: u64 = 0;
        let mut line_number = 0;
        let mut current: Option<BlockEntry> = None;
        let mut saw_header = false;
        loop {
            line.clear();
            let read = reader.read_until(b'\n', &mut line)?;
            if read == 0 {
                break;
            }
            let line_start = offset;
            offset += read as u64;
            line_number += 1;
            let text = line.trim_ascii();
            match text.first() {
                None => {
                    if let Some(block) = current.take() {
                        handle.push_block(block);
                    }
                }
                Some(b'#') if text.starts_with(b"##maf") => saw_header = true,
                Some(b'a') => {
                    if let Some(block) = current.take() {
                        handle.push_block(block);
                    }
                    let mut alignment = MafAlignment::new();
                    alignment.parse_scores(&String::from_utf8_lossy(text));
                    current = Some(BlockEntry {
                        offset: line_start,
                        score: alignment.score,
                        reference: u32::MAX,
                        start: 0,
                        size: 0,
                        is_reverse: false,
                        sequence_count: 0,
                        columns: 0,
                    });
                }
                Some(b's') => {
                    let Some(block) = current.as_mut() else {
                        bail!("Sequence line {} is outside a block", line_number);
                    };
                    let source = field(text, 1).with_context(|| {
                        format!("Invalid MAF sequence line {}", line_number)
                    })?;
                    let species = species_of(&source);
                    if !species_ids.contains_key(species) {
                        species_ids.insert(species.to_string(), handle.species.len());
                        handle.species.push(species.to_string());
                    }
                    if block.sequence_count == 0 {
                        let sequence = MafSequence::from_buf(text).with_context(|| {
                            format!("Invalid MAF sequence line {}", line_number)
                        })?;
                        let next_id = handle.references.len() as u32;
                        let id = *reference_ids.entry(sequence.source.clone()).or_insert(next_id);
                        if id == next_id {
                            handle.references.push(sequence.source.clone());
                            handle.reference_sizes.push(sequence.src_size as u64);
                        }
                        block.reference = id;
                        block.start = sequence.start as u64;
                        block.size = sequence.size as u64;
                        block.is_reverse = matches!(sequence.strand, DnaStrand::Reverse);
                        block.columns = sequence.text.len() as u32;
                    }
                    block.sequence_count += 1;
                }
                _ => {}
            }
        }
        if let Some(block) = current.take() {
            handle.push_block(block);
        }
        if handle.blocks.is_empty() {
            if saw_header {
                bail!("No alignment blocks found");
            }
            bail!("Not a MAF file: no alignment blocks found");
        }
        Ok(handle)
    }

    // Keeps blocks that hold at least one sequence.
    fn push_block(&mut self, block: BlockEntry) {
        if block.sequence_count > 0 {
            self.blocks.push(block);
        }
    }

    fn reader_at(&self, offset: u64) -> anyhow::Result<Box<dyn BufRead>> {
        let mut file = File::open(&self.path)
            .with_context(|| format!("Failed opening {}", self.path.display()))?;
        if self.is_gzip {
            let mut decoder =
                BufReader::with_capacity(BUF_SIZE, MultiGzDecoder::new(BufReader::new(file)));
            // Gzip has no random access; read past the earlier blocks.
            io::copy(&mut (&mut decoder).take(offset), &mut io::sink())?;
            return Ok(Box::new(decoder));
        }
        file.seek(SeekFrom::Start(offset))?;
        Ok(Box::new(BufReader::with_capacity(BUF_SIZE, file)))
    }
}

/// Whether `path` is gzipped, by its first bytes.
fn is_gzip(path: &Path) -> anyhow::Result<bool> {
    let mut file =
        File::open(path).with_context(|| format!("Failed opening {}", path.display()))?;
    let mut magic = [0u8; 2];
    let read = file.read(&mut magic)?;
    Ok(read == 2 && magic == [0x1F, 0x8B])
}

// Reads one block, starting at its `a` line.
fn read_block(reader: &mut dyn BufRead, index: u32) -> anyhow::Result<MafBlock> {
    let mut block = MafBlock {
        index,
        score: None,
        columns: 0,
        rows: Vec::new(),
        contexts: Vec::new(),
        empty_rows: Vec::new(),
    };
    let mut line = Vec::new();
    let mut started = false;
    loop {
        line.clear();
        if reader.read_until(b'\n', &mut line)? == 0 {
            break;
        }
        let text = line.trim_ascii();
        match text.first() {
            None if started => break,
            None => {}
            Some(b'a') if started => break,
            Some(b'a') => {
                let mut alignment = MafAlignment::new();
                alignment.parse_scores(&String::from_utf8_lossy(text));
                block.score = alignment.score;
                started = true;
            }
            Some(b's') => {
                let sequence = MafSequence::from_buf(text)?;
                if block.rows.is_empty() {
                    block.columns = sequence.text.len() as u32;
                }
                block.rows.push(MafRow {
                    species: species_of(&sequence.source).to_string(),
                    source: sequence.source,
                    start: sequence.start as u64,
                    size: sequence.size as u64,
                    is_reverse: matches!(sequence.strand, DnaStrand::Reverse),
                    source_size: sequence.src_size as u64,
                    text: sequence.text,
                });
            }
            Some(b'i') => block.contexts.push(parse_context(text)?),
            Some(b'e') => block.empty_rows.push(parse_empty_row(text)?),
            _ => {}
        }
    }
    if !started {
        bail!("Block starts with no alignment line");
    }
    Ok(block)
}

// `i src leftStatus leftCount rightStatus rightCount`
fn parse_context(line: &[u8]) -> anyhow::Result<MafContext> {
    let fields = fields(line, 6).context("Invalid MAF information line")?;
    Ok(MafContext {
        source: fields[1].clone(),
        left_status: fields[2].clone(),
        left_count: number(&fields[3], "leftCount")?,
        right_status: fields[4].clone(),
        right_count: number(&fields[5], "rightCount")?,
    })
}

// `e src start size strand srcSize status`
fn parse_empty_row(line: &[u8]) -> anyhow::Result<MafEmptyRow> {
    let fields = fields(line, 7).context("Invalid MAF empty line")?;
    Ok(MafEmptyRow {
        species: species_of(&fields[1]).to_string(),
        source: fields[1].clone(),
        start: number(&fields[2], "start")?,
        size: number(&fields[3], "size")?,
        is_reverse: fields[4] == "-",
        source_size: number(&fields[5], "srcSize")?,
        status: fields[6].clone(),
    })
}

fn fields(line: &[u8], count: usize) -> Option<Vec<String>> {
    let fields: Vec<String> = line
        .split(|b| b.is_ascii_whitespace())
        .filter(|f| !f.is_empty())
        .map(|f| String::from_utf8_lossy(f).into_owned())
        .collect();
    (fields.len() >= count).then_some(fields)
}

fn field(line: &[u8], index: usize) -> Option<String> {
    line.split(|b| b.is_ascii_whitespace())
        .filter(|f| !f.is_empty())
        .nth(index)
        .map(|f| String::from_utf8_lossy(f).into_owned())
}

fn number(value: &str, name: &str) -> anyhow::Result<u64> {
    value
        .parse()
        .with_context(|| format!("Invalid {} '{}'", name, value))
}

/// Species part of a MAF source name: `hg38` in `hg38.chr22`.
fn species_of(source: &str) -> &str {
    source.split_once('.').map_or(source, |(species, _)| species)
}

#[cfg(test)]
mod test {
    use std::fs;
    use std::io::Write;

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
        let handle = MafHandle::index(&fixture()).unwrap();
        let summary = handle.summary();
        assert_eq!(summary.block_count, 3);
        assert_eq!(summary.species, ["hg18", "panTro1", "baboon", "mm4", "rn3"]);
        assert_eq!(summary.reference.as_deref(), Some("hg18.chr7"));
        assert_eq!(summary.reference_length, 158545518);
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
        let handle = MafHandle::index(&fixture()).unwrap();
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
            s hg38.chr1 104 3 + 1000 GGA\n";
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
        assert_eq!(handle.find_block(None, 0), Some(0));
        assert_eq!(handle.find_block(None, 500), None);
        assert_eq!(handle.find_block(Some("mm39.chr2".to_string()), 105), None);
    }

    #[test]
    fn test_read_gzipped() {
        let mut encoder = GzEncoder::new(Vec::new(), Compression::default());
        encoder
            .write_all(&fs::read(fixture()).unwrap())
            .unwrap();
        let path = temp_file("simple.maf.gz", &encoder.finish().unwrap());
        let handle = MafHandle::index(&path).unwrap();
        assert_eq!(handle.summary().block_count, 3);
        assert_eq!(handle.block(2).unwrap().rows[0].start, 27707221);
    }

    #[test]
    fn test_overview_bins() {
        let handle = MafHandle::index(&fixture()).unwrap();
        let overview = handle.overview(4);
        assert!(overview.is_by_position);
        assert_eq!(overview.start, 27578828);
        assert_eq!(overview.end, 27707221 + 13);
        assert_eq!(overview.bins.len(), 4);
        assert_eq!(overview.bins[0].block_count, 1);
        let counted: u32 = overview.bins.iter().map(|b| b.block_count).sum();
        assert_eq!(counted, 3);
        assert!(overview.bins.iter().all(|b| b.first_block < 3));
    }

    #[test]
    fn test_rejects_non_maf() {
        let path = temp_file("not.maf", b">a\nACGT\n");
        assert!(MafHandle::index(&path).is_err());
    }
}
