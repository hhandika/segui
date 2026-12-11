import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show AnyhowException;

/// Why a file could not be shown.
enum FileErrorKind {
  /// The file is gone, moved, or renamed.
  missing,

  /// The app may not read the file.
  noAccess,

  /// The file is in cloud storage and did not download.
  notDownloaded,

  /// The file has no content.
  empty,

  /// The file was read but is not in a format the viewer reads.
  unreadable,
}

/// What a viewer says when a file fails to open: a short [title], what to
/// do next in [reason], and the original message in [detail] for reports.
class FileErrorText {
  const FileErrorText({
    required this.kind,
    required this.title,
    required this.reason,
    this.detail,
  });

  final FileErrorKind kind;
  final String title;
  final String reason;
  final String? detail;
}

/// Explains [error] from opening [file] in a viewer for [content], such as
/// `an alignment` or `a tree`. The file is checked again, so a file that was
/// deleted or emptied since is named as such. Without a [file], only the
/// message is used.
Future<FileErrorText> explainFileError(
  Object error, {
  File? file,
  String? content,
}) async {
  final String detail = fileErrorMessage(error);
  final FileErrorKind kind = classifyFileError(
    detail,
    exists: file == null || await _exists(file),
    size: file == null ? null : await _size(file),
  );
  return switch (kind) {
    FileErrorKind.missing => FileErrorText(
        kind: kind,
        title: 'File not found',
        reason: 'It may have been moved, renamed, or deleted.',
        detail: detail,
      ),
    FileErrorKind.noAccess => FileErrorText(
        kind: kind,
        title: 'No permission to read this file',
        reason: 'Open the file or its folder again to allow access.',
        detail: detail,
      ),
    FileErrorKind.notDownloaded => FileErrorText(
        kind: kind,
        title: 'File is not downloaded',
        reason: 'Download it from cloud storage, then try again.',
        detail: detail,
      ),
    FileErrorKind.empty => FileErrorText(
        kind: kind,
        title: 'File is empty',
        reason: 'There is nothing to show.',
        detail: detail,
      ),
    FileErrorKind.unreadable => FileErrorText(
        kind: kind,
        title: content == null
            ? 'Could not read this file'
            : 'Could not read this file as $content',
        reason: 'It may be in another format or damaged.',
        detail: detail,
      ),
  };
}

/// Sorts an error [message] into a [FileErrorKind]. [exists] and [size]
/// describe the file now; a null size means it could not be read.
FileErrorKind classifyFileError(
  String message, {
  required bool exists,
  required int? size,
}) {
  final String text = message.toLowerCase();
  if (!exists || _matches(text, _missingHints)) return FileErrorKind.missing;
  if (_matches(text, _accessHints)) return FileErrorKind.noAccess;
  if (_matches(text, _cloudHints)) return FileErrorKind.notDownloaded;
  if (size == 0) return FileErrorKind.empty;
  return FileErrorKind.unreadable;
}

/// The message of [error] without wrappers such as `AnyhowException(...)`.
String fileErrorMessage(Object error) {
  final String message = switch (error) {
    AnyhowException(:final String message) => message,
    FileSystemException(:final String message, :final OSError? osError) =>
      [message, if (osError != null) osError.toString()].join(': '),
    _ => error.toString(),
  };
  // Rust may add a backtrace after the message, which only adds noise.
  final int backtrace = message.indexOf('\nStack backtrace:');
  final String trimmed =
      backtrace < 0 ? message : message.substring(0, backtrace);
  return trimmed.replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
}

// OS messages and codes, as Rust and Dart report them on each platform.
const List<String> _missingHints = [
  'no such file',
  'cannot find the file',
  'cannot find the path',
  'os error 2)',
  'os error 3)',
];

const List<String> _accessHints = [
  'permission denied',
  'operation not permitted',
  'access is denied',
  'os error 1)',
  'os error 5)',
  'os error 13)',
];

const List<String> _cloudHints = [
  'timed out',
  'resource deadlock',
  'cloud file provider',
  'cloud operation',
  'os error 11)',
  'os error 60)',
  'os error 362)',
];

bool _matches(String text, List<String> hints) => hints.any(text.contains);

Future<bool> _exists(File file) async {
  try {
    return await file.exists();
  } on FileSystemException {
    return true;
  }
}

Future<int?> _size(File file) async {
  try {
    return await file.length();
  } on FileSystemException {
    return null;
  }
}
