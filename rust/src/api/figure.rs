//! Figure export with SEGUL's embedded Typst compiler.
//!
//! Figures are drawn by SEGUL (`segul_core::core::tree::figure` for trees,
//! `segul_core::plot::typst` for charts) and compiled in process to PDF,
//! SVG, or PNG, or written as Typst source. Text uses the system fonts,
//! loaded once, or Helvetica, Roboto, or Noto Sans on phones.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

use anyhow::Context;
use flutter_rust_bridge::frb;
use segul_core::color::{Colormap, Rgb, Theme};
use segul_core::core::tree::figure::{
    TreeAxisKind, TreeFigure, TreeFigureShape, TreeFigureStyle, TreeLegend, TreeLegendBackground,
    TreeLegendCorner, TreeLegendEntry, TreeLegendNames, TreeScaleBarAlign, TreeScene,
};
use segul_core::core::tree::tanglegram::{TanglegramFigure, TanglegramScene, TanglegramStyle};
use segul_core::plot::fonts::PlotFonts;
use segul_core::plot::spec::{ChartKind, PlotFormat, PlotSpec, Series, YZone};
use segul_core::plot::typst::{TypstExporter, TypstOptions, TypstPdfStandard};
use serde::{Deserialize, Serialize};

use crate::api::timescale::{tree_timescale, TimescaleAgeUnit, TimescaleRank};

/// Points per millimeter.
const PT_PER_MM: f64 = 72.0 / 25.4;
/// Flutter logical pixels to Typst points, matching SEGUL charts.
const PX_TO_PT: f64 = 0.75;
/// Chart height as a share of its width.
const CHART_ASPECT: f64 = 0.625;

/// File formats figures are exported in.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FigureFormat {
    Pdf,
    Svg,
    Png,
    /// Typst source, to edit and compile with Typst.
    Typst,
}

impl FigureFormat {
    fn plot_format(self) -> PlotFormat {
        match self {
            Self::Pdf => PlotFormat::Pdf,
            Self::Svg => PlotFormat::Svg,
            Self::Png => PlotFormat::Png,
            Self::Typst => PlotFormat::Typst,
        }
    }
}

/// Figure colors: dark text on white, or light text on black.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum FigureTheme {
    Light,
    Dark,
}

/// How to export a figure.
pub struct FigureOptions {
    pub format: FigureFormat,
    pub theme: FigureTheme,
    /// Background as `0xAARRGGBB`; none uses the theme's. Text and lines
    /// follow it to stay readable.
    pub background: Option<u32>,
    /// Figure width in millimeters; none sizes it to the content.
    pub width_mm: Option<f64>,
    /// Writes archival PDF/A-2b.
    pub is_archival: bool,
    /// PNG pixels per point.
    pub png_scale: f64,
}

/// Axis below a tree figure.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TreeFigureAxis {
    None,
    ScaleBar,
    Ruler,
}

/// Where the scale bar sits across a tree figure.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub enum TreeFigureScaleBarAlign {
    /// Figures recorded before the setting drew it here.
    #[default]
    Left,
    Center,
    Right,
}

/// How a tree figure looks. Sizes are logical pixels, as in the viewer.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TreeFigureSettings {
    pub title: Option<String>,
    pub row_height: f64,
    pub branch_width: f64,
    pub tip_font_size: f64,
    pub show_tip_names: bool,
    pub bold_tips: bool,
    pub align_tips: bool,
    pub show_node_labels: bool,
    pub axis: TreeFigureAxis,
    pub grid: bool,
    /// Scale bar length in tree units; none picks a round one.
    pub scale_bar_length: Option<f64>,
    #[serde(default)]
    pub scale_bar_align: TreeFigureScaleBarAlign,
    pub axis_unit: String,
    pub axis_label: Option<String>,
    pub axis_decimals: Option<u32>,
    /// SEGUL colormap name for colored branches, such as `viridis`.
    pub colormap: Option<String>,
    /// Node bar color as `0xAARRGGBB`.
    pub bar_color: Option<u32>,
    pub bar_opacity: f64,
    /// Node bar height as a share of the row.
    pub bar_thickness: f64,
    /// Key to symbols, colors, and bars; none draws no legend.
    #[serde(default)]
    pub legend: Option<TreeFigureLegend>,
    /// Geologic timescale of a dated tree; none draws no bands.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub timescale: Option<TreeFigureTimescale>,
    /// How far around a circular tree goes, in degrees; none draws the tree
    /// in rows.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub open_angle: Option<f64>,
}

