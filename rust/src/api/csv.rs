//! Read delimited tables and parse SEGUL summary CSVs into HashMaps.

use std::{
    collections::HashMap,
    fs::File,
    io::{BufRead, BufReader},
    path::Path,
};

use anyhow::{Context, Result};
use flutter_rust_bridge::frb;

use polars::{error::PolarsResult, frame::DataFrame, io::SerReader, prelude::CsvReadOptions};

pub enum CsvSegulType {
    /// Locus summary from alignment summary
    LocusSummary,
    /// Taxon summary from alignment summary
    TaxonSummary,
    /// Whole read summary from raw read summary
    /// Add default settings
    WholeReadSummary,
    /// Per read summary from raw read summary
    /// When the complete setting is used.
    PerReadSummary,
    /// Contig summary from assembly summary
    ContigSummary,
}

/// Reads a CSV or TSV file into rows of cells, header first.
///
/// Tabs separate fields in `.tsv` and `.tab` files, commas otherwise. Rows
/// may differ in length.
pub fn read_delimited_table(input_path: String) -> Result<Vec<Vec<String>>> {
    let path = Path::new(&input_path);
    read_table(path, field_delimiter(path))
}

/// Characters that separate the fields of a table.
pub enum TableDelimiter {
    Comma,
    Tab,
}

/// Reads a table whose fields are separated by [delimiter], whatever its
/// extension.
pub fn read_delimited_table_as(
    input_path: String,
    delimiter: TableDelimiter,
) -> Result<Vec<Vec<String>>> {
    let byte = match delimiter {
        TableDelimiter::Comma => b',',
        TableDelimiter::Tab => b'\t',
    };
    read_table(Path::new(&input_path), byte)
}

fn read_table(path: &Path, delimiter: u8) -> Result<Vec<Vec<String>>> {
    let mut reader = ::csv::ReaderBuilder::new()
        .has_headers(false)
        .flexible(true)
        .delimiter(delimiter)
        .from_path(path)
        .with_context(|| format!("Failed opening {}", path.display()))?;
    reader
        .records()
        .map(|record| {
            let record = record.context("Failed reading a table row")?;
            Ok(record.iter().map(str::to_string).collect())
        })
        .collect()
}

fn field_delimiter(path: &Path) -> u8 {
    let is_tab = path
        .extension()
        .and_then(|ext| ext.to_str())
        .is_some_and(|ext| ext.eq_ignore_ascii_case("tsv") || ext.eq_ignore_ascii_case("tab"));
    if is_tab {
        b'\t'
    } else {
        b','
    }
}

const ID_COLOMN: [&str; 4] = ["locus", "taxon", "name", "path"];

trait PolarDataFrame {
    #[frb(ignore)]
    fn get_dataframe(&self, input_path: &Path) -> PolarsResult<DataFrame> {
        let df = CsvReadOptions::default()
            .with_has_header(true)
            .try_into_reader_with_file_path(Some(input_path.to_path_buf()))?
            .finish()?;
        Ok(df)
    }
}

pub struct CsvSummaryServices {
    pub input_path: String,
    pub segul_type: CsvSegulType,
}

impl PolarDataFrame for CsvSummaryServices {}

impl CsvSummaryServices {
    pub fn new(input_path: String, segul_type: CsvSegulType) -> CsvSummaryServices {
        CsvSummaryServices {
            input_path,
            segul_type,
        }
    }

    pub fn get_line(&self) -> usize {
        let rdr = File::open(&self.input_path).expect("Error parsing file.");
        let buffer = BufReader::new(rdr);

        buffer.lines().map_while(|ok| ok.ok()).count()
    }

    pub fn get_column_names(&self) -> Vec<String> {
        let df: DataFrame = self
            .get_dataframe(Path::new(&self.input_path))
            .expect("Error parsing file.");
        // Filter column names that is not id column
        df.get_column_names()
            .iter()
            .map(|s| s.to_string())
            .filter(|s| !self.is_id_column_names(s))
            .collect()
    }

    pub fn parse_columns(&self, col_name: String) -> HashMap<String, String> {
        let col_names = self.match_type_id_column(col_name);
        let mut map = HashMap::new();
        let new_df = self
            .select_columns(&col_names)
            .expect("Error parsing file.");
        new_df.columns().iter().for_each(|s| {
            let file = s.get(0).expect("Failed getting locus column").to_string();
            let num_reads = s.get(1).expect("Failed getting a column").to_string();
            map.insert(file, num_reads);
        });
        map
    }

    fn match_type_id_column(&self, col_name: String) -> Vec<String> {
        match self.segul_type {
            CsvSegulType::LocusSummary => Vec::from([String::from("locus"), col_name]),
            CsvSegulType::TaxonSummary => Vec::from([String::from("taxon"), col_name]),
            CsvSegulType::WholeReadSummary => Vec::from([String::from("file_name"), col_name]),
            CsvSegulType::ContigSummary => Vec::from([String::from("contig_name"), col_name]),
            _ => unreachable!("Invalid type"),
        }
    }

    fn select_columns(&self, col_names: &[String]) -> PolarsResult<DataFrame> {
        let df: DataFrame = self.get_dataframe(Path::new(&self.input_path))?;
        df.select(col_names)
    }

    fn is_id_column_names(&self, col_name: &str) -> bool {
        ID_COLOMN.contains(&col_name)
    }
}

#[cfg(test)]
mod test {
    use std::fs;

    use super::*;

    #[test]
    fn test_read_delimited_table() {
        let input_path = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests")
            .join("limited_oli_locus_summary.csv");
        let rows = read_delimited_table(input_path.to_string_lossy().into_owned())
            .expect("Failed reading table");
        assert_eq!(rows.len(), 96);
        assert_eq!(rows[0][0], "path");
        assert!(rows.iter().all(|row| row.len() == rows[0].len()));
    }

    #[test]
    fn test_read_delimited_table_tabs_quotes_and_ragged_rows() {
        let dir = std::env::temp_dir().join(format!("segui-table-{}", std::process::id()));
        fs::create_dir_all(&dir).expect("Failed creating temp dir");
        let tsv = dir.join("table.tsv");
        fs::write(&tsv, "name\tcount\n\"a, b\"\t2\nc\n").expect("Failed writing tsv");
        let rows = read_delimited_table(tsv.to_string_lossy().into_owned());
        fs::remove_dir_all(&dir).expect("Failed removing temp dir");
        let rows = rows.expect("Failed reading table");
        assert_eq!(
            rows,
            vec![vec!["name", "count"], vec!["a, b", "2"], vec!["c"]]
        );
    }

    #[test]
    fn test_read_delimited_table_as_tab() {
        let dir = std::env::temp_dir().join(format!("segui-table-as-{}", std::process::id()));
        fs::create_dir_all(&dir).expect("Failed creating temp dir");
        let txt = dir.join("table.txt");
        fs::write(&txt, "name\tcount\na\t2\n").expect("Failed writing table");
        let rows = read_delimited_table_as(txt.to_string_lossy().into_owned(), TableDelimiter::Tab);
        fs::remove_dir_all(&dir).expect("Failed removing temp dir");
        let rows = rows.expect("Failed reading table");
        assert_eq!(rows, vec![vec!["name", "count"], vec!["a", "2"]]);
    }

    #[test]
    fn test_get_line() {
        let input_path = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests")
            .join("limited_oli_locus_summary.csv");
        let csv = CsvSummaryServices::new(
            input_path.to_string_lossy().into_owned(),
            CsvSegulType::LocusSummary,
        );
        // The fixture contains a header and 95 locus records.
        assert_eq!(csv.get_line(), 96);
    }
}
