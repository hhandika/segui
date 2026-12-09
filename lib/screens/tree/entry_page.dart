import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/screens/shared/pages.dart';
import 'package:segui/screens/tree/convert.dart';
import 'package:segui/screens/tree/distance.dart';
import 'package:segui/screens/tree/infer.dart';
import 'package:segui/screens/tree/rename.dart';
import 'package:segui/screens/tree/summary.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/types.dart';

class TreePage extends ConsumerWidget {
  const TreePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final operation = ref.watch(treeOperationSelectionProvider);
    return SharedOperationPage(
      operation: operation,
      child: TreeOptions(analysis: operation),
    );
  }
}

class TreeOptions extends StatelessWidget {
  const TreeOptions({super.key, required this.analysis});

  final TreeOperationType analysis;

  @override
  Widget build(BuildContext context) {
    switch (analysis) {
      case TreeOperationType.conversion:
        return const TreeConversionView();
      case TreeOperationType.renaming:
        return const TreeRenamingView();
      case TreeOperationType.inference:
        return const TreeInferenceView();
      case TreeOperationType.summary:
        return const TreeSummaryView();
      case TreeOperationType.distance:
        return const TreeDistanceView();
    }
  }
}
