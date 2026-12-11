import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/common.dart';
import 'package:segui/services/viewers/file_error.dart';
import 'package:segui/styles/design_tokens.dart';

/// Shown when a viewer cannot open [file]: what went wrong, what to try,
/// a retry button, and the original message under Details.
class FileErrorView extends StatefulWidget {
  const FileErrorView({
    super.key,
    required this.file,
    required this.error,
    this.content,
    this.onRetry,
  });

  /// The file that failed; null when it is not known yet.
  final File? file;
  final Object error;

  /// What the viewer reads, such as `an alignment`, used in the title.
  final String? content;
  final VoidCallback? onRetry;

  @override
  State<FileErrorView> createState() => _FileErrorViewState();
}

class _FileErrorViewState extends State<FileErrorView> {
  late Future<FileErrorText> _text = _explain();
  bool _showDetails = false;

  @override
  void didUpdateWidget(covariant FileErrorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.error != widget.error ||
        oldWidget.file?.path != widget.file?.path) {
      _text = _explain();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<FileErrorText>(
      future: _text,
      builder: (context, snapshot) {
        final FileErrorText? text = snapshot.data;
        if (text == null) return const SizedBox.shrink();
        final ThemeData theme = Theme.of(context);
        final TextStyle? secondary = theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
        final String? detail = text.detail;
        final File? file = widget.file;
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(SeguiSpacing.xl),
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(maxWidth: SeguiContentWidth.dialog),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const FileErrorIcon(),
                  Text(
                    text.title,
                    style: theme.textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: SeguiSpacing.xs),
                  Text(
                    text.reason,
                    style: secondary,
                    textAlign: TextAlign.center,
                  ),
                  if (file != null) ...[
                    const SizedBox(height: SeguiSpacing.xs),
                    Text(
                      p.basename(file.path),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: SeguiSpacing.lg),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: SeguiSpacing.sm,
                    runSpacing: SeguiSpacing.sm,
                    children: [
                      if (widget.onRetry != null)
                        OutlinedButton.icon(
                          onPressed: widget.onRetry,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Try again'),
                        ),
                      if (detail != null && detail.isNotEmpty)
                        TextButton(
                          onPressed: () =>
                              setState(() => _showDetails = !_showDetails),
                          child: Text(
                            _showDetails ? 'Hide details' : 'Show details',
                          ),
                        ),
                    ],
                  ),
                  if (_showDetails && detail != null)
                    FileErrorDetails(detail: detail),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<FileErrorText> _explain() {
    return explainFileError(
      widget.error,
      file: widget.file,
      content: widget.content,
    );
  }
}

/// The original error message, selectable and copyable for bug reports.
class FileErrorDetails extends StatelessWidget {
  const FileErrorDetails({super.key, required this.detail});

  final String detail;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(top: SeguiSpacing.md),
      padding: const EdgeInsets.all(SeguiSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(SeguiRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SelectableText(
              detail,
              style: theme.textTheme.bodySmall,
            ),
          ),
          IconButton(
            tooltip: 'Copy details',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () => _copy(context),
          ),
        ],
      ),
    );
  }

  Future<void> _copy(BuildContext context) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: detail));
    messenger.showSnackBar(const SnackBar(content: Text('Details copied')));
  }
}
