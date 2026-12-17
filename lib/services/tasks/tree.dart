import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/input_cache.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/io/mobile_io.dart';
import 'package:segui/services/tasks/sequences.dart';
import 'package:segui/src/rust/api/progress.dart';
import 'package:segui/src/rust/api/tree.dart';

/// Tree files from [inputFiles]. Throws if a selected file is not a tree file.
List<String> treePaths(List<SegulInputFile> inputFiles) {
  final List<String> paths =
      IOServices().convertPathsToString(inputFiles, SegulType.phylogeneticTree);
  if (paths.isEmpty) {
    throw 'No input files';
  }
  for (final String path in paths) {
    if (!isTreePath(path)) {
      throw 'Not a tree file: ${p.basename(path)}';
    }
  }
  return paths;
}

class TreeConversionRunner {
  const TreeConversionRunner({
    required this.inputFiles,
    required this.outputDir,
    required this.inputFormat,
    required this.outputFormat,
    this.isTranslateSkipped = false,
    this.isAnnotationStripped = false,
    this.isGzipped = false,
    this.monitor,
  });

  final List<SegulInputFile> inputFiles;
  final Directory outputDir;

  /// A key of [treeInputFormat].
  final String inputFormat;

  /// A key of [treeOutputFormat].
  final String outputFormat;

  /// Write NEXUS trees without a TRANSLATE block.
  final bool isTranslateSkipped;
  final bool isAnnotationStripped;
  final bool isGzipped;

  /// Reports file progress and cancels the run. Null runs untracked.
  final RunMonitor? monitor;

  /// Returns the path of the report.
  Future<String> run() async {
    return TreeConversionServices(
      inputFiles: treePaths(inputFiles),
      inputFmt: inputFormat,
      outputDir: outputDir.path,
      outputFmt: outputFormat,
      noTranslate: isTranslateSkipped,
      stripAnnotations: isAnnotationStripped,
      gzip: isGzipped,
    ).convert(monitor: monitor ?? RunMonitor());
  }
}

class TreeRenamingRunner {
  const TreeRenamingRunner({
    required this.inputFiles,
    required this.outputDir,
    required this.inputFormat,
    required this.outputFormat,
    required this.option,
    this.value = '',
    this.replaceWith = '',
    this.isMatchAll = false,
    this.nameFile,
    this.isTranslateSkipped = false,
    this.isAnnotationStripped = false,
    this.isGzipped = false,
    this.monitor,
  });

  /// Tree files, plus the name file for [RenamingOptions.renameFile].
  final List<SegulInputFile> inputFiles;
  final Directory outputDir;

  /// A key of [treeInputFormat].
  final String inputFormat;

  /// A key of [treeOutputFormat].
  final String outputFormat;
  final RenamingOptions option;

  /// Text or regex to find.
  final String value;
  final String replaceWith;

  /// Remove or replace every regex match, not only the first.
  final bool isMatchAll;

  /// Name file to use when [inputFiles] has none, such as from a rerun.
  final String? nameFile;

  /// Write NEXUS trees without a TRANSLATE block.
  final bool isTranslateSkipped;
  final bool isAnnotationStripped;
  final bool isGzipped;

  /// Reports file progress and cancels the run. Null runs untracked.
  final RunMonitor? monitor;

  /// Returns the path of the report.
  Future<String> run() async {
    return TreeRenamingServices(
      inputFiles: treePaths(inputFiles),
      inputFmt: inputFormat,
      outputDir: outputDir.path,
      outputFmt: outputFormat,
      params: params,
      noTranslate: isTranslateSkipped,
      stripAnnotations: isAnnotationStripped,
      gzip: isGzipped,
    ).rename(monitor: monitor ?? RunMonitor());
  }

  TreeRenamingParams get params {
    return switch (option) {
      RenamingOptions.renameFile => TreeRenamingParams.renameId(
          nameFilePath(inputFiles, fallback: nameFile),
        ),
      RenamingOptions.removeString => TreeRenamingParams.removeStr(value),
      RenamingOptions.removeRegex =>
        TreeRenamingParams.removeRegex(value, isMatchAll),
      RenamingOptions.replaceString =>
        TreeRenamingParams.replaceStr(value, replaceWith),
      RenamingOptions.replaceRegex =>
        TreeRenamingParams.replaceRegex(value, replaceWith, isMatchAll),
    };
  }
}

