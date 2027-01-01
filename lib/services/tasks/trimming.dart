import 'dart:io';

import 'package:segui/services/io/input.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/tasks/alignment.dart';
import 'package:segui/src/rust/api/sequence/alignment.dart';

/// Ways to pick sites to trim. Sites are kept when they meet all that are on.
enum TrimCriterion {
  missingData('Missing data', 'Remove sites with more than this proportion.'),
  autoGap('Automatic gap cutoff', 'Find a cutoff for each alignment.'),
  informative(
    'Parsimony informative sites',
    'Keep sites with at least this many states, each in two or more taxa.',
  ),
  singletons(
    'Singletons',
    'Keep only parsimony informative and constant sites.',
  ),
  entropy('Entropy', 'Remove sites more variable than this, from 0 to 1.');

  const TrimCriterion(this.label, this.helper);

  final String label;
  final String helper;
}

/// Trimming settings as entered in the form.
class TrimChoices {
  const TrimChoices({
    this.criteria = const {TrimCriterion.missingData},
    this.maxMissing = '0.5',
    this.minInformative = '2',
    this.maxEntropy = '0.5',
    this.entropyWindow = '0',
    this.codon = false,
    this.endsOnly = false,
    this.removeShortBlocks = false,
    this.minBlock = '10',
    this.saveRemoved = false,
  });

  /// Choices recorded in the parameters of a report. Older reports have one
  /// criterion instead of a list.
  factory TrimChoices.fromReport(Map<String, dynamic> parameters) {
    final Object? recorded = parameters['criteria'] ?? parameters['criterion'];
    final List<Object?> items = recorded is List ? recorded : [recorded];
    final Set<TrimCriterion> criteria = {};
    TrimChoices choices = const TrimChoices();
    for (final Map<dynamic, dynamic> item in items.whereType<Map>()) {
      switch (item['kind']) {
        case 'missing_data':
          criteria.add(TrimCriterion.missingData);
          choices = choices.copyWith(maxMissing: '${item['max_missing']}');
        case 'auto_gap':
          criteria.add(TrimCriterion.autoGap);
        case 'pars_inf':
          criteria.add(TrimCriterion.informative);
          choices = choices.copyWith(minInformative: '${item['min_pars_inf']}');
        case 'singletons':
          criteria.add(TrimCriterion.singletons);
        case 'entropy':
          criteria.add(TrimCriterion.entropy);
          choices = choices.copyWith(
            maxEntropy: '${item['max_entropy']}',
            entropyWindow: '${item['window'] ?? 0}',
          );
      }
    }
    final Object? minBlock = parameters['min_block'];
    return choices.copyWith(
      criteria: criteria,
      codon: parameters['codon'] == true,
      endsOnly: parameters['ends_only'] == true,
      removeShortBlocks: minBlock != null,
      minBlock: minBlock == null ? null : '$minBlock',
      saveRemoved: parameters['save_removed'] == true,
    );
  }

  final Set<TrimCriterion> criteria;
  final String maxMissing;
  final String minInformative;
  final String maxEntropy;

  /// Sites on each side to average entropy over.
  final String entropyWindow;
  final bool codon;
  final bool endsOnly;
  final bool removeShortBlocks;
  final String minBlock;
  final bool saveRemoved;

  bool has(TrimCriterion criterion) => criteria.contains(criterion);

  /// Whether at least one criterion is on and every value in use is valid.
  bool get isValid =>
      criteria.isNotEmpty &&
      (!has(TrimCriterion.missingData) || isValidProportion(maxMissing)) &&
      (!has(TrimCriterion.informative) || isValidCount(minInformative)) &&
      (!has(TrimCriterion.entropy) ||
          (isValidProportion(maxEntropy) && isValidCount(entropyWindow))) &&
      (!removeShortBlocks || isValidCount(minBlock));

