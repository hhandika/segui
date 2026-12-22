//! Geologic timescale for dated trees.
//!
//! The app bundles the ICS chart as JSON (`assets/timescale/ics-chart.json`)
//! and keeps downloaded updates in a cache folder. Charts are validated by
//! SEGUL before use, and the newest valid one wins. Bands are laid out in
//! tree positions, so the viewer draws them with the same scale as the
//! branches.

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

use flutter_rust_bridge::frb;
use segul_core::color::Rgb;
use segul_core::core::tree::figure::TreeTimescale;
use segul_core::timescale::band::{bands, AgeScale, AgeUnit, Band, RankSelection};
use segul_core::timescale::theme::{ChartColors, TimescaleTheme};
use segul_core::timescale::update::{self, UpdateOutcome};
use segul_core::timescale::{cached_chart, save_cached_chart, Chart, Rank, CACHE_FILE};
use serde::{Deserialize, Serialize};

use crate::api::figure::{TreeFigureBand, TreeFigureTimescale};

/// Interval colors.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum TimescaleThemeKind {
    /// ICS colors adjusted for color vision deficiencies.
    IcsAccessible,
    /// Official ICS colors.
    Ics,
    Greyscale,
    /// Okabe-Ito colors.
    Segul,
}

/// Chronostratigraphic ranks, coarse to fine.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TimescaleRank {
    SuperEon,
    Eon,
    Era,
    Period,
    SubPeriod,
    Epoch,
    /// Stage.
    Age,
}

/// Units of node ages.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TimescaleAgeUnit {
    Ma,
    Ka,
    Years,
}

/// Where the chart in use came from.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TimescaleOrigin {
    Bundled,
    Downloaded,
}

/// Version, license, and citation of a chart.
pub struct TimescaleInfo {
    pub name: String,
    pub publisher: String,
    pub chart_version: String,
    pub release: String,
    pub modified: String,
    pub retrieved: String,
    pub license: String,
    pub license_url: String,
    pub url: String,
    pub doi: String,
    /// Full citation, ready to copy.
    pub citation: String,
    pub intervals: u32,
    pub origin: TimescaleOrigin,
}

/// One interval cell of a band row, in tree positions.
pub struct TimescaleBand {
    pub rank: TimescaleRank,
    pub id: String,
    pub name: String,
    /// Tree positions of the older (left) and younger (right) visible edges.
    pub from_x: f64,
    pub to_x: f64,
    /// Ages of the visible edges in Ma.
    pub young_ma: f64,
    pub old_ma: f64,
    /// Ages of the interval's boundaries in Ma.
    pub start_ma: f64,
    pub end_ma: f64,
    /// Fill and label colors as `0xAARRGGBB`.
    pub fill: u32,
    pub text: u32,
}

/// How tree ages map to the chart.
pub struct TimescaleAges {
    pub unit: TimescaleAgeUnit,
    /// Age of the youngest tip in Ma.
    pub tip_age_ma: f64,
    /// Root age in tree units; positions count back from it.
    pub height_top: f64,
}

/// Result of an update check.
pub struct TimescaleUpdate {
    pub release: String,
    /// Whether a newer chart was downloaded.
    pub is_updated: bool,
}

/// A loaded chart with colors for every theme.
#[frb(opaque)]
pub struct TimescaleChart {
    chart: Chart,
    origin: TimescaleOrigin,
    colors: HashMap<TimescaleThemeKind, ChartColors>,
}

impl TimescaleChart {
    /// The newer of the bundled chart (`bundled_json`) and a valid chart
    /// downloaded to `cache_dir`. A broken download is ignored.
    #[frb(sync)]
    pub fn load(bundled_json: String, cache_dir: Option<String>) -> anyhow::Result<Self> {
        let bundled = Chart::from_json(&bundled_json)?;
        let cached = cache_dir
            .and_then(|dir| cached_chart(Path::new(&dir)).ok().flatten())
            .filter(|cached| is_newer(cached, &bundled));
        Ok(match cached {
            Some(chart) => Self::new(chart, TimescaleOrigin::Downloaded),
            None => Self::new(bundled, TimescaleOrigin::Bundled),
        })
    }

