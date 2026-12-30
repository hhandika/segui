//! Composed figures: trees and charts on a grid over one or more pages.
//!
//! The composer works on figure recipes (SEGUL `segul-figure` JSON). Each
//! panel names a source: a tree file with the view and figure settings
//! that draw it, or a report chart with its plotted values. Rust draws the
//! sources, lays the pages out with SEGUL, and compiles them with Typst, so
//! the preview and the export are the same pages.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

use flutter_rust_bridge::frb;
use segul_core::core::figure::export::{read_figure, FigureExport};
use segul_core::core::figure::render::{FigureCache, FigureRenderer, FileStamp};
use segul_core::core::figure::settings::{
    ChartSourceSettings, TanglegramSourceSettings, CHART_SOURCE, TANGLEGRAM_SOURCE,
};
use segul_core::core::figure::style::import_styles;
use segul_core::plot::typst::compose::{PanelBox, PT_PER_MM};
use segul_core::plot::typst::items::ImageAsset;
use segul_core::plot::typst::recipe::{
    FigureRecipe, RecipeFormat, RecipeSource, SourceStatus, IMAGE_SOURCE,
};
use segul_core::report::checksum::sha256_file;
use segul_core::report::{report_path, RunReport};

use crate::api::figure::{
    fonts, to_core_chart, ExportCancel, FigureChart, FigureFormat, ReleaseMemory,
};
use crate::api::report::current_report_context;

/// How to export a composed figure.
pub struct FigureExportOptions {
    pub format: FigureFormat,
    /// Writes archival PDF/A-2b.
    pub is_archival: bool,
    /// PNG pixels per point.
    pub png_scale: f64,
}

/// An image to place on a page.
pub struct FigureImageSource {
    /// The figure source, as JSON.
    pub source: String,
    pub width_px: f64,
    pub height_px: f64,
}

/// A panel's place on its page with its border, in points from the
/// top-left corner.
pub struct FigurePanelBox {
    /// Panel index on its page.
    pub index: u32,
    /// Panel number across pages, as labeled.
    pub number: u32,
    pub column: u32,
    pub row: u32,
    pub col_span: u32,
    pub row_span: u32,
    pub x_pt: f64,
    /// Top of the panel below its title row.
    pub y_pt: f64,
    /// Height of the title row above `y_pt`, or 0 without a title.
    pub title_height_pt: f64,
    pub width_pt: f64,
    /// Height of the panel with its title, caption, and border.
    pub height_pt: f64,
}

/// Page size and the panel boxes of one page.
pub struct FigurePageBoxes {
    pub width_pt: f64,
    pub height_pt: f64,
    pub panels: Vec<FigurePanelBox>,
}

/// Width and height of a page in millimeters.
pub struct FigurePageMm {
    pub width_mm: f64,
    pub height_mm: f64,
}

/// Whether a source file still matches its recipe.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FigureSourceStatus {
    Ok,
    /// The file differs from when the panel was made.
    Changed,
    Missing,
    /// No checksum was recorded.
    Unchecked,
}

/// Status of one source of a recipe.
pub struct FigureSourceCheck {
    pub id: String,
    pub status: FigureSourceStatus,
}

/// An empty recipe with SEGUL's default layout, as JSON.
#[frb(sync)]
pub fn new_figure_recipe() -> anyhow::Result<String> {
    FigureRecipe::default().to_json()
}

/// A chart from the report at `report_path` as a figure source in JSON.
/// `report` is the report kind, `chart` the chart name, and `sample` the
/// sample it shows, if any. `palette` names the color palette of its series.
pub fn chart_figure_source(
    report_path: Option<String>,
    report: String,
    chart: String,
    sample: Option<String>,
    palette: Option<String>,
    data: FigureChart,
) -> anyhow::Result<String> {
    let name = data.title.trim().to_string();
    let settings = ChartSourceSettings {
        report,
        chart,
        sample,
        palette,
        data: to_core_chart(data),
    };
    let path = report_path.map(PathBuf::from).unwrap_or_default();
    let mut source = RecipeSource::new(CHART_SOURCE, &path);
    if path.is_file() {
        source.sha256 = cached_sha256(&path).ok();
    }
    source.name = Some(name).filter(|n| !n.is_empty());
    source.settings = serde_json::to_value(&settings)?;
    Ok(serde_json::to_string(&source)?)
}

