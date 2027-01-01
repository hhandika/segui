import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/alignment/alignment_axes.dart';
import 'package:segui/screens/viewers/alignment/alignment_edit.dart';
import 'package:segui/screens/viewers/alignment/alignment_overview.dart';
import 'package:segui/screens/viewers/alignment/alignment_trim.dart';
import 'package:segui/screens/viewers/alignment/alignment_view.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/viewers/alignment.dart';
import 'package:segui/services/viewers/alignment_edit.dart';
import 'package:segui/src/rust/api/alignment_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

AlignmentViewData _data() {
  return AlignmentViewData.fromSequences(
    ['a', 'b', 'c', 'd'],
    [
      for (final String row in [
        'ATG---CCCAAA',
        'ATGC--CCCAAG',
        'ATGA--CCC---',
        'ATGG--CCCAAT',
      ])
        Uint8List.fromList(row.codeUnits),
    ],
  );
}

List<String> _sequences(AlignmentResidues residues) => [
      for (final Uint8List row in (residues as MemoryResidues).rows)
        String.fromCharCodes(row),
    ];

List<(int, int)> _spans(SiteSelection selection) =>
    [for (final AlignmentSiteSpan s in selection.spans) (s.start, s.end)];

void main() {
  group('SiteSelection', () {
    test('Taps pick, extend, toggle, and clear sites', () {
      SiteSelection selection = const SiteSelection().tap(3);
      expect(_spans(selection), [(3, 4)]);
      selection = selection.tap(6, extend: true);
      expect(_spans(selection), [(3, 7)]);
      expect(selection.count, 4);
      selection = selection.tap(10, toggle: true);
      expect(_spans(selection), [(3, 7), (10, 11)]);
      expect(selection.contains(5) && !selection.contains(8), isTrue);
      selection = selection.tap(5, toggle: true);
      expect(_spans(selection), [(3, 5), (6, 7), (10, 11)]);
      expect(const SiteSelection().tap(2).tap(2).isEmpty, isTrue);
    });
  });

  test('Shares of picked sites in even runs', () {
    const SiteSelection selection = SiteSelection(spans: [
      AlignmentSiteSpan(start: 0, end: 4),
      AlignmentSiteSpan(start: 9, end: 10),
    ]);
    expect(selection.sharesOf(12, 3), [1, 0, 0.25]);
    expect(selection.sharesOf(12, 12).where((s) => s == 1).length, 5);
    expect(const SiteSelection().sharesOf(12, 3), [0, 0, 0]);
    expect(selection.sharesOf(0, 0), isEmpty);
  });

  group('Save options', () {
    test('Paths and names fit the format', () {
      expect(
        alignmentSaveFormatOf('locus.NEX'),
        AlignmentSaveFormat.nexus,
      );
      expect(
        alignmentSavePath('out', AlignmentSaveFormat.phylip),
        'out.phy',
      );
      expect(
        alignmentSaveFileName('locus.fas', AlignmentSaveFormat.nexus),
        'locus-edited.nex',
      );
      expect(
        AlignmentSaveFormat.nexus.bridgeName(interleaved: true),
        'nexus-int',
      );
      expect(
        AlignmentSavePartitions.embedded.fits(AlignmentSaveFormat.fasta),
        isFalse,
      );
    });
  });

  group('MemoryResidues edits', () {
    test('Edits rows and sites and undoes them', () async {
      final AlignmentResidues residues = _data().residues;
      AlignmentEditState state = await residues.trimGapSites();
      expect(state.changed, 2);
      expect(_sequences(residues).first, 'ATG-CCCAAA');
      state = await residues.deleteRows([1]);
      expect(state.summary.names, ['a', 'c', 'd']);
      state = await residues.moveRows([2], -1);
      expect(state.summary.names, ['a', 'd', 'c']);
      await expectLater(residues.renameRow(0, 'c'), throwsStateError);
      state = await residues.deleteSites(
        [const AlignmentSiteSpan(start: 0, end: 3)],
      );
      expect(state.summary.length, 7);
      expect(state.isEdited && state.canUndo, isTrue);
      while (residues.editState().canUndo) {
        await residues.undo();
      }
      state = residues.editState();
      expect(state.isEdited, isFalse);
      expect(state.summary.names, ['a', 'b', 'c', 'd']);
      state = await residues.redo();
      expect(state.summary.length, 10);
      state = await residues.save();
      expect(state.isEdited || state.canUndo, isFalse);
    });
  });

  group('Edit mode', () {
    late AlignmentViewData data;

    Future<void> pumpExplorer(
      WidgetTester tester, {
      Size size = const Size(1600, 1200),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      data = _data();
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: Scaffold(
            body: AlignmentExplorer(fileName: 'locus.fas', data: data),
          ),
        ),
      ));
      await tester.pump();
    }

    Future<void> tapName(WidgetTester tester, int row) async {
      await tester.tapAt(
        tester.getTopLeft(find.byType(AlignmentNames)) +
            Offset(20, SeguiAlignmentLayout.cellDefault * (row + 0.5)),
      );
      await tester.pump();
    }

    Future<void> startEditing(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Viewing · switch to edit'));
      await tester.pumpAndSettle();
      expect(find.byType(AlignmentEditNote), findsOneWidget);
      expect(find.byTooltip('Editing · switch to view'), findsOneWidget);
    }

    testWidgets('View mode has no edit tools', (tester) async {
      await pumpExplorer(tester);
      expect(find.byType(AlignmentModeButton), findsOneWidget);
      expect(find.byType(AlignmentEditNote), findsNothing);
      expect(find.byTooltip('Undo'), findsNothing);
    });

    testWidgets('Deletes taxa with the key and undoes', (tester) async {
      await pumpExplorer(tester);
      await startEditing(tester);
      await tapName(tester, 1);
      expect(find.text('1 taxa'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(find.text('Deleted 1 taxon.'), findsOneWidget);
      expect(find.textContaining('3 taxa · 12 sites'), findsOneWidget);
      expect(
          find.byTooltip('Save alignment · unsaved changes'), findsOneWidget);

      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 taxa · 12 sites'), findsOneWidget);
      expect(find.byTooltip('Save alignment'), findsOneWidget);
    });

    testWidgets('Deletes sites picked on the ruler and trims', (tester) async {
      await pumpExplorer(tester);
      await startEditing(tester);
      final Offset ruler = tester.getTopLeft(find.byType(AlignmentRuler));
      const double cell = SeguiAlignmentLayout.cellDefault;
      await tester.tapAt(ruler + const Offset(cell * 0.5, 4));
      await tester.pump();
      expect(find.text('1 sites'), findsOneWidget);
      await tester.tap(find.byTooltip('Delete sites'));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 taxa · 11 sites'), findsOneWidget);

      await tester.tap(find.byTooltip('Trim gap-only sites'));
      await tester.pumpAndSettle();
      expect(find.text('Trimmed 2 gap-only sites.'), findsOneWidget);
      expect(_sequences(data.residues).first, 'TG-CCCAAA');
    });

    testWidgets('Previews trimming, then trims as one edit', (tester) async {
      await pumpExplorer(tester);
      await startEditing(tester);
      await tester.tap(find.byTooltip('Trim by criteria'));
      await tester.pumpAndSettle();
      // Sites 5 and 6 are gaps in every taxon, and site 4 in one.
      expect(find.textContaining('Removes 2 of 12 sites'), findsOneWidget);
      List<(int, int)> marked() => _spans(
            tester
                .widget<AlignmentRuler>(find.byType(AlignmentRuler))
                .selectedSites,
          );
      expect(marked(), [(4, 5), (5, 6)]);
      List<(int, int)> highlighted() => _spans(
            tester
                .widget<AlignmentOverview>(find.byType(AlignmentOverview))
                .trimSites,
          );
      expect(highlighted(), marked());
      expect(find.text('To trim'), findsOneWidget);
      expect(_sequences(data.residues).first, 'ATG---CCCAAA');

      await tester.tap(find.text('≤ 50%'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('≤ 20%').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Removes 6 of 12 sites'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Trim'));
      await tester.pumpAndSettle();
      expect(_sequences(data.residues).first, 'ATGCCC');
      expect(find.text('Trimmed 6 sites.'), findsOneWidget);
      expect(find.byType(AlignmentTrimPanel), findsNothing);
      expect(marked(), isEmpty);
      expect(highlighted(), isEmpty);
      expect(find.text('To trim'), findsNothing);

      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(_sequences(data.residues).first, 'ATG---CCCAAA');
    });

    testWidgets('Phones list more ways to trim under More', (tester) async {
      await pumpExplorer(tester, size: const Size(402, 874));
      ProviderScope.containerOf(
        tester.element(find.byType(AlignmentExplorer)),
      ).read(alignmentViewSettingsProvider.notifier).setEditing(true);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trim by criteria'));
      await tester.pumpAndSettle();
      expect(find.text('Missing data'), findsOneWidget);
      expect(find.text('Gap cutoff'), findsNothing);

      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxMenuButton, 'Entropy'));
      await tester.pumpAndSettle();
      // The menu stays open, and the option joins the chips with its value.
      expect(find.text('More (1)'), findsOneWidget);
      expect(
          find.widgetWithText(CheckboxMenuButton, 'Ends only'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Entropy'), findsOneWidget);
      await tester.tap(find.text('More (1)'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxMenuButton), findsNothing);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlignmentTrimPanel), findsNothing);
    });

    testWidgets('Smaller windows show the first ways to trim', (tester) async {
      await pumpExplorer(tester, size: const Size(900, 900));
      await startEditing(tester);
      await tester.tap(find.byTooltip('Trim by criteria'));
      await tester.pumpAndSettle();
      expect(
          find.widgetWithText(FilterChip, 'Informative only'), findsOneWidget);
      expect(find.text('No singletons'), findsNothing);
      expect(find.text('More'), findsOneWidget);
    });

    testWidgets('Trim panel asks for a criterion', (tester) async {
      await pumpExplorer(tester);
      await startEditing(tester);
      await tester.tap(find.byTooltip('Trim by criteria'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Missing data'));
      await tester.pumpAndSettle();
      expect(find.text('Select at least one way to trim.'), findsOneWidget);
      final FilledButton trim =
          tester.widget(find.widgetWithText(FilledButton, 'Trim'));
      expect(trim.onPressed, isNull);
    });

    testWidgets('Renames and moves a taxon', (tester) async {
      await pumpExplorer(tester);
      await startEditing(tester);
      await tapName(tester, 2);
      await tester.tap(find.byTooltip('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('alignment-rename')),
        'gamma',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
      await tester.pumpAndSettle();
      expect((data.residues as MemoryResidues).names[2], 'gamma');

      await tapName(tester, 2);
      await tester.tap(find.byTooltip('Move up'));
      await tester.pumpAndSettle();
      expect(
        (data.residues as MemoryResidues).names,
        ['a', 'gamma', 'b', 'd'],
      );
      // The moved taxon stays picked.
      expect(find.text('1 taxa'), findsOneWidget);
    });

    testWidgets('Saves over the file or to a new one', (tester) async {
      await pumpExplorer(tester);
      await startEditing(tester);
      await tester.tap(find.byTooltip('Trim gap-only sites'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save alignment · unsaved changes'));
      await tester.pumpAndSettle();
      expect(find.byType(AlignmentSaveSheet), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Saved locus.fas.'), findsOneWidget);
      expect(find.byTooltip('Save alignment'), findsOneWidget);
    });
  });

  group('AlignmentSaveSheet', () {
    testWidgets('Saving to a new file picks format and partitions',
        (tester) async {
      AlignmentSaveRequest? request;
      await tester.pumpWidget(MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                request = await Navigator.of(context).push(
                  MaterialPageRoute<AlignmentSaveRequest>(
                    builder: (context) => Material(
                      child: AlignmentSaveSheet(
                        path: 'locus.fas',
                        hasPartitions: true,
                        isEdited: false,
                        pickLocation: ({
                          required suggestedName,
                          required format,
                          directory,
                        }) async =>
                            alignmentSavePath(
                          suggestedName.replaceAll('-edited', '-copy'),
                          format,
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      // Nothing to save over the file, so Save to is picked.
      expect(find.text('No changes to save'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('alignment-save-format')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('NEXUS').last);
      await tester.pumpAndSettle();
      expect(find.text('In the alignment'), findsOneWidget);
      await tester.tap(find.text('Choose file…'));
      await tester.pumpAndSettle();
      expect(request?.path, 'locus-copy.nex');
      expect(request?.format, AlignmentSaveFormat.nexus);
      expect(request?.partitions, AlignmentSavePartitions.embedded);
      expect(request?.isOverwrite, isFalse);
    });
  });
}
