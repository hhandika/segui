import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/home_features.dart';
import 'package:segui/services/io/directory.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/screens/tree/rename.dart';
import 'package:segui/services/tasks/sequences.dart';
import 'package:segui/services/tasks/tree.dart';
import 'package:segui/src/rust/api/sequence.dart';
import 'package:segui/src/rust/api/tree.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/workbench.dart';

const String _nexusTrees = '''#NEXUS
[Trees from a run]
BEGIN TREES;
  TRANSLATE
    1 Taxon_A,
    2 Taxon_B
  ;
  TREE tree_1 = (1:0.1,2:0.2);
END;
''';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('segui-tree-');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  File write(String name, String content) {
    return File(p.join(dir.path, name))..writeAsStringSync(content);
  }

  SegulInputFile input(String name) {
    return SegulInputFile(
      file: File(p.join(dir.path, name)),
      type: SegulType.phylogeneticTree,
    );
  }

  test('Tree files match by their full extension', () {
    expect(isTreePath('species.nwk'), isTrue);
    expect(isTreePath('species.TRE.gz'), isTrue);
    expect(isTreePath('run.trees'), isTrue);
    for (final String name in [
      'run.treefile',
      'run.contree',
      'run.ufboot',
      'run.bionj',
      'genes.treefiles',
    ]) {
      expect(isTreePath(name), isTrue, reason: name);
    }
    expect(isTreePath('run.iqtree'), isFalse);
    expect(isTreePath('species.nex'), isTrue);
    expect(isTreePath('reads.fq.gz'), isFalse);
    expect(matchesTypeGroup(File('a.phyloxml.gz'), treeTypeGroup), isTrue);
    expect(matchesTypeGroup(File('a.maf.gz'), treeTypeGroup), isFalse);
    expect(matchTypeByXTypeGroup(treeTypeGroup), SegulType.phylogeneticTree);
  });

  test('Tree formats use SEGUL names', () {
    expect(treeInputFormat.keys.first, 'auto');
    expect(treeOutputFormat.keys, isNot(contains('auto')));
    expect(defaultOutputDir[SupportedTask.treeConversion],
        'segui-tree-conversion');
  });

  test('Tree paths reject empty and non-tree input', () {
    expect(() => treePaths(const []), throwsA('No input files'));
    expect(() => treePaths([input('reads.fq')]),
        throwsA('Not a tree file: reads.fq'));
    expect(treePaths([input('a.nwk')]), [p.join(dir.path, 'a.nwk')]);
  });

  test('Tree conversion passes trees to the next step', () {
    final ToolDataFlow flow = dataFlowFor(treeConversionTool);
    expect(flow.accepts, {ToolData.tree});
    expect(flow.produces, ToolData.tree);
    expect(flow.inputGroup, treeTypeGroup);
    expect(homeToolFor(TreeOperationType.conversion), treeConversionTool);
  });

  test('Tree renaming passes trees to the next step', () {
    final ToolDataFlow flow = dataFlowFor(treeRenamingTool);
    expect(flow.accepts, {ToolData.tree});
    expect(flow.produces, ToolData.tree);
    expect(flow.inputGroup, treeTypeGroup);
    expect(homeToolFor(TreeOperationType.renaming), treeRenamingTool);
    expect(toolForTaskKind('tree.rename'), treeRenamingTool);
    expect(defaultOutputDir[SupportedTask.treeRenaming], 'segui-tree-renaming');
    expect(treeRenameModes.values.toSet(), RenamingOptions.values.toSet());
  });

  test('Tree renaming maps options to SEGUL parameters', () {
    TreeRenamingRunner runner(RenamingOptions option,
            {List<SegulInputFile> inputFiles = const [], String? nameFile}) =>
        TreeRenamingRunner(
          inputFiles: inputFiles,
          outputDir: dir,
          inputFormat: 'auto',
          outputFormat: 'newick',
          option: option,
          value: 'Taxon_',
          replaceWith: 'T',
          isMatchAll: true,
          nameFile: nameFile,
        );
    expect(runner(RenamingOptions.removeString).params,
        const TreeRenamingParams.removeStr('Taxon_'));
    expect(runner(RenamingOptions.removeRegex).params,
        const TreeRenamingParams.removeRegex('Taxon_', true));
    expect(runner(RenamingOptions.replaceString).params,
        const TreeRenamingParams.replaceStr('Taxon_', 'T'));
    expect(runner(RenamingOptions.replaceRegex).params,
        const TreeRenamingParams.replaceRegex('Taxon_', 'T', true));

    final SegulInputFile names = SegulInputFile(
      file: File(p.join(dir.path, 'names.csv')),
      type: SegulType.plainText,
    );
    expect(
      runner(RenamingOptions.renameFile, inputFiles: [input('a.nwk'), names])
          .params,
      TreeRenamingParams.renameId(names.file.path),
    );
    expect(
      runner(RenamingOptions.renameFile, nameFile: 'old.csv').params,
      const TreeRenamingParams.renameId('old.csv'),
    );
    expect(() => runner(RenamingOptions.renameFile).params,
        throwsA('No name file selected.'));
    expect(
      () =>
          runner(RenamingOptions.renameFile, inputFiles: [names, names]).params,
      throwsA('Select only one name file.'),
    );
  });

  test('Sequence renaming sends the picked name file', () {
    final SegulInputFile names = SegulInputFile(
      file: File(p.join(dir.path, 'names.csv')),
      type: SegulType.plainText,
    );
    SequenceRenamingRunner runner(List<SegulInputFile> inputFiles) =>
        SequenceRenamingRunner(
          inputFiles: inputFiles,
          inputFmt: 'Auto',
          datatype: 'DNA',
          outputDir: dir,
          outputFmt: 'NEXUS',
          params: RenamingOptions.renameFile,
          value: '',
          replaceWithValue: '',
          isRegexMatchAll: false,
        );
    expect(
      runner([input('a.nex'), names]).renameParams,
      SequenceRenamingParams.renameId(names.file.path),
    );
    expect(() => runner([input('a.nex')]).renameParams,
        throwsA('No name file selected.'));
  });

  test('Tree inference turns alignments into trees', () {
    final ToolDataFlow flow = dataFlowFor(treeInferenceTool);
    expect(flow.accepts, {ToolData.alignment});
    expect(flow.produces, ToolData.tree);
    expect(flow.inputGroup, sequenceTypeGroup);
    expect(homeToolFor(TreeOperationType.inference), treeInferenceTool);
    expect(
        defaultOutputDir[SupportedTask.treeInference], 'segui-tree-inference');
  });

  test('Tree inference options use SEGUL names', () {
    expect(treeMethods.keys, ['nj', 'bionj', 'upgma', 'parsimony']);
    expect(isDistanceTreeMethod('upgma'), isTrue);
    expect(isDistanceTreeMethod('parsimony'), isFalse);
    expect(treeRootings.keys.first, 'none');
    expect(outgroupTaxa(' Taxon_A, ,Taxon_B '), ['Taxon_A', 'Taxon_B']);
    expect(outgroupTaxa(''), isEmpty);
  });

  test('Tree inference rejects empty input', () {
    expect(
      () => TreeInferenceRunner(
        inputFiles: const [],
        inputFmt: 'Auto',
        datatype: 'DNA',
        outputDir: dir,
        method: 'nj',
        outputFormat: 'newick',
      ).run(),
      throwsA('No input files'),
    );
  });

  group('NEXUS trees', () {
    test('A trees block without sequences is a tree file', () {
      expect(isNexusTreeHeader(_nexusTrees), isTrue);
      expect(isNexusTreeHeader('#nexus\n[begin trees;]\nbegin data;'), isFalse);
      expect(isNexusPartitionHeader(_nexusTrees), isFalse);
    });

    test('Opens in the tree viewer, not the alignment viewer', () async {
      final File trees = write('species.nex', _nexusTrees);
      final File newick = write('species.nwk', '(A,B);\n');
      expect(await isNexusTree(trees), isTrue);
      expect(await contentKindOf(trees), FileContentKind.tree);
      expect(await contentKindOf(newick), FileContentKind.tree);
      expect(await alignmentFilesOf([trees, newick]), isEmpty);
    });
  });

  test('Tree summary turns trees into one tree', () {
    final ToolDataFlow flow = dataFlowFor(treeSummaryTool);
    expect(flow.accepts, {ToolData.tree});
    expect(flow.produces, ToolData.tree);
    expect(flow.inputGroup, treeTypeGroup);
    expect(homeToolFor(TreeOperationType.summary), treeSummaryTool);
    expect(toolForTaskKind('tree.summary'), treeSummaryTool);
    expect(defaultOutputDir[SupportedTask.treeSummary], 'segui-tree-summary');
  });

  test('Tree summary options use SEGUL names', () {
    expect(treeSummaryMethods.keys,
        ['mcc', 'mrc', 'mre', 'strict', 'map', 'target']);
    expect(isConsensusSummary('mre'), isTrue);
    expect(isConsensusSummary('mcc'), isFalse);
    expect(isSelectedTreeSummary('map'), isTrue);
    expect(treeSummaryBranchLengths.keys.first, 'mean');
    expect(treeRootedModes.keys.first, 'auto');
  });

  test('Burn-in takes a count, a percentage, or a fraction', () {
    for (final String valid in ['', '0', '250', '10%', ' 12.5 % ', '0.1']) {
      expect(isValidBurnin(valid), isTrue, reason: valid);
    }
    for (final String invalid in ['-1', '100%', '1.5', 'lots', '%']) {
      expect(isValidBurnin(invalid), isFalse, reason: invalid);
    }
  });

  test('Tree subsample uses SEGUL names', () {
    expect(treeSubsampleModes.keys, ['none', 'sample', 'thin']);
    expect(treeSubsampleSpec('none', '50'), 'none');
    expect(treeSubsampleSpec('thin', ' 100 '), 'thin:100');
    expect(treeSubsampleSpec('sample', '2000'), 'sample:2000');
    expect(parseTreeSubsample('thin:100'), ('thin', '100'));
    expect(parseTreeSubsample('sample:2000'), ('sample', '2000'));
    expect(parseTreeSubsample('none'), ('none', ''));
    expect(parseTreeSubsample(''), ('none', ''));
    for (final String invalid in ['thin:0', 'sample:x', 'none:3', 'keep:5']) {
      expect(parseTreeSubsample(invalid), isNull, reason: invalid);
    }
    expect(isValidSubsampleCount('1'), isTrue);
    expect(isValidSubsampleCount('0'), isFalse);
    expect(isValidSubsampleCount('2.5'), isFalse);
  });

  test('Tree summary rejects empty input', () {
    expect(
      () => TreeSummaryRunner(
        inputFiles: const [],
        outputDir: dir,
        inputFormat: 'auto',
        method: 'mcc',
        outputFormat: 'newick',
      ).run(),
      throwsA('No input files'),
    );
  });

  test('Tree distance compares trees and writes tables', () {
    final ToolDataFlow flow = dataFlowFor(treeDistanceTool);
    expect(flow.accepts, {ToolData.tree});
    expect(flow.produces, ToolData.report);
    expect(flow.inputGroup, treeTypeGroup);
    expect(homeToolFor(TreeOperationType.distance), treeDistanceTool);
    expect(toolForTaskKind('tree.distance'), treeDistanceTool);
    expect(defaultOutputDir[SupportedTask.treeDistance], 'segui-tree-distance');
  });

  test('Tree distance options use SEGUL names', () {
    expect(treeDistanceMetrics.keys, ['rf', 'nrf', 'wrf', 'kf']);
    expect(treeDistanceModes.keys, ['all', 'target', 'against']);
  });

  test('Tree distance rejects empty input and no metrics', () {
    expect(
      () => TreeDistanceRunner(
        inputFiles: const [],
        outputDir: dir,
        inputFormat: 'auto',
        metrics: const ['rf'],
      ).run(),
      throwsA('No input files'),
    );
    expect(
      () => TreeDistanceRunner(
        inputFiles: const [],
        outputDir: dir,
        inputFormat: 'auto',
        metrics: const [],
      ).run(),
      throwsA('No distance metrics'),
    );
  });
}
