import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/file_error_view.dart';
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/screens/shared/home_button.dart';
import 'package:segui/screens/viewers/alignment/alignment_view.dart';
import 'package:segui/screens/viewers/alignment_report.dart';
import 'package:segui/screens/viewers/contig_report.dart';
import 'package:segui/screens/viewers/trim_report.dart';
import 'package:segui/screens/viewers/distance_report.dart';
import 'package:segui/screens/viewers/maf/maf_view.dart';
import 'package:segui/screens/viewers/read_report.dart';
import 'package:segui/screens/viewers/run_report.dart';
import 'package:segui/screens/viewers/tabulated.dart';
import 'package:segui/screens/viewers/text.dart';
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/screens/viewers/tree_report.dart';
import 'package:segui/screens/viewers/unknown.dart';
import 'package:segui/services/providers/viewer_format.dart';
import 'package:segui/services/viewers/alignment_files.dart';
import 'package:segui/services/viewers/csv.dart';
import 'package:segui/services/viewers/file_open.dart';
import 'package:segui/services/viewers/inspector.dart';
import 'package:segui/services/viewers/viewer_format.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

class FileView extends StatelessWidget {
  const FileView({
    super.key,
    required this.file,
    required this.kind,
    this.siblings = const [],
    this.format,
    this.failedCheck,
  });

  final File file;
  final FileContentKind kind;

  /// Files listed beside [file], which viewers that can switch files step
  /// through.
  final Iterable<File> siblings;

  /// How [file] is read when its extension does not say.
  final ViewerFormat? format;

  /// Why the format [file]'s content showed did not open, for files that
  /// ask for a format.
  final ViewerFormatCheck? failedCheck;

  @override
  Widget build(BuildContext context) {
    switch (kind) {
      case FileContentKind.alignment:
        return AlignmentFileView(file: file, siblings: siblings);
      // Partitions are text, so NEXUS sets blocks are not read as sequences.
      case FileContentKind.partition:
      case FileContentKind.text:
        return PlainTextView(file: file, kind: kind);
      case FileContentKind.table:
        return TabulatedFileView(
          file: file,
          loadTable: tableLoaderFor(format?.tableDelimiter),
        );
      case FileContentKind.readReport:
        return ReadReportView(file: file);
      case FileContentKind.alignmentReport:
        return AlignmentReportView(file: file);
      case FileContentKind.distanceReport:
        return DistanceReportView(file: file);
      case FileContentKind.contigReport:
        return ContigReportView(file: file);
      case FileContentKind.trimReport:
        return TrimReportView(file: file);
      case FileContentKind.treeReport:
        return TreeReportView(file: file);
      case FileContentKind.runReport:
        return RunReportView(file: file);
      case FileContentKind.tree:
        return TreeFileView(file: file);
      case FileContentKind.maf:
        return MafFileView(file: file);
      case FileContentKind.other:
        return UnknownFileView(file: file, failedCheck: failedCheck);
    }
  }
}

/// Opens [file] in the viewer that matches its content. The page opens
/// right away and shows progress while the file is read, since files in
/// cloud storage may need to download first. [siblings] are the files
/// listed with it, so the viewer can switch between them; partitions among
/// them are left out of the alignment viewer.
Future<void> openFileView(
  BuildContext context,
  File file, {
  Iterable<File> siblings = const [],
}) {
  final List<File> listed = siblings.toList();
  // A format picked for the file earlier in the session opens it again.
  final ViewerFormat? chosen = ProviderScope.containerOf(context, listen: false)
      .read(viewerFormatProvider)[file.path];
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => FileOpenPage(
        title: p.basename(file.path),
        file: file,
        open: () => fileOpeningOf(file, chosen: chosen),
        siblings: listed,
      ),
    ),
  );
}

/// Opens the alignment viewer on every sequence file in [files], starting
/// with the first in [order], so the viewer can step through them all.
/// Returns false when [files] hold no sequences, leaving partitions out.
Future<bool> openAllSequences(
  BuildContext context,
  Iterable<File> files, {
  required FileOrder order,
}) async {
  final List<File> listed = files.toList();
  final bool? isOpened = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (context) => FileOpenPage(
        title: 'Sequences',
        open: () => allSequencesOpening(listed, order: order),
      ),
    ),
  );
  // Null when the user leaves the page.
  return isOpened ?? true;
}

/// Shows progress while [open] finds the file and its viewer, then shows
/// the viewer. Files the viewer steps through are checked afterward, so a
/// slow folder does not hold up the file. Pops with false when [open]
/// finds nothing to view.
class FileOpenPage extends ConsumerStatefulWidget {
  const FileOpenPage({
    super.key,
    required this.title,
    required this.open,
    this.file,
    this.siblings = const [],
  });

  final String title;

  /// The file being opened, named if it fails; null when [open] picks it.
  final File? file;
  final Future<FileOpening?> Function() open;

  /// Files listed beside the opened one, checked once it is shown when
  /// [open] leaves its siblings out.
  final List<File> siblings;

  @override
  ConsumerState<FileOpenPage> createState() => _FileOpenPageState();
}

class _FileOpenPageState extends ConsumerState<FileOpenPage> {
  FileOpening? _opening;
  List<File> _siblings = const [];
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final FileOpening? opening = _opening;
    if (opening != null) {
      return FileView(
        file: opening.file,
        kind: opening.kind,
        siblings: _siblings,
        format: opening.format,
        failedCheck: opening.failedCheck,
      );
    }
    final Object? error = _error;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: const [HomeButton(), SizedBox(width: SeguiSpacing.md)],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: SafeArea(
        child: error == null
            ? FileLoadingIndicator(
                file: widget.file,
                onCancel: () => Navigator.of(context).maybePop(),
              )
            : FileErrorView(
                file: widget.file,
                error: error,
                onRetry: () {
                  setState(() => _error = null);
                  _load();
                },
              ),
      ),
    );
  }

  Future<void> _load() async {
    final FileOpening? opening;
    try {
      opening = await widget.open();
    } catch (error) {
      if (mounted) setState(() => _error = error);
      return;
    }
    if (!mounted) return;
    if (opening == null) {
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.of(context).pop(false);
      }
      return;
    }
    final ViewerFormat? format = opening.format;
    if (format != null) {
      // Viewers that load by path read the format from here.
      ref.read(viewerFormatProvider.notifier).set(opening.file.path, format);
    }
    final List<File>? known = opening.siblings;
    setState(() {
      _opening = opening;
      _siblings = known ?? const [];
    });
    if (known != null) return;
    try {
      final List<File> siblings =
          await siblingsFor(opening.kind, widget.siblings);
      if (mounted) setState(() => _siblings = siblings);
    } catch (_) {
      // The file stays open on its own.
    }
  }
}
