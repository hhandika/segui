enum PlatformType { isDesktop, isMobile }

enum GenomicOperationType {
  readSummary,
  contigSummary,
  mafConversion,
  mafSummary,
}

const Map<GenomicOperationType, String> genomicOperationMap = {
  GenomicOperationType.readSummary: 'Summarize genomic reads',
  GenomicOperationType.contigSummary: 'Summarize genomic contigs',
  GenomicOperationType.mafConversion: 'Convert MAF alignments',
  GenomicOperationType.mafSummary: 'Summarize MAF alignments',
};

const List<String> sequenceReadFormat = [
  'Auto',
  'FASTQ',
  'GZip',
];

const List<String> contigFormat = [
  'Auto',
  'FASTA',
  'GZip',
];

const List<String> sequenceReadSummaryMode = [
  'Complete',
  'Basic',
  'Minimal',
];

/// Quality-check profiles for raw reads, keyed by the SEGUL option name.
const Map<String, String> sequenceReadQcProfiles = {
  'auto': 'Auto',
  'short-wgs': 'Short (WGS)',
  'amplicon': 'Amplicon / Capture',
  'long-ont': 'Long (ONT)',
  'long-hifi': 'Long (HiFi)',
};

/// Quality score offsets for raw reads. Auto detects it from the reads.
const List<String> sequenceReadPhredOffset = [
  'Auto',
  '33',
  '64',
];

/// Preset numbers of distinct sequences kept to estimate read duplication.
/// The first matches SEGUL's default.
const Map<String, int> sequenceReadDupSketchSizes = {
  '100k': 100000,
  '500k': 500000,
  '1M': 1000000,
};

/// Option to enter a duplication sketch size not in the presets.
const String customDupSketchSize = 'Custom';

enum AlignmentOperationType {
  concatenation,
  conversion,
  filter,
  partition,
  summary,
  split,
  distance,
  trimming,
  unalignment,
}

const Map<AlignmentOperationType, String> alignmentOperationMap = {
  AlignmentOperationType.concatenation: 'Concatenate alignments',
  AlignmentOperationType.conversion: 'Convert alignments',
  AlignmentOperationType.partition: 'Convert partition',
  AlignmentOperationType.filter: 'Filter alignments',
  AlignmentOperationType.split: 'Split alignments',
  AlignmentOperationType.summary: 'Summarize alignments',
  AlignmentOperationType.distance: 'Compute genetic distances',
  AlignmentOperationType.trimming: 'Trim alignments',
  AlignmentOperationType.unalignment: 'Unalign sequences',
};

enum SequenceOperationType {
  extraction,
  idExtraction,
  removal,
  renaming,
  translation,
  addition,
  filtering,
  transposition,
}

const Map<SequenceOperationType, String> sequenceOperationMap = {
  SequenceOperationType.extraction: 'Extract sequences',
  SequenceOperationType.idExtraction: 'Extract and map sequence IDs',
  SequenceOperationType.removal: 'Remove sequences',
  SequenceOperationType.renaming: 'Rename sequence IDs',
  SequenceOperationType.translation: 'Translate sequences',
  SequenceOperationType.addition: 'Add sequences',
  SequenceOperationType.filtering: 'Filter sequences',
  SequenceOperationType.transposition: 'Transpose sequences',
};

enum TreeOperationType { conversion, renaming, inference, summary, distance }

const Map<TreeOperationType, String> treeOperationMap = {
  TreeOperationType.conversion: 'Convert tree formats',
  TreeOperationType.renaming: 'Rename tree tips',
  TreeOperationType.inference: 'Infer trees',
  TreeOperationType.summary: 'Summarize trees',
  TreeOperationType.distance: 'Compare trees',
};

/// Tree distance metrics, keyed by the SEGUL metric name.
const Map<String, String> treeDistanceMetrics = {
  'rf': 'Robinson-Foulds (RF)',
  'nrf': 'Normalized Robinson-Foulds (nRF)',
  'wrf': 'Weighted Robinson-Foulds (wRF)',
  'kf': 'Branch score (KF)',
};

/// What input trees are compared with.
const Map<String, String> treeDistanceModes = {
  'all': 'Each other',
  'target': 'A target tree',
  'against': 'Another set of trees',
};

/// Tree summary methods, keyed by the SEGUL method name.
const Map<String, String> treeSummaryMethods = {
  'mcc': 'Maximum clade credibility (MCC)',
  'mrc': 'Majority-rule consensus',
  'mre': 'Extended majority-rule consensus',
  'strict': 'Strict consensus',
  'map': 'Maximum a posteriori topology (MAP)',
  'target': 'Annotate a target tree',
};

