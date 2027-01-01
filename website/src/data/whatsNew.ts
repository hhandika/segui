/// Content of the What's new page, shared with the news on the landing page.
/// "Before" is SEGUL v0.20.0, described in Handika and Esselstyn 2024.
import treeScreenshot from "../assets/screenshots/gui/tree-dated-large.webp";
import alignmentScreenshot from "../assets/showcase/segui-desktop-alignment.webp";
import { tools } from "./site";

export const whatsNewPath = "/docs/whats-new/";

/// The paper that "before" refers to.
export const paper = {
  authors: "Handika & Esselstyn",
  year: 2024,
  journal: "Molecular Ecology Resources",
  url: "https://doi.org/10.1111/1755-0998.13964",
};

/// The three major advances. Without `image`, a card shows the shared report.
export const advances = [
  {
    title: "From alignments to trees",
    before: "Stopped at alignments",
    now: "Infer, summarize, compare, and view trees",
    href: `${whatsNewPath}#from-alignments-to-trees`,
    image: treeScreenshot,
    alt: "SEGUI tree viewer showing a dated rodent tree with colored and labeled genera and the geologic timescale",
  },
  {
    title: "View data and compose figures",
    before: "Text and CSV viewer",
    now: "Interactive viewers and a figure composer",
    href: `${whatsNewPath}#view-data-and-compose-figures`,
    image: alignmentScreenshot,
    alt: "SEGUI alignment viewer showing a UCE locus with colored bases",
  },
  {
    title: "Reproducible in every interface",
    before: "Log files",
    now: "The same report from the app, command line, Python, and AI agents",
    href: `${whatsNewPath}#reproducible-in-every-interface`,
  },
];

interface ViewerShot {
  /// Path under `src/assets/screenshots/`.
  src: string;
  alt: string;
}

export interface Viewer {
  id: string;
  title: string;
  text: string;
  href: string;
  shots: { desktop: ViewerShot; phone?: ViewerShot; terminal?: ViewerShot };
}

