/// Sends a file open in a viewer to a tool as its input.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/types.dart';

/// Tab of the alignment tools, in the order of the home pages.
const int alignmentToolTab = 2;

/// Tab of the sequence tools, in the order of the home pages.
const int sequenceToolTab = 3;

/// Reads a provider, such as `ref.read` or `container.read`.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// An alignment or sequence tool that takes one alignment as input.
class ToolTarget {
  const ToolTarget.alignment(AlignmentOperationType this.alignment)
      : sequence = null;

  const ToolTarget.sequence(SequenceOperationType this.sequence)
      : alignment = null;

  final AlignmentOperationType? alignment;
  final SequenceOperationType? sequence;

  /// Home tab that holds the tool.
  int get tab => alignment != null ? alignmentToolTab : sequenceToolTab;

  /// Tool name, as in the tool list.
  String get label => alignment != null
      ? alignmentOperationMap[alignment]!
      : sequenceOperationMap[sequence]!;

  @override
  bool operator ==(Object other) =>
      other is ToolTarget &&
      other.alignment == alignment &&
      other.sequence == sequence;

  @override
  int get hashCode => Object.hash(alignment, sequence);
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

/// Opens [target]'s tool with [file] as its only input.
///
/// The tab changes first, as changing tabs clears the inputs.
Future<void> sendToTool(
  ProviderReader read,
  File file,
  ToolTarget target,
) async {
  read(tabSelectionProvider.notifier).setTab(target.tab);
  final AlignmentOperationType? alignment = target.alignment;
  final SequenceOperationType? sequence = target.sequence;
  if (alignment != null) {
    read(alignmentOperationSelectionProvider.notifier).setOperation(alignment);
  }
  if (sequence != null) {
    read(sequenceOperationSelectionProvider.notifier).setOperation(sequence);
  }
  await read(fileInputProvider.notifier)
      .addFiles([XFile(file.path)], sequenceTypeGroup);
}
