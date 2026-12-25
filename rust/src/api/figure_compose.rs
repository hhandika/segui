//! Composed figures: trees and charts on a grid over one or more pages.
//!
//! The composer works on figure recipes (SEGUL `segul-figure` JSON). Each
//! panel names a source: a tree file with the view and figure settings
//! that draw it, or a report chart with its plotted values. Rust draws the
//! sources, lays the pages out with SEGUL, and compiles them with Typst, so
//! the preview and the export are the same pages.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::SystemTime;

use anyhow::{bail, Context};
use flutter_rust_bridge::frb;
use segul_core::core::tree::figure::{TreeFigure, TreeFigureStyle, TreeLegendCorner, TreeScene};
use segul_core::core::tree::tanglegram::{TanglegramFigure, TanglegramScene, TanglegramStyle};
use segul_core::plot::spec::{LegendPosition, PlotFormat, PlotSpec};
use segul_core::plot::typst::compose::{Composition, PanelBox, PanelContent, PT_PER_MM};
use segul_core::plot::typst::items::ImageAsset;
use segul_core::plot::typst::recipe::{
    FigureRecipe, RecipeFormat, RecipeSource, SourceStatus, IMAGE_SOURCE, RECIPE_EXTENSION,
};
use segul_core::plot::typst::TypstPdfStandard;
use segul_core::report::checksum::sha256_file;
use serde::{Deserialize, Serialize};

use crate::api::figure::{
    chart_spec, fonts, tanglegram_style, tree_style_for, ExportCancel, FigureChart, FigureFormat,
    ReleaseMemory,
};
use crate::api::tree_compare::{TanglegramSourceSettings, TANGLEGRAM_SOURCE};
use crate::api::tree_view::{TreeHandle, TreeSourceSettings};

/// Tree scenes kept for the preview, so edits do not read files again.
const SCENE_CACHE_SIZE: usize = 16;
/// Most rows the kept scenes hold together, about 1 GB: a scene takes about
/// 200 bytes a row. The newest scene is always kept.
const SCENE_CACHE_ROWS: usize = 4_000_000;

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

/// Settings of a chart source: the report it shows and its values.
#[derive(Debug, Clone, Serialize, Deserialize)]
struct ChartSourceSettings {
    /// Report kind, such as `read-summary`.
    report: String,
    /// Chart name within the report.
    chart: String,
    /// Sample or file the chart shows, when the report has several.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    sample: Option<String>,
    data: FigureChart,
}

/// What a panel changes in how its source draws, kept in the source's
/// settings under `overrides`: text in place of the source's, where empty
/// text draws none, and where the legend sits. Unset fields keep the
/// source's.
#[frb(ignore)]
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
struct PanelOverrides {
    title: Option<String>,
    /// Chart x axis or tree axis title.
    x_label: Option<String>,
    /// Chart y axis title.
    y_label: Option<String>,
    legend: Option<LegendPosition>,
}

impl PanelOverrides {
    /// The overrides of `source`; none when unset or unreadable.
    fn of(source: &RecipeSource) -> Self {
        source
            .settings
            .get("overrides")
            .and_then(|v| serde_json::from_value(v.clone()).ok())
            .unwrap_or_default()
    }

    fn apply_to_chart(&self, spec: &mut PlotSpec) {
        if let Some(title) = &self.title {
            spec.title = title.trim().to_string();
        }
        if let Some(label) = &self.x_label {
            spec.x_axis.label = label.trim().to_string();
        }
        if let Some(label) = &self.y_label {
            spec.y_axis.label = label.trim().to_string();
        }
        if let Some(legend) = self.legend {
            spec.legend = legend;
        }
    }

    fn apply_to_tree(&self, style: &mut TreeFigureStyle) {
        let text = |t: &String| Some(t.trim().to_string()).filter(|t| !t.is_empty());
        if let Some(title) = &self.title {
            style.title = text(title);
        }
        if let Some(label) = &self.x_label {
            style.axis_label = text(label);
        }
        match self.legend {
            Some(LegendPosition::Hidden) => style.legend = None,
            Some(position) => {
                if let Some(legend) = style.legend.as_mut() {
                    legend.corner = tree_legend_corner(position);
                }
            }
            None => {}
        }
    }
}

