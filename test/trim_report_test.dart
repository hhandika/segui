import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/trim_report.dart';
import 'package:segui/services/providers/trim_report.dart';
import 'package:segui/services/viewers/trim_report.dart';
import 'package:segui/src/rust/api/trim_report.dart';
import 'package:segui/styles/themes.dart';

Float64List _values(List<double> values) => Float64List.fromList(values);

/// A report of three alignments, one of them emptied, and two taxa. Older
/// reports only have sites.
TrimReportData _report({bool isOld = false}) {
  Float64List detail(List<double> values) => _values(isOld ? [] : values);
  return TrimReportData(
    before: isOld
        ? null
        : const TrimTotalsData(
            informative: 120, missing: 0.4, entropy: 0.3, gc: 0.42),
    after: isOld
        ? null
        : const TrimTotalsData(
            informative: 100, missing: 0.1, entropy: 0.25, gc: 0.45),
    reasons: isOld
        ? const []
        : const [
            TrimReasonData(name: 'missing_data', sites: 1000),
            TrimReasonData(name: 'singleton', sites: 50),
          ],
    loci: TrimLociData(
      paths: const ['in/a.nex', 'in/b.nex', 'in/c.nex'],
      sitesBefore: _values([1000, 1000, 1000]),
      sitesAfter: _values([950, 1000, 0]),
      sitesRemoved: _values([50, 0, 1000]),
      informativeBefore: detail([60, 50, 10]),
      informativeAfter: detail([50, 50, 0]),
      missingBefore: detail([0.1, 0.1, 1]),
      missingAfter: detail([0.05, 0.1, 0]),
      entropyBefore: detail([0.3, 0.2, 0]),
      entropyAfter: detail([0.2, 0.2, 0]),
      emptiedTaxa: detail([1, 0, 2]),
    ),
    taxa: TrimTaxaData(
      names: isOld ? const [] : const ['taxon_a', 'taxon_b'],
      residuesBefore: detail([2000, 1000]),
      residuesAfter: detail([1500, 1000]),
      lociBefore: detail([3, 3]),
      lociAfter: detail([2, 1]),
    ),
  );
}

Future<void> _pumpReport(WidgetTester tester, TrimReportData report) async {
  tester.view.physicalSize = const Size(1600, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        trimReportLoaderProvider.overrideWithValue((_) async => report),
      ],
      child: MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const Scaffold(body: TrimReportBody(path: 'report.json')),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('Overview counts alignments by what trimming did', () {
    final TrimOverview overview = TrimOverview.of(_report());
    expect(overview.sitesRemoved, 1050);
    expect(overview.unchanged, 1);
    expect(overview.emptied, 1);
    expect(overview.heavy, 1);
    expect(overview.histogram.counts, [2, 0, 0, 0, 0, 0, 0, 0, 0, 1]);
  });

  testWidgets('Shows values before and after, and every tab', (tester) async {
    await _pumpReport(tester, _report());
    expect(find.text('35.0%'), findsOneWidget);
    expect(find.text('from 40.0%'), findsOneWidget);
    expect(find.text('No sites left'), findsOneWidget);
    expect(find.text('Sites removed by reason'), findsOneWidget);

    await tester.tap(find.text('Alignments').first);
    await tester.pumpAndSettle();
    expect(find.text('a.nex'), findsWidgets);
    await tester.tap(find.text('Taxa'));
    await tester.pumpAndSettle();
    expect(find.text('taxon_a'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Older reports show sites only', (tester) async {
    await _pumpReport(tester, _report(isOld: true));
    expect(find.text('Sites removed per alignment'), findsOneWidget);
    expect(find.text('Informative sites'), findsNothing);
    expect(find.text('Sites removed by reason'), findsNothing);
    expect(find.text('Taxa'), findsNothing);
    expect(trimLocusMetrics(_report(isOld: true).loci), hasLength(4));
    expect(tester.takeException(), isNull);
  });
}