/// The image at `path` as a figure source, with its size. Fails when the
/// file is not a PNG, JPEG, GIF, WebP, or SVG image.
pub fn image_figure_source(path: String) -> anyhow::Result<FigureImageSource> {
    let path = Path::new(&path);
    let (width_px, height_px) = ImageAsset::read(path)?.size_px()?;
    let mut source = RecipeSource::new(IMAGE_SOURCE, path);
    source.sha256 = cached_sha256(path).ok();
    source.name = path.file_name().map(|n| n.to_string_lossy().into_owned());
    Ok(FigureImageSource {
        source: serde_json::to_string(&source)?,
        width_px,
        height_px,
    })
}

/// Size of every page of `recipe`, with fit pages as large as their panels
/// need. Reads the sources of fit pages, so it may take a moment.
pub fn figure_page_sizes(
    recipe: String,
    recipe_dir: Option<String>,
) -> anyhow::Result<Vec<FigurePageMm>> {
    let recipe = FigureRecipe::from_json(&recipe)?;
    let fitted = renderer(recipe_dir.as_deref().map(Path::new)).fit_pages(&recipe)?;
    Ok(fitted
        .pages
        .iter()
        .map(|page| {
            let (width_pt, height_pt) = fitted.layout.for_page(&page.style).page_size_pt();
            FigurePageMm {
                width_mm: width_pt / PT_PER_MM,
                height_mm: height_pt / PT_PER_MM,
            }
        })
        .collect())
}

/// Page sizes and panel boxes of `recipe`, page by page. Fit pages need
/// their size from [`figure_page_sizes`] first.
#[frb(sync)]
pub fn figure_recipe_boxes(recipe: String) -> anyhow::Result<Vec<FigurePageBoxes>> {
    let recipe = FigureRecipe::from_json(&recipe)?;
    Ok(recipe
        .panel_boxes()?
        .into_iter()
        .zip(&recipe.pages)
        .map(|(boxes, page)| {
            let (width_pt, height_pt) = recipe.layout.for_page(&page.style).page_size_pt();
            FigurePageBoxes {
                width_pt,
                height_pt,
                panels: boxes.iter().map(to_bridge_box).collect(),
            }
        })
        .collect())
}

/// Renders every page of `recipe` as PNG for the preview. Relative source
/// paths are read from `recipe_dir`. `scale` is pixels per CSS pixel.
pub fn render_figure_preview(
    recipe: String,
    recipe_dir: Option<String>,
    scale: f64,
) -> anyhow::Result<Vec<Vec<u8>>> {
    let _release = ReleaseMemory;
    let recipe = FigureRecipe::from_json(&recipe)?;
    let composition = renderer(recipe_dir.as_deref().map(Path::new)).compose(&recipe)?;
    composition.render_png_pages(fonts(), scale.clamp(0.1, 8.0) as f32)
}

/// Exports `recipe` to `path` with a report beside it, as
/// `<name>_report.json`, that draws it again. Returns the files written,
/// the report last. With `export_id`,
/// [`crate::api::figure::cancel_figure_export`] stops it.
pub fn export_figure(
    recipe: String,
    recipe_dir: Option<String>,
    path: String,
    options: FigureExportOptions,
    export_id: Option<u32>,
) -> anyhow::Result<Vec<String>> {
    let _release = ReleaseMemory;
    let cancel = ExportCancel::new(export_id);
    let mut recipe = FigureRecipe::from_json(&recipe)?;
    if let Some(dir) = &recipe_dir {
        recipe.absolutize_paths(Path::new(dir));
    }
    recipe.export.format = recipe_format(options.format);
    recipe.export.archival = options.is_archival && options.format == FigureFormat::Pdf;
    recipe.export.png_scale = options.png_scale;
    stamp(&mut recipe);
    let written = FigureExport::new(&recipe, fonts())
        .with_renderer(renderer(None))
        .with_report_context(current_report_context())
        .write_unless(Path::new(&path), || cancel.check())?;
    Ok(written
        .files
        .into_iter()
        .chain([written.report.path])
        .map(|p| p.to_string_lossy().into_owned())
        .collect())
}

