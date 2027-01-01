import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/file_error_view.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/providers/viewer_format.dart';
import 'package:segui/services/viewers/viewer_format.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

/// Shown for a file whose format SEGUI cannot tell. Open as lets the user
/// pick a format, which is checked before the file opens in its viewer.
class UnknownFileView extends ConsumerWidget {
  const UnknownFileView({
    super.key,
    required this.file,
    this.failedCheck,
    this.validator = const ViewerFormatValidator(),
  });

  final File file;

  /// Why the format the file's content showed did not open.
  final ViewerFormatCheck? failedCheck;
  final ViewerFormatValidator validator;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ViewerFormatCheck? check = failedCheck;
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(file.path)),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [ViewerActions(file: file)],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: ColorVisionFilter(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(SeguiSpacing.xl),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: SeguiContentWidth.dialog),
                child: OutlinedPanel(
                  child: Padding(
                    padding: const EdgeInsets.all(SeguiSpacing.xl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            PrimaryFileIcon(file: file),
                            const SizedBox(width: SeguiSpacing.md),
                            Flexible(child: FileIOSubtitle(file: file)),
                          ],
                        ),
                        const SizedBox(height: SeguiSpacing.xl),
                        const TopDivider(),
                        const SizedBox(height: SeguiSpacing.xl),
                        Text(
                          'Unknown file format',
                          style: theme.textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: SeguiSpacing.xs),
                        Text(
                          'Select a format to view it.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        if (check != null) ...[
                          const SizedBox(height: SeguiSpacing.lg),
                          FormatCheckMessage(check: check),
                        ],
                        const SizedBox(height: SeguiSpacing.lg),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: SeguiSpacing.sm,
                          runSpacing: SeguiSpacing.sm,
                          children: [
                            FilledButton.icon(
                              key: const ValueKey('open-as'),
                              onPressed: () => _openAs(context, ref),
                              icon: const Icon(Icons.file_open_outlined),
                              label: const Text('Open as…'),
                            ),
                            ExternalAppLauncher(file: file, fromPopUp: false),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openAs(BuildContext context, WidgetRef ref) async {
    final ViewerFormat? format = await showResponsiveSheet<ViewerFormat>(
      context: context,
      builder: (context) => OpenAsSheet(file: file, validator: validator),
    );
    if (format == null || !context.mounted) return;
    ref.read(viewerFormatProvider.notifier).set(file.path, format);
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (context) =>
            FileView(file: file, kind: format.kind, format: format),
      ),
    );
  }
}

/// Formats offered by Open as, in groups.
const List<(String, List<ViewerFormat>)> _openAsGroups = [
  (
    'Sequences',
    [
      ViewerFormat.fasta,
      ViewerFormat.nexus,
      ViewerFormat.phylip,
      ViewerFormat.maf,
    ]
  ),
  ('Trees', [ViewerFormat.tree]),
  ('Tables', [ViewerFormat.csv, ViewerFormat.tsv]),
  ('Other', [ViewerFormat.text]),
];

/// Lists the formats a file can be opened as. Picking one checks the file
/// first: the sheet closes with the format when it fits, and otherwise
/// says why and stays open.
class OpenAsSheet extends StatefulWidget {
  const OpenAsSheet({
    super.key,
    required this.file,
    this.validator = const ViewerFormatValidator(),
  });

  final File file;
  final ViewerFormatValidator validator;

  @override
  State<OpenAsSheet> createState() => _OpenAsSheetState();
}

class _OpenAsSheetState extends State<OpenAsSheet> {
  ViewerFormat? _checking;
  ViewerFormatCheck? _failed;

  @override
  Widget build(BuildContext context) {
    final ViewerFormatCheck? failed = _failed;
    return SheetContent(
      title: 'Open as',
      hasDone: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (failed != null) ...[
            FormatCheckMessage(check: failed),
            const SizedBox(height: SeguiSpacing.lg),
          ],
          for (final (int i, (String, List<ViewerFormat>) group)
              in _openAsGroups.indexed) ...[
            if (i > 0) const SizedBox(height: SeguiSpacing.md),
            SectionHeader(title: group.$1),
            for (final ViewerFormat format in group.$2)
              ListTile(
                key: ValueKey('open-as-${format.name}'),
                contentPadding: EdgeInsets.zero,
                enabled: _checking == null,
                title: Text(format.label),
                trailing: _checking == format
                    ? const SizedBox.square(
                        dimension: SeguiControlSize.iconSmall,
                        child: CircularProgressIndicator(
                          strokeWidth: SeguiStroke.regular,
                        ),
                      )
                    : const Icon(Icons.chevron_right_rounded),
                onTap: () => _check(format),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _check(ViewerFormat format) async {
    setState(() {
      _checking = format;
      _failed = null;
    });
    final ViewerFormatCheck check =
        await widget.validator.validate(widget.file, format);
    if (!mounted) return;
    if (check.isValid) {
      Navigator.of(context).pop(format);
      return;
    }
    setState(() {
      _checking = null;
      _failed = check;
    });
  }
}

/// Why a file did not open as a format, with the original message under
/// Show details.
class FormatCheckMessage extends StatefulWidget {
  const FormatCheckMessage({super.key, required this.check});

  final ViewerFormatCheck check;

  @override
  State<FormatCheckMessage> createState() => _FormatCheckMessageState();
}

class _FormatCheckMessageState extends State<FormatCheckMessage> {
  bool _showDetails = false;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String? detail = widget.check.detail;
    return Container(
      key: const ValueKey('format-check-message'),
      padding: const EdgeInsets.all(SeguiSpacing.md),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(SeguiRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline_rounded, color: colors.onErrorContainer),
              const SizedBox(width: SeguiSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.check.title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                    Text(
                      widget.check.reason,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (detail != null && detail.isNotEmpty) ...[
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() => _showDetails = !_showDetails),
                child: Text(_showDetails ? 'Hide details' : 'Show details'),
              ),
            ),
            if (_showDetails) FileErrorDetails(detail: detail),
          ],
        ],
      ),
    );
  }
}

class UnknownViewIcon extends StatelessWidget {
  const UnknownViewIcon({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/images/unknown.svg',
      width: SeguiControlSize.illustration,
      height: SeguiControlSize.illustration,
      colorFilter: ColorFilter.mode(
        Theme.of(context).colorScheme.primary,
        BlendMode.srcIn,
      ),
    );
  }
}