/// Viewers in the gallery. Tables have no terminal viewer.
export const viewers: Viewer[] = [
  {
    id: "alignment",
    title: "Alignments",
    text: "Scan a whole alignment, then zoom in to single bases.",
    href: "/docs/features/viewers/alignment/",
    shots: {
      desktop: { src: "gui/viewer-alignment-large.webp", alt: "SEGUI alignment viewer on a desktop showing aligned bases of a UCE locus" },
      phone: { src: "gui/viewer-alignment-small.webp", alt: "SEGUI alignment viewer on a phone showing aligned bases of a UCE locus" },
      terminal: { src: "cli/view-align.webp", alt: "SEGUL alignment viewer showing a concatenated DNA alignment with colored bases" },
    },
  },
  {
    id: "tree",
    title: "Trees",
    text: "Read support, dates, and node bars on a geologic timescale.",
    href: "/docs/features/viewers/tree/",
    shots: {
      desktop: { src: "gui/viewer-tree-large.webp", alt: "SEGUI tree viewer on a desktop with a dated tree, node bars, and a geologic timescale" },
      phone: { src: "gui/viewer-tree-small.webp", alt: "SEGUI tree viewer on a phone with a dated tree and node bars" },
      terminal: { src: "cli/view-tree.webp", alt: "SEGUL tree viewer showing a dated tree of 31 rodents with node bars and the geologic timescale" },
    },
  },
  {
    id: "tanglegram",
    title: "Tanglegram",
    text: "Compare two trees side by side and find the samples that moved.",
    href: "/docs/features/viewers/tree/#tanglegrams",
    shots: {
      desktop: { src: "gui/viewer-tanglegram-large.webp", alt: "SEGUI on a desktop with two rodent trees side by side and moved tips linked in red" },
      phone: { src: "gui/viewer-tanglegram-small.webp", alt: "SEGUI on a phone with two rodent trees side by side and moved tips linked in red" },
      terminal: { src: "cli/view-tanglegram.webp", alt: "SEGUL tree viewer showing two trees of 11 rodents facing each other, with lines between matching tips" },
    },
  },
  {
    id: "maf",
    title: "Genome alignments",
    text: "Step through the blocks of a MAF file and see which species they cover.",
    href: "/docs/features/viewers/maf/",
    shots: {
      desktop: { src: "gui/viewer-maf-large.webp", alt: "SEGUI MAF viewer on a desktop with the overview, block list, and grid of one block" },
      phone: { src: "gui/viewer-maf-small.webp", alt: "SEGUI MAF viewer on a phone" },
      terminal: { src: "cli/view-maf.webp", alt: "SEGUL MAF viewer showing a list of alignment blocks and the colored bases of one block" },
    },
  },
  {
    id: "reads",
    title: "Read quality",
    text: "Check the quality of each sample and compare samples.",
    href: "/docs/features/viewers/reports/#explore-other-reports",
    shots: {
      desktop: { src: "gui/genomic-read-report-large.webp", alt: "SEGUI read report on a desktop with a list of samples and a chart of quality along the reads" },
      phone: { src: "gui/genomic-read-report-small.webp", alt: "SEGUI read report on a phone with a chart of quality along the reads" },
      terminal: { src: "cli/view-summary-reads.webp", alt: "SEGUL summary viewer table of six FASTQ samples with reads, bases, GC content, and quality" },
    },
  },
  {
    id: "report",
    title: "Alignment reports",
    text: "See totals for all loci, then sort and plot single loci or taxa.",
    href: "/docs/features/viewers/reports/",
    shots: {
      desktop: { src: "gui/viewer-summary-report-large.webp", alt: "SEGUI alignment report on a desktop with totals for 4,040 loci" },
      phone: { src: "gui/viewer-summary-report-small.webp", alt: "SEGUI alignment report on a phone with totals for 4,040 loci" },
      terminal: { src: "cli/view-summary-overview.webp", alt: "SEGUL summary viewer overview with alignment totals, a matrix completeness chart, and a character count chart" },
    },
  },
  {
    id: "table",
    title: "Tables",
    text: "Open CSV and TSV files, with bars that make outliers easy to spot.",
    href: "/docs/features/viewers/tables/",
    shots: {
      desktop: { src: "gui/viewer-table-large.webp", alt: "SEGUI table viewer on a desktop with the summary of each taxon and bars behind the numbers" },
      phone: { src: "gui/viewer-table-small.webp", alt: "SEGUI table viewer on a phone" },
    },
  },
];

/// Smaller additions, shown as tiles.
export const additions = [
  { title: "Download data", description: "Reads, sequences, and assemblies from GenBank and ENA.", href: "/docs/cli-usage/download/" },
  { title: "AI agents", description: "Run SEGUL from Claude, Codex, and others. Results stay private by default.", href: "/docs/agent-usage/intro/" },
  { title: "Read quality", description: "Duplication, adapters, and checks for short and long reads.", href: "/docs/features/genomics/#read-summary" },
  { title: "Genome alignments", description: "Turn MAF files into loci, or summarize them.", href: "/docs/features/genomics/#maf-conversion" },
  { title: "Genetic distances", description: "Five models, with means for each group.", href: "/docs/features/alignments/#alignment-distance" },
  { title: "Unalign", description: "Strip gaps to realign your sequences.", href: "/docs/features/alignments/#alignment-unalignment" },
];

/// Tasks already in v0.20.0, matching its commands.
const existing = new Set([
  "Concatenate alignments",
  "Convert alignments",
  "Filter alignments",
  "Convert partition",
  "Split alignments",
  "Summarize alignments",
  "Extract sequences",
  "Extract and map sequence IDs",
  "Remove sequences",
  "Rename sequence IDs",
  "Translate sequences",
  "Summarize genomic reads",
  "Summarize genomic contigs",
]);

