/** Small illustrative datasets. The labels are the positions along the horizontal axis. */
export interface Plot {
  title: string;
  axis: string;
  measure: string;
  hint: string;
  labels: string[];
  values: number[];
  details: string[];
  shape?: "density" | "log" | "presence";
  internal?: number[];
}

const regions = ["A", "B", "C", "D", "E"];
const axis = "Reference region";
const blocks = [[4, 3], [5], [2, 6, 3], [2, 2], [4]];
const scores = [[12, 18], [24], [9, 21, 6], [15, 8], [12]];
const lengths = [80, 60, 90, 40, 75];
const gaps = [0, 15, 10, 10, 0];
const reverse = [1, 0, 2, 2, 0];
// Rows are species, columns are regions. Counts refer to blocks containing a species.
export const presence = [
  [2, 1, 3, 2, 1],
  [2, 1, 3, 1, 1],
  [2, 1, 2, 1, 1],
  [1, 1, 1, 0, 1],
  [0, 1, 1, 0, 0],
  [0, 0, 1, 0, 0],
];
const percent = (n: number, total: number) => Math.round((100 * n) / total);

export const maf: Plot[] = [
  {
    title: "Block score",
    axis,
    labels: regions,
    measure: "Highest block score",
    hint: "A peak can come from a single block. Compare scores from the same scoring system.",
    values: scores.map((group) => Math.max(...group)),
    details: scores.map(
      (group) =>
        `Block scores: ${group.join(", ")}. The highest is ${Math.max(...group)}.`,
    ),
  },
  {
    title: "Sequences",
    axis,
    labels: regions,
    measure: "Most sequences in one block",
    hint: "A region opens at its first block. Step through the others to find the largest one.",
    values: blocks.map((group) => Math.max(...group)),
    details: blocks.map(
      (group) =>
        `Sequences per block: ${group.join(", ")}. The largest block has ${Math.max(...group)}.`,
    ),
  },
  {
    title: "Aligned bases",
    axis,
    labels: regions,
    measure: "Aligned reference bases",
    hint: "Long blocks can cover many bases even where block density is low.",
    values: lengths,
    details: lengths.map(
      (n, i) =>
        `${n} reference bases across ${blocks[i].length} ${blocks[i].length === 1 ? "block" : "blocks"}.`,
    ),
  },
  {
    title: "Block density",
    axis,
    labels: regions,
    measure: "Overlapping blocks",
    hint: "Each block counts once in every region it overlaps. One long block can appear in several bars.",
    values: blocks.map((group) => group.length),
    details: blocks.map(
      (group, i) =>
        `Block count: ${group.length}. Together they cover ${lengths[i]} reference bases.`,
    ),
  },
  {
    title: "Insertion ratio",
    axis,
    labels: regions,
    measure: "Gaps in the reference (%)",
    hint: "Gaps in the reference mark inserted sequence in other rows.",
    values: gaps.map((n, i) => percent(n, n + lengths[i])),
    details: gaps.map(
      (n, i) =>
        `${n} of ${n + lengths[i]} alignment columns have a gap in the reference.`,
    ),
  },
  {
    title: "Reverse strand",
    axis,
    labels: regions,
    measure: "Blocks with a reverse-strand row (%)",
    hint: "A block counts once even if several sequences run in reverse.",
    values: reverse.map((n, i) => percent(n, blocks[i].length)),
    details: reverse.map(
      (n, i) =>
        `Blocks with at least one reverse-strand sequence: ${n} of ${blocks[i].length}.`,
    ),
  },
  {
    title: "Species presence",
    axis,
    labels: regions,
    measure: "Species 1–6, top to bottom",
    hint: "Follow a row across the heatmap. Darker cells show a species in more blocks. Numbers are percentages.",
    shape: "presence",
    values: blocks.map((group) => group.length),
    details: blocks.map(
      (group, i) =>
        `Species 3 appears in ${presence[2][i]} of ${group.length} blocks here.`,
    ),
  },
];

const depths = [
  [2, 4],
  [3, 5],
  [7, 5],
  [1, 3],
  [4, 6],
];
const branches = [6, 8, 4, 3, 1];
const internal = [2, 4, 2, 1, 1];
export const tree: Plot[] = [
  {
    title: "Root-to-tip",
    axis: "Tip rows, top to bottom",
    measure: "Mean distance from root",
    hint: "The highlighted range tracks the rows in view. Taller bars mean longer paths from the root on this branch-length scale.",
    labels: ["1–2", "3–4", "5–6", "7–8", "9–10"],
    values: depths.map(([a, b]) => (a + b) / 2),
    details: depths.map(
      ([a, b]) =>
        `Distances of ${a} and ${b} average ${(a + b) / 2} branch length units.`,
    ),
  },
  {
    title: "Lineages through time",
    axis: "Time from root",
    measure: "Lineages (log scale)",
    hint: "Follow the steps from the root. The log scale compresses large counts.",
    shape: "log",
    labels: ["0", "1", "2", "3", "4"],
    values: [2, 3, 5, 8, 10],
    details: [2, 3, 5, 8, 10].map(
      (n) => `${n} branches cross this point in time.`,
    ),
  },
  {
    title: "Tip depth density",
    axis: "Distance from root",
    measure: "Tip density",
    hint: "Peaks show common root-to-tip distances. Nearby tips contribute to the same peak.",
    shape: "density",
    labels: ["0", "2", "4", "6", "8"],
    values: [0.02, 0.12, 0.23, 0.13, 0.02],
    details: [
      "Few tips end near the root.",
      "Short paths are less frequent.",
      "Most paths cluster near 4 units.",
      "Some paths reach 6 units.",
      "Few paths extend this far.",
    ],
  },
  {
    title: "Branch lengths",
    axis: "Branch length (bin midpoint)",
    measure: "Branches",
    hint: "The striped portion counts internal branches within the total. The rest lead to tips.",
    labels: ["0.1", "0.3", "0.5", "0.7", "0.9"],
    values: branches,
    internal,
    details: branches.map(
      (n, i) =>
        `${internal[i]} internal + ${n - internal[i]} leading to tips = ${n} total.`,
    ),
  },
  {
    title: "Support",
    axis: "Support (%)",
    measure: "Nodes",
    hint: "A peak on the right means many nodes have high support. Check which support measure the tree supplies.",
    labels: ["60", "70", "80", "90", "100"],
    values: [1, 2, 3, 7, 4],
    details: [1, 2, 3, 7, 4].map((n) => `Nodes in this support range: ${n}.`),
  },
  {
    title: "Node age density",
    axis: "Node age (time units)",
    measure: "Node density",
    hint: "Peaks mark common branching ages in a dated tree. On the height scale the curve follows the tree’s time axis.",
    shape: "density",
    labels: ["0", "2", "4", "6", "8"],
    values: [0.04, 0.26, 0.1, 0.12, 0.01],
    details: [
      "Few nodes are this recent.",
      "The largest cluster is near age 2.",
      "Fewer nodes occur between peaks.",
      "A smaller cluster lies near age 6.",
      "Few nodes are this old.",
    ],
  },
];

export const summary: Plot[] = [
  {
    title: "Matrix completeness",
    axis: "Minimum share of taxa present",
    measure: "Loci meeting the threshold",
    labels: ["100%", "90%", "80%", "70%", "60%"],
    hint: "Each threshold includes the loci that meet stricter ones. Subtract adjacent counts to see how many loci you gain.",
    values: [3, 8, 12, 18, 20],
    details: [3, 8, 12, 18, 20].map(
      (n, i) => `${n} of 20 loci include at least ${10 - i} of 10 taxa.`,
    ),
  },
];
