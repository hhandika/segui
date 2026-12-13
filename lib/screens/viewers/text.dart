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

class PlainTextView extends StatelessWidget {
  const PlainTextView({super.key, required this.file});

  final File file;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(basename(file.path)),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [
          ViewerActions(file: file),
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
  late Future<String> _content = TextParser().parse(widget.file);

  @override
  void didUpdateWidget(covariant PlainTextViewBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) {
      _content = TextParser().parse(widget.file);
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
                child: FutureBuilder<String>(
                  future: _content,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const FileLoadingIndicator();
                    }
                    if (snapshot.hasError) {
                      return FileErrorView(
                        file: file,
                        error: snapshot.error!,
                        content: 'text',
                        onRetry: () => setState(
                          () => _content = TextParser().parse(file),
                        ),
                      );
                    }
                    if (snapshot.data case final String text) {
                      return SingleChildScrollView(
                          child: SelectableText(
                        text,
                        maxLines: null,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ));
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
