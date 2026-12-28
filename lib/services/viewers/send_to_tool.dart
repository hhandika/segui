/// Sends a file open in a viewer to a tool as its input.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/io/file.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/types.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/viewer_format.dart';

/// Tab of the genomic tools, in the order of the home pages.
const int genomicToolTab = 1;

/// Tab of the alignment tools, in the order of the home pages.
const int alignmentToolTab = 2;

/// Tab of the sequence tools, in the order of the home pages.
const int sequenceToolTab = 3;

/// Tab of the tree tools, in the order of the home pages.
const int treeToolTab = 4;

/// Reads a provider, such as `ref.read` or `container.read`.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// What a sent file is to a tool.
enum ToolInputRole {
  /// The files the tool works on.
  main,

  /// A file that goes with them, such as a partition or BED file. The user
  /// picks the main input afterward.
  second,
}

/// A tool that takes the open file as input.
class ToolTarget {
  const ToolTarget.genomic(
    GenomicOperationType this.genomic, {
    required this.inputType,
    this.role = ToolInputRole.main,
  })  : alignment = null,
        sequence = null,
        tree = null;

  const ToolTarget.alignment(
    AlignmentOperationType this.alignment, {
    this.inputType = sequenceTypeGroup,
    this.role = ToolInputRole.main,
  })  : genomic = null,
        sequence = null,
        tree = null;

  const ToolTarget.sequence(
    SequenceOperationType this.sequence, {
    this.inputType = sequenceTypeGroup,
  })  : genomic = null,
        alignment = null,
        tree = null,
        role = ToolInputRole.main;

  const ToolTarget.tree(
    TreeOperationType this.tree, {
    this.inputType = treeTypeGroup,
  })  : genomic = null,
        alignment = null,
        sequence = null,
        role = ToolInputRole.main;

  final GenomicOperationType? genomic;
  final AlignmentOperationType? alignment;
  final SequenceOperationType? sequence;
  final TreeOperationType? tree;

  /// The input the file goes to, which decides the files it accepts.
  final XTypeGroup inputType;
  final ToolInputRole role;

  /// Home tab that holds the tool.
  int get tab {
    if (genomic != null) return genomicToolTab;
    if (alignment != null) return alignmentToolTab;
    if (sequence != null) return sequenceToolTab;
    return treeToolTab;
  }

  /// Tool name, as in the tool list.
  String get label {
    if (genomic case final GenomicOperationType op) {
      return genomicOperationMap[op]!;
    }
    if (alignment case final AlignmentOperationType op) {
      return alignmentOperationMap[op]!;
    }
    if (sequence case final SequenceOperationType op) {
      return sequenceOperationMap[op]!;
    }
    return treeOperationMap[tree]!;
  }

  /// Which input of the tool the file fills, for a second input only.
  String? get inputLabel {
    if (role == ToolInputRole.main) return null;
    return inputType == bedTypeGroup
        ? 'As the BED file'
        : 'As the partition file';
  }

  @override
  bool operator ==(Object other) =>
      other is ToolTarget &&
      other.genomic == genomic &&
      other.alignment == alignment &&
      other.sequence == sequence &&
      other.tree == tree &&
      other.inputType == inputType &&
      other.role == role;

  @override
  int get hashCode =>
      Object.hash(genomic, alignment, sequence, tree, inputType, role);
}

/// Tools of one tab a file can go to, listed under [title].
class ToolTargetGroup {
  const ToolTargetGroup(this.title, this.targets);

  final String title;
  final List<ToolTarget> targets;
}

/// Alignment tools an open alignment can go to. Partition conversion needs
/// a partition file, so it is left out.
const List<ToolTarget> alignmentToolTargets = [
  ToolTarget.alignment(AlignmentOperationType.concatenation),
  ToolTarget.alignment(AlignmentOperationType.conversion),
  ToolTarget.alignment(AlignmentOperationType.filter),
  ToolTarget.alignment(AlignmentOperationType.split),
  ToolTarget.alignment(AlignmentOperationType.summary),
  ToolTarget.alignment(AlignmentOperationType.distance),
  ToolTarget.alignment(AlignmentOperationType.trimming),
  ToolTarget.alignment(AlignmentOperationType.unalignment),
];

