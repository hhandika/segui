//! Progress of opening a tree file, so the viewer can show how far a large
//! file has been read.
//!
//! The file is read through a counter, so progress follows SEGUL's
//! streaming tree parser as it consumes the file, compressed or not.

use std::fs::File;
use std::io::{self, BufRead, BufReader, Read};
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

use anyhow::Context;
use flate2::read::MultiGzDecoder;
use flutter_rust_bridge::frb;
use segul_core::helper::files::is_gzip;
use segul_core::parser::tree::{detect_tree_format, ParseOptions, Tree, TreeFmt, TreeReader};

/// Bytes buffered per read, matching SEGUL's tree reader.
const TREE_BUF_SIZE: usize = 64 * 1024;

/// What opening a tree is doing.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TreeLoadStage {
    /// No bytes read yet, as while a file in cloud storage downloads.
    Waiting,
    /// Reading and parsing the file.
    Reading,
    /// Laying out the parsed tree.
    Building,
}

/// How far opening a tree has got.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TreeLoadStatus {
    pub stage: TreeLoadStage,
    pub bytes_read: u64,
    /// Size of the file on disk; zero when unknown.
    pub total_bytes: u64,
}

/// Progress of a tree being opened, read by the viewer while it waits.
#[frb(opaque)]
#[derive(Debug)]
pub struct TreeLoadProgress {
    bytes_read: AtomicU64,
    total_bytes: AtomicU64,
    is_building: AtomicBool,
}

impl TreeLoadProgress {
    #[frb(sync)]
    pub fn new() -> Self {
        Self {
            bytes_read: AtomicU64::new(0),
            total_bytes: AtomicU64::new(0),
            is_building: AtomicBool::new(false),
        }
    }

    /// Where opening the tree has got to.
    #[frb(sync)]
    pub fn status(&self) -> TreeLoadStatus {
        let bytes_read = self.bytes_read.load(Ordering::Relaxed);
        let stage = if self.is_building.load(Ordering::Relaxed) {
            TreeLoadStage::Building
        } else if bytes_read == 0 {
            TreeLoadStage::Waiting
        } else {
            TreeLoadStage::Reading
        };
        TreeLoadStatus {
            stage,
            bytes_read,
            total_bytes: self.total_bytes.load(Ordering::Relaxed),
        }
    }

    /// Reads tree `index` (zero-based) from `path`, skipping the trees
    /// before it without building them, and counting bytes as they are
    /// read. Matches SEGUL's `read_tree_at`.
    #[frb(ignore)]
    pub(crate) fn read_tree(&self, path: &Path, index: usize) -> anyhow::Result<Tree> {
        let file =
            File::open(path).with_context(|| format!("Failed opening {}", path.display()))?;
        if let Ok(metadata) = file.metadata() {
            self.total_bytes.store(metadata.len(), Ordering::Relaxed);
        }
        let counted = CountingReader {
            inner: file,
            count: &self.bytes_read,
        };
        let mut buffered = BufReader::with_capacity(TREE_BUF_SIZE, counted);
        let is_gz = is_gzip(path) || buffered.fill_buf()?.starts_with(&[0x1F, 0x8B]);
        let reader: Box<dyn BufRead + '_> = if is_gz {
            Box::new(BufReader::with_capacity(
                TREE_BUF_SIZE,
                MultiGzDecoder::new(buffered),
            ))
        } else {
            Box::new(buffered)
        };
        let mut trees = TreeReader::from_reader(reader, TreeFmt::Auto, ParseOptions::default())?;
        if index > 0 {
            trees.skip_trees(index)?;
        }
        trees
            .next()
            .transpose()?
            .with_context(|| format!("Failed finding tree {} in {}", index + 1, path.display()))
    }

    /// Marks the file as read, so the viewer shows the layout step.
    #[frb(ignore)]
    pub(crate) fn start_building(&self) {
        self.is_building.store(true, Ordering::Relaxed);
    }
}

/// Format of the tree file at `path` from its first bytes, and whether it
/// is gzip compressed.
pub(crate) fn source_format(path: &Path) -> anyhow::Result<(TreeFmt, bool)> {
    let file = File::open(path).with_context(|| format!("Failed opening {}", path.display()))?;
    let mut buffered = BufReader::with_capacity(TREE_BUF_SIZE, file);
    let is_gz = is_gzip(path) || buffered.fill_buf()?.starts_with(&[0x1F, 0x8B]);
    let mut head = Vec::with_capacity(SNIFF_BYTES);
    if is_gz {
        MultiGzDecoder::new(buffered)
            .take(SNIFF_BYTES as u64)
            .read_to_end(&mut head)?;
    } else {
        buffered.take(SNIFF_BYTES as u64).read_to_end(&mut head)?;
    }
    Ok((detect_tree_format(&head), is_gz))
}

/// Bytes read to tell a tree file's format.
const SNIFF_BYTES: usize = 8 * 1024;

/// Counts the bytes read from the file, before any decompression.
struct CountingReader<'a, R> {
    inner: R,
    count: &'a AtomicU64,
}

impl<R: Read> Read for CountingReader<'_, R> {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let read = self.inner.read(buf)?;
        self.count.fetch_add(read as u64, Ordering::Relaxed);
        Ok(read)
    }
}

#[cfg(test)]
mod test {
    use std::io::Write;

    use flate2::write::GzEncoder;
    use flate2::Compression;

    use super::*;

    fn fixture(name: &str) -> std::path::PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests")
            .join("trees")
            .join(name)
    }

    #[test]
    fn test_read_tree_counts_bytes() {
        let path = fixture("simple.nwk");
        let progress = TreeLoadProgress::new();
        assert_eq!(progress.status().stage, TreeLoadStage::Waiting);
        let tree = progress.read_tree(&path, 0).expect("Failed reading tree");
        assert!(!tree.is_empty());
        let size = std::fs::metadata(&path).expect("Failed reading size").len();
        let status = progress.status();
        assert_eq!(status.stage, TreeLoadStage::Reading);
        assert_eq!(status.total_bytes, size);
        assert_eq!(status.bytes_read, size);
        progress.start_building();
        assert_eq!(progress.status().stage, TreeLoadStage::Building);
    }

    #[test]
    fn test_read_tree_gzip_counts_compressed_bytes() {
        let text = std::fs::read(fixture("simple.nwk")).expect("Failed reading fixture");
        let dir = std::env::temp_dir().join(format!("segui-tree-load-{}", std::process::id()));
        std::fs::create_dir_all(&dir).expect("Failed creating temp dir");
        let path = dir.join("simple.nwk.gz");
        let mut encoder = GzEncoder::new(Vec::new(), Compression::default());
        encoder.write_all(&text).expect("Failed compressing");
        std::fs::write(&path, encoder.finish().expect("Failed compressing"))
            .expect("Failed writing");

        let progress = TreeLoadProgress::new();
        let tree = progress.read_tree(&path, 0);
        let size = std::fs::metadata(&path).expect("Failed reading size").len();
        std::fs::remove_dir_all(&dir).expect("Failed removing temp dir");
        assert!(!tree.expect("Failed reading tree").is_empty());
        assert_eq!(progress.status().bytes_read, size);
    }

    #[test]
    fn test_read_tree_missing_index() {
        let progress = TreeLoadProgress::new();
        assert!(progress.read_tree(&fixture("simple.nwk"), 5).is_err());
    }
}