    #[frb(sync)]
    pub fn info(&self) -> TimescaleInfo {
        to_info(&self.chart, self.origin)
    }

    #[allow(clippy::too_many_arguments)]
    /// Band rows for tree positions `x_min..x_max`, `width` pixels wide.
    /// With no `ranks`, picks divisions whose intervals average at least
    /// `min_width` pixels. Rows come coarse to fine.
    #[frb(sync)]
    pub fn bands(
        &self,
        theme: TimescaleThemeKind,
        ranks: Vec<TimescaleRank>,
        ages: TimescaleAges,
        x_min: f64,
        x_max: f64,
        width: f64,
        min_width: f64,
    ) -> Vec<TimescaleBand> {
        let Some(colors) = self.colors.get(&theme) else {
            return Vec::new();
        };
        let scale = AgeScale::new(from_unit(ages.unit), ages.tip_age_ma);
        // Tree ages in view; positions past the youngest tip have none.
        let young_age = (ages.height_top - x_max).max(0.0);
        let old_age = (ages.height_top - x_min).max(0.0);
        if old_age <= young_age {
            return Vec::new();
        }
        let (young_ma, old_ma) = (scale.to_ma(young_age), scale.to_ma(old_age));
        let selection = to_selection(ranks);
        let to_x = |ma: f64| ages.height_top - scale.from_ma(ma);
        selection
            .resolve(&self.chart, young_ma, old_ma, width, min_width)
            .into_iter()
            .flat_map(|rank| bands(&self.chart, colors, rank, young_ma, old_ma))
            .map(|band| {
                let (start_ma, end_ma) = self
                    .chart
                    .interval(&band.id)
                    .map_or((band.old_ma, band.young_ma), |i| (i.start_ma, i.end_ma));
                TimescaleBand {
                    rank: to_rank(band.rank),
                    from_x: to_x(band.old_ma),
                    to_x: to_x(band.young_ma),
                    id: band.id,
                    name: band.name,
                    young_ma: band.young_ma,
                    old_ma: band.old_ma,
                    fill: band.fill.to_argb(),
                    text: band.text.to_argb(),
                    start_ma,
                    end_ma,
                }
            })
            .collect()
    }

    /// The bands a figure of a tree with ages up to `oldest`, in tree units,
    /// may draw. With no `ranks`, the figure picks divisions that fit it.
    #[frb(sync)]
    pub fn figure_timescale(
        &self,
        theme: TimescaleThemeKind,
        ranks: Vec<TimescaleRank>,
        ages: TimescaleAges,
        oldest: f64,
        is_shaded: bool,
    ) -> Option<TreeFigureTimescale> {
        let colors = self.colors.get(&theme)?;
        let timescale = TreeTimescale::new(
            &self.chart,
            colors,
            to_selection(ranks.clone()),
            AgeScale::new(from_unit(ages.unit), ages.tip_age_ma),
            oldest,
        );
        Some(TreeFigureTimescale {
            ranks,
            unit: ages.unit,
            tip_age_ma: ages.tip_age_ma,
            is_shaded,
            bands: timescale
                .bands
                .into_iter()
                .map(|band| TreeFigureBand {
                    rank: to_rank(band.rank),
                    name: band.name,
                    young_ma: band.young_ma,
                    old_ma: band.old_ma,
                    fill: band.fill.to_argb(),
                    text: band.text.to_argb(),
                })
                .collect(),
        })
    }
}

impl TimescaleChart {
    fn new(chart: Chart, origin: TimescaleOrigin) -> Self {
        let colors = TimescaleTheme::all()
            .iter()
            .map(|theme| (to_theme_kind(*theme), ChartColors::new(&chart, *theme)))
            .collect();
        Self {
            chart,
            origin,
            colors,
        }
    }
}