class TreeInferenceRunner {
  const TreeInferenceRunner({
    required this.inputFiles,
    required this.inputFmt,
    required this.datatype,
    required this.outputDir,
    required this.method,
    required this.outputFormat,
    this.prefix = '',
    this.model = 'jc69',
    this.search = 'auto',
    this.swap = 'tbr',
    this.replicates = 10,
    this.gapMode = 'missing',
    this.branchLengths = 'acctran',
    this.bootstrap = 0,
    this.seed = 42,
    this.rooting = 'none',
    this.outgroup = '',
    this.isSingleFile = false,
    this.isTranslateSkipped = false,
    this.isGzipped = false,
    this.monitor,
  });

  final List<SegulInputFile> inputFiles;

  /// An entry of [inputFormat].
  final String inputFmt;

  /// DNA or AA.
  final String datatype;
  final Directory outputDir;

  /// A key of [treeMethods].
  final String method;

  /// A key of [treeOutputFormat].
  final String outputFormat;
  final String prefix;

  /// A key of [distanceModels]. Used by distance methods.
  final String model;

  /// Keys of [parsimonySearches], [parsimonySwaps], [parsimonyGapModes],
  /// and [parsimonyBranchLengths]. Used by Maximum Parsimony.
  final String search;
  final String swap;
  final int replicates;
  final String gapMode;
  final String branchLengths;

  /// Bootstrap replicates. Zero skips bootstrapping.
  final int bootstrap;
  final int seed;

  /// A key of [treeRootings].
  final String rooting;

  /// Comma-separated outgroup taxa, used when [rooting] is `outgroup`.
  final String outgroup;
  final bool isSingleFile;

  /// Write NEXUS trees without a TRANSLATE block.
  final bool isTranslateSkipped;
  final bool isGzipped;

  /// Reports file progress and cancels the run. Null runs untracked.
  final RunMonitor? monitor;

  /// Returns the path of the report.
  Future<String?> run() async {
    final List<String> paths = IOServices()
        .convertPathsToString(inputFiles, SegulType.standardSequence);
    if (paths.isEmpty) {
      throw 'No input files';
    }
    return TreeInferenceServices(
      inputFiles: paths,
      inputFmt: inputFmt,
      datatype: datatype,
      outputDir: outputDir.path,
      prefix: prefix.isEmpty ? null : prefix,
      method: method,
      model: model,
      search: search,
      swap: swap,
      replicates: BigInt.from(replicates),
      gapMode: gapMode,
      branchLengths: branchLengths,
      bootstrap: BigInt.from(bootstrap),
      seed: BigInt.from(seed),
      rooting: rooting,
      outgroup: outgroupTaxa(outgroup),
      outputFmt: outputFormat,
      singleFile: isSingleFile,
      noTranslate: isTranslateSkipped,
      gzip: isGzipped,
    ).infer(monitor: monitor ?? RunMonitor());
  }
}

class TreeSummaryRunner {
  const TreeSummaryRunner({
    required this.inputFiles,
    required this.outputDir,
    required this.inputFormat,
    required this.method,
    required this.outputFormat,
    this.prefix = '',
    this.targetTree,
    this.burnin = '0',
    this.minCladeProb,
    this.rootedMode = 'auto',
    this.mccScoring = 'log-product',
    this.branchLengths = 'mean',
    this.supportFormat = 'proportion',
    this.supportPlacement = 'auto',
    this.hpdLevel = 0.95,
    this.isAnnotationSummarized = true,
    this.isPartialTaxaAllowed = false,
    this.rooting = 'none',
    this.outgroup = '',
    this.isTranslateSkipped = false,
    this.isAnnotationStripped = false,
    this.isGzipped = false,
    this.monitor,
  });

  final List<SegulInputFile> inputFiles;
  final Directory outputDir;

  /// A key of [treeInputFormat].
  final String inputFormat;

  /// A key of [treeSummaryMethods].
  final String method;