/// Sequence tools an open alignment can go to. Adding sequences needs a
/// destination file, so it is left out.
const List<ToolTarget> sequenceToolTargets = [
  ToolTarget.sequence(SequenceOperationType.extraction),
  ToolTarget.sequence(SequenceOperationType.idExtraction),
  ToolTarget.sequence(SequenceOperationType.removal),
  ToolTarget.sequence(SequenceOperationType.renaming),
  ToolTarget.sequence(SequenceOperationType.translation),
  ToolTarget.sequence(SequenceOperationType.filtering),
  ToolTarget.sequence(SequenceOperationType.transposition),
];

/// Tree tools an open tree file can go to. Tree inference takes
/// alignments, so it is offered for those instead.
const List<ToolTarget> treeToolTargets = [
  ToolTarget.tree(TreeOperationType.conversion),
  ToolTarget.tree(TreeOperationType.renaming),
  ToolTarget.tree(TreeOperationType.summary),
  ToolTarget.tree(TreeOperationType.distance),
];

/// Tools a sequence file can go to besides the alignment and sequence
/// tools. Contig summaries take FASTA only.
const List<ToolTarget> _alignmentTreeTargets = [
  ToolTarget.tree(TreeOperationType.inference, inputType: sequenceTypeGroup),
];

const List<ToolTarget> _contigTargets = [
  ToolTarget.genomic(
    GenomicOperationType.contigSummary,
    inputType: genomicContigTypeGroup,
  ),
];

const List<ToolTarget> _partitionTargets = [
  ToolTarget.alignment(
    AlignmentOperationType.partition,
    inputType: partitionTypeGroup,
  ),
  ToolTarget.alignment(
    AlignmentOperationType.split,
    inputType: partitionTypeGroup,
    role: ToolInputRole.second,
  ),
];

const List<ToolTarget> _readTargets = [
  ToolTarget.genomic(
    GenomicOperationType.readSummary,
    inputType: genomicRawReadTypeGroup,
  ),
];

const List<ToolTarget> _mafTargets = [
  ToolTarget.genomic(
    GenomicOperationType.mafConversion,
    inputType: mafTypeGroup,
  ),
  ToolTarget.genomic(
    GenomicOperationType.mafSummary,
    inputType: mafTypeGroup,
  ),
];

const List<ToolTarget> _bedTargets = [
  ToolTarget.genomic(
    GenomicOperationType.mafConversion,
    inputType: bedTypeGroup,
    role: ToolInputRole.second,
  ),
];

/// Tools [file], open in the viewer for [kind], can go to, by tab. Text,
/// tables, and reports are view only. Files opened in a [format] their
/// extension does not name get none, as the tools read formats from the
/// extension. Every target accepts [file] in its file picker.
List<ToolTargetGroup> toolTargetsFor(
  File file,
  FileContentKind kind, {
  ViewerFormat? format,
}) {
  if (format != null) return const [];
  final List<ToolTargetGroup> groups = switch (kind) {
    FileContentKind.alignment => [
        const ToolTargetGroup('Alignment tools', alignmentToolTargets),
        const ToolTargetGroup('Sequence tools', sequenceToolTargets),
        const ToolTargetGroup('Tree tools', _alignmentTreeTargets),
        const ToolTargetGroup('Genomic tools', _contigTargets),
      ],
    FileContentKind.partition => [
        const ToolTargetGroup('Alignment tools', _partitionTargets),
      ],
    FileContentKind.tree => [
        const ToolTargetGroup('Tree tools', treeToolTargets),
      ],
    FileContentKind.maf => [
        const ToolTargetGroup('Genomic tools', _mafTargets),
      ],
    FileContentKind.text => [
        ToolTargetGroup('Genomic tools', _genomicTextTargets(file)),
      ],
    _ => const [],
  };
  return [
    for (final ToolTargetGroup group in groups)
      if (group.targets
              .where((target) => matchesTypeGroup(file, target.inputType))
              .toList()
          case final List<ToolTarget> targets when targets.isNotEmpty)
        ToolTargetGroup(group.title, targets),
  ];
}