/// Geologic timescale of a tree figure, with its intervals, so the figure
/// draws the same without the chart.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TreeFigureTimescale {
    /// Divisions drawn; empty picks the ones that fit the figure.
    pub ranks: Vec<TimescaleRank>,
    pub unit: TimescaleAgeUnit,
    /// Age of the youngest tip in Ma.
    pub tip_age_ma: f64,
    /// Shades the finest division behind the tree.
    pub is_shaded: bool,
    pub bands: Vec<TreeFigureBand>,
}

/// One interval of a figure's timescale.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TreeFigureBand {
    pub rank: TimescaleRank,
    pub name: String,
    pub young_ma: f64,
    pub old_ma: f64,
    /// Fill and label colors as `0xAARRGGBB`.
    pub fill: u32,
    pub text: u32,
}

/// Corner of the tree drawing that holds the legend.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TreeFigureLegendCorner {
    BottomLeft,
    BottomRight,
    TopLeft,
    TopRight,
}

/// What the legend sits on: a filled card, an outline, or nothing.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TreeFigureLegendBackground {
    Card,
    Outline,
    None,
}

/// A row of a tree figure legend.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum TreeFigureLegendEntry {
    /// Support symbols: filled for `strong`, open for `weak`, then the name
    /// of the support value.
    Symbols {
        strong: String,
        weak: String,
        label: String,
    },
    /// Branch colors from `min` to `max`.
    Colors {
        label: String,
        min: String,
        max: String,
    },
    /// Node bars.
    Bars { label: String },
    /// A name and its value, such as `Collapsed` and `< 50`.
    Note { label: String, value: String },
}

/// Legend of a tree figure, as the viewer shows it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TreeFigureLegend {
    pub title: Option<String>,
    pub entries: Vec<TreeFigureLegendEntry>,
    pub corner: TreeFigureLegendCorner,
    pub background: TreeFigureLegendBackground,
    /// Rows side by side on one line instead of stacked.
    pub is_row: bool,
    /// Names after their keys instead of before.
    #[serde(default)]
    pub names_last: bool,
    /// Keys without their names.
    #[serde(default)]
    pub names_hidden: bool,
    /// Text size in logical pixels.
    pub font_size: f64,
    /// Names and values in bold.
    #[serde(default)]
    pub bold: bool,
    /// Names and values in italic.
    #[serde(default)]
    pub italic: bool,
}

/// Width and height of a figure in points.
#[derive(Debug, Clone, PartialEq)]
pub struct FigureSize {
    pub width_pt: f64,
    pub height_pt: f64,
    /// Why the figure is too large to draw, naming how many tips fit, or
    /// none when it fits.
    pub limit_error: Option<String>,
}

/// Kinds of charts exported from the report viewers.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum FigureChartKind {
    /// Bars grouped by category.
    Bar,
    /// Lines over numeric x values.
    Line,
}

/// One series of a chart.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FigureSeries {
    pub name: String,
    /// Numeric x values of a line; empty for bars.
    pub x: Vec<f64>,
    pub y: Vec<f64>,
    /// Lower edge of a shaded band around a line.
    pub lower: Option<Vec<f64>>,
    /// Upper edge of a shaded band around a line.
    pub upper: Option<Vec<f64>>,
    /// Color as `0xAARRGGBB`.
    pub color: u32,
    pub dashed: bool,
}

/// Band behind a chart between two y values. The color's alpha sets its
/// opacity.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FigureZone {
    pub from: f64,
    pub to: f64,
    /// Color as `0xAARRGGBB`.
    pub color: u32,
}

/// A chart as the report viewer shows it.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FigureChart {
    pub kind: FigureChartKind,
    pub title: String,
    pub x_label: String,
    pub y_label: String,
    /// Bar categories; empty for lines.
    pub categories: Vec<String>,
    pub series: Vec<FigureSeries>,
    pub y_min: Option<f64>,
    pub y_max: Option<f64>,
    pub zones: Vec<FigureZone>,
}

/// Writes `chart` as a figure to `path`.
pub fn export_chart(
    path: String,
    chart: FigureChart,
    options: FigureOptions,
) -> anyhow::Result<()> {
    let _release = ReleaseMemory;
    let spec = chart_spec(chart, options.png_scale);
    spec.validate().context("Failed exporting the chart")?;
    let width_pt = options.width_mm.map(|mm| mm * PT_PER_MM);
    let typst = TypstOptions {
        theme: theme(options.theme),
        background: options.background.map(Rgb::from_argb),
        width_pt,
        height_pt: width_pt.map(|w| w * CHART_ASPECT),
        pdf_standard: pdf_standard(&options),
        ..TypstOptions::default()
    };
    let exporter = TypstExporter::new(&spec).with_options(typst);
    let path = Path::new(&path);
    if options.format == FigureFormat::Typst {
        return exporter.write_typst(path);
    }
    exporter.render(path, &options.format.plot_format(), fonts())
}