/// Whether summary [method] builds a consensus from clade frequencies.
bool isConsensusSummary(String method) =>
    method == 'mrc' || method == 'mre' || method == 'strict';

/// Whether summary [method] picks one of the input trees.
bool isSelectedTreeSummary(String method) => method == 'mcc' || method == 'map';

/// Whether input trees are read as rooted, keyed by the SEGUL name.
/// Which trees to keep from each file after burn-in, keyed by the SEGUL name.
const Map<String, String> treeSubsampleModes = {
  'none': 'All trees',
  'sample': 'Evenly spaced',
  'thin': 'Every N-th tree',
};

const Map<String, String> treeRootedModes = {
  'auto': 'Detect from trees',
  'rooted': 'Rooted',
  'unrooted': 'Unrooted',
};

/// How clade credibility is scored for MCC and MAP, keyed by the SEGUL name.
const Map<String, String> treeMccScorings = {
  'log-product': 'Product of clade support',
  'sum': 'Sum of clade support',
};

/// Summary branch lengths and node heights, keyed by the SEGUL name.
const Map<String, String> treeSummaryBranchLengths = {
  'mean': 'Mean',
  'median': 'Median',
  'ca': 'Common ancestor heights',
  'keep': 'Keep from the chosen tree',
  'none': 'None',
};

/// Support value formats, keyed by the SEGUL name.
const Map<String, String> treeSupportFormats = {
  'proportion': 'Proportion (0 to 1)',
  'percent': 'Percent (0 to 100)',
};

/// Where support values are written, keyed by the SEGUL name.
const Map<String, String> treeSupportPlacements = {
  'auto': 'Auto',
  'annotation': 'Annotations',
  'label': 'Node labels',
  'both': 'Both',
};

/// Tree inference methods, keyed by the SEGUL method name.
const Map<String, String> treeMethods = {
  'nj': 'Neighbor-Joining (NJ)',
  'bionj': 'BIONJ',
  'upgma': 'UPGMA',
  'parsimony': 'Maximum Parsimony',
};

/// Whether [method] builds trees from a distance matrix.
bool isDistanceTreeMethod(String method) => method != 'parsimony';

/// Maximum Parsimony search strategies, keyed by the SEGUL name.
const Map<String, String> parsimonySearches = {
  'auto': 'Auto',
  'exact': 'Exact (branch and bound)',
  'heuristic': 'Heuristic',
};

/// Maximum Parsimony branch swapping, keyed by the SEGUL name.
const Map<String, String> parsimonySwaps = {
  'tbr': 'TBR',
  'spr': 'SPR',
  'nni': 'NNI',
  'none': 'None',
};

/// Maximum Parsimony gap handling, keyed by the SEGUL name.
const Map<String, String> parsimonyGapModes = {
  'missing': 'Missing data',
  'fifth': 'Fifth state',
};

/// Maximum Parsimony branch lengths, keyed by the SEGUL name.
const Map<String, String> parsimonyBranchLengths = {
  'acctran': 'ACCTRAN',
  'deltran': 'DELTRAN',
  'none': 'None',
};

/// Tree rooting methods, keyed by the SEGUL name.
const Map<String, String> treeRootings = {
  'none': 'Unrooted',
  'midpoint': 'Midpoint',
  'outgroup': 'Outgroup',
};

/// Tree input formats, keyed by the SEGUL format name.
const Map<String, String> treeInputFormat = {
  'auto': 'Auto',
  'newick': 'Newick',
  'enewick': 'Extended Newick',
  'nexus': 'NEXUS',
  'phyloxml': 'PhyloXML',
  'nexml': 'NeXML',
};

/// Tree output formats, keyed by the SEGUL format name.
const Map<String, String> treeOutputFormat = {
  'newick': 'Newick',
  'enewick': 'Extended Newick',
  'nexus': 'NEXUS',
  'phyloxml': 'PhyloXML',
  'nexml': 'NeXML',
};

const List<String> inputFormat = [
  'Auto',
  'FASTA',
  'NEXUS',
  'PHYLIP',
];

const List<String> outputFormat = [
  'FASTA',
  'NEXUS',
  'PHYLIP',
];

enum PartitionFormat { charset, nexus, raxml }

const List<String> partitionFormat = [
  'Charset',
  'NEXUS',
  'RaXML',
];

const List<String> dataType = [
  'DNA',
  'AA',
  'Ignore',
];

const List<String> summaryInt = ["1", "2", "5", "10"];

