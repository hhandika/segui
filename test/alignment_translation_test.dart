import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/alignment/alignment_axes.dart';
import 'package:segui/screens/viewers/alignment/alignment_grid.dart';
import 'package:segui/screens/viewers/alignment/alignment_overview.dart';
import 'package:segui/screens/viewers/alignment/alignment_toolbar.dart';
import 'package:segui/screens/viewers/alignment/alignment_view.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _seq(String residues) => Uint8List.fromList(residues.codeUnits);

// Codons of the test rows in the standard code.
const Map<String, String> _code = {
  'ATG': 'M',
  'AAA': 'K',
  'TAA': '*',
  'CTG': 'L',
  'TGG': 'W',
};

/// Residues held in Dart that translate in frame 1 of the standard code,
/// as Rust would.
class _CodonResidues extends MemoryResidues {
  _CodonResidues(List<String> rows, {this.stopsPerFrame = const [1, 4, 2]})
      : super(
          [for (int i = 0; i < rows.length; i++) 'taxon_$i'],
          rows.map(_seq).toList(),
          isDna: true,
        );

  final List<int> stopsPerFrame;

  @override
  CodonBlock? codonBlockAt(
    int row,
    int site,
    AlignmentCodonSettings settings,
  ) {
    final String seq = String.fromCharCodes(rows[row]);
    final Uint8List codes = Uint8List(seq.length);
    final Uint8List phases = Uint8List(seq.length);
    for (int s = 0; s < seq.length; s++) {
      final int start = s - s % 3;
      phases[s] = s % 3;
      final String codon =
          start + 3 <= seq.length ? seq.substring(start, start + 3) : '';
      codes[s] = (_code[codon] ?? '~').codeUnitAt(0);
    }
    return CodonBlock(codes, phases, 0);
  }

  @override
  Future<AlignmentStopSummary?> stopSummary(
    AlignmentCodonSettings settings,
  ) async {
    return AlignmentStopSummary(
      perRow: Uint32List.fromList([0, stopsPerFrame[settings.frame]]),
      total: stopsPerFrame[settings.frame],
      perFrame: Uint32List.fromList(stopsPerFrame),
    );
  }

  @override
  Future<AlignmentStop?> nextStop(
    AlignmentCodonSettings settings,
    int row,
    int site, {
    required bool forward,
    bool inclusive = false,
  }) async {
    final List<AlignmentStop> stops = [];
    for (int r = 0; r < rows.length; r++) {
      final String seq = String.fromCharCodes(rows[r]);
      for (int s = settings.frame; s + 2 < seq.length; s += 3) {
        if (_code[seq.substring(s, s + 3)] == '*') {
          stops.add(AlignmentStop(row: r, site: s));
        }
      }
    }
    if (forward) {
      for (final AlignmentStop stop in stops) {
        final int cmp = stop.row != row
            ? stop.row.compareTo(row)
            : stop.site.compareTo(site);
        if (inclusive ? cmp >= 0 : cmp > 0) return stop;
      }
      return null;
    }
    for (int i = stops.length - 1; i >= 0; i--) {
      final AlignmentStop stop = stops[i];
      final int cmp =
          stop.row != row ? stop.row.compareTo(row) : stop.site.compareTo(site);
      if (inclusive ? cmp <= 0 : cmp < 0) return stop;
    }
    return null;
  }
}

AlignmentViewData _codonData({
  List<String> rows = const ['ATGAAACTGTGG', 'ATGTAACTGTGG'],
  List<int> stopsPerFrame = const [1, 4, 2],
}) {
  final _CodonResidues residues = _CodonResidues(
    rows,
    stopsPerFrame: stopsPerFrame,
  );
  return AlignmentViewData(
    names: residues.names,
    lengths: Uint32List.fromList([for (final String r in rows) r.length]),
    length: rows.first.length,
    isAligned: true,
    isDna: true,
    residues: residues,
  );
}