/// Familiar tools for a similar task, checked against their documentation.
/// Tasks without a close match have an empty list.
/// `*` marks tools that read one file at a time for a task where SEGUL reads many.
/// `+` marks tools that combine the results of many files into one output.
/// `^` marks tools that extract one sample per run.
const similar: Record<string, string[]> = {
  "Concatenate alignments": ["AMAS", "goalign", "phyluce"],
  "Convert alignments": ["AMAS", "goalign*", "phyluce"],
  "Compute genetic distances": ["ape*", "scikit-bio*", "goalign*"],
  "Filter alignments": ["phyluce"],
  "Convert partition": [],
  "Split alignments": ["AMAS", "goalign", "phyluce"],
  "Summarize alignments": ["AMAS", "goalign*", "phyluce"],
  "Trim alignments": ["trimAl*", "ClipKIT*", "AMAS"],
  "Unalign sequences": ["goalign*", "SeqKit+"],
  "Add sequences": ["goalign"],
  "Extract sequences": ["SeqKit+", "goalign*", "phyluce"],
  "Extract and map sequence IDs": ["SeqKit"],
  "Filter sequences": ["SeqKit+"],
  "Remove sequences": ["AMAS", "SeqKit+"],
  "Rename sequence IDs": ["SeqKit+", "goalign*"],
  "Translate sequences": ["AMAS", "SeqKit+", "goalign*"],
  "Transpose sequences": ["phyluce^"],
  "Summarize genomic reads": ["FastQC", "fastp*", "fastplong*"],
  "Summarize genomic contigs": ["QUAST", "SeqKit"],
  "Convert MAF alignments": ["mafsInRegion", "Biopython*", "MafFilter*", "mafTools*"],
  "Summarize MAF alignments": ["mafTools*", "MafFilter*"],
  "Convert tree formats": ["gotree*"],
  "Rename tree tips": ["gotree*"],
  "Infer trees": ["RapidNJ*", "FastME*"],
  "Summarize trees": ["TreeAnnotator*", "SumTrees", "IQ-TREE*"],
  "Compare trees": ["RAxML-NG", "IQ-TREE*", "gotree*"],
};

/// Tasks outside the tool list of the landing page. All are new.
const extra = [
  { title: "Collapse weak branches", docs: "/docs/cli-usage/tree-collapse/", group: "Trees", similar: ["gotree*"] },
  { title: "Download reads", docs: "/docs/cli-usage/download/", group: "Downloads", similar: ["fastq-dl", "Kingfisher"] },
  { title: "Download sequences and assemblies", docs: "/docs/cli-usage/download/", group: "Downloads", similar: ["Entrez Direct", "NCBI Datasets"] },
  { title: "View alignments", docs: "/docs/features/viewers/alignment/", group: "Viewers and figures", similar: ["AliView"] },
  { title: "View trees", docs: "/docs/features/viewers/tree/", group: "Viewers and figures", similar: ["FigTree"] },
  { title: "View genome alignments (MAF)", docs: "/docs/features/viewers/maf/", group: "Viewers and figures", similar: [] },
  { title: "Explore summary reports", docs: "/docs/features/viewers/reports/", group: "Viewers and figures", similar: [] },
  { title: "Compose figures", docs: "/docs/gui-usage/viewer-figures/", group: "Viewers and figures", similar: [] },
  { title: "Verify and rerun analyses", docs: "/docs/features/reproducibility/", group: "Reproducibility", similar: [] },
];

const groupNames = { alignment: "Alignments", sequence: "Sequences", genomics: "Genomics", tree: "Trees" };

const tasks = [
  ...tools.map(({ title, docs, category }) => {
    // Fail the build when a new tool is missing here.
    if (!(title in similar)) throw new Error(`Add "${title}" to similar tools in whatsNew.ts`);
    return { title, docs, group: groupNames[category], similar: similar[title], isNew: !existing.has(title) };
  }),
  ...extra.map((task) => ({ ...task, isNew: true })),
];

