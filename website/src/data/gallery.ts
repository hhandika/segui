/// Captures shown in the gallery on the What's New and feature pages. Every
/// file is in `src/assets/screenshots/`.
import { viewers, type Viewer } from "./whatsNew";

/// The form of the tool `name`, captured on a computer and a phone.
function form(id: string, title: string, name: string, text: string, file = id): Viewer {
  return {
    id,
    title,
    text,
    href: `/docs/gui-usage/${id}/`,
    shots: {
      desktop: { src: `gui/${file}-large.webp`, alt: `SEGUI ${name} page on a desktop with the tool form and file panel` },
      phone: { src: `gui/${file}-small.webp`, alt: `SEGUI ${name} page on a phone with the tool form` },
    },
  };
}

const forms: Viewer[] = [
  form("align-concat", "Concatenate", "Concatenate alignments", "Join loci into one alignment with a partition file."),
  form("align-convert", "Convert", "Convert alignments", "Change the format of many alignments at once."),
  form("align-distance", "Distance", "Compute genetic distances", "Measure how different your samples are."),
  form("align-filter", "Filter", "Filter alignments", "Keep the loci that meet your cutoff."),
  form("align-partition", "Partition", "Convert partition", "Convert partitions between formats."),
  form("align-split", "Split", "Split alignments", "Divide an alignment by its partitions."),
  form("align-trim", "Trim", "Trim alignments", "Remove sites by missing data or informative characters."),
  form("align-unalign", "Unalign", "Unalign sequences", "Remove gaps from aligned sequences."),
  form("contig-summary", "Contig summary", "Summarize genomic contigs", "Check how fragmented your assemblies are.", "genomic-contig"),
  form("maf-convert", "MAF conversion", "Convert MAF alignments", "Extract loci from a whole-genome alignment."),
  form("maf-summary", "MAF summary", "Summarize MAF alignments", "Check blocks, gaps, and coverage, and compare species."),
  form("sequence-id", "IDs", "Extract and map sequence IDs", "List sample names and map them across files."),
  form("sequence-rename", "Rename", "Rename sequence IDs", "Change sample names in every file at once."),
  form("sequence-add", "Add", "Add sequences", "Add new samples to matching locus files."),
  form("sequence-extract", "Extract", "Extract sequences", "Keep only the samples you choose."),
  form("sequence-filter", "Filter", "Filter sequences", "Keep sequences by length or gaps."),
  form("sequence-remove", "Remove", "Remove sequences", "Drop samples from every file."),
  form("sequence-translate", "Translate", "Translate sequences", "Translate DNA into amino acids."),
  form("sequence-transpose", "Transpose", "Transpose sequences", "Turn files by locus into files by sample."),
  form("tree-convert", "Convert", "Convert tree formats", "Change the format of your trees."),
  form("tree-rename", "Rename tips", "Rename tree tips", "Change tip names in every tree at once."),
  form("tree-infer", "Infer", "Infer trees", "Build trees from alignments."),
  form("tree-summary", "Summarize", "Summarize trees", "Combine many trees into one."),
  form("tree-distance", "Compare", "Compare trees", "Measure how much trees differ."),
];

const others: Viewer[] = [
  {
    id: "run-report",
    title: "Run report",
    text: "See the settings and files behind a result, then check or rerun it.",
    href: "/docs/gui-usage/viewer-run-reports/",
    shots: {
      desktop: { src: "gui/viewer-run-report-large.webp", alt: "SEGUI run report on a desktop with the run, its parameters, and its files" },
      phone: { src: "gui/viewer-run-report-small.webp", alt: "SEGUI run report on a phone" },
    },
  },
  {
    id: "composer",
    title: "Figure Composer",
    text: "Combine trees and charts on one page.",
    href: "/docs/gui-usage/viewer-figures/",
    shots: {
      desktop: { src: "gui/figure-composer-large.webp", alt: "SEGUI Figure Composer with a dated tree, a node age chart, and a lineages through time chart on one page" },
    },
  },
];

const all = [...viewers, ...forms, ...others];

/// The captures named in `ids`, in that order, or every viewer.
export function galleryItems(ids?: string[]): Viewer[] {
  if (!ids) return viewers;
  return ids.map((id) => {
    const item = all.find((other) => other.id === id);
    if (!item) throw new Error(`No gallery capture named "${id}"`);
    return item;
  });
}
