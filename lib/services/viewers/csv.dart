import 'dart:io';

import 'package:segui/src/rust/api/csv.dart';

/// Reads the rows of a delimited file, header first.
typedef TableLoader = Future<List<List<dynamic>>> Function(File file);

/// Reads a CSV or TSV file in Rust. Cells that hold numbers become [num];
/// the rest stay text.
Future<List<List<dynamic>>> readTable(File file) async {
  final List<List<String>> rows =
      await readDelimitedTable(inputPath: file.path);
  return typedRows(rows);
}

/// Reads a table split by [delimiter], or by the delimiter its extension
/// names when null.
TableLoader tableLoaderFor(TableDelimiter? delimiter) {
  if (delimiter == null) return readTable;
  return (File file) async => typedRows(
        await readDelimitedTableAs(inputPath: file.path, delimiter: delimiter),
      );
}

/// Turns cells that hold finite numbers into [num].
List<List<dynamic>> typedRows(List<List<String>> rows) {
  return [
    for (final List<String> row in rows) [for (final cell in row) _typed(cell)],
  ];
}

dynamic _typed(String cell) {
  final num? value = num.tryParse(cell.trim());
  return value != null && value.isFinite ? value : cell;
}