pub(crate) fn chart_spec(chart: FigureChart, png_scale: f64) -> PlotSpec {
    let kind = match chart.kind {
        FigureChartKind::Bar => ChartKind::Bar,
        FigureChartKind::Line => ChartKind::Line,
    };
    let mut spec = PlotSpec::new(chart.title.trim(), kind, &chart.x_label, &chart.y_label);
    spec.categories = chart.categories;
    spec.series = chart
        .series
        .into_iter()
        .map(|s| Series {
            name: s.name,
            x: s.x,
            y: s.y,
            lower: s.lower,
            upper: s.upper,
            color: Some(Rgb::from_argb(s.color)),
            dashed: s.dashed,
        })
        .collect();
    spec.y_min = chart.y_min;
    spec.y_max = chart.y_max;
    spec.zones = chart
        .zones
        .into_iter()
        .map(|z| YZone::new(z.from, z.to, Rgb::from_argb(z.color), alpha(z.color)))
        .collect();
    spec.style.png_scale = png_scale.clamp(0.5, 8.0) as f32;
    spec
}

/// Opacity of a `0xAARRGGBB` color, from 0 to 1.
fn alpha(argb: u32) -> f64 {
    f64::from(argb >> 24) / 255.0
}

/// Writes `scene` as a figure to `path`.
pub(crate) fn export_tree_scene(
    scene: &TreeScene,
    settings: TreeFigureSettings,
    options: &FigureOptions,
    path: &Path,
    cancel: &ExportCancel,
) -> anyhow::Result<()> {
    let _release = ReleaseMemory;
    let style = tree_style(settings, options)?;
    let figure = TreeFigure::new(scene, &style);
    cancel.check()?;
    if options.format == FigureFormat::Typst {
        return figure.write_typst(path);
    }
    let bytes = figure.render_bytes(
        &options.format.plot_format(),
        fonts(),
        pdf_standard(options),
        options.png_scale.clamp(0.5, 8.0) as f32,
    )?;
    // Compiling cannot stop midway, so a cancelled export ends here
    // without writing.
    cancel.check()?;
    if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
        std::fs::create_dir_all(parent)
            .with_context(|| format!("Failed creating {}", parent.display()))?;
    }
    std::fs::write(path, bytes).with_context(|| format!("Failed writing {}", path.display()))
}

/// Writes `scene`, two trees with lines between linked tips, as a figure
/// to `path`.
pub(crate) fn export_tanglegram_scene(
    scene: &TanglegramScene,
    settings: TreeFigureSettings,
    options: &FigureOptions,
    path: &Path,
    cancel: &ExportCancel,
) -> anyhow::Result<()> {
    let _release = ReleaseMemory;
    let style = tanglegram_style(tree_style(settings, options)?);
    let figure = TanglegramFigure::new(scene, &style);
    cancel.check()?;
    if options.format == FigureFormat::Typst {
        return figure.write_typst(path);
    }
    let bytes = figure.render_bytes(
        &options.format.plot_format(),
        fonts(),
        pdf_standard(options),
        options.png_scale.clamp(0.5, 8.0) as f32,
    )?;
    cancel.check()?;
    if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
        std::fs::create_dir_all(parent)
            .with_context(|| format!("Failed creating {}", parent.display()))?;
    }
    std::fs::write(path, bytes).with_context(|| format!("Failed writing {}", path.display()))
}

/// Size of `scene` as a tanglegram figure sized to its content.
pub(crate) fn tanglegram_scene_size(
    scene: &TanglegramScene,
    settings: TreeFigureSettings,
) -> anyhow::Result<FigureSize> {
    let style = tanglegram_style(tree_style_for(settings, Theme::Light, None)?);
    let figure = TanglegramFigure::new(scene, &style);
    let (width_pt, height_pt) = figure.size_pt();
    Ok(FigureSize {
        width_pt,
        height_pt,
        limit_error: figure.check_size().err().map(|e| e.to_string()),
    })
}

