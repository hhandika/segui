import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart';
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/file_error_view.dart';
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/services/viewers/text.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/viewers/inspector.dart';

class PlainTextView extends StatelessWidget {
  const PlainTextView({
    super.key,
    required this.file,
    this.kind = FileContentKind.text,
  });

  final File file;

  /// Text or a partition, which decides the tools it can be sent to.
  final FileContentKind kind;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(basename(file.path)),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [
          ViewerActions(file: file, kind: kind),
        ],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: ColorVisionFilter(
          child: SafeArea(child: PlainTextViewBody(file: file))),
    );
  }
}

class PlainTextViewBody extends StatefulWidget {
  const PlainTextViewBody({super.key, required this.file});

  final File file;

  @override
  State<PlainTextViewBody> createState() => _PlainTextViewBodyState();
}

class _PlainTextViewBodyState extends State<PlainTextViewBody> {
  // Read once, so rebuilds do not read the file again.
  late Future<TextPreview> _content = readTextPreview(widget.file);

  @override
  void didUpdateWidget(covariant PlainTextViewBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) {
      _content = readTextPreview(widget.file);
    }
  }

  @override
  Widget build(BuildContext context) {
    final File file = widget.file;
    return Padding(
      padding: const EdgeInsets.all(SeguiSpacing.xl),
      child: OutlinedPanel(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(SeguiSpacing.xl),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FileIcon(file: file),
                  const SizedBox(width: SeguiSpacing.md),
                  Flexible(
                    fit: FlexFit.loose,
                    child: FileIOSubtitle(file: file),
                  ),
                ],
              ),
            ),
            const TopDivider(),
            Expanded(
                child: Padding(
              padding: const EdgeInsets.all(SeguiSpacing.xl),
              child: SizedBox(
                width: double.infinity,
                child: FutureBuilder<TextPreview>(
                  future: _content,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return FileLoadingIndicator(file: file);
                    }
                    if (snapshot.hasError) {
                      return FileErrorView(
                        file: file,
                        error: snapshot.error!,
                        content: 'text',
                        onRetry: () => setState(
                          () => _content = readTextPreview(file),
                        ),
                      );
                    }
                    if (snapshot.data case final TextPreview preview) {
                      return TextPreviewContent(preview: preview);
                    }
                    return const SizedBox.shrink();
                  },
                ),
              ),
            )),
          ],
        ),
      ),
    );
  }
}

/// The text of a file, with a note when only its start is shown.
class TextPreviewContent extends StatelessWidget {
  const TextPreviewContent({super.key, required this.preview});

  final TextPreview preview;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (preview.isCut)
            Padding(
              padding: const EdgeInsets.only(bottom: SeguiSpacing.md),
              child: Text(
                'Showing the first ${textPreviewBytes ~/ (1024 * 1024)} MB',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          SelectableText(
            preview.text,
            maxLines: null,
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}