/// Checks a chart file. Returns the problems found, or None when valid.
#[frb(sync)]
pub fn validate_timescale_file(path: String) -> Option<String> {
    Chart::from_path(Path::new(&path))
        .err()
        .map(|e| e.to_string())
}

/// Version and citation of a chart file, if it is valid.
#[frb(sync)]
pub fn timescale_file_info(path: String) -> anyhow::Result<TimescaleInfo> {
    let chart = Chart::from_path(Path::new(&path))?;
    Ok(to_info(&chart, TimescaleOrigin::Downloaded))
}

/// The latest chart release published by the ICS.
pub async fn latest_timescale_release() -> anyhow::Result<String> {
    update::latest_release().await
}

/// Downloads the latest chart to `cache_dir` when it is newer than the
/// bundled and downloaded charts, or always with `force`.
pub async fn update_timescale(cache_dir: String, force: bool) -> anyhow::Result<TimescaleUpdate> {
    Ok(
        match update::update_cache(Path::new(&cache_dir), force).await? {
            UpdateOutcome::Updated { release, .. } => TimescaleUpdate {
                release,
                is_updated: true,
            },
            UpdateOutcome::UpToDate { release } => TimescaleUpdate {
                release,
                is_updated: false,
            },
        },
    )
}

/// Validates the chart file at `path` and uses it as the downloaded chart.
#[frb(sync)]
pub fn import_timescale(path: String, cache_dir: String) -> anyhow::Result<TimescaleInfo> {
    let chart = Chart::from_path(Path::new(&path))?;
    save_cached_chart(&chart, Path::new(&cache_dir))?;
    Ok(to_info(&chart, TimescaleOrigin::Downloaded))
}

/// Removes the downloaded chart, so the bundled one is used.
#[frb(sync)]
pub fn clear_timescale(cache_dir: String) -> anyhow::Result<()> {
    let path: PathBuf = Path::new(&cache_dir).join(CACHE_FILE);
    if path.is_file() {
        fs::remove_file(&path)?;
    }
    Ok(())
}

/// Menu name of a theme.
#[frb(sync)]
pub fn timescale_theme_label(theme: TimescaleThemeKind) -> String {
    from_theme_kind(theme).label().to_string()
}

/// Menu name of a rank.
#[frb(sync)]
pub fn timescale_rank_label(rank: TimescaleRank) -> String {
    from_rank(rank).label().to_string()
}

/// Menu name of an age unit.
#[frb(sync)]
pub fn timescale_unit_label(unit: TimescaleAgeUnit) -> String {
    from_unit(unit).label().to_string()
}

/// `ranks` with `rank` added or removed, coarse to fine; empty picks the
/// ranks to fit, as in `segul view tree`.
#[frb(sync)]
pub fn toggle_timescale_rank(ranks: Vec<TimescaleRank>, rank: TimescaleRank) -> Vec<TimescaleRank> {
    let mut selection = to_selection(ranks);
    selection.toggle(from_rank(rank));
    match selection {
        RankSelection::Auto => Vec::new(),
        RankSelection::Ranks(ranks) => ranks.into_iter().map(to_rank).collect(),
    }
}

fn is_newer(chart: &Chart, than: &Chart) -> bool {
    match (chart.version(), than.version()) {
        (Ok(a), Ok(b)) => a > b,
        _ => false,
    }
}

fn to_info(chart: &Chart, origin: TimescaleOrigin) -> TimescaleInfo {
    let source = &chart.source;
    TimescaleInfo {
        name: source.name.clone(),
        publisher: source.publisher.clone(),
        chart_version: source.chart_version.clone(),
        release: source.release.clone(),
        modified: source.modified.clone(),
        retrieved: source.retrieved.clone(),
        license: source.license.clone(),
        license_url: source.license_url.clone(),
        url: source.url.clone(),
        doi: chart.citation.doi.clone(),
        citation: chart.cite(),
        intervals: chart.intervals.len() as u32,
        origin,
    }
}