fn tree_legend_corner(position: LegendPosition) -> TreeLegendCorner {
    match position {
        LegendPosition::TopLeft => TreeLegendCorner::TopLeft,
        LegendPosition::BottomLeft => TreeLegendCorner::BottomLeft,
        LegendPosition::BottomRight => TreeLegendCorner::BottomRight,
        LegendPosition::TopRight | LegendPosition::Hidden => TreeLegendCorner::TopRight,
    }
}

/// An empty recipe with SEGUL's default layout, as JSON.
#[frb(sync)]
pub fn new_figure_recipe() -> anyhow::Result<String> {
    FigureRecipe::default().to_json()
}

/// A chart from the report at `report_path` as a figure source in JSON.
/// `report` is the report kind, `chart` the chart name, and `sample` the
/// sample it shows, if any.
pub fn chart_figure_source(
    report_path: Option<String>,
    report: String,
    chart: String,
    sample: Option<String>,
    data: FigureChart,
) -> anyhow::Result<String> {
    let name = data.title.trim().to_string();
    let settings = ChartSourceSettings {
        report,
        chart,
        sample,
        data,
    };
    let path = report_path.map(PathBuf::from).unwrap_or_default();
    let mut source = RecipeSource::new("chart", &path);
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
    let fitted = fit_pages(&recipe, recipe_dir.as_deref().map(Path::new))?;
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
    let composition = compose(&recipe, recipe_dir.as_deref().map(Path::new))?;
    composition.render_png_pages(fonts(), scale.clamp(0.1, 8.0) as f32)
}

/// Exports `recipe` to `path` and writes its recipe beside it, as
/// `<name>.segul-figure.json`. Returns the files written. With `export_id`,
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
    let dir = recipe_dir.as_deref().map(Path::new);
    if let Some(dir) = dir {
        recipe.absolutize_paths(dir);
    }
    let composition = compose(&recipe, None)?;
    cancel.check()?;
    let pdf_standard = if options.is_archival && options.format == FigureFormat::Pdf {
        TypstPdfStandard::PdfA2b
    } else {
        TypstPdfStandard::Default
    };
    let output = Path::new(&path);
    let mut written = composition.render(
        output,
        &plot_format(options.format),
        fonts(),
        pdf_standard,
        options.png_scale.clamp(0.5, 8.0) as f32,
    )?;
    // Compiling cannot stop midway, so a cancelled export removes what it
    // wrote.
    if let Err(e) = cancel.check() {
        for page in &written {
            let _ = std::fs::remove_file(page);
        }
        return Err(e);
    }
    recipe.export.format = recipe_format(options.format);
    recipe.export.archival = pdf_standard == TypstPdfStandard::PdfA2b;
    recipe.export.png_scale = options.png_scale;
    let recipe_path = recipe_path_for(output);
    stamp(&mut recipe);
    recipe.write(&recipe_path)?;
    written.push(recipe_path);
    Ok(written
        .into_iter()
        .map(|p| p.to_string_lossy().into_owned())
        .collect())
}

