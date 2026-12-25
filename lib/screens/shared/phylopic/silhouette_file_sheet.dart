/// Asks what a silhouette from a file shows, who made it, and its license.
library;

import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/phylopic/silhouette_image.dart';
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/styles/design_tokens.dart';

/// Opens [SilhouetteFileSheet] for [silhouette] and returns it with its
/// credit, or null when closed.
Future<FigureSilhouette?> showSilhouetteFileSheet(
  BuildContext context,
  FigureSilhouette silhouette,
) =>
    showResponsiveSheet<FigureSilhouette>(
      context: context,
      builder: (context) => SilhouetteFileSheet(silhouette: silhouette),
    );

/// The drawing of a file with its name, creator, and license. Pops the
/// [FigureSilhouette] with what was entered.
class SilhouetteFileSheet extends StatefulWidget {
  const SilhouetteFileSheet({super.key, required this.silhouette});

  final FigureSilhouette silhouette;

  @override
  State<SilhouetteFileSheet> createState() => _SilhouetteFileSheetState();
}

class _SilhouetteFileSheetState extends State<SilhouetteFileSheet> {
  late final TextEditingController _name =
      TextEditingController(text: widget.silhouette.name);
  final TextEditingController _creator = TextEditingController();
  final TextEditingController _license = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _creator.dispose();
    _license.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SheetContent(
        title: 'Your silhouette',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _name,
            builder: (context, value, _) => FilledButton(
              key: const ValueKey('silhouette-file-use'),
              onPressed: value.text.trim().isEmpty ? null : _use,
              child: const Text('Use silhouette'),
            ),
          ),
        ],
        child: FormCard(
          children: [
            Center(
              child: SizedBox(
                height: SeguiControlSize.silhouettePreview,
                child: SilhouetteImage(
                  silhouette: widget.silhouette,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
            TextField(
              key: const ValueKey('silhouette-file-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            TextField(
              key: const ValueKey('silhouette-file-creator'),
              controller: _creator,
              decoration: const InputDecoration(labelText: 'Credit (optional)'),
            ),
            TextField(
              key: const ValueKey('silhouette-file-license'),
              controller: _license,
              decoration: const InputDecoration(
                labelText: 'License (optional)',
                hintText: 'e.g. CC BY 4.0 or a link',
              ),
            ),
          ],
        ),
      );

  void _use() => Navigator.of(context).pop(
        FigureSilhouette(
          name: _name.text.trim(),
          svg: widget.silhouette.svg,
          attribution: _textOf(_creator),
          licenseUrl: _textOf(_license),
        ),
      );

  static String? _textOf(TextEditingController field) {
    final String text = field.text.trim();
    return text.isEmpty ? null : text;
  }
}