/// The timescale a figure draws, from its settings.
pub(crate) fn tree_timescale(settings: TreeFigureTimescale) -> TreeTimescale {
    TreeTimescale {
        bands: settings
            .bands
            .into_iter()
            .map(|band| Band {
                rank: from_rank(band.rank),
                id: String::new(),
                name: band.name,
                young_ma: band.young_ma,
                old_ma: band.old_ma,
                fill: Rgb::from_argb(band.fill),
                text: Rgb::from_argb(band.text),
            })
            .collect(),
        ranks: to_selection(settings.ranks),
        ages: AgeScale::new(from_unit(settings.unit), settings.tip_age_ma),
        is_shaded: settings.is_shaded,
    }
}

// No ranks picks them to fit.
fn to_selection(ranks: Vec<TimescaleRank>) -> RankSelection {
    if ranks.is_empty() {
        RankSelection::Auto
    } else {
        RankSelection::Ranks(ranks.into_iter().map(from_rank).collect())
    }
}

fn from_theme_kind(theme: TimescaleThemeKind) -> TimescaleTheme {
    match theme {
        TimescaleThemeKind::IcsAccessible => TimescaleTheme::IcsAccessible,
        TimescaleThemeKind::Ics => TimescaleTheme::Ics,
        TimescaleThemeKind::Greyscale => TimescaleTheme::Greyscale,
        TimescaleThemeKind::Segul => TimescaleTheme::Segul,
    }
}

fn to_theme_kind(theme: TimescaleTheme) -> TimescaleThemeKind {
    match theme {
        TimescaleTheme::IcsAccessible => TimescaleThemeKind::IcsAccessible,
        TimescaleTheme::Ics => TimescaleThemeKind::Ics,
        TimescaleTheme::Greyscale => TimescaleThemeKind::Greyscale,
        TimescaleTheme::Segul => TimescaleThemeKind::Segul,
    }
}

fn from_rank(rank: TimescaleRank) -> Rank {
    match rank {
        TimescaleRank::SuperEon => Rank::SuperEon,
        TimescaleRank::Eon => Rank::Eon,
        TimescaleRank::Era => Rank::Era,
        TimescaleRank::Period => Rank::Period,
        TimescaleRank::SubPeriod => Rank::SubPeriod,
        TimescaleRank::Epoch => Rank::Epoch,
        TimescaleRank::Age => Rank::Age,
    }
}

fn to_rank(rank: Rank) -> TimescaleRank {
    match rank {
        Rank::SuperEon => TimescaleRank::SuperEon,
        Rank::Eon => TimescaleRank::Eon,
        Rank::Era => TimescaleRank::Era,
        Rank::Period => TimescaleRank::Period,
        Rank::SubPeriod => TimescaleRank::SubPeriod,
        Rank::Epoch => TimescaleRank::Epoch,
        Rank::Age => TimescaleRank::Age,
    }
}