export const taskGroups = [...new Set(tasks.map((task) => task.group))].map((name) => ({
  name,
  tasks: tasks.filter((task) => task.group === name),
}));

export const taskCounts = { all: tasks.length, added: tasks.filter((task) => task.isNew).length };

/// `source` needs a build from source, `wsl` runs the Linux version through
/// WSL, and `none` means that its documentation mentions no version.
export type OsCell = "yes" | "source" | "wsl" | "none";

interface OsTool {
  name: string;
  /// Where the support was checked.
  href: string;
  /// Number of a note below the table.
  note?: number;
  linux: OsCell;
  macos: OsCell;
  windows: OsCell;
  /// Systems with a version for ARM computers.
  arm?: ("linux" | "macos" | "windows")[];
  /// Systems of a native mobile app.
  mobile?: string;
}

const all = { linux: "yes", macos: "yes", windows: "yes" } as const;
const anyArm = ["linux", "macos", "windows"] as const;

/// Operating systems of SEGUL and the tools on the page, checked in December 2026.
export const osSupport: { isOurs: boolean; tools: OsTool[] }[] = [
  {
    isOurs: true,
    tools: [
      { name: "SEGUL", href: "/docs/installation/install_cli/", note: 1, ...all, arm: [...anyArm] },
      { name: "SEGUI", href: "/docs/installation/install_gui/", ...all, arm: ["linux", "macos"], mobile: "Android, iOS, iPadOS" },
      { name: "PySEGUL", href: "/docs/api-usage/python/intro/", note: 2, ...all, arm: [...anyArm] },
    ],
  },
  {
    isOurs: false,
    tools: [
      { name: "ape", href: "https://cran.r-project.org/package=ape", ...all, arm: ["macos"] },
      { name: "Biopython", href: "https://biopython.org/wiki/Download", ...all, arm: [...anyArm] },
      { name: "ClipKIT", href: "https://jlsteenwyk.com/ClipKIT/", ...all, arm: [...anyArm] },
      { name: "FastQC", href: "https://www.bioinformatics.babraham.ac.uk/projects/download.html", ...all },
      { name: "IQ-TREE", href: "https://iqtree.github.io/", ...all, arm: ["linux", "macos"] },
      { name: "scikit-bio", href: "https://scikit.bio/install.html", ...all, arm: [...anyArm] },
      { name: "SeqKit", href: "https://bioinf.shenwei.me/seqkit/download/", ...all, arm: [...anyArm] },
      { name: "TreeAnnotator", href: "https://beast.community/installing", ...all, arm: ["macos"] },
      { name: "trimAl", href: "https://trimal.readthedocs.io/en/latest/installation.html", ...all, arm: ["linux", "macos"] },
      { name: "mafsInRegion", href: "https://hgdownload.soe.ucsc.edu/downloads.html#utilities_downloads", ...all, windows: "wsl", arm: ["linux", "macos"] },
      { name: "RAxML-NG", href: "https://github.com/amkozlov/raxml-ng", ...all, windows: "wsl", arm: ["macos"] },
      { name: "fastp", href: "https://github.com/OpenGene/fastp", linux: "yes", macos: "source", windows: "none" },
    ],
  },
];

export const strengths = [
  "Thousands of files in one run",
  "Fast, with low memory for most tasks",
  "One tool from reads to trees",
  "Native on phones and tablets, as well as computers and clusters",
  "Official AI agent support",
  "Reproducible in every interface",
];

export const limits = [
  { text: "No maximum likelihood or Bayesian trees", use: "IQ-TREE, RAxML-NG, or BEAST" },
  { text: "Does not align sequences or assemble reads", use: "MAFFT or SPAdes" },
  { text: "Checks reads but does not trim them", use: "fastp" },
  { text: "Five distance models", use: "ape, with 17 options for DNA" },
];