pub(crate) fn tanglegram_style(tree: TreeFigureStyle) -> TanglegramStyle {
    TanglegramStyle {
        // Lines keep the branch width, a little lighter.
        link_width_pt: (tree.branch_width_pt * 0.8).max(0.3),
        tree,
        ..TanglegramStyle::default()
    }
}

/// Stops the figure export started with `export_id` at its next step,
/// without writing its files. Does nothing once the export ended.
#[frb(sync)]
pub fn cancel_figure_export(export_id: u32) {
    if let Ok(mut exports) = exports().lock() {
        if let Some(cancelled) = exports.get_mut(&export_id) {
            *cancelled = true;
        }
    }
}

// Running exports by id, and whether each was asked to stop.
fn exports() -> &'static Mutex<HashMap<u32, bool>> {
    static EXPORTS: OnceLock<Mutex<HashMap<u32, bool>>> = OnceLock::new();
    EXPORTS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// A running export that [`cancel_figure_export`] can stop. Exports
/// without an id cannot be stopped.
pub(crate) struct ExportCancel(Option<u32>);

impl ExportCancel {
    pub(crate) fn new(export_id: Option<u32>) -> Self {
        if let (Some(id), Ok(mut exports)) = (export_id, exports().lock()) {
            exports.insert(id, false);
        }
        Self(export_id)
    }

    /// Fails when the export was asked to stop.
    pub(crate) fn check(&self) -> anyhow::Result<()> {
        let cancelled = self.0.is_some_and(|id| {
            exports()
                .lock()
                .is_ok_and(|exports| exports.get(&id).copied().unwrap_or(false))
        });
        if cancelled {
            anyhow::bail!("Export cancelled");
        }
        Ok(())
    }
}

impl Drop for ExportCancel {
    fn drop(&mut self) {
        if let (Some(id), Ok(mut exports)) = (self.0, exports().lock()) {
            exports.remove(&id);
        }
    }
}

/// Size of `scene` as a figure sized to its content.
pub(crate) fn tree_scene_size(
    scene: &TreeScene,
    settings: TreeFigureSettings,
) -> anyhow::Result<FigureSize> {
    let style = tree_style_for(settings, Theme::Light, None)?;
    let figure = TreeFigure::new(scene, &style);
    let (width_pt, height_pt) = figure.size_pt();
    Ok(FigureSize {
        width_pt,
        height_pt,
        limit_error: figure.check_size().err().map(|e| e.to_string()),
    })
}

fn tree_style(
    settings: TreeFigureSettings,
    options: &FigureOptions,
) -> anyhow::Result<TreeFigureStyle> {
    let mut style = tree_style_for(
        settings,
        theme(options.theme),
        options.width_mm.map(|mm| mm * PT_PER_MM),
    )?;
    style.background = options.background.map(Rgb::from_argb);
    Ok(style)
}

/// Tree figure style for `settings` in `theme`, `width_pt` wide or sized to
/// the content.
pub(crate) fn tree_style_for(
    settings: TreeFigureSettings,
    theme: Theme,
    width_pt: Option<f64>,
) -> anyhow::Result<TreeFigureStyle> {
    let colormap = match settings.colormap.as_deref() {
        Some(name) => name
            .parse::<Colormap>()
            .map_err(|e| anyhow::anyhow!(e))
            .context("Failed reading the branch colormap")?,
        None => Colormap::Viridis,
    };
    let tip_size = settings.tip_font_size * PX_TO_PT;
    Ok(TreeFigureStyle {
        shape: match settings.open_angle {
            Some(open_angle) => TreeFigureShape::Circular { open_angle },
            None => TreeFigureShape::Rectangular,
        },
        theme,
        font_family: None,
        title: settings.title.filter(|t| !t.trim().is_empty()),
        width_pt,
        row_pt: (settings.row_height * PX_TO_PT).max(tip_size),
        branch_width_pt: settings.branch_width * PX_TO_PT,
        colormap,
        tip_size_pt: tip_size,
        bold_tips: settings.bold_tips,
        show_tip_names: settings.show_tip_names,
        align_tips: settings.align_tips,
        node_label_size_pt: tip_size * 0.8,
        show_node_labels: settings.show_node_labels,
        symbol_size_pt: tip_size * 0.6,
        bar_color: settings.bar_color.map(Rgb::from_argb),
        bar_opacity: settings.bar_opacity,
        bar_thickness: settings.bar_thickness,
        axis: match settings.axis {
            TreeFigureAxis::None => TreeAxisKind::None,
            TreeFigureAxis::ScaleBar => TreeAxisKind::ScaleBar,
            TreeFigureAxis::Ruler => TreeAxisKind::Ruler,
        },
        grid: settings.grid,
        scale_bar_length: settings.scale_bar_length,
        scale_bar_align: match settings.scale_bar_align {
            TreeFigureScaleBarAlign::Left => TreeScaleBarAlign::Left,
            TreeFigureScaleBarAlign::Center => TreeScaleBarAlign::Center,
            TreeFigureScaleBarAlign::Right => TreeScaleBarAlign::Right,
        },
        axis_unit: settings.axis_unit,
        axis_label: settings.axis_label.filter(|l| !l.trim().is_empty()),
        axis_decimals: settings.axis_decimals.map(|d| d as usize),
        legend: settings.legend.map(tree_legend),
        timescale: settings.timescale.map(tree_timescale),
        ..TreeFigureStyle::default()
    })
}