/// `recipe` with the page and panel styles of the figure at `path`, a
/// report or a saved figure. Data, titles, and the grid stay.
pub fn import_figure_styles(recipe: String, path: String) -> anyhow::Result<String> {
    let recipe = FigureRecipe::from_json(&recipe)?;
    let donor = read_figure(Path::new(&path))?;
    import_styles(&recipe, &donor).to_json()
}

/// Whether the file at `path` is a run report, not a saved figure.
pub fn is_figure_report(path: String) -> bool {
    RunReport::from_path(Path::new(&path)).is_ok()
}

/// Reads the figure in the saved figure or report at `path` as JSON, with
/// source paths made absolute.
pub fn read_figure_recipe(path: String) -> anyhow::Result<String> {
    read_figure(Path::new(&path))?.to_json()
}

/// Writes `recipe` to `path`, with sources inside its folder stored
/// relative to it.
pub fn write_figure_recipe(path: String, recipe: String) -> anyhow::Result<()> {
    let mut recipe = FigureRecipe::from_json(&recipe)?;
    stamp(&mut recipe);
    recipe.write(Path::new(&path))
}

/// Whether each source of `recipe` still matches its file.
pub fn check_figure_sources(
    recipe: String,
    recipe_dir: Option<String>,
) -> anyhow::Result<Vec<FigureSourceCheck>> {
    let recipe = FigureRecipe::from_json(&recipe)?;
    let dir = recipe_dir.as_deref().map(Path::new);
    Ok(recipe
        .check_sources(dir, cached_sha256)
        .into_iter()
        .map(|(id, status)| {
            // A tanglegram also reads its right tree.
            let status = match recipe.sources.get(&id) {
                Some(source) if source.kind == TANGLEGRAM_SOURCE => {
                    worse_status(status, right_tree_status(source, dir))
                }
                _ => status,
            };
            FigureSourceCheck {
                id,
                status: match status {
                    SourceStatus::Ok => FigureSourceStatus::Ok,
                    SourceStatus::Changed => FigureSourceStatus::Changed,
                    SourceStatus::Missing => FigureSourceStatus::Missing,
                    SourceStatus::Unchecked => FigureSourceStatus::Unchecked,
                },
            }
        })
        .collect())
}

// Status of the right tree file of a tanglegram source.
fn right_tree_status(source: &RecipeSource, dir: Option<&Path>) -> SourceStatus {
    let Ok(settings) = TanglegramSourceSettings::of(source) else {
        return SourceStatus::Missing;
    };
    let left = match dir {
        Some(dir) if source.path.is_relative() => dir.join(&source.path),
        _ => source.path.clone(),
    };
    let path = settings.right_path(&left);
    if !path.is_file() {
        return SourceStatus::Missing;
    }
    match (&settings.right_sha256, cached_sha256(&path)) {
        (None, _) => SourceStatus::Unchecked,
        (Some(want), Ok(got)) if want.eq_ignore_ascii_case(&got) => SourceStatus::Ok,
        (Some(_), Ok(_)) => SourceStatus::Changed,
        (Some(_), Err(_)) => SourceStatus::Missing,
    }
}

// The status that needs more attention of two.
fn worse_status(a: SourceStatus, b: SourceStatus) -> SourceStatus {
    let rank = |s: SourceStatus| match s {
        SourceStatus::Ok => 0,
        SourceStatus::Unchecked => 1,
        SourceStatus::Changed => 2,
        SourceStatus::Missing => 3,
    };
    if rank(b) > rank(a) {
        b
    } else {
        a
    }
}

/// The SHA-256 of the file at `path`.
pub fn figure_file_sha256(path: String) -> anyhow::Result<String> {
    cached_sha256(Path::new(&path))
}

