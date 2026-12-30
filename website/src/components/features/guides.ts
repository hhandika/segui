/// Usage guides for each feature, per interface. An empty list means the
/// interface does not support the feature yet.

export interface GuideLink {
  href: string;
  /// Distinguishes several guides for one interface.
  label?: string;
}

export interface FeatureGuides {
  gui: GuideLink[];
  cli: GuideLink[];
  python: GuideLink[];
}

export const interfaces = [
  { key: "gui", name: "GUI", icon: "laptop" },
  { key: "cli", name: "CLI", icon: "seti:shell" },
  { key: "python", name: "Python", icon: "seti:python" },
] as const;

const gui = (page: string): GuideLink[] => [{ href: `/docs/gui-usage/${page}/` }];
const cli = (page: string): GuideLink[] => [{ href: `/docs/cli-usage/${page}/` }];
const python = (page: string): GuideLink[] => [{ href: `/docs/api-usage/python/${page}/` }];
const none: GuideLink[] = [];

export const featureGuides = {
  "align-concat": { gui: gui("align-concat"), cli: cli("align-concat"), python: python("align_concat") },
  "align-convert": { gui: gui("align-convert"), cli: cli("align-convert"), python: python("align_convert") },
  "align-distance": { gui: gui("align-distance"), cli: cli("align-distance"), python: python("align_distance") },
  "align-filter": { gui: gui("align-filter"), cli: cli("align-filter"), python: python("align_filter") },
  "align-partition": {
    gui: gui("align-partition"),
    cli: cli("align-partition"),
    python: python("align_partition"),
  },
  "align-split": { gui: gui("align-split"), cli: cli("align-split"), python: python("align_split") },
  "align-trim": { gui: gui("align-trim"), cli: cli("align-trim"), python: python("align_trim") },
  "align-unalign": { gui: gui("align-unalign"), cli: cli("align-unalign"), python: python("align_unalign") },
  "align-summary": { gui: gui("align-summary"), cli: cli("align-summary"), python: python("align_summary") },
  "read-summary": { gui: gui("read-summary"), cli: cli("read-summary"), python: python("read_summary") },
  "contig-summary": {
    gui: gui("contig-summary"),
    cli: cli("contig-summary"),
    python: python("contig_summary"),
  },
  "sequence-add": { gui: gui("sequence-add"), cli: cli("sequence-add"), python: python("sequence_addition") },
  "maf-convert": { gui: gui("maf-convert"), cli: cli("maf-convert"), python: python("maf") },
  "maf-summary": { gui: gui("maf-summary"), cli: cli("maf-summary"), python: python("maf") },
  "tree-collapse": { gui: none, cli: cli("tree-collapse"), python: python("tree_collapse") },
  "tree-convert": { gui: gui("tree-convert"), cli: cli("tree-convert"), python: python("tree_convert") },
  "tree-rename": { gui: gui("tree-rename"), cli: cli("tree-rename"), python: python("tree_rename") },
  "tree-infer": { gui: gui("tree-infer"), cli: cli("tree-infer"), python: python("tree_infer") },
  "tree-summary": { gui: gui("tree-summary"), cli: cli("tree-summary"), python: python("tree_summary") },
  "tree-distance": { gui: gui("tree-distance"), cli: cli("tree-distance"), python: python("tree_distance") },
  "sequence-id": { gui: gui("sequence-id"), cli: cli("sequence-id"), python: python("sequence_id") },
  "sequence-map": { gui: gui("sequence-id-map"), cli: cli("sequence-map"), python: python("sequence_id") },
  "sequence-rename": { gui: gui("sequence-rename"), cli: cli("sequence-rename"), python: python("sequence_rename") },
  "sequence-extract": {
    gui: gui("sequence-extract"),
    cli: cli("sequence-extract"),
    python: python("sequence_extract"),
  },
  "sequence-filter": { gui: gui("sequence-filter"), cli: cli("sequence-filter"), python: python("sequence_filter") },
  "sequence-remove": {
    gui: gui("sequence-remove"),
    cli: cli("sequence-remove"),
    python: python("sequence_remove"),
  },
  "sequence-translate": {
    gui: gui("sequence-translate"),
    cli: cli("sequence-translate"),
    python: python("sequence_translation"),
  },
  "sequence-transpose": {
    gui: gui("sequence-transpose"),
    cli: cli("sequence-transpose"),
    python: python("sequence_transpose"),
  },
  reproducibility: {
    gui: gui("reproducibility"),
    cli: cli("reproducibility"),
    python: [{ href: "/docs/api-usage/python/plots_reports/#reproducibility" }],
  },
} satisfies Record<string, FeatureGuides>;

export type Feature = keyof typeof featureGuides;
