use std::collections::BTreeMap;
use std::path::Path;

use segul_core::report::stats::{ReportStatistics, TrimSiteStats, TrimStats};
use segul_core::report::RunReport;

/// Loads a trimming `report.json` for the interactive report.
pub struct TrimReportServices {
    pub path: String,
}

impl Default for TrimReportServices {
    fn default() -> Self {
        Self::new()
    }
}

impl TrimReportServices {
    pub fn new() -> TrimReportServices {
        TrimReportServices {
            path: String::new(),
        }
    }

    pub fn load(&self) -> anyhow::Result<TrimReportData> {
        let report = RunReport::from_path(Path::new(&self.path))?;
        match report.typed_statistics()? {
            Some(ReportStatistics::Trim(stats)) => Ok(TrimReportData::from(&stats)),
            _ => anyhow::bail!("Not a trimming report"),
        }
    }
}

// Counts are sent as f64 so Dart charts can use them directly, and rows are
// sent in columns, like the contig report.

pub struct TrimReportData {
    /// Totals over all alignments. Reports of older versions only have sites.
    pub before: Option<TrimTotalsData>,
    pub after: Option<TrimTotalsData>,
    /// Sites removed for each reason, such as `missing_data`.
    pub reasons: Vec<TrimReasonData>,
    pub loci: TrimLociData,
    pub taxa: TrimTaxaData,
}

pub struct TrimTotalsData {
    pub informative: f64,
    /// Share of gaps and missing data, from 0 to 1.
    pub missing: f64,
    /// Mean Shannon entropy, in bits.
    pub entropy: f64,
    /// Share of G and C, from 0 to 1. DNA only.
    pub gc: Option<f64>,
}

pub struct TrimReasonData {
    pub name: String,
    pub sites: f64,
}

/// One value per alignment in each column. Columns from `informative_before`
/// on are empty for reports of older versions, and the `after` columns are 0
/// for alignments without sites left.
pub struct TrimLociData {
    pub paths: Vec<String>,
    pub sites_before: Vec<f64>,
    pub sites_after: Vec<f64>,
    pub sites_removed: Vec<f64>,
    pub informative_before: Vec<f64>,
    pub informative_after: Vec<f64>,
    pub missing_before: Vec<f64>,
    pub missing_after: Vec<f64>,
    pub entropy_before: Vec<f64>,
    pub entropy_after: Vec<f64>,
    pub emptied_taxa: Vec<f64>,
}

/// One value per taxon in each column. Empty for reports of older versions.
pub struct TrimTaxaData {
    pub names: Vec<String>,
    pub residues_before: Vec<f64>,
    pub residues_after: Vec<f64>,
    pub loci_before: Vec<f64>,
    pub loci_after: Vec<f64>,
}

impl From<&TrimSiteStats> for TrimTotalsData {
    fn from(stats: &TrimSiteStats) -> Self {
        TrimTotalsData {
            informative: stats.informative as f64,
            missing: stats.prop_missing(),
            entropy: stats.mean_entropy,
            gc: stats.gc(),
        }
    }
}

impl From<&TrimStats> for TrimReportData {
    fn from(stats: &TrimStats) -> Self {
        let entries = &stats.entries;
        let mut reasons: BTreeMap<&str, usize> = BTreeMap::new();
        for (reason, sites) in entries.iter().flat_map(|e| &e.reasons) {
            *reasons.entry(reason).or_default() += sites;
        }
        let locus = |value: fn(&_) -> usize| entries.iter().map(|e| value(e) as f64).collect();
        let has_details = entries.iter().any(|e| e.before.is_some());
        let detail = |is_before: bool, value: fn(&TrimSiteStats) -> f64| {
            if !has_details {
                return Vec::new();
            }
            entries
                .iter()
                .map(|e| if is_before { &e.before } else { &e.after })
                .map(|s| s.as_ref().map_or(0.0, value))
                .collect()
        };
        let taxa = &stats.taxa;
        let taxon = |value: fn(&_) -> usize| taxa.iter().map(|t| value(t) as f64).collect();
        TrimReportData {
            before: stats.before.as_ref().map(TrimTotalsData::from),
            after: stats.after.as_ref().map(TrimTotalsData::from),
            reasons: reasons
                .into_iter()
                .map(|(name, sites)| TrimReasonData {
                    name: name.to_string(),
                    sites: sites as f64,
                })
                .collect(),
            loci: TrimLociData {
                paths: entries.iter().map(|e| e.path.clone()).collect(),
                sites_before: locus(|e| e.initial_sites),
                sites_after: locus(|e| e.final_sites),
                sites_removed: locus(|e| e.removed_sites),
                informative_before: detail(true, |s| s.informative as f64),
                informative_after: detail(false, |s| s.informative as f64),
                missing_before: detail(true, |s| s.prop_missing()),
                missing_after: detail(false, |s| s.prop_missing()),
                entropy_before: detail(true, |s| s.mean_entropy),
                entropy_after: detail(false, |s| s.mean_entropy),
                emptied_taxa: if has_details {
                    locus(|e| e.emptied_taxa.len())
                } else {
                    Vec::new()
                },
            },
            taxa: TrimTaxaData {
                names: taxa.iter().map(|t| t.name.clone()).collect(),
                residues_before: taxon(|t| t.initial_residues),
                residues_after: taxon(|t| t.final_residues),
                loci_before: taxon(|t| t.initial_loci),
                loci_after: taxon(|t| t.final_loci),
            },
        }
    }
}

#[cfg(test)]
mod test {
    use super::*;

    fn load(path: &str) -> TrimReportData {
        TrimReportServices {
            path: path.to_string(),
        }
        .load()
        .unwrap()
    }

    #[test]
    fn test_report_columns() {
        let data = load("src/tests/trim-report.json");
        assert_eq!(data.loci.sites_before, vec![11.0, 8.0]);
        assert_eq!(data.loci.sites_removed, vec![6.0, 5.0]);
        assert_eq!(data.loci.missing_after, vec![0.0, 0.0]);
        assert_eq!(data.reasons[0].name, "missing_data");
        assert_eq!(data.reasons[0].sites, 11.0);
        assert_eq!(data.taxa.names.len(), 3);
        assert!(data.before.unwrap().gc.is_some());
    }

    #[test]
    fn test_older_report() {
        let data = load("src/tests/trim-report-v0.25.json");
        assert!(data.before.is_none());
        assert!(!data.loci.paths.is_empty());
        assert!(data.loci.informative_before.is_empty());
        assert!(data.taxa.names.is_empty());
    }
}
