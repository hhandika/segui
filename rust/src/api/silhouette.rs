//! Silhouettes for trees and composed figures, such as those of PhyloPic.
//!
//! The app finds and downloads them; SEGUL checks, credits, and draws them.
//! A figure recipe keeps the whole drawing, so figures can be drawn again
//! offline.

use flutter_rust_bridge::frb;
use segul_core::plot::typst::items::PageItem;
use segul_core::plot::typst::recipe::{FigureRecipe, RecipeSource};
use segul_core::plot::typst::silhouette::{credits, Silhouette};

use crate::api::tree_compare::{TanglegramSourceSettings, TANGLEGRAM_SOURCE};
use crate::api::tree_view::TreeSourceSettings;

/// A silhouette with where it comes from and its license.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FigureSilhouette {
    /// What it shows, such as a taxon.
    pub name: String,
    /// The drawing, as SVG text.
    pub svg: String,
    /// Identifier at its source, such as a PhyloPic image UUID.
    pub source_id: Option<String>,
    pub source_url: Option<String>,
    pub license_url: Option<String>,
    /// Who to credit, as the source says.
    pub attribution: Option<String>,
    /// Who added it to the source.
    pub contributor: Option<String>,
}

impl FigureSilhouette {
    #[frb(ignore)]
    pub(crate) fn from_core(silhouette: &Silhouette) -> Self {
        let Silhouette {
            name,
            svg,
            source_id,
            source_url,
            license_url,
            attribution,
            contributor,
        } = silhouette.clone();
        Self {
            name,
            svg,
            source_id,
            source_url,
            license_url,
            attribution,
            contributor,
        }
    }

    #[frb(ignore)]
    pub(crate) fn to_core(&self) -> Silhouette {
        let Self {
            name,
            svg,
            source_id,
            source_url,
            license_url,
            attribution,
            contributor,
        } = self.clone();
        Silhouette {
            name,
            svg,
            source_id,
            source_url,
            license_url,
            attribution,
            contributor,
        }
    }
}

/// Width divided by height of `silhouette`. Fails when it cannot be drawn
/// or holds scripts, links, or images.
#[frb(sync)]
pub fn silhouette_ratio(silhouette: FigureSilhouette) -> anyhow::Result<f64> {
    let silhouette = silhouette.to_core();
    silhouette.validate()?;
    silhouette.aspect_ratio()
}

/// Short name of the license at `url`, such as `CC BY 4.0`.
#[frb(sync)]
pub fn silhouette_license(url: String) -> String {
    segul_core::plot::typst::silhouette::license_name(&url)
}

/// One credit for all `silhouettes`, or none without any.
#[frb(sync)]
pub fn silhouette_credits(silhouettes: Vec<FigureSilhouette>) -> Option<String> {
    let silhouettes: Vec<Silhouette> = silhouettes.iter().map(FigureSilhouette::to_core).collect();
    credits(&silhouettes)
}

/// One credit for the silhouettes of `recipe`: those on its pages and those
/// in its trees. None without any.
#[frb(sync)]
pub fn figure_credits(recipe: String) -> anyhow::Result<Option<String>> {
    let recipe = FigureRecipe::from_json(&recipe)?;
    let on_pages = recipe
        .pages
        .iter()
        .flat_map(|page| &page.items)
        .filter_map(|item| match item {
            PageItem::Silhouette(item) => Some(item.silhouette.clone()),
            _ => None,
        });
    let in_trees = recipe
        .pages
        .iter()
        .flat_map(|page| &page.panels)
        .filter_map(|panel| recipe.sources.get(&panel.source))
        .flat_map(source_silhouettes);
    let silhouettes: Vec<Silhouette> = on_pages.chain(in_trees).collect();
    Ok(credits(&silhouettes))
}

// Silhouettes marking the trees of `source`.
fn source_silhouettes(source: &RecipeSource) -> Vec<Silhouette> {
    let settings = source.settings.clone();
    let trees: Vec<TreeSourceSettings> = match source.kind.as_str() {
        "tree" => serde_json::from_value(settings).into_iter().collect(),
        TANGLEGRAM_SOURCE => serde_json::from_value::<TanglegramSourceSettings>(settings)
            .map(|pair| vec![pair.left, pair.right])
            .unwrap_or_default(),
        _ => Vec::new(),
    };
    trees
        .iter()
        .flat_map(|tree| &tree.marks)
        .filter_map(|mark| mark.silhouette().cloned())
        .collect()
}

#[cfg(test)]
pub(crate) mod test {
    use segul_core::plot::typst::recipe::RecipePage;

    use super::*;

    pub(crate) fn silhouette(name: &str) -> FigureSilhouette {
        let svg = r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2 1">
<path d="M0 0h2v1z" fill="#000000"/></svg>"##;
        FigureSilhouette {
            name: name.to_string(),
            svg: svg.to_string(),
            source_id: Some(name.to_lowercase()),
            source_url: None,
            license_url: Some("https://creativecommons.org/licenses/by/4.0/".to_string()),
            attribution: Some("A. Name".to_string()),
            contributor: None,
        }
    }

    #[test]
    fn test_ratio_refuses_scripts() {
        let mut item = silhouette("Rattus");
        assert_eq!(silhouette_ratio(item.clone()).unwrap(), 2.0);
        item.svg = item.svg.replace("<path", "<script>x</script><path");
        assert!(silhouette_ratio(item).is_err());
    }

    #[test]
    fn test_figure_credits_on_pages() {
        let mut recipe = FigureRecipe::default();
        assert_eq!(figure_credits(recipe.to_json().unwrap()).unwrap(), None);
        let item = segul_core::plot::typst::items::SilhouetteItem {
            silhouette: silhouette("Rattus").to_core(),
            ..Default::default()
        };
        let mut page = RecipePage::new(1, 1, Vec::new());
        page.items.push(PageItem::Silhouette(item));
        recipe.pages.push(page);
        let text = figure_credits(recipe.to_json().unwrap()).unwrap().unwrap();
        assert!(text.contains("Rattus by A. Name (CC BY 4.0)"), "{text}");
    }
}