  /// A key of [treeOutputFormat].
  final String outputFormat;
  final String prefix;

  /// Tree file to annotate when [method] is `target`.
  final String? targetTree;

  /// Trees to drop from the start of each file: a count, a percentage such
  /// as `10%`, or a fraction.
  final String burnin;

  /// Minimum clade frequency for consensus methods. Null uses the default.
  final double? minCladeProb;

  /// Keys of [treeRootedModes], [treeMccScorings],
  /// [treeSummaryBranchLengths], [treeSupportFormats], and
  /// [treeSupportPlacements].
  final String rootedMode;
  final String mccScoring;
  final String branchLengths;
  final String supportFormat;
  final String supportPlacement;

  /// HPD interval level from 0 to below 1. Zero skips HPD intervals.
  final double hpdLevel;
  final bool isAnnotationSummarized;
  final bool isPartialTaxaAllowed;

  /// A key of [treeRootings].
  final String rooting;

  /// Comma-separated outgroup taxa, used when [rooting] is `outgroup`.
  final String outgroup;

  /// Write NEXUS trees without a TRANSLATE block.
  final bool isTranslateSkipped;
  final bool isAnnotationStripped;
  final bool isGzipped;

  /// Reports file progress and cancels the run. Null runs untracked.
  final RunMonitor? monitor;

  /// Returns the path of the report.
  Future<String?> run() async {
    return TreeSummaryServices(
      inputFiles: treePaths(inputFiles),
      inputFmt: inputFormat,
      outputDir: outputDir.path,
      prefix: prefix.isEmpty ? null : prefix,
      method: method,
      targetTree: method == 'target' ? targetTree : null,
      burnin: burnin.trim().isEmpty ? '0' : burnin.trim(),
      minCladeProb: minCladeProb,
      rootedMode: rootedMode,
      mccScoring: mccScoring,
      branchLengths: branchLengths,
      supportFormat: supportFormat,
      supportPlacement: supportPlacement,
      hpdLevel: hpdLevel,
      summarizeAnnotations: isAnnotationSummarized,
      allowPartialTaxa: isPartialTaxaAllowed,
      rooting: rooting,
      outgroup: outgroupTaxa(outgroup),
      outputFmt: outputFormat,
      noTranslate: isTranslateSkipped,
      stripAnnotations: isAnnotationStripped,
      gzip: isGzipped,
    ).summarize(monitor: monitor ?? RunMonitor());
  }
}

class TreeDistanceRunner {
  const TreeDistanceRunner({
    required this.inputFiles,
    required this.outputDir,
    required this.inputFormat,
    required this.metrics,
    this.prefix = '',
    this.targetTree,
    this.againstFiles = const [],
    this.burnin = '0',
    this.subsampleMode = 'none',
    this.subsampleCount = '',
    this.rootedMode = 'auto',
    this.isPartialTaxaAllowed = false,
    this.triangle = 'full',
    this.diagonal = 'zero',
    this.isLongFormat = false,
    this.monitor,
  });

  final List<SegulInputFile> inputFiles;
  final Directory outputDir;

  /// A key of [treeInputFormat].
  final String inputFormat;

  /// Keys of [treeDistanceMetrics].
  final List<String> metrics;
  final String prefix;

  /// Tree to compare every input tree with. Null compares the input trees
  /// with each other or with [againstFiles].
  final String? targetTree;

  /// Tree files to compare the input trees with.
  final List<String> againstFiles;

  /// Trees to drop from the start of each file: a count, a percentage such
  /// as `10%`, or a fraction.
  final String burnin;

  /// A key of [treeSubsampleModes].
  final String subsampleMode;

  /// Trees to keep, or the interval between kept trees, unless
  /// [subsampleMode] is `none`.
  final String subsampleCount;

  /// A key of [treeRootedModes].
  final String rootedMode;
  final bool isPartialTaxaAllowed;

  /// Keys of [distanceMatrixTriangles] and [distanceMatrixDiagonals].
  final String triangle;
  final String diagonal;

  /// Also write every pairwise distance as a long table.
  final bool isLongFormat;

  /// Reports file progress and cancels the run. Null runs untracked.
  final RunMonitor? monitor;

