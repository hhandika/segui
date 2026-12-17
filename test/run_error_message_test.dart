import 'package:flutter_rust_bridge/flutter_rust_bridge.dart'
    show AnyhowException, PanicException;
import 'package:flutter_test/flutter_test.dart';
import 'package:segui/services/utils.dart';

void main() {
  group('runErrorMessage', () {
    test('Shows the core message without the wrapper or backtrace', () {
      final error = AnyhowException(
        'Output file already exists: run_summary.txt.\n\n'
        'Stack backtrace:\n   0: segul_core::writer',
      );
      expect(runErrorMessage(error),
          'Output file already exists: run_summary.txt.');
    });

    test('Shows the message of a panic', () {
      expect(
          runErrorMessage(PanicException('No input files')), 'No input files');
    });

    test('Falls back to the error text', () {
      expect(runErrorMessage('No input files'), 'No input files');
    });
  });
}
