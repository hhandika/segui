import 'package:flutter_test/flutter_test.dart';
import 'package:segui/services/tasks/trimming.dart';

void main() {
  test('Settings hold only what is on', () {
    final settings = const TrimChoices()
        .toggle(TrimCriterion.singletons)
        .copyWith(codon: true)
        .toSettings(isDna: false);
    expect(settings.maxMissing, 0.5);
    expect(settings.removeSingletons, isTrue);
    expect(settings.maxEntropy, isNull);
    expect(settings.minParsInf, isNull);
    expect(settings.minBlock, isNull);
    // Amino acids have no codons.
    expect(settings.codon, isFalse);
  });

  test('Needs a criterion and valid values', () {
    const TrimChoices choices = TrimChoices();
    expect(choices.isValid, isTrue);
    expect(choices.copyWith(maxMissing: '30').isValid, isFalse);
    expect(choices.toggle(TrimCriterion.missingData).isValid, isFalse);
    expect(choices.copyWith(maxEntropy: 'a').isValid, isTrue);
    expect(
      choices.toggle(TrimCriterion.entropy).copyWith(maxEntropy: 'a').isValid,
      isFalse,
    );
  });

  test('Ends only and short blocks exclude each other', () {
    final TrimChoices ends = const TrimChoices().withEndsOnly(true);
    final TrimChoices blocks = ends.withShortBlocks(true);
    expect((blocks.endsOnly, blocks.removeShortBlocks), (false, true));
    expect(blocks.withEndsOnly(true).removeShortBlocks, isFalse);
  });

  test('Reads reports of older versions', () {
    final TrimChoices choices = TrimChoices.fromReport({
      'criterion': {'kind': 'missing_data', 'max_missing': 0.25},
    });
    expect(choices.criteria, {TrimCriterion.missingData});
    expect(choices.maxMissing, '0.25');
    expect(choices.saveRemoved, isFalse);
  });
}