/// The report written beside an export at `output`.
#[frb(sync)]
pub fn figure_report_path(output: String) -> String {
    let output = Path::new(&output);
    let name = output.file_stem().map(|s| s.to_string_lossy());
    let dir = output.parent().unwrap_or(Path::new(""));
    report_path(dir, name.as_deref())
        .to_string_lossy()
        .into_owned()
}

/// The SHA-256 of the file at `path`, remembered while its size and time
/// of change stay the same, so checking large tree files again is quick.
pub(crate) fn cached_sha256(path: &Path) -> anyhow::Result<String> {
    static CACHE: OnceLock<Mutex<HashMap<PathBuf, (FileStamp, String)>>> = OnceLock::new();
    let cache = CACHE.get_or_init(|| Mutex::new(HashMap::new()));
    let stamp = FileStamp::of(path)?;
    if let Some((known, sha)) = cache.lock().ok().and_then(|c| c.get(path).cloned()) {
        if known == stamp {
            return Ok(sha);
        }
    }
    let sha = sha256_file(path)?;
    if let Ok(mut cache) = cache.lock() {
        cache.insert(path.to_path_buf(), (stamp, sha.clone()));
    }
    Ok(sha)
}

fn stamp(recipe: &mut FigureRecipe) {
    recipe.created = Some(chrono::Utc::now().to_rfc3339());
}

// Draws figures whose relative paths start at `dir`. Trees and images stay
// in memory, so edits do not read them again.
fn renderer(dir: Option<&Path>) -> FigureRenderer<'_> {
    static CACHE: OnceLock<FigureCache> = OnceLock::new();
    FigureRenderer::new()
        .with_recipe_dir(dir)
        .with_cache(CACHE.get_or_init(FigureCache::new))
}

fn to_bridge_box(b: &PanelBox) -> FigurePanelBox {
    let to_u32 = |v: usize| u32::try_from(v).unwrap_or(u32::MAX);
    FigurePanelBox {
        index: to_u32(b.index),
        number: to_u32(b.number),
        column: to_u32(b.column),
        row: to_u32(b.row),
        col_span: to_u32(b.col_span),
        row_span: to_u32(b.row_span),
        x_pt: b.x_pt - b.inset_pt,
        y_pt: b.y_pt - b.inset_pt,
        title_height_pt: b.title_height_pt,
        width_pt: b.width_pt + 2.0 * b.inset_pt,
        height_pt: b.cell_height_pt,
    }
}