  TrimChoices copyWith({
    Set<TrimCriterion>? criteria,
    String? maxMissing,
    String? minInformative,
    String? maxEntropy,
    String? entropyWindow,
    bool? codon,
    bool? endsOnly,
    bool? removeShortBlocks,
    String? minBlock,
    bool? saveRemoved,
  }) {
    return TrimChoices(
      criteria: criteria ?? this.criteria,
      maxMissing: maxMissing ?? this.maxMissing,
      minInformative: minInformative ?? this.minInformative,
      maxEntropy: maxEntropy ?? this.maxEntropy,
      entropyWindow: entropyWindow ?? this.entropyWindow,
      codon: codon ?? this.codon,
      endsOnly: endsOnly ?? this.endsOnly,
      removeShortBlocks: removeShortBlocks ?? this.removeShortBlocks,
      minBlock: minBlock ?? this.minBlock,
      saveRemoved: saveRemoved ?? this.saveRemoved,
    );
  }

  TrimChoices toggle(TrimCriterion criterion) => copyWith(
        criteria: has(criterion)
            ? criteria.difference({criterion})
            : {...criteria, criterion},
      );

  /// Turns trimming only the ends on or off. It excludes removing short
  /// blocks.
  TrimChoices withEndsOnly(bool isOn) => copyWith(
        endsOnly: isOn,
        removeShortBlocks: isOn ? false : removeShortBlocks,
      );

  /// Turns removing short blocks on or off. It excludes trimming only the
  /// ends.
  TrimChoices withShortBlocks(bool isOn) => copyWith(
        removeShortBlocks: isOn,
        endsOnly: isOn ? false : endsOnly,
      );

  /// Settings for SEGUL. Codons only apply to DNA.
  TrimmingSettings toSettings({required bool isDna}) {
    return TrimmingSettings(
      maxMissing: has(TrimCriterion.missingData)
          ? double.parse(maxMissing.trim())
          : null,
      autoGap: has(TrimCriterion.autoGap),
      minParsInf: has(TrimCriterion.informative)
          ? int.parse(minInformative.trim())
          : null,
      removeSingletons: has(TrimCriterion.singletons),
      maxEntropy:
          has(TrimCriterion.entropy) ? double.parse(maxEntropy.trim()) : null,
      entropyWindow:
          has(TrimCriterion.entropy) ? int.parse(entropyWindow.trim()) : 0,
      codon: codon && isDna,
      endsOnly: endsOnly,
      minBlock: removeShortBlocks ? int.parse(minBlock.trim()) : null,
      saveRemoved: saveRemoved,
    );
  }

  /// Settings in use, to list with a run.
  Map<String, String> describe({required bool isDna}) => {
        if (has(TrimCriterion.missingData)) 'Maximum missing data': maxMissing,
        if (has(TrimCriterion.autoGap)) 'Automatic gap cutoff': 'Yes',
        if (has(TrimCriterion.informative))
          'Minimum informative states': minInformative,
        if (has(TrimCriterion.singletons)) 'Remove singletons': 'Yes',
        if (has(TrimCriterion.entropy)) ...{
          'Maximum entropy': maxEntropy,
          'Entropy window': entropyWindow,
        },
        if (codon && isDna) 'Whole codons': 'Yes',
        if (endsOnly) 'Ends only': 'Yes',
        if (removeShortBlocks) 'Shortest block': minBlock,
        if (saveRemoved) 'Save removed sites': 'Yes',
      };
}

class AlignmentTrimmingRunner {
  const AlignmentTrimmingRunner({
    required this.inputFiles,
    required this.inputFmt,
    required this.datatype,
    required this.outputDir,
    required this.outputFormat,
    required this.isInterleave,
    required this.settings,
  });

  /// Alignments, and a partition file to update, if any.
  final List<SegulInputFile> inputFiles;
  final String inputFmt;
  final String datatype;
  final Directory outputDir;
  final String outputFormat;
  final bool isInterleave;
  final TrimmingSettings settings;

  /// Returns the path of the report.
  Future<String> run() async {
    final List<String> alignments = IOServices()
        .convertPathsToString(inputFiles, SegulType.standardSequence);
    if (alignments.isEmpty) {
      throw 'No input files';
    }
    final List<String> partitions = IOServices()
        .convertPathsToString(inputFiles, SegulType.alignmentPartition);
    return AlignmentTrimmingServices(
      inputFiles: alignments,
      inputFmt: inputFmt,
      datatype: datatype,
      outputDir: outputDir.path,
      outputFmt: getOutputFmt(outputFormat, isInterleave),
      settings: settings,
      partition: partitions.firstOrNull,
    ).trim();
  }
}
