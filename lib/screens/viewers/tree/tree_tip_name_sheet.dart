/// Edits the name of the selected tip, in a dialog on larger screens and a
/// bottom sheet on phones.
library;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/services/viewers/tree.dart';

/// Opens [TreeTipNameSheet] for the selected tip of [controller]. Does
/// nothing unless a tip with a name is selected.
Future<void> showTipNameSheet(
  BuildContext context,
  TreeViewController controller,
) async {
  final String? fileName = controller.selectedTipFileName;
  if (fileName == null) return;
  final int node = controller.cursor;
  final String shown = controller.cursorInfo?.label ?? fileName;
  final String? name = await showResponsiveSheet<String>(
    context: context,
    builder: (context) => TreeTipNameSheet(fileName: fileName, name: shown),
  );
  if (name == null) return;
  controller.setTipName(node, name);
}

/// A tip's name with Save, Cancel, and Reset to the name in the file. Pops
/// the new name, or the file name to reset it.
class TreeTipNameSheet extends StatefulWidget {
  const TreeTipNameSheet({
    super.key,
    required this.fileName,
    required this.name,
  });

  /// The tip's name in the file.
  final String fileName;

  /// The name shown now, edited or not.
  final String name;

  @override
  State<TreeTipNameSheet> createState() => _TreeTipNameSheetState();
}

class _TreeTipNameSheetState extends State<TreeTipNameSheet> {
  late final TextEditingController _text = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isEdited = widget.name != widget.fileName;
    return SheetContent(
      title: 'Edit name',
      actions: [
        if (isEdited)
          TextButton(
            onPressed: () => Navigator.of(context).pop(widget.fileName),
            child: const Text('Reset'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _text,
          builder: (context, value, _) => FilledButton(
            onPressed: value.text.trim().isEmpty ? null : _save,
            child: const Text('Save'),
          ),
        ),
      ],
      child: FieldWithHelper(
        helper: isEdited
            ? 'In the file: ${widget.fileName}. Save the tree to keep it.'
            : 'Save the tree to keep it.',
        child: TextField(
          key: const ValueKey('tree-tip-name'),
          controller: _text,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Tip name'),
          onSubmitted: (_) => _save(),
        ),
      ),
    );
  }

  void _save() {
    final String name = _text.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(name);
  }
}