fn from_unit(unit: TimescaleAgeUnit) -> AgeUnit {
    match unit {
        TimescaleAgeUnit::Ma => AgeUnit::Ma,
        TimescaleAgeUnit::Ka => AgeUnit::Ka,
        TimescaleAgeUnit::Years => AgeUnit::Years,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn bundled_json() -> String {
        fs::read_to_string("../assets/timescale/ics-chart.json").expect("Failed reading asset")
    }

    #[test]
    fn test_asset_matches_segul_bundle() {
        let asset = Chart::from_json(&bundled_json()).unwrap();
        assert_eq!(asset.source.release, Chart::bundled().source.release);
    }

    #[test]
    fn test_bands_follow_tree_positions() {
        let chart = TimescaleChart::load(bundled_json(), None).unwrap();
        assert_eq!(chart.info().origin, TimescaleOrigin::Bundled);
        let ages = TimescaleAges {
            unit: TimescaleAgeUnit::Ma,
            tip_age_ma: 0.0,
            height_top: 10.0,
        };
        let rows = chart.bands(
            TimescaleThemeKind::IcsAccessible,
            vec![TimescaleRank::Epoch],
            ages,
            0.0,
            12.0,
            800.0,
            40.0,
        );
        let names: Vec<&str> = rows.iter().map(|b| b.name.as_str()).collect();
        assert_eq!(names, ["Holocene", "Pleistocene", "Pliocene", "Miocene"]);
        // The Miocene starts at the root, at position 0.
        let miocene = rows.last().unwrap();
        assert!(miocene.from_x.abs() < 1e-9);
        // The Holocene ends at the tips, at position 10.
        assert!((rows[0].to_x - 10.0).abs() < 1e-9);
    }

    #[test]
    fn test_figure_timescale() {
        let chart = TimescaleChart::load(bundled_json(), None).unwrap();
        let figure = |ranks| {
            let ages = TimescaleAges {
                unit: TimescaleAgeUnit::Ma,
                tip_age_ma: 0.0,
                height_top: 10.0,
            };
            chart
                .figure_timescale(TimescaleThemeKind::Ics, ranks, ages, 12.0, true)
                .unwrap()
        };
        let epochs = figure(vec![TimescaleRank::Epoch]);
        let names: Vec<&str> = epochs.bands.iter().map(|b| b.name.as_str()).collect();
        assert_eq!(names, ["Holocene", "Pleistocene", "Pliocene", "Miocene"]);
        assert_eq!(epochs.bands[3].old_ma, 12.0);
        // Figures keep it in their recipe.
        let json = serde_json::to_string(&epochs).unwrap();
        let read = tree_timescale(serde_json::from_str(&json).unwrap());
        assert_eq!(read, tree_timescale(epochs));
        assert!(read.is_shaded);
        // Without ranks, the figure can pick any of the main ones.
        let auto = figure(Vec::new());
        assert!(auto.bands.iter().any(|b| b.rank == TimescaleRank::Eon));
        assert!(auto.bands.iter().any(|b| b.rank == TimescaleRank::Age));
        assert_eq!(tree_timescale(auto).ranks, RankSelection::Auto);
    }

    #[test]
    fn test_import_and_clear() {
        let dir = std::env::temp_dir().join("segui-timescale-test");
        let _ = fs::remove_dir_all(&dir);
        let file = dir.join("chart.json");
        fs::create_dir_all(&dir).unwrap();
        fs::write(&file, bundled_json()).unwrap();
        let cache = dir.join("cache");
        let cache_str = cache.to_string_lossy().into_owned();
        import_timescale(file.to_string_lossy().into_owned(), cache_str.clone()).unwrap();
        assert!(cache.join(CACHE_FILE).is_file());
        assert!(validate_timescale_file(file.to_string_lossy().into_owned()).is_none());
        clear_timescale(cache_str).unwrap();
        assert!(!cache.join(CACHE_FILE).is_file());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_labels_and_rank_toggle() {
        assert_eq!(timescale_rank_label(TimescaleRank::Age), "Age (stage)");
        assert_eq!(
            timescale_unit_label(TimescaleAgeUnit::Ma),
            "Million years (Ma)"
        );
        let ranks = toggle_timescale_rank(Vec::new(), TimescaleRank::Epoch);
        assert_eq!(ranks, [TimescaleRank::Epoch]);
        let ranks = toggle_timescale_rank(ranks, TimescaleRank::Era);
        assert_eq!(ranks, [TimescaleRank::Era, TimescaleRank::Epoch]);
        let ranks = toggle_timescale_rank(ranks, TimescaleRank::Era);
        let ranks = toggle_timescale_rank(ranks, TimescaleRank::Epoch);
        assert!(ranks.is_empty());
    }
}
