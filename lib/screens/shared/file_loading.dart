import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:segui/services/viewers/file_open.dart';
import 'package:segui/styles/design_tokens.dart';

/// How long a file loads before the indicator says why it may be slow.
const Duration fileLoadingHintDelay = Duration(seconds: 2);

/// Spinner shown while a file opens. If it takes longer than
/// [fileLoadingHintDelay], it adds how long it has waited, so a slow open
/// does not look frozen. It mentions a download only while the file's
/// content is not on the device yet, as with cloud storage.
/// With a [fraction], a progress bar replaces the spinner.
class FileLoadingIndicator extends StatefulWidget {
  const FileLoadingIndicator({
    super.key,
    this.label,
    this.detail,
    this.fraction,
    this.file,
    this.isWaiting = false,
    this.onCancel,
  });

  /// What is loading, shown under the spinner from the start.
  final String? label;

  /// More about the progress, such as bytes read.
  final String? detail;

  /// Share done, from 0 to 1; null shows a spinner.
  final double? fraction;

  /// The file being opened, checked for whether its content has arrived.
  final File? file;

  /// Whether the caller knows nothing has arrived yet. Only then, or when
  /// [file] cannot be read yet, does the hint mention a download.
  final bool isWaiting;

  /// Shows a cancel button once the hint appears.
  final VoidCallback? onCancel;

  @override
  State<FileLoadingIndicator> createState() => _FileLoadingIndicatorState();
}

class _FileLoadingIndicatorState extends State<FileLoadingIndicator> {
  int _seconds = 0;
  bool _isFileWaiting = false;
  late final Timer _ticker;

  @override
  void initState() {
    super.initState();
    _checkFile();
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _seconds++),
    );
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool showHint = _seconds >= fileLoadingHintDelay.inSeconds;
    final ThemeData theme = Theme.of(context);
    final TextStyle? secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SeguiSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: SeguiContentWidth.card),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.fraction case final double fraction)
                LinearProgressIndicator(value: fraction)
              else
                const CircularProgressIndicator(),
              if (_title(showHint) case final String title) ...[
                const SizedBox(height: SeguiSpacing.xl),
                Text(
                  title,
                  style: theme.textTheme.titleSmall,
                  textAlign: TextAlign.center,
                ),
              ],
              if (widget.detail case final String detail) ...[
                const SizedBox(height: SeguiSpacing.xs),
                Text(
                  detail,
                  style: secondary,
                  textAlign: TextAlign.center,
                ),
              ],
              if (showHint) ...[
                if (widget.isWaiting || _isFileWaiting) ...[
                  const SizedBox(height: SeguiSpacing.xs),
                  Text(
                    'The file may still be downloading',
                    style: secondary,
                    textAlign: TextAlign.center,
                  ),
                ],
                if (widget.onCancel != null) ...[
                  const SizedBox(height: SeguiSpacing.lg),
                  OutlinedButton(
                    onPressed: widget.onCancel,
                    child: const Text('Cancel'),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _checkFile() async {
    final File? file = widget.file;
    if (file == null) return;
    _isFileWaiting = true;
    await waitForFileContent(file);
    if (mounted) setState(() => _isFileWaiting = false);
  }

  /// The label, with the time waited once the hint shows.
  String? _title(bool showHint) {
    final String? label = widget.label;
    if (!showHint) return label;
    return '${label ?? 'Still opening'} ($_seconds s)';
  }
}