fn tree_legend(legend: TreeFigureLegend) -> TreeLegend {
    let entries = legend
        .entries
        .into_iter()
        .map(|entry| match entry {
            TreeFigureLegendEntry::Symbols {
                strong,
                weak,
                label,
            } => TreeLegendEntry::Symbols {
                strong,
                weak,
                label,
            },
            TreeFigureLegendEntry::Colors { label, min, max } => {
                TreeLegendEntry::Colors { label, min, max }
            }
            TreeFigureLegendEntry::Bars { label } => TreeLegendEntry::Bars { label },
            TreeFigureLegendEntry::Note { label, value } => TreeLegendEntry::Note { label, value },
        })
        .collect();
    TreeLegend {
        title: legend.title.filter(|t| !t.trim().is_empty()),
        entries,
        corner: match legend.corner {
            TreeFigureLegendCorner::BottomLeft => TreeLegendCorner::BottomLeft,
            TreeFigureLegendCorner::BottomRight => TreeLegendCorner::BottomRight,
            TreeFigureLegendCorner::TopLeft => TreeLegendCorner::TopLeft,
            TreeFigureLegendCorner::TopRight => TreeLegendCorner::TopRight,
        },
        background: match legend.background {
            TreeFigureLegendBackground::Card => TreeLegendBackground::Card,
            TreeFigureLegendBackground::Outline => TreeLegendBackground::Outline,
            TreeFigureLegendBackground::None => TreeLegendBackground::None,
        },
        is_row: legend.is_row,
        names: if legend.names_hidden {
            TreeLegendNames::Hidden
        } else if legend.names_last {
            TreeLegendNames::Last
        } else {
            TreeLegendNames::First
        },
        size_pt: legend.font_size * PX_TO_PT,
        bold: legend.bold,
        italic: legend.italic,
    }
}

/// Hands memory freed by a figure back to the system when dropped, also
/// after an error. Glibc keeps freed memory in an arena per thread, and
/// exports run on different bridge threads, so each large figure would
/// otherwise keep its memory, about 1 GB for 20,000 tips.
pub(crate) struct ReleaseMemory;

impl Drop for ReleaseMemory {
    fn drop(&mut self) {
        #[cfg(all(target_os = "linux", target_env = "gnu"))]
        // SAFETY: `malloc_trim` only returns free heap pages to the system.
        unsafe {
            malloc_trim(0);
        }
    }
}

#[cfg(all(target_os = "linux", target_env = "gnu"))]
unsafe extern "C" {
    fn malloc_trim(pad: usize) -> i32;
}

pub(crate) fn theme(theme: FigureTheme) -> Theme {
    match theme {
        FigureTheme::Light => Theme::Light,
        FigureTheme::Dark => Theme::Dark,
    }
}

fn pdf_standard(options: &FigureOptions) -> TypstPdfStandard {
    if options.is_archival {
        TypstPdfStandard::PdfA2b
    } else {
        TypstPdfStandard::Default
    }
}

/// Font families phones use when the system lists no fonts, in order, each
/// as files under the system root: Helvetica on iOS, Roboto or Noto Sans on
/// Android. Files of a family after the first are optional extra weights.
const PHONE_FONT_FAMILIES: &[&[&[&str]]] = &[
    &[&["System", "Library", "Fonts", "Core", "Helvetica.ttc"]],
    &[&["System", "Library", "Fonts", "Core", "HelveticaNeue.ttc"]],
    &[
        &["system", "fonts", "Roboto-Regular.ttf"],
        &["system", "fonts", "Roboto-Bold.ttf"],
    ],
    &[
        &["system", "fonts", "NotoSans-Regular.ttf"],
        &["system", "fonts", "NotoSans-Bold.ttf"],
    ],
];