fn recipe_format(format: FigureFormat) -> RecipeFormat {
    match format {
        FigureFormat::Pdf => RecipeFormat::Pdf,
        FigureFormat::Svg => RecipeFormat::Svg,
        FigureFormat::Png => RecipeFormat::Png,
        FigureFormat::Typst => RecipeFormat::Typst,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::figure::{
        FigureChartKind, FigureSeries, TreeFigureAxis, TreeFigureScaleBarAlign, TreeFigureSettings,
    };
    use crate::api::timescale::{
        TimescaleAgeUnit, TimescaleAges, TimescaleChart, TimescaleThemeKind,
    };
    use crate::api::tree_view::{TreeFigureRows, TreeHandle, TreeLayoutScale};
    use segul_core::core::figure::settings::TreeSourceSettings;
    use segul_core::core::figure::tree::{tree_style, FigureTree};
    use segul_core::core::tree::figure::TreeFigure;
    use segul_core::plot::typst::compose::PanelSlot;
    use segul_core::plot::typst::recipe::{RecipePage, RecipePanel};

    fn temp_dir(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("segui-{name}-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn chart() -> FigureChart {
        FigureChart {
            kind: FigureChartKind::Bar,
            title: "Sites".to_string(),
            x_label: "Type".to_string(),
            y_label: "Count".to_string(),
            categories: vec!["A".to_string(), "B".to_string()],
            series: vec![FigureSeries {
                name: "Sites".to_string(),
                x: Vec::new(),
                y: vec![1.0, 2.0],
                lower: None,
                upper: None,
                color: 0xFF1B9E77,
                dashed: false,
            }],
            y_min: None,
            y_max: None,
            zones: Vec::new(),
        }
    }

    #[test]
    fn test_chart_source_colors() {
        let mut data = chart();
        data.zones.push(crate::api::figure::FigureZone {
            from: 0.0,
            to: 1.0,
            color: 0x40E7298A,
        });
        let palette = Some("dark2".to_string());
        let json = chart_figure_source(None, "r".into(), "c".into(), None, palette, data).unwrap();
        let source: RecipeSource = serde_json::from_str(&json).unwrap();
        let at = |pointer: &str| source.settings.pointer(pointer).unwrap().clone();
        assert_eq!(at("/palette"), "dark2");
        assert_eq!(at("/data/series/0/color"), "#1B9E77");
        assert_eq!(at("/data/zones/0/color"), "#E7298A40");
    }

    // Bands have no line of their own, so their y values are NaN.
    #[test]
    fn test_band_chart_draws() {
        let mut data = chart();
        data.kind = FigureChartKind::Line;
        data.categories.clear();
        data.series[0].x = vec![1.0, 2.0];
        data.series[0].y = vec![f64::NAN, f64::NAN];
        data.series[0].lower = Some(vec![1.0, 2.0]);
        data.series[0].upper = Some(vec![2.0, 3.0]);
        let json = chart_figure_source(None, "r".into(), "c".into(), None, None, data).unwrap();
        let source: RecipeSource = serde_json::from_str(&json).unwrap();
        assert!(source.settings.get("palette").is_none());
        segul_core::core::figure::chart::chart_panel(&source).unwrap();
    }

    #[test]
    fn test_dated_tree_draws_timescale() {
        let json = std::fs::read_to_string("../assets/timescale/ics-chart.json").unwrap();
        let chart = TimescaleChart::load(json, None).unwrap();
        let ages = TimescaleAges {
            unit: TimescaleAgeUnit::Ma,
            tip_age_ma: 0.0,
            height_top: 3.6,
        };
        let timescale =
            chart.figure_timescale(TimescaleThemeKind::IcsAccessible, vec![], ages, 3.6, true);
        let settings = TreeFigureSettings {
            axis: TreeFigureAxis::Ruler,
            timescale,
            ..tree_settings()
        };
        let rows = TreeFigureRows {
            scale: TreeLayoutScale::Heights,
            layers: Vec::new(),
            color: None,
            bar_layer: Some(3),
            decimals: None,
        };
        let path = PathBuf::from("src/tests/trees/time_tree.nwk");
        let handle = TreeHandle::open(path.to_string_lossy().into_owned(), 0).unwrap();
        let source = handle.figure_source(rows, settings, None).unwrap();
        let source: RecipeSource = serde_json::from_str(&source).unwrap();
        // As a composer panel draws it.
        let read = TreeSourceSettings::of(&source).unwrap();
        let scene = FigureTree::open(&path, &read)
            .and_then(|tree| tree.scene(&read))
            .unwrap();
        let theme = segul_core::color::Theme::Light;
        let style = tree_style(read.figure, theme, Some(300.0)).unwrap();
        let typst = TreeFigure::new(&scene, &style).to_typst();
        assert!(typst.contains("\"Pliocene\""));
    }

    fn tree_settings() -> TreeFigureSettings {
        TreeFigureSettings {
            title: None,
            row_height: 20.0,
            branch_width: 1.5,
            tip_font_size: 12.0,
            show_tip_names: true,
            bold_tips: false,
            align_tips: false,
            show_node_labels: true,
            axis: TreeFigureAxis::ScaleBar,
            grid: false,
            scale_bar_length: None,
            scale_bar_align: TreeFigureScaleBarAlign::default(),
            axis_unit: String::new(),
            axis_label: None,
            axis_decimals: None,
            colormap: None,
            bar_color: None,
            bar_opacity: 0.3,
            bar_thickness: 0.4,
            legend: None,
            timescale: None,
            open_angle: None,
        }
    }

    fn recipe(dir: &Path) -> String {
        let tree_path = dir.join("tree.nwk");
        std::fs::write(&tree_path, "((A:1,B:2)95:1,(C:1,D:3)60:1);").unwrap();
        let mut handle = TreeHandle::open(tree_path.to_string_lossy().into_owned(), 0).unwrap();
        handle.ladderize(crate::api::tree_view::TreeLadder::LargerFirst);
        let rows = TreeFigureRows {
            scale: TreeLayoutScale::Lengths,
            layers: Vec::new(),
            color: None,
            bar_layer: None,
            decimals: None,
        };
        let tree = handle.figure_source(rows, tree_settings(), None).unwrap();
        let palette = Some("dark2".to_string());
        let chart = chart_figure_source(
            None,
            "read-summary".into(),
            "sites".into(),
            None,
            palette,
            chart(),
        )
        .unwrap();
        let mut recipe = FigureRecipe::default();
        recipe
            .sources
            .insert("tree-1".into(), serde_json::from_str(&tree).unwrap());
        recipe
            .sources
            .insert("chart-1".into(), serde_json::from_str(&chart).unwrap());
        let mut tree_panel = RecipePanel::new("tree-1");
        tree_panel.slot = PanelSlot {
            col_span: 1,
            row_span: 2,
            caption: Some("Tree".into()),
            ..PanelSlot::default()
        };
        recipe.pages.push(RecipePage::new(
            2,
            2,
            vec![tree_panel, RecipePanel::new("chart-1")],
        ));
        recipe
            .pages
            .push(RecipePage::new(1, 1, vec![RecipePanel::new("chart-1")]));
        recipe.to_json().unwrap()
    }

    #[test]
    fn test_boxes() {
        let dir = temp_dir("boxes");
        let pages = figure_recipe_boxes(recipe(&dir)).unwrap();
        assert_eq!(pages.len(), 2);
        assert_eq!(pages[0].panels[0].row_span, 2);
        assert_eq!(pages[1].panels[0].number, 2);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn test_fit_pages() {
        use segul_core::plot::typst::compose::PageSize;

        let dir = temp_dir("fit");
        let mut recipe = FigureRecipe::from_json(&recipe(&dir)).unwrap();
        recipe.layout.page = PageSize::Fit;
        let sizes = figure_page_sizes(recipe.to_json().unwrap(), None).unwrap();
        assert_eq!(sizes.len(), 2);
        // The chart alone fills page two inside its margins.
        let margins = 2.0 * recipe.layout.margin_mm.left;
        assert!((sizes[1].width_mm - margins - 720.0 / PT_PER_MM).abs() < 0.1);
        assert!((sizes[1].height_mm - margins - 450.0 / PT_PER_MM).abs() < 0.1);
        // The drawn pages have these sizes, and nothing shrinks.
        let typst = renderer(None).compose(&recipe).unwrap().to_typst().unwrap();
        assert!(typst.contains("scale(x: 100"));
        if !fonts().is_empty() {
            let json = recipe.to_json().unwrap();
            let png = render_figure_preview(json, None, 1.0).unwrap().remove(1);
            let width = u32::from_be_bytes(png[16..20].try_into().unwrap());
            let expected = sizes[1].width_mm * 96.0 / 25.4;
            assert!((f64::from(width) - expected).abs() < 2.0);
        }
        // Without its file, a tree has no size.
        std::fs::remove_dir_all(&dir).unwrap();
        recipe.sources.get_mut("tree-1").unwrap().sha256 = None;
        assert!(figure_page_sizes(recipe.to_json().unwrap(), None).is_err());
    }

    #[test]
    fn test_sources_and_export() {
        let dir = temp_dir("compose");
        let recipe = recipe(&dir);
        let checks = check_figure_sources(recipe.clone(), None).unwrap();
        let tree = checks.iter().find(|c| c.id == "tree-1").unwrap();
        assert_eq!(tree.status, FigureSourceStatus::Ok);
        let out = dir.join("figure.typ").to_string_lossy().into_owned();
        let options = FigureExportOptions {
            format: FigureFormat::Typst,
            is_archival: false,
            png_scale: 2.0,
        };
        let written = export_figure(recipe, None, out, options, None).unwrap();
        assert_eq!(written.len(), 2);
        let typ = std::fs::read_to_string(&written[0]).unwrap();
        assert_eq!(typ.matches("#page(fill:").count(), 2);
        assert!(typ.contains("\"Tree\""));
        // The report beside the figure reads back with the tree beside it.
        let back = read_figure_recipe(written[1].clone()).unwrap();
        let back = FigureRecipe::from_json(&back).unwrap();
        assert_eq!(back.sources["tree-1"].path, dir.join("tree.nwk"));
        if !fonts().is_empty() {
            let back = serde_json::to_string(&back).unwrap();
            let pages = render_figure_preview(back, None, 0.5).unwrap();
            assert_eq!(pages.len(), 2);
        }
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn test_reports_and_styles() {
        let dir = temp_dir("report");
        let recipe = recipe(&dir);
        let mut styled = FigureRecipe::from_json(&recipe).unwrap();
        styled.layout.margin_mm = 3.0.into();
        styled.layout.title = Some("Other".to_string());
        let out = dir.join("figure.typ").to_string_lossy().into_owned();
        let options = FigureExportOptions {
            format: FigureFormat::Typst,
            is_archival: false,
            png_scale: 2.0,
        };
        let written =
            export_figure(styled.to_json().unwrap(), None, out.clone(), options, None).unwrap();
        let report = written.last().unwrap().clone();
        assert_eq!(report, figure_report_path(out));
        assert!(report.ends_with("figure_report.json"));
        assert!(is_figure_report(report.clone()));
        let saved = dir.join("saved.segul-figure.json");
        let saved = saved.to_string_lossy().into_owned();
        write_figure_recipe(saved.clone(), styled.to_json().unwrap()).unwrap();
        assert!(!is_figure_report(saved.clone()));
        for path in [report, saved] {
            let read = import_figure_styles(recipe.clone(), path).unwrap();
            let read = FigureRecipe::from_json(&read).unwrap();
            assert_eq!(read.layout.margin_mm, 3.0.into());
            assert_eq!(read.layout.title, None);
        }
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn test_images_and_borders() {
        use segul_core::plot::typst::compose::PanelBorder;
        use segul_core::plot::typst::items::{ImageItem, PageItem};

        let dir = temp_dir("images");
        let path = dir.join("map.svg");
        let svg = r#"<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"/>"#;
        std::fs::write(&path, svg).unwrap();
        let image = image_figure_source(path.to_string_lossy().into_owned()).unwrap();
        assert_eq!((image.width_px, image.height_px), (40.0, 20.0));
        assert!(image_figure_source(dir.to_string_lossy().into_owned()).is_err());

        let plain = recipe(&dir);
        let mut framed = FigureRecipe::from_json(&plain).unwrap();
        framed.sources.insert(
            "image-1".into(),
            serde_json::from_str(&image.source).unwrap(),
        );
        framed.pages[0].items = vec![PageItem::Image(ImageItem {
            source: "image-1".into(),
            ..ImageItem::default()
        })];
        framed.pages[0].panels[0].slot.border = Some(PanelBorder::default());
        let framed = framed.to_json().unwrap();
        // The outline stays on the outer edge of the border.
        let outer = |json: &str| {
            let page = figure_recipe_boxes(json.to_string()).unwrap().remove(0);
            let b = &page.panels[0];
            let top = b.y_pt - b.title_height_pt;
            [b.x_pt, top, b.width_pt, b.height_pt].map(|v| (v * 100.0).round())
        };
        assert_eq!(outer(&plain), outer(&framed));
        let out = dir.join("figure.typ").to_string_lossy().into_owned();
        let options = FigureExportOptions {
            format: FigureFormat::Typst,
            is_archival: false,
            png_scale: 2.0,
        };
        let written = export_figure(framed.clone(), None, out, options, None).unwrap();
        // The source, its image, and the report.
        assert_eq!(written.len(), 3);
        assert!(Path::new(&written[1]).is_file());
        std::fs::remove_file(&path).unwrap();
        let framed = FigureRecipe::from_json(&framed).unwrap();
        assert!(renderer(None).compose(&framed).is_err());
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn test_tanglegram_panel() {
        use crate::api::tree_compare::{compare_trees, TreeCompareOptions, TreeLinkPaint};

        let dir = temp_dir("tangle-panel");
        let left_path = dir.join("left.nwk");
        let right_path = dir.join("right.nwk");
        std::fs::write(&left_path, "((A:1,B:2):1,(C:1,D:3):1);").unwrap();
        std::fs::write(&right_path, "((A:1,C:2):1,(B:1,D:3):1);").unwrap();
        let open = |path: &Path| TreeHandle::open(path.to_string_lossy().into_owned(), 0).unwrap();
        let (mut left, mut right) = (open(&left_path), open(&right_path));
        let options = TreeCompareOptions {
            association_path: None,
            untangle: true,
        };
        let data = compare_trees(&mut left, &mut right, options).unwrap();
        let links: Vec<TreeLinkPaint> = data
            .links
            .iter()
            .map(|l| TreeLinkPaint {
                left: l.left,
                right: l.right,
                color: Some(0xFFD95F02),
                width: None,
            })
            .collect();
        let rows = || TreeFigureRows {
            scale: TreeLayoutScale::Lengths,
            layers: Vec::new(),
            color: None,
            bar_layer: None,
            decimals: None,
        };
        let json = crate::api::tree_compare::tanglegram_figure_source(
            &left,
            &right,
            rows(),
            rows(),
            links,
            tree_settings(),
            TreeCompareOptions {
                association_path: Some("links.csv".to_string()),
                untangle: false,
            },
        )
        .unwrap();
        let source: RecipeSource = serde_json::from_str(&json).unwrap();
        assert_eq!(source.kind, TANGLEGRAM_SOURCE);
        assert_eq!(source.name.as_deref(), Some("left.nwk · right.nwk"));
        // The right tree sits beside the left one.
        assert_eq!(source.settings["right_path"], "right.nwk");
        // Kept to compare the trees again; older sources lack both.
        assert_eq!(source.settings["association_path"], "links.csv");
        assert_eq!(source.settings["untangle"], false);
        let mut older = source.settings.clone();
        let fields = older.as_object_mut().unwrap();
        fields.remove("association_path");
        fields.remove("untangle");
        let older: TanglegramSourceSettings = serde_json::from_value(older).unwrap();
        assert!(older.association_path.is_none() && older.untangle);
        let mut recipe = FigureRecipe::default();
        recipe.sources.insert("tangle-1".into(), source);
        recipe
            .pages
            .push(RecipePage::new(1, 1, vec![RecipePanel::new("tangle-1")]));
        let recipe = recipe.to_json().unwrap();
        let checks = check_figure_sources(recipe.clone(), None).unwrap();
        assert_eq!(checks[0].status, FigureSourceStatus::Ok);

        let out = dir.join("figure.typ").to_string_lossy().into_owned();
        let options = FigureExportOptions {
            format: FigureFormat::Typst,
            is_archival: false,
            png_scale: 2.0,
        };
        let written = export_figure(recipe.clone(), None, out, options, None).unwrap();
        let typ = std::fs::read_to_string(&written[0]).unwrap();
        assert_eq!(typ.matches("curve(").count(), 4);
        assert!(typ.contains("scale(x: -100%)"));

        // A changed right tree flags the panel.
        std::fs::write(&right_path, "((A:1,D:2):1,(B:1,C:3):10);").unwrap();
        let checks = check_figure_sources(recipe.clone(), None).unwrap();
        assert_eq!(checks[0].status, FigureSourceStatus::Changed);
        std::fs::remove_file(&right_path).unwrap();
        let checks = check_figure_sources(recipe, None).unwrap();
        assert_eq!(checks[0].status, FigureSourceStatus::Missing);
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
