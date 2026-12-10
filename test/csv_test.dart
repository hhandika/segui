import 'package:flutter_test/flutter_test.dart';
import 'package:segui/services/viewers/csv.dart';

void main() {
  test('Types cells that hold finite numbers', () {
    final List<List<dynamic>> rows = typedRows([
      ['locus', 'sites'],
      ['a', ' 12 '],
      ['b', '0.5'],
      ['NaN', ''],
    ]);
    expect(rows[0], ['locus', 'sites']);
    expect(rows[1], ['a', 12]);
    expect(rows[2][1], 0.5);
    expect(rows[3], ['NaN', '']);
  });
}
