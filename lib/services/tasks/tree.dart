import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';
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

  Future<void> run() async {
    await TreeConversionServices(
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

  Future<void> run() async {
    final List<String> paths = IOServices()
        .convertPathsToString(inputFiles, SegulType.standardSequence);
    if (paths.isEmpty) {
      throw 'No input files';
    }
    await TreeInferenceServices(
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

/// Taxon names from a comma-separated [text], trimmed, without blanks.
List<String> outgroupTaxa(String text) {
  return text
      .split(',')
      .map((taxon) => taxon.trim())
      .where((taxon) => taxon.isNotEmpty)
      .toList();
}