// Reading every system font is slow, so it happens once.
pub(crate) fn fonts() -> &'static PlotFonts {
    static FONTS: OnceLock<PlotFonts> = OnceLock::new();
    FONTS.get_or_init(|| {
        let mut fonts = PlotFonts::system();
        // fontdb finds no system fonts on iOS or Android.
        if fonts.is_empty() {
            add_phone_fonts(&mut fonts, &phone_font_root());
        }
        fonts
    })
}

// The iOS simulator keeps the device's system files under its own root.
fn phone_font_root() -> PathBuf {
    std::env::var_os("IPHONE_SIMULATOR_ROOT")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(std::path::MAIN_SEPARATOR_STR))
}

// Loads the first family in `PHONE_FONT_FAMILIES` found under `root`.
fn add_phone_fonts(fonts: &mut PlotFonts, root: &Path) {
    for family in PHONE_FONT_FAMILIES {
        let mut files = family.iter().map(|parts| parts.iter().collect::<PathBuf>());
        let Some(first) = files.next() else {
            continue;
        };
        if fonts.add_font_file(&root.join(first)).is_ok() {
            for file in files {
                // Extra weights are optional; the regular face covers all text.
                let _ = fonts.add_font_file(&root.join(file));
            }
            return;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use segul_core::core::tree::view::{TreeScale, TreeView};
    use segul_core::parser::tree::parse_tree_str;

    fn settings() -> TreeFigureSettings {
        TreeFigureSettings {
            title: Some("Tree".to_string()),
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

    fn none() -> ExportCancel {
        ExportCancel::new(None)
    }

    #[test]
    fn test_cancelled_export_writes_nothing() {
        let view = TreeView::new(parse_tree_str("((A:1,B:2)95:1,C:3);").unwrap());
        let scene = TreeScene::from_view(&view, TreeScale::Length);
        let dir = std::env::temp_dir().join(format!("segui-cancel-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let typ = dir.join("tree.typ");
        let cancel = ExportCancel::new(Some(7_001));
        assert!(cancel.check().is_ok());
        cancel_figure_export(7_001);
        let err = export_tree_scene(
            &scene,
            settings(),
            &options(FigureFormat::Typst),
            &typ,
            &cancel,
        )
        .unwrap_err();
        assert_eq!(err.to_string(), "Export cancelled");
        assert!(!typ.exists());
        drop(cancel);
        // Ended exports forget their id.
        cancel_figure_export(7_001);
        assert!(ExportCancel::new(Some(7_001)).check().is_ok());
        std::fs::remove_dir_all(&dir).unwrap();
    }

    fn options(format: FigureFormat) -> FigureOptions {
        FigureOptions {
            format,
            theme: FigureTheme::Light,
            background: None,
            width_mm: Some(85.0),
            is_archival: false,
            png_scale: 2.0,
        }
    }

    #[test]
    fn test_phone_fonts_skip_missing_files() {
        let root = std::env::temp_dir().join(format!("segui-fonts-{}", std::process::id()));
        std::fs::create_dir_all(&root).unwrap();
        let mut fonts = PlotFonts::new();
        add_phone_fonts(&mut fonts, &root);
        assert!(fonts.is_empty());
        std::fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn test_export_tree_formats() {
        let view = TreeView::new(parse_tree_str("((A:1,B:2)95:1,C:3);").unwrap());
        let scene = TreeScene::from_view(&view, TreeScale::Length);
        let dir = std::env::temp_dir().join(format!("segui-figure-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let typ = dir.join("tree.typ");
        export_tree_scene(
            &scene,
            settings(),
            &options(FigureFormat::Typst),
            &typ,
            &none(),
        )
        .unwrap();
        assert!(std::fs::read_to_string(&typ).unwrap().contains("\"Tree\""));
        // A custom background fills the page.
        let navy = FigureOptions {
            background: Some(0xFF10_2040),
            ..options(FigureFormat::Typst)
        };
        export_tree_scene(&scene, settings(), &navy, &typ, &none()).unwrap();
        assert!(std::fs::read_to_string(&typ)
            .unwrap()
            .to_lowercase()
            .contains("#102040"));
        if !fonts().is_empty() {
            let pdf = dir.join("tree.pdf");
            export_tree_scene(
                &scene,
                settings(),
                &options(FigureFormat::Pdf),
                &pdf,
                &none(),
            )
            .unwrap();
            assert!(std::fs::read(&pdf).unwrap().starts_with(b"%PDF"));
        }
        std::fs::remove_dir_all(&dir).unwrap();
    }

    fn legend() -> TreeFigureLegend {
        TreeFigureLegend {
            title: Some("Key".to_string()),
            entries: vec![
                TreeFigureLegendEntry::Symbols {
                    strong: "≥95".to_string(),
                    weak: "70–95".to_string(),
                    label: "UFboot".to_string(),
                },
                TreeFigureLegendEntry::Colors {
                    label: "rate".to_string(),
                    min: "0.1".to_string(),
                    max: "2.5".to_string(),
                },
                TreeFigureLegendEntry::Bars {
                    label: "height_95%_HPD".to_string(),
                },
                TreeFigureLegendEntry::Note {
                    label: "Collapsed".to_string(),
                    value: "< 50".to_string(),
                },
            ],
            corner: TreeFigureLegendCorner::TopRight,
            background: TreeFigureLegendBackground::Outline,
            is_row: true,
            names_last: false,
            names_hidden: false,
            font_size: 12.0,
            bold: true,
            italic: false,
        }
    }

    #[test]
    fn test_export_tree_legend_only_when_set() {
        let view = TreeView::new(parse_tree_str("((A:1,B:2)95:1,C:3);").unwrap());
        let scene = TreeScene::from_view(&view, TreeScale::Length);
        let dir = std::env::temp_dir().join(format!("segui-legend-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let typ = dir.join("tree.typ");
        let export = |settings: TreeFigureSettings| {
            export_tree_scene(
                &scene,
                settings,
                &options(FigureFormat::Typst),
                &typ,
                &none(),
            )
            .unwrap();
            std::fs::read_to_string(&typ).unwrap()
        };
        let plain = export(settings());
        assert!(!plain.contains("UFboot"));
        let source = export(TreeFigureSettings {
            legend: Some(legend()),
            ..settings()
        });
        for text in [
            "\"Key\"",
            "\"≥95\"",
            "\"UFboot\"",
            "\"rate\"",
            "\"height_95%_HPD\"",
            "\"Collapsed\"",
            "#place(top + right",
            "stack(dir: ltr",
        ] {
            assert!(source.contains(text), "missing {text}");
        }
        if !fonts().is_empty() {
            for (format, name) in [
                (FigureFormat::Pdf, "tree.pdf"),
                (FigureFormat::Svg, "tree.svg"),
                (FigureFormat::Png, "tree.png"),
            ] {
                let path = dir.join(name);
                let settings = TreeFigureSettings {
                    legend: Some(legend()),
                    ..settings()
                };
                export_tree_scene(&scene, settings, &options(format), &path, &none()).unwrap();
                assert!(std::fs::metadata(&path).unwrap().len() > 0);
            }
        }
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn test_tree_legend_style() {
        let style = tree_style_for(
            TreeFigureSettings {
                legend: Some(legend()),
                ..settings()
            },
            Theme::Light,
            None,
        )
        .unwrap();
        let legend = style.legend.unwrap();
        assert_eq!(legend.corner, TreeLegendCorner::TopRight);
        assert_eq!(legend.background, TreeLegendBackground::Outline);
        assert!(legend.is_row);
        assert_eq!(legend.size_pt, 12.0 * PX_TO_PT);
        assert!(legend.bold && !legend.italic);
        assert_eq!(legend.entries.len(), 4);
        assert!(tree_style_for(settings(), Theme::Light, None)
            .unwrap()
            .legend
            .is_none());
        for (names_last, names_hidden, names) in [
            (false, false, TreeLegendNames::First),
            (true, false, TreeLegendNames::Last),
            (false, true, TreeLegendNames::Hidden),
        ] {
            let legend = tree_legend(TreeFigureLegend {
                names_last,
                names_hidden,
                ..self::legend()
            });
            assert_eq!(legend.names, names);
        }
    }

    #[test]
    fn test_settings_without_legend_read() {
        // Figure sources saved before legends keep working.
        let mut json = serde_json::to_value(settings()).unwrap();
        json.as_object_mut().unwrap().remove("legend");
        let read: TreeFigureSettings = serde_json::from_value(json).unwrap();
        assert!(read.legend.is_none());
        let with_legend = TreeFigureSettings {
            legend: Some(legend()),
            ..settings()
        };
        let json = serde_json::to_string(&with_legend).unwrap();
        let read: TreeFigureSettings = serde_json::from_str(&json).unwrap();
        assert_eq!(read.legend, Some(legend()));
        // Legends saved before names could be hidden show them.
        let mut json = serde_json::to_value(legend()).unwrap();
        json.as_object_mut().unwrap().remove("names_hidden");
        let read: TreeFigureLegend = serde_json::from_value(json).unwrap();
        assert!(!read.names_hidden);
    }

    #[test]
    fn test_tree_scene_size_matches_png() {
        if fonts().is_empty() {
            return;
        }
        let view = TreeView::new(parse_tree_str("((A:1,B:2)95:1,C:3);").unwrap());
        let scene = TreeScene::from_view(&view, TreeScale::Length);
        let size = tree_scene_size(&scene, settings()).unwrap();
        let dir = std::env::temp_dir().join(format!("segui-figure-size-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let png = dir.join("tree.png");
        let options = FigureOptions {
            width_mm: None,
            ..options(FigureFormat::Png)
        };
        export_tree_scene(&scene, settings(), &options, &png, &none()).unwrap();
        // PNG IHDR stores big-endian width and height at bytes 16..24.
        let bytes = std::fs::read(&png).unwrap();
        std::fs::remove_dir_all(&dir).unwrap();
        let width = u32::from_be_bytes(bytes[16..20].try_into().unwrap());
        let height = u32::from_be_bytes(bytes[20..24].try_into().unwrap());
        let pixel_per_pt = options.png_scale / PX_TO_PT;
        assert_eq!(width, (size.width_pt * pixel_per_pt).round() as u32);
        assert_eq!(height, (size.height_pt * pixel_per_pt).round() as u32);
    }

    fn chart(kind: FigureChartKind) -> FigureChart {
        let series = |name: &str, y: Vec<f64>| FigureSeries {
            name: name.to_string(),
            x: if kind == FigureChartKind::Line {
                vec![1.0, 2.0]
            } else {
                Vec::new()
            },
            y,
            lower: None,
            upper: None,
            color: 0xFF1B9E77,
            dashed: false,
        };
        FigureChart {
            kind,
            title: "Sites".to_string(),
            x_label: "Type".to_string(),
            y_label: "Share (%)".to_string(),
            categories: if kind == FigureChartKind::Bar {
                vec!["Conserved".to_string(), "Variable".to_string()]
            } else {
                Vec::new()
            },
            series: vec![series("Sites", vec![60.0, 40.0])],
            y_min: Some(0.0),
            y_max: None,
            zones: vec![FigureZone {
                from: 0.0,
                to: 20.0,
                color: 0x33D95F02,
            }],
        }
    }

    #[test]
    fn test_chart_spec() {
        let spec = chart_spec(chart(FigureChartKind::Bar), 4.0);
        assert_eq!(spec.kind, ChartKind::Bar);
        assert_eq!(spec.series[0].color, Some(Rgb::new(0x1B, 0x9E, 0x77)));
        assert_eq!(spec.zones[0].color, Rgb::new(0xD9, 0x5F, 0x02));
        assert!((spec.zones[0].opacity - 0.2).abs() < 1e-9);
        assert_eq!(spec.style.png_scale, 4.0);
        spec.validate().unwrap();
    }

    #[test]
    fn test_export_chart_formats() {
        let dir = std::env::temp_dir().join(format!("segui-chart-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let typ = dir.join("chart.typ");
        let path = typ.to_string_lossy().to_string();
        export_chart(
            path,
            chart(FigureChartKind::Bar),
            options(FigureFormat::Typst),
        )
        .unwrap();
        assert!(std::fs::read_to_string(&typ).unwrap().contains("Conserved"));
        if !fonts().is_empty() {
            let svg = dir.join("chart.svg");
            let path = svg.to_string_lossy().to_string();
            export_chart(
                path,
                chart(FigureChartKind::Line),
                options(FigureFormat::Svg),
            )
            .unwrap();
            assert!(std::fs::read_to_string(&svg).unwrap().starts_with('<'));
        }
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn test_export_chart_rejects_mismatched_series() {
        let mut chart = chart(FigureChartKind::Bar);
        chart.series[0].y.pop();
        let path = std::env::temp_dir().join("segui-never-written.typ");
        let path = path.to_string_lossy().to_string();
        assert!(export_chart(path, chart, options(FigureFormat::Typst)).is_err());
    }

    #[test]
    fn test_bad_colormap() {
        let mut settings = settings();
        settings.colormap = Some("not-a-map".to_string());
        assert!(tree_style(settings, &options(FigureFormat::Pdf)).is_err());
    }
}