/// Reads the recipe at `path` as JSON, with source paths made absolute.
pub fn read_figure_recipe(path: String) -> anyhow::Result<String> {
    let path = Path::new(&path);
    let mut recipe = FigureRecipe::read(path)?;
    if let Some(dir) = path.parent() {
        recipe.absolutize_paths(dir);
    }
    recipe.to_json()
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
    let Ok(settings) = serde_json::from_value::<TanglegramSourceSettings>(source.settings.clone())
    else {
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

/// The recipe file written beside an export at `output`.
#[frb(sync)]
pub fn figure_recipe_path(output: String) -> String {
    recipe_path_for(Path::new(&output))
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

/// Size and time of last change of a file.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct FileStamp {
    len: u64,
    modified: Option<SystemTime>,
}

impl FileStamp {
    fn of(path: &Path) -> anyhow::Result<Self> {
        let meta = std::fs::metadata(path)
            .with_context(|| format!("Failed reading {}", path.display()))?;
        Ok(Self {
            len: meta.len(),
            modified: meta.modified().ok(),
        })
    }
}

fn recipe_path_for(output: &Path) -> PathBuf {
    let stem = output
        .file_stem()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_else(|| "figure".to_string());
    output.with_file_name(format!("{stem}.{RECIPE_EXTENSION}"))
}

fn stamp(recipe: &mut FigureRecipe) {
    recipe.created = Some(chrono::Utc::now().to_rfc3339());
}

fn compose(recipe: &FigureRecipe, dir: Option<&Path>) -> anyhow::Result<Composition> {
    let fitted = fit_pages(recipe, dir)?;
    let composition = fitted.to_composition(|_, source, b| {
        // Trees take the theme and background of their own page.
        let (theme, background) = recipe.pages.get(b.page).map_or(
            (recipe.layout.theme, recipe.layout.background),
            |page| {
                let layout = recipe.layout.for_page(&page.style);
                (layout.theme, layout.background)
            },
        );
        let path = resolved_path(source, dir);
        // Trees on a fit page keep the width the page was sized for.
        let width_pt = (!recipe.is_fit_page(b.page)).then_some(b.width_pt);
        match source.kind.as_str() {
            "tree" => {
                let (scene, style) = tree_panel(source, &path, theme, width_pt)?;
                draw_tree(&scene, style, b, background)
            }
            TANGLEGRAM_SOURCE => {
                let (scene, style) = tanglegram_panel(source, &path, theme, width_pt)?;
                draw_tanglegram(&scene, style, b, background)
            }
            "chart" => draw_chart(source),
            other => bail!("Unknown figure source {other}"),
        }
    })?;
    let images = recipe_images(recipe, dir)?;
    Ok(images
        .into_iter()
        .fold(composition, |c, (id, image)| c.with_image(id, image)))
}

fn resolved_path(source: &RecipeSource, dir: Option<&Path>) -> PathBuf {
    match dir {
        Some(dir) if source.path.is_relative() => dir.join(&source.path),
        _ => source.path.clone(),
    }
}

// `recipe` with fit pages sized to their panels.
fn fit_pages(recipe: &FigureRecipe, dir: Option<&Path>) -> anyhow::Result<FigureRecipe> {
    // The theme changes colors only, never the size.
    let theme = recipe.layout.theme;
    recipe.fit_pages(|_, source| {
        let path = resolved_path(source, dir);
        match source.kind.as_str() {
            "tree" => {
                let (scene, style) = tree_panel(source, &path, theme, None)?;
                Ok(TreeFigure::new(&scene, &style).size_pt())
            }
            TANGLEGRAM_SOURCE => {
                let (scene, style) = tanglegram_panel(source, &path, theme, None)?;
                Ok(TanglegramFigure::new(&scene, &style).size_pt())
            }
            "chart" => Ok(draw_chart(source)?.natural_size_pt()),
            other => bail!("Unknown figure source {other}"),
        }
    })
}

// Images of the recipe by source id. Those of the last recipe stay in
// memory while their files stay the same, so edits do not read them again.
fn recipe_images(
    recipe: &FigureRecipe,
    dir: Option<&Path>,
) -> anyhow::Result<Vec<(String, ImageAsset)>> {
    static CACHE: OnceLock<Mutex<HashMap<PathBuf, (FileStamp, ImageAsset)>>> = OnceLock::new();
    let cache = CACHE.get_or_init(|| Mutex::new(HashMap::new()));
    let mut kept = HashMap::new();
    let mut images = Vec::new();
    for id in recipe.image_sources().into_keys() {
        let Some(path) = recipe.source_path(id, dir) else {
            continue;
        };
        let stamp = FileStamp::of(&path)?;
        let known = cache
            .lock()
            .ok()
            .and_then(|c| c.get(&path).cloned())
            .filter(|(known, _)| *known == stamp);
        let image = match known {
            Some((_, image)) => image,
            None => ImageAsset::read(&path)?,
        };
        kept.insert(path, (stamp, image.clone()));
        images.push((id.to_string(), image));
    }
    if let Ok(mut cache) = cache.lock() {
        *cache = kept;
    }
    Ok(images)
}

fn draw_chart(source: &RecipeSource) -> anyhow::Result<PanelContent> {
    let settings: ChartSourceSettings = serde_json::from_value(source.settings.clone())
        .context("Failed reading the chart settings")?;
    let mut spec = chart_spec(settings.data, 2.0);
    PanelOverrides::of(source).apply_to_chart(&mut spec);
    spec.validate()?;
    Ok(PanelContent::Chart(Box::new(spec)))
}

// Scene and style of a tree panel `width_pt` wide, or sized to the tree.
fn tree_panel(
    source: &RecipeSource,
    path: &Path,
    theme: segul_core::color::Theme,
    width_pt: Option<f64>,
) -> anyhow::Result<(Arc<TreeScene>, TreeFigureStyle)> {
    let settings: TreeSourceSettings = serde_json::from_value(source.settings.clone())
        .context("Failed reading the tree settings")?;
    let scene = tree_scene(source, path, &settings)?;
    let mut style = tree_style_for(settings.figure, theme, width_pt)?;
    PanelOverrides::of(source).apply_to_tree(&mut style);
    Ok((scene, style))
}

fn draw_tree(
    scene: &TreeScene,
    mut style: TreeFigureStyle,
    b: &PanelBox,
    background: Option<segul_core::color::Rgb>,
) -> anyhow::Result<PanelContent> {
    // Panels sit on the page, so they take its background.
    style.background = background;
    // The panel shrinks tall trees to fit; drawing them at that scale skips
    // text and lines too small to see.
    let (width_pt, height_pt) = TreeFigure::new(scene, &style).size_pt();
    style.display_scale = (b.width_pt / width_pt)
        .min(b.height_pt / height_pt)
        .min(1.0);
    TreeFigure::new(scene, &style).to_panel_content()
}

// Scene and style of a tanglegram panel `width_pt` wide, or sized to the
// trees.
fn tanglegram_panel(
    source: &RecipeSource,
    path: &Path,
    theme: segul_core::color::Theme,
    width_pt: Option<f64>,
) -> anyhow::Result<(Arc<TanglegramScene>, TanglegramStyle)> {
    let settings: TanglegramSourceSettings = serde_json::from_value(source.settings.clone())
        .context("Failed reading the tanglegram settings")?;
    let scene = tanglegram_scene(source, path, &settings)?;
    let mut tree = tree_style_for(settings.left.figure.clone(), theme, width_pt)?;
    PanelOverrides::of(source).apply_to_tree(&mut tree);
    Ok((scene, tanglegram_style(tree)))
}

fn draw_tanglegram(
    scene: &TanglegramScene,
    mut style: TanglegramStyle,
    b: &PanelBox,
    background: Option<segul_core::color::Rgb>,
) -> anyhow::Result<PanelContent> {
    style.tree.background = background;
    let (width_pt, height_pt) = TanglegramFigure::new(scene, &style).size_pt();
    style.tree.display_scale = (b.width_pt / width_pt)
        .min(b.height_pt / height_pt)
        .min(1.0);
    TanglegramFigure::new(scene, &style).to_panel_content()
}

// Tanglegram scenes by source, so the preview reads tree files once.
fn tanglegram_scene(
    source: &RecipeSource,
    path: &Path,
    settings: &TanglegramSourceSettings,
) -> anyhow::Result<Arc<TanglegramScene>> {
    static CACHE: OnceLock<Mutex<HashMap<String, Arc<TanglegramScene>>>> = OnceLock::new();
    let cache = CACHE.get_or_init(|| Mutex::new(HashMap::new()));
    let mut view_settings = source.settings.clone();
    // Figure styling and panel overrides do not change the scene.
    if let Some(map) = view_settings.as_object_mut() {
        map.remove("overrides");
    }
    for side in ["left", "right"] {
        if let Some(map) = view_settings
            .get_mut(side)
            .and_then(serde_json::Value::as_object_mut)
        {
            map.remove("figure");
        }
    }
    let key = format!(
        "{}\n{}\n{}",
        path.display(),
        source.sha256.as_deref().unwrap_or_default(),
        view_settings
    );
    if let Some(scene) = cache.lock().ok().and_then(|c| c.get(&key).cloned()) {
        return Ok(scene);
    }
    if !path.is_file() {
        bail!("Failed finding {}", path.display());
    }
    let scene = Arc::new(settings.scene(path)?);
    if let Ok(mut cache) = cache.lock() {
        let rows: usize = cache
            .values()
            .map(|s| s.left.row_count + s.right.row_count)
            .sum();
        let added = scene.left.row_count + scene.right.row_count;
        if cache.len() >= SCENE_CACHE_SIZE || rows + added > SCENE_CACHE_ROWS {
            cache.clear();
        }
        cache.insert(key, Arc::clone(&scene));
    }
    Ok(scene)
}

// Tree scenes by source, so the preview reads a tree file once.
fn tree_scene(
    source: &RecipeSource,
    path: &Path,
    settings: &TreeSourceSettings,
) -> anyhow::Result<Arc<TreeScene>> {
    static CACHE: OnceLock<Mutex<HashMap<String, Arc<TreeScene>>>> = OnceLock::new();
    let cache = CACHE.get_or_init(|| Mutex::new(HashMap::new()));
    let mut view_settings = source.settings.clone();
    // Figure styling and panel overrides do not change the scene.
    if let Some(map) = view_settings.as_object_mut() {
        map.remove("figure");
        map.remove("overrides");
    }
    let key = format!(
        "{}\n{}\n{}",
        path.display(),
        source.sha256.as_deref().unwrap_or_default(),
        view_settings
    );
    if let Some(scene) = cache.lock().ok().and_then(|c| c.get(&key).cloned()) {
        return Ok(scene);
    }
    if !path.is_file() {
        bail!("Failed finding {}", path.display());
    }
    let handle = TreeHandle::from_figure_settings(path, settings)?;
    let scene = Arc::new(handle.source_scene(settings)?);
    if let Ok(mut cache) = cache.lock() {
        let rows: usize = cache.values().map(|s| s.row_count).sum();
        if cache.len() >= SCENE_CACHE_SIZE || rows + scene.row_count > SCENE_CACHE_ROWS {
            cache.clear();
        }
        cache.insert(key, Arc::clone(&scene));
    }
    Ok(scene)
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

fn plot_format(format: FigureFormat) -> PlotFormat {
    match format {
        FigureFormat::Pdf => PlotFormat::Pdf,
        FigureFormat::Svg => PlotFormat::Svg,
        FigureFormat::Png => PlotFormat::Png,
        FigureFormat::Typst => PlotFormat::Typst,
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
    use crate::api::tree_view::{TreeFigureRows, TreeLayoutScale};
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
        let read: TreeSourceSettings = serde_json::from_value(source.settings.clone()).unwrap();
        let scene = tree_scene(&source, &path, &read).unwrap();
        let theme = segul_core::color::Theme::Light;
        let style = tree_style_for(read.figure, theme, Some(300.0)).unwrap();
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
        let chart = chart_figure_source(None, "read-summary".into(), "sites".into(), None, chart())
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
        let margins = 2.0 * recipe.layout.margin_mm;
        assert!((sizes[1].width_mm - margins - 720.0 / PT_PER_MM).abs() < 0.1);
        assert!((sizes[1].height_mm - margins - 450.0 / PT_PER_MM).abs() < 0.1);
        // The drawn pages have these sizes, and nothing shrinks.
        let typst = compose(&recipe, None).unwrap().to_typst().unwrap();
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
        // The recipe beside the figure reads back with the tree beside it.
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

    fn with_overrides(overrides: serde_json::Value) -> RecipeSource {
        let mut source = RecipeSource::new("chart", Path::new(""));
        source.settings = serde_json::json!({ "overrides": overrides });
        source
    }

    #[test]
    fn test_chart_overrides() {
        let source = with_overrides(serde_json::json!({
            "title": "",
            "x_label": " Kind ",
            "legend": "bottom-left",
        }));
        let mut spec = chart_spec(chart(), 2.0);
        PanelOverrides::of(&source).apply_to_chart(&mut spec);
        assert_eq!(spec.title, "");
        assert_eq!(spec.x_axis.label, "Kind");
        // Unset fields keep the source's.
        assert_eq!(spec.y_axis.label, "Count");
        assert_eq!(spec.legend, LegendPosition::BottomLeft);
        // Sources without overrides draw as they are.
        let plain = RecipeSource::new("chart", Path::new(""));
        assert_eq!(PanelOverrides::of(&plain), PanelOverrides::default());
    }

    #[test]
    fn test_tree_overrides() {
        let style = || TreeFigureStyle {
            title: Some("Tree".to_string()),
            legend: Some(Default::default()),
            ..TreeFigureStyle::default()
        };
        let mut moved = style();
        PanelOverrides::of(&with_overrides(serde_json::json!({
            "title": " ",
            "x_label": "Years",
            "legend": "bottom-right",
        })))
        .apply_to_tree(&mut moved);
        assert_eq!(moved.title, None);
        assert_eq!(moved.axis_label.as_deref(), Some("Years"));
        assert_eq!(moved.legend.unwrap().corner, TreeLegendCorner::BottomRight);
        let mut hidden = style();
        PanelOverrides::of(&with_overrides(serde_json::json!({ "legend": "hidden" })))
            .apply_to_tree(&mut hidden);
        assert!(hidden.legend.is_none());
        assert_eq!(hidden.title.as_deref(), Some("Tree"));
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
        // The source, its image, and the recipe.
        assert_eq!(written.len(), 3);
        assert!(Path::new(&written[1]).is_file());
        std::fs::remove_file(&path).unwrap();
        let framed = FigureRecipe::from_json(&framed).unwrap();
        assert!(compose(&framed, None).is_err());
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