/// Output formats for tasks that write unaligned sequences.
const List<String> fastaOutputFormat = ['FASTA'];

/// Output formats for MAF conversion.
const List<String> mafOutputFormat = ['FASTA', 'NEXUS', 'PHYLIP'];

/// How MAF blocks are grouped without a BED file, keyed by the SEGUL value.
const Map<String, String> mafGroupingOptions = {
  'block': 'One file per block',
  'chrom': 'One file per chromosome',
};

/// Pairwise distance models, keyed by the SEGUL model name.
const Map<String, String> distanceModels = {
  'p': 'Uncorrected p-distance',
  'jc69': 'Jukes-Cantor (JC69)',
  'k2p': 'Kimura 2-parameter (K2P), DNA only',
  'tn93': 'Tamura-Nei (TN93), DNA only',
  'poisson': 'Poisson, amino acid only',
};

/// Distance models that SEGUL accepts for [datatype].
List<String> distanceModelsFor(String datatype) {
  switch (datatype) {
    case 'DNA':
      return const ['p', 'jc69', 'k2p', 'tn93'];
    case 'AA':
      return const ['p', 'jc69', 'poisson'];
    default:
      return const [];
  }
}

/// Distance matrix triangles, keyed by the SEGUL option name.
const Map<String, String> distanceMatrixTriangles = {
  'full': 'Full matrix',
  'lower': 'Lower triangle',
  'upper': 'Upper triangle',
};

/// Distance matrix diagonals, keyed by the SEGUL option name.
const Map<String, String> distanceMatrixDiagonals = {
  'zero': 'Zero',
  'blank': 'Blank',
  'na': 'NA',
};

/// Diagonals of the group mean matrices, keyed by the SEGUL option name.
/// Sample matrices hold zero with `mean` and `max`.
const Map<String, String> distanceGroupMatrixDiagonals = {
  'mean': 'Mean within the group',
  'max': 'Highest within the group',
  ...distanceMatrixDiagonals,
};

/// Ways to assign samples to groups, such as populations or species,
/// for group mean distances.
const Map<String, String> distanceGroupingMethods = {
  'none': 'No grouping',
  'auto': 'Detect from sample names',
  'delimiter': 'Split sample names',
  'regex': 'Regular expression',
  'file': 'Group file (CSV or TSV)',
};

const List<String> readingFrame = ["1", "2", "3"];

const List<String> translationTable = [
  "Standard Code", // Table 1
  "Vertebrate Mitochondrial Code", // Table 2
  "Yeast Mitochondrial Code", // Table 3
  "Mold, Protozoan, and Coelenterate Mitochondrial Code and the Mycoplasma/Spiroplasma Code", // Table 4
  "Invertebrate Mitochondrial Code", // Table 5
  "Ciliate, Dasycladacean and Hexamita Nuclear Code", // Table 6
  "Echinoderm and Flatworm Mitochondrial Code", // Table 9
  "Euplotid Nuclear Code", // Table 10
  "Bacterial, Archaeal and Plant Plastid Code", // Table 11
  "Alternative Yeast Nuclear Code", // Table 12
  "Ascidian Mitochondrial Code", // Table 13
  "Alternative Flatworm Mitochondrial Code", // Table 14
  "Chlorophycean Mitochondrial Code", // Table 16
  "Trematode Mitochondrial Code", // Table 21
  "Scenedesmus obliquus Mitochondrial Code", // Table 22
  "Thraustochytrium Mitochondrial Code", // Table 23
  "Rhabdopleuridae Mitochondrial Code", // Table 24
  "Candidate Division SR1 and Gracilibacteria Code", // Table 25
  "Pachysolen tannophilus Nuclear Code", // Table 26
  "Mesodinium Nuclear Code", // Table 29
  "Peritrich Nuclear Code", // Table 30
  "Cephalodiscidae Mitochondrial UAA-Tyr Code", // Table 33
];

/// Match NCBI translation table to the corresponding index
/// We use list index to represent the translation table
/// then convert to matching NCBI table number
/// Internally segul API uses String to parse
/// the translation table number to Genetic Code
/// enum. Dart is zero-based index, so we start from 0.
const Map<int, String> translationTableMap = {
  0: "1",
  1: "2",
  2: "3",
  3: "4",
  4: "5",
  5: "6",
  6: "9",
  7: "10",
  8: "11",
  9: "12",
  10: "13",
  11: "14",
  12: "16",
  13: "21",
  14: "22",
  15: "23",
  16: "24",
  17: "25",
  18: "26",
  19: "29",
  20: "30",
  21: "33",
};