void main() {
  group('TileCache', () {
    test('Loads a tile once and keeps the most recent', () async {
      final List<(int, int)> requests = [];
      int loaded = 0;
      final TileCache<int> cache = TileCache<int>(
        rows: 4,
        tileRows: 2,
        tileSites: 10,
        maxTiles: 1,
        fetch: (rowStart, rowCount, siteStart) async {
          requests.add((rowStart, siteStart));
          return [for (int r = 0; r < rowCount; r++) rowStart + r];
        },
        onLoaded: () => loaded++,
      );
      expect(cache.blockAt(1, 5), isNull);
      expect(cache.blockAt(0, 3), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(requests, [(0, 0)]);
      expect(loaded, 1);
      expect(cache.blockAt(1, 5), 1);
      expect(cache.blockAt(3, 15), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(cache.blockAt(3, 15), 3);
      // Only one tile is kept, so the first loads again.
      expect(cache.blockAt(0, 0), isNull);
      expect(requests.length, 3);
    });
  });

  group('AlignmentViewSettings', () {
    test('Sends the frame, code, and partition choice to Rust', () {
      const AlignmentViewSettings settings = AlignmentViewSettings(
        readingFrame: 2,
        geneticCode: '2',
        frameFromPartitions: false,
      );
      expect(
        settings.codonSettings,
        const AlignmentCodonSettings(
          table: '2',
          frame: 2,
          usePartitions: false,
        ),
      );
    });
  });

  group('Translation', () {
    Future<ProviderContainer> pump(
      WidgetTester tester,
      AlignmentViewData data, {
      Size size = const Size(2000, 1200),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      await tester.pumpWidget(ProviderScope(
        overrides: [settingProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: AlignmentExplorer(fileName: 'codons.fas', data: data),
          ),
        ),
      ));
      await tester.pump();
      return ProviderScope.containerOf(
        tester.element(find.byType(AlignmentExplorer)),
      );
    }

    // Picks a translation mode from the toolbar menu.
    Future<void> translate(WidgetTester tester, String mode) async {
      await tester.tap(find.byType(AlignmentTranslationModeControl));
      await tester.pumpAndSettle();
      await tester.tap(find.text(mode).last);
      await tester.pumpAndSettle();
    }

    testWidgets('Protein alignments have no translation', (tester) async {
      await pump(
        tester,
        AlignmentViewData.fromSequences(['a'], [_seq('MKLW')], isDna: false),
      );
      expect(find.byType(AlignmentTranslationModeControl), findsNothing);
    });

    testWidgets('Amino acids show frames with their stops', (tester) async {
      final ProviderContainer container = await pump(tester, _codonData());
      expect(find.text('1 · 1'), findsNothing);
      await translate(tester, 'Amino acids');
      expect(
        container.read(alignmentViewSettingsProvider).translation,
        AlignmentTranslation.aminoAcids,
      );
      expect(find.text('1 · 1'), findsOneWidget);
      expect(find.text('2 · 4'), findsOneWidget);
      expect(find.text('1 stop'), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
      final AlignmentGrid grid = tester.widget(find.byType(AlignmentGrid));
      expect(grid.translation, AlignmentTranslation.aminoAcids);

      await tester.tap(find.text('3 · 2'));
      await tester.pump();
      expect(container.read(alignmentViewSettingsProvider).readingFrame, 2);
    });

    for (final Size size in const [Size(1280, 800), Size(2000, 1200)]) {
      testWidgets(
          'The stop codon overview picks a frame and genetic code at '
          '${size.width.toInt()} px', (tester) async {
        final ProviderContainer container =
            await pump(tester, _codonData(), size: size);
        final Finder code = find.byType(AlignmentGeneticCodeControl);
        expect(code, findsNothing);
        container
            .read(alignmentViewSettingsProvider.notifier)
            .setOverviewMode(AlignmentOverviewMode.stops);
        await tester.pumpAndSettle();
        expect(code, findsOneWidget);
        await tester.ensureVisible(code);
        await tester.tap(code);
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('2. Vertebrate').last);
        await tester.pumpAndSettle();
        expect(container.read(alignmentViewSettingsProvider).geneticCode, '2');
        final AlignmentOverview overview =
            tester.widget(find.byType(AlignmentOverview));
        expect(overview.codonSettings?.table, '2');
        await tester.tap(find.text('2 · 4'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<AlignmentOverview>(find.byType(AlignmentOverview))
              .codonSettings
              ?.frame,
          1,
        );
        // The stop tools act on codons in the grid, so they need Translate.
        expect(find.byType(AlignmentStopControls), findsNothing);
        // Translating keeps one of each and adds the stop tools.
        container
            .read(alignmentViewSettingsProvider.notifier)
            .setTranslation(AlignmentTranslation.aminoAcids);
        await tester.pumpAndSettle();
        expect(code, findsOneWidget);
        expect(find.byType(AlignmentReadingFrameControl), findsOneWidget);
        expect(find.byType(AlignmentStopControls), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('The phone sheet picks a frame and code for stop codons',
        (tester) async {
      final ProviderContainer container =
          await pump(tester, _codonData(), size: const Size(390, 800));
      container
          .read(alignmentViewSettingsProvider.notifier)
          .setOverviewMode(AlignmentOverviewMode.stops);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('View settings'));
      await tester.pumpAndSettle();
      expect(find.byType(AlignmentGeneticCodeControl), findsOneWidget);
      expect(find.byType(AlignmentReadingFrameControl), findsOneWidget);
    });

    testWidgets('Next stop selects the stop codon', (tester) async {
      await pump(tester, _codonData());
      await translate(tester, 'Color by AA');
      await tester.tap(find.byTooltip('Next stop codon'));
      await tester.pumpAndSettle();
      expect(find.textContaining('taxon_1 · site 4'), findsOneWidget);
      expect(find.textContaining('TAA → stop'), findsOneWidget);

      await tester.tap(find.byTooltip('Previous stop codon'));
      await tester.pumpAndSettle();
      expect(find.text('No stop codon before this.'), findsOneWidget);
    });

    testWidgets('Stop counts beside names turn off', (tester) async {
      final ProviderContainer container = await pump(tester, _codonData());
      await translate(tester, 'Amino acids');
      AlignmentNames names() => tester.widget(find.byType(AlignmentNames));
      expect(names().stopCounts, isNotNull);

      await tester.tap(find.text('In names'));
      await tester.pumpAndSettle();
      expect(
          container.read(alignmentViewSettingsProvider).stopsInNames, isFalse);
      expect(names().stopCounts, isNull);
    });

    testWidgets('A frame without stops hides the stop tools', (tester) async {
      await pump(tester, _codonData(stopsPerFrame: const [0, 4, 2]));
      await translate(tester, 'Amino acids');
      expect(find.text('No stops'), findsOneWidget);
      expect(find.text('Stops only'), findsNothing);
      expect(find.byTooltip('Next stop codon'), findsNothing);

      await tester.tap(find.text('2 · 4'));
      await tester.pumpAndSettle();
      expect(find.text('No stops'), findsNothing);
      expect(find.byTooltip('Next stop codon'), findsOneWidget);
    });

    testWidgets('Stops only paints every mode', (tester) async {
      await pump(tester, _codonData());
      await translate(tester, 'Amino acids');
      await tester.tap(find.text('Stops only'));
      await tester.pumpAndSettle();
      await translate(tester, 'Color by AA');
      expect(tester.takeException(), isNull);
    });

    testWidgets('Next stop selects stop at first cell when nothing is selected',
        (tester) async {
      await pump(
        tester,
        _codonData(rows: const ['TAAAAACTGTGG', 'ATGTAACTGTGG']),
      );
      await translate(tester, 'Color by AA');
      await tester.tap(find.byTooltip('Next stop codon'));
      await tester.pumpAndSettle();
      expect(find.textContaining('taxon_0 · site 1'), findsOneWidget);
      expect(find.textContaining('TAA → stop'), findsOneWidget);
    });

    testWidgets('Unaligned short row status shows past end without NUL byte',
        (tester) async {
      final _CodonResidues residues = _CodonResidues(['ACGT', 'ACGTACGTAC']);
      final AlignmentViewData data = AlignmentViewData(
        names: residues.names,
        lengths: Uint32List.fromList([4, 10]),
        length: 10,
        isAligned: false,
        isDna: true,
        residues: residues,
      );
      final ScrollController horizontal = ScrollController();
      final ValueNotifier<AlignmentCell?> hover = ValueNotifier(null);
      final ValueNotifier<AlignmentCell?> selection =
          ValueNotifier(const AlignmentCell(0, 7));
      addTearDown(() {
        horizontal.dispose();
        hover.dispose();
        selection.dispose();
      });
      await tester.pumpWidget(MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: AlignmentStatusBar(
            data: data,
            siteRange: const AlignmentSiteRange(0, 10),
            cellSize: 16,
            horizontalController: horizontal,
            hover: hover,
            selection: selection,
            codonSettings: const AlignmentCodonSettings(
              table: '1',
              frame: 0,
              usePartitions: false,
            ),
          ),
        ),
      ));
      expect(
          find.textContaining('taxon_0 · site 8 · past end'), findsOneWidget);
      expect(find.textContaining('\u0000'), findsNothing);
    });

    testWidgets('Protein alignments hide stop codons overview', (tester) async {
      await pump(
        tester,
        AlignmentViewData.fromSequences(['a'], [_seq('MKLW')], isDna: false),
      );
      await tester.tap(find.byType(AlignmentOverviewModeControl));
      await tester.pumpAndSettle();
      expect(find.text('Stop codons'), findsNothing);
    });

    testWidgets('Color by AA paints Diff to first cleanly', (tester) async {
      await pump(tester, _codonData());
      await translate(tester, 'Color by AA');
      await tester.tap(find.text('Diff to first'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stops only'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