// Reads and BED show in the text viewer, plain or gzipped.
List<ToolTarget> _genomicTextTargets(File file) {
  final String name = p.basename(file.path).toLowerCase();
  final String ext = isGzipPath(name)
      ? gzipInnerExtension(name)
      : p.extension(name).replaceFirst('.', '');
  if (fastqExtensions.contains(ext)) return _readTargets;
  if (mafExtensions.contains(ext)) return _mafTargets;
  if (bedExtensions.contains(ext)) return _bedTargets;
  return const [];
}

/// Tools that downloaded [files] can go to, by tab. Archives serve unaligned
/// records, so alignment tools are left out, except for conversion.
List<ToolTargetGroup> downloadToolTargetsFor(List<File> files) {
  bool isAccepted(ToolTarget target) =>
      files.isNotEmpty &&
      files.every((file) => matchesTypeGroup(file, target.inputType));
  if (_readTargets.any(isAccepted)) {
    return const [ToolTargetGroup('Genomic tools', _readTargets)];
  }
  return [
    for (final ToolTargetGroup group in const [
      ToolTargetGroup('Sequence tools', sequenceToolTargets),
      ToolTargetGroup('Alignment tools', [
        ToolTarget.alignment(AlignmentOperationType.conversion),
      ]),
      ToolTargetGroup('Genomic tools', _contigTargets),
    ])
      if (group.targets.where(isAccepted).toList()
          case final List<ToolTarget> targets when targets.isNotEmpty)
        ToolTargetGroup(group.title, targets),
  ];
}

/// Data type of files sent to a tool, for its form to pick up.
typedef SentDataType = ({String path, String dataType});

final sentDataTypeProvider =
    NotifierProvider<SentDataTypeNotifier, SentDataType?>(
        SentDataTypeNotifier.new);

class SentDataTypeNotifier extends Notifier<SentDataType?> {
  @override
  SentDataType? build() => null;

  void send(SentDataType? value) => state = value;
}

/// Opens [target]'s tool with [file] as its only input.
Future<void> sendToTool(ProviderReader read, File file, ToolTarget target) =>
    sendFilesToTool(read, [file], target);

/// Opens [target]'s tool with [sent] as its only inputs, and sets the form to
/// [dataType] when given.
///
/// The tab changes first, as changing tabs clears the inputs.
Future<void> sendFilesToTool(
  ProviderReader read,
  List<File> sent,
  ToolTarget target, {
  String? dataType,
}) async {
  read(tabSelectionProvider.notifier).setTab(target.tab);
  if (target.genomic case final GenomicOperationType op) {
    read(genomicOperationSelectionProvider.notifier).setOperation(op);
  }
  if (target.alignment case final AlignmentOperationType op) {
    read(alignmentOperationSelectionProvider.notifier).setOperation(op);
  }
  if (target.sequence case final SequenceOperationType op) {
    read(sequenceOperationSelectionProvider.notifier).setOperation(op);
  }
  if (target.tree case final TreeOperationType op) {
    read(treeOperationSelectionProvider.notifier).setOperation(op);
  }
  final List<XFile> files = [for (final file in sent) XFile(file.path)];
  final FileInput input = read(fileInputProvider.notifier);
  switch (target.role) {
    case ToolInputRole.main:
      await input.addFiles(files, target.inputType);
    case ToolInputRole.second:
      // Kept beside any main input the tool has.
      await input.replaceType(files, target.inputType);
  }
  read(sentDataTypeProvider.notifier).send(
    dataType == null || sent.isEmpty
        ? null
        : (path: sent.first.path, dataType: dataType),
  );
}
