import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/services/tasks/genomics.dart';

/// Picks an optional FASTA file that a tool reads besides its input files,
/// and shows its name.
class SequenceListField extends StatelessWidget {
  const SequenceListField({
    super.key,
    required this.label,
    required this.helper,
    required this.session,
    required this.path,
    required this.onChanged,
    required this.onError,
  });

  final String label;
  final String helper;

  /// Keeps the file apart from those of other fields on mobile.
  final String session;

  /// Picked file, or null before one is picked.
  final String? path;

  /// Called with the new file, or null when it is removed.
  final ValueChanged<String?> onChanged;
  final ValueChanged<String> onError;

  @override
  Widget build(BuildContext context) {
    final String? picked = path;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        picked == null
            ? Icons.upload_file_outlined
            : Icons.description_outlined,
      ),
      title: Text(
        picked == null ? label : p.basename(picked),
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        picked == null ? helper : label,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (picked != null)
            IconButton(
              tooltip: 'Remove ${label.toLowerCase()}',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => onChanged(null),
            ),
          TextButton(
            onPressed: _pick,
            child: Text(picked == null ? 'Choose' : 'Change'),
          ),
        ],
      ),
    );
  }

  Future<void> _pick() async {
    try {
      final String? file = await pickSequenceList(session: session);
      if (file != null) {
        onChanged(file);
      }
    } catch (e) {
      onError(e.toString());
    }
  }
}
