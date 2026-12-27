// Checks the database requests that go through SEGUL, without a network. Run
// on a native target:
//
//   flutter test integration_test/databases_test.dart -d linux
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/rust_archive.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/src/rust/api/download.dart' show DatabaseFinder;
import 'package:segui/src/rust/frb_generated.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late RustArchive genBank;
  late RustArchive ena;

  setUpAll(() async {
    await RustLibraryService.init();
    final finder = DatabaseFinder();
    genBank = RustArchive(finder, DatabaseSource.genBank);
    ena = RustArchive(finder, DatabaseSource.ena);
  });

  tearDownAll(RustLib.dispose);

  Matcher explains(String message) => throwsA(isA<DatabaseException>()
      .having((e) => e.message, 'message', contains(message)));

  test('Empty requests explain what to enter', () async {
    await expectLater(
      genBank.lookUp(' \n', DownloadContent.nucleotide),
      explains('Enter one or more accessions.'),
    );
    await expectLater(
      genBank.search(const DatabaseQuery(content: DownloadContent.coding)),
      explains('Enter an organism, gene, or keyword.'),
    );
    await expectLater(
      ena.search(const DatabaseQuery(content: DownloadContent.reads)),
      explains('Enter an organism to search ENA.'),
    );
    expect(await ena.suggestOrganisms(' '), isEmpty);
  });

  test('Text that is not an accession is missing', () async {
    final page = await ena.lookUp('nope, "bad"', DownloadContent.nucleotide);
    expect(page.records, isEmpty);
    expect(page.missing, ['nope', '"bad"']);
  });

  test('A stopped request is not an error', () async {
    final token = CancelToken()..cancel();
    await expectLater(
      genBank.lookUp('U49845', DownloadContent.nucleotide, cancel: token),
      throwsA(isA<DatabaseCancelled>()),
    );
  });
}