  /// Returns the path of the report.
  Future<String?> run() async {
    if (metrics.isEmpty) {
      throw 'No distance metrics';
    }
    return TreeDistanceServices(
      inputFiles: treePaths(inputFiles),
      inputFmt: inputFormat,
      outputDir: outputDir.path,
      prefix: prefix.isEmpty ? null : prefix,
      metrics: metrics,
      targetTree: targetTree,
      againstFiles: againstFiles,
      burnin: burnin.trim().isEmpty ? '0' : burnin.trim(),
      subsample: treeSubsampleSpec(subsampleMode, subsampleCount),
      rootedMode: rootedMode,
      allowPartialTaxa: isPartialTaxaAllowed,
      triangle: triangle,
      diagonal: diagonal,
      longFormat: isLongFormat,
    ).compute(monitor: monitor ?? RunMonitor());
  }
}

/// The subsample SEGUL reads: `none`, `thin:<n>`, or `sample:<n>`.
String treeSubsampleSpec(String mode, String count) {
  return mode == 'none' ? 'none' : '$mode:${count.trim()}';
}

/// The mode and count in a SEGUL subsample such as `thin:100`, or null when
/// [spec] is not one.
(String, String)? parseTreeSubsample(String spec) {
  final String value = spec.trim();
  if (value.isEmpty || value == 'none') {
    return ('none', '');
  }
  final List<String> parts = value.split(':');
  if (parts.length != 2 ||
      !['sample', 'thin'].contains(parts.first) ||
      !isValidSubsampleCount(parts.last)) {
    return null;
  }
  return (parts.first, parts.last.trim());
}

/// Whether [text] is a whole number of at least 1.
bool isValidSubsampleCount(String text) {
  final int? count = int.tryParse(text.trim());
  return count != null && count >= 1;
}

/// Whether [text] is a burn-in SEGUL reads: a whole count, a percentage
/// such as `10%`, or a fraction below 1.
bool isValidBurnin(String text) {
  final String value = text.trim();
  if (value.isEmpty) {
    return true;
  }
  if (value.endsWith('%')) {
    final double? percent =
        double.tryParse(value.substring(0, value.length - 1).trim());
    return percent != null && percent >= 0 && percent < 100;
  }
  if (int.tryParse(value) case final int count) {
    return count >= 0;
  }
  final double? fraction = double.tryParse(value);
  return fraction != null && fraction >= 0 && fraction < 1;
}

/// Lets the user pick one tree file, such as a target tree. Returns its
/// path, or null when nothing was picked. Mobile pickers copy the file into
/// the app first.
Future<String?> pickTreeFile() async {
  final List<String> trees = await pickTreeFiles(multiple: false);
  return trees.isEmpty ? null : trees.first;
}

/// Lets the user pick tree files, such as trees to compare with. Returns
/// their paths, or an empty list when nothing was picked. Mobile pickers
/// copy the files into the app first.
Future<List<String>> pickTreeFiles({
  bool multiple = true,
  String session = 'target',
}) async {
  if (!MobileIoChannel.isSupported) {
    if (!multiple) {
      final XFile? file = await openFile(acceptedTypeGroups: [treeTypeGroup]);
      return file == null ? const [] : [file.path];
    }
    final List<XFile> files =
        await openFiles(acceptedTypeGroups: [treeTypeGroup]);
    return files.map((file) => file.path).where(isTreePath).toList();
  }
  final InputCacheServices cache = await InputCacheServices.create();
  final picked = await cache.withSessionDir(session, (destination) {
    return MobileIoChannel.instance.pickFiles(
      multiple: multiple,
      extensions: treeTypeGroup.extensions ?? const [],
      typeIdentifiers: treeTypeGroup.uniformTypeIdentifiers ?? const [],
      destination: destination,
    );
  });
  return picked.paths.where(isTreePath).toList();
}

/// Taxon names from a comma-separated [text], trimmed, without blanks.
List<String> outgroupTaxa(String text) {
  return text
      .split(',')
      .map((taxon) => taxon.trim())
      .where((taxon) => taxon.isNotEmpty)
      .toList();
}
