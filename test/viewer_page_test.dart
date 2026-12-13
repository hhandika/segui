import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/home/compact_screen.dart';
import 'package:segui/screens/home/components/navigation.dart';
import 'package:segui/screens/home/components/pages.dart';
import 'package:segui/screens/home/large_screen.dart';
import 'package:segui/screens/home/more_page.dart';
import 'package:segui/screens/settings/settings.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/screens/shared/io/file_list.dart';
import 'package:segui/screens/shared/panel_page.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/screens/shared/tool_layout.dart';
import 'package:segui/screens/viewers/viewer_page.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/viewer.dart';
import 'package:segui/services/viewers/viewer_files.dart';
import 'package:segui/src/rust/api/file_sort.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<int> _pathOrder(
  List<String> paths,
  FileSortKey key, {
  required bool ascending,
  List<int?> sizes = const [],
}) {
  return List.generate(paths.length, (i) => i)
    ..sort((a, b) => paths[a].compareTo(paths[b]));
}

void main() {
  late Directory dir;
  late ProviderContainer container;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('segui-viewer-page-');
    SharedPreferences.setMockInitialValues({});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        settingProvider.overrideWithValue(preferences),
        fileOrderProvider.overrideWithValue(_pathOrder),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await dir.delete(recursive: true);
  });

  File write(String name, [String content = 'hello\n']) {
    final File file = File(p.join(dir.path, name));
    file.writeAsStringSync(content);
    return file;
  }

  Future<void> pump(WidgetTester tester, Widget home, {double width = 390}) {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: SeguiTheme.lightTheme(), home: home),
    ));
  }

  group('ViewerPage', () {
    testWidgets('Empty viewer asks for files and lists recent ones',
        (tester) async {
      container.read(viewerRecentsProvider.notifier)
        ..record(ViewerRecent(path: write('old.txt').path, isFolder: false))
        ..record(ViewerRecent(path: dir.path, isFolder: true));
      await pump(tester, const ViewerPage());
      expect(find.text('Browse'), findsOneWidget);
      expect(find.byType(ToolGuideButton), findsOneWidget);
      expect(find.byType(ViewerSidePanel), findsNothing);
      expect(find.text('Open a file or folder to view'), findsOneWidget);
      expect(find.text('Recent'), findsOneWidget);
      expect(find.byType(ViewerRecentTile), findsNWidgets(2));

      await tester.tap(find.byTooltip('Remove from recent').first);
      await tester.pump();
      expect(find.byType(ViewerRecentTile), findsOneWidget);
    });

    testWidgets('A recent folder that is gone is removed with a note',
        (tester) async {
      final String gone = p.join(dir.path, 'gone');
      container
          .read(viewerRecentsProvider.notifier)
          .record(ViewerRecent(path: gone, isFolder: true));
      await pump(tester, const ViewerPage());
      await tester.tap(find.byType(ViewerRecentTile));
      await tester.pump();
      expect(find.byType(ViewerRecentTile), findsNothing);
      expect(find.text('Open gone again to view it'), findsOneWidget);
    });

    testWidgets('Opened files list, filter, and open in their viewer',
        (tester) async {
      container.read(viewerFilesProvider.notifier).addFiles([
        for (int i = 0; i < 9; i++) write('note_$i.txt', 'line $i\n'),
      ]);
      await pump(tester, const ViewerPage());
      expect(find.text('9 files'), findsOneWidget);
      expect(find.byType(ViewerFileTile), findsWidgets);

      await tester.enterText(find.byType(TextField), 'note_3');
      await tester.pump();
      expect(find.byType(ViewerFileTile), findsOneWidget);

      await tester.tap(find.text('note_3.txt'));
      // The viewer opens at once, then reads the file.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(FileOpenPage), findsOneWidget);
      for (int i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(find.byType(FileView), findsOneWidget);
      expect(find.byType(FileLoadingIndicator), findsNothing);
      expect(find.text('line 3\n'), findsOneWidget);
    });

    testWidgets('Compact pages show open buttons in the header with files',
        (tester) async {
      container.read(viewerFilesProvider.notifier).addFiles([write('a.txt')]);
      await pump(tester, const ViewerPage());
      final Finder header = find.byType(PageHeader);
      expect(
        find.descendant(of: header, matching: find.text('Open file')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: header, matching: find.text('Open folder')),
        findsOneWidget,
      );
    });

    testWidgets('Shows progress while a folder opens', (tester) async {
      container.read(viewerBusyProvider.notifier).start('Opening folder');
      await pump(tester, const ViewerPage());
      expect(find.byType(FileLoadingIndicator), findsOneWidget);
      expect(find.text('Opening folder'), findsOneWidget);
      expect(find.text('Open a file or folder to view'), findsNothing);

      await tester.pump(fileLoadingHintDelay);
      expect(find.text('Opening folder (2 s)'), findsOneWidget);

      container.read(viewerBusyProvider.notifier).stop();
      await tester.pump();
      expect(find.byType(FileLoadingIndicator), findsNothing);
      expect(find.text('Open a file or folder to view'), findsOneWidget);
    });

    testWidgets('Open buttons wait while files load', (tester) async {
      container.read(viewerFilesProvider.notifier).addFiles([write('a.txt')]);
      container.read(viewerBusyProvider.notifier).start('Copying files');
      await pump(tester, const ViewerPage());
      expect(find.byType(ViewerBusyBar), findsOneWidget);
      expect(find.text('Copying files'), findsOneWidget);
      final FilledButton openFile = tester.widget(
        find.ancestor(
          of: find.text('Open file'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(openFile.onPressed, isNull);
      expect(find.byType(ViewerFileTile), findsOneWidget);
    });

    testWidgets('Wide pages show open buttons and recent files in a panel',
        (tester) async {
      container
          .read(viewerRecentsProvider.notifier)
          .record(ViewerRecent(path: write('old.txt').path, isFolder: false));
      container.read(viewerFilesProvider.notifier).addFiles([write('a.txt')]);
      await pump(tester, const ViewerPage(), width: 1280);
      final Finder panel = find.byType(ViewerSidePanel);
      expect(panel, findsOneWidget);
      expect(
        find.descendant(of: panel, matching: find.text('Open file')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.byType(ViewerRecentTile)),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.byType(PageHeader),
          matching: find.text('Open folder'),
        ),
        findsNothing,
      );
      expect(find.byType(ToolGuideButton), findsOneWidget);
    });

    testWidgets('Wide empty pages keep open buttons out of the panel',
        (tester) async {
      await pump(tester, const ViewerPage(), width: 1280);
      expect(
        find.descendant(
          of: find.byType(ViewerSidePanel),
          matching: find.text('Open file'),
        ),
        findsNothing,
      );
      expect(find.text('Open file'), findsOneWidget);
    });

    testWidgets('Long lists show files a page at a time', (tester) async {
      container.read(viewerFilesProvider.notifier).addFiles([
        for (int i = 0; i < 25; i++)
          write('note_${i.toString().padLeft(2, '0')}.txt'),
      ]);
      await pump(tester, const ViewerPage(), width: 1280);
      final Finder more = find.text('Show 5 more');
      final Finder list = find
          .descendant(
            of: find.byType(PagedFileList),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(more, 200, scrollable: list);
      Finder listed(String name) => find.descendant(
            of: find.byType(ViewerFileList),
            matching: find.text(name),
          );
      expect(listed('note_24.txt'), findsNothing);
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pump();
      await tester.scrollUntilVisible(listed('note_24.txt'), 200,
          scrollable: list);
      expect(find.text('Show 5 more'), findsNothing);
    });

    testWidgets('Clear empties the list', (tester) async {
      container.read(viewerFilesProvider.notifier).addFiles([write('a.txt')]);
      await pump(tester, const ViewerPage());
      expect(find.text('1 file'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.pump();
      expect(find.byType(ViewerEmptyState), findsOneWidget);
    });
  });

  group('Navigation', () {
    testWidgets('Phones have a full More tab with the viewer and settings',
        (tester) async {
      await pump(tester, const CompactScreenView());
      final NavigationBar bar = tester.widget(find.byType(NavigationBar));
      expect(bar.destinations, hasLength(compactNavigationTargets.length + 1));
      // Settings left the app bar for More.
      expect(find.byType(SettingButtons), findsNothing);

      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(container.read(tabSelectionProvider), moreTab);
      expect(find.byType(MorePage), findsOneWidget);
      expect(find.text('Quick settings'), findsOneWidget);
      expect(find.text('Colors'), findsOneWidget);

      await tester.tap(find.text('Viewer'));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerPage), findsOneWidget);
    });

    testWidgets('Wider windows open Home instead of More', (tester) async {
      container.read(tabSelectionProvider.notifier).setTab(moreTab);
      await pump(tester, const LargeScreenView(), width: 1200);
      await tester.pumpAndSettle();
      final NavigationRail rail = tester.widget(find.byType(NavigationRail));
      expect(rail.selectedIndex, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('The rail has a viewer button', (tester) async {
      await pump(tester, const LargeScreenView(), width: 1200);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ViewerButton));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerPage), findsOneWidget);
    });

    testWidgets('Phones open Trees from a full-width tile in More',
        (tester) async {
      await pump(tester, const CompactScreenView());
      expect(find.text('Trees'), findsNothing);

      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      final Finder trees = find.byType(TreesShortcutTile);
      final Finder viewer = find.byType(ViewerShortcutTile);
      final Finder run = find.widgetWithText(MoreShortcutTile, 'Run');
      expect(tester.getSize(trees).width,
          greaterThan(tester.getSize(run).width * 1.5));
      // Viewer shares its row with Composer.
      expect(
          tester.getSize(viewer).width, lessThan(tester.getSize(trees).width));
      expect(tester.getBottomLeft(trees).dy,
          lessThanOrEqualTo(tester.getTopLeft(viewer).dy));

      await tester.tap(trees);
      await tester.pumpAndSettle();
      expect(container.read(tabSelectionProvider), treeTab);
      expect(find.text('Tree Tools'), findsOneWidget);
      final NavigationBar bar = tester.widget(find.byType(NavigationBar));
      expect(bar.selectedIndex, compactNavigationTargets.length);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(container.read(tabSelectionProvider), moreTab);
    });

    testWidgets('The rail lists Trees after Sequences', (tester) async {
      await pump(tester, const LargeScreenView(), width: 1200);
      await tester.pumpAndSettle();
      final NavigationRail rail = tester.widget(find.byType(NavigationRail));
      final List<String> labels = [
        for (final destination in rail.destinations)
          (destination.label as Text).data!,
      ];
      expect(labels.indexOf('Trees'), labels.indexOf('Sequences') + 1);
      expect(labels.last, 'Trees');
    });

    testWidgets('The drawer lists Trees before the divider', (tester) async {
      await pump(tester, const LargeScreenView(), width: 1600);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Trees')).dy,
        greaterThan(tester.getTopLeft(find.text('Sequences')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Trees')).dy,
        lessThan(tester.getTopLeft(find.byType(DrawerDivider)).dy),
      );
    });

    testWidgets('The drawer has a viewer entry', (tester) async {
      await pump(tester, const LargeScreenView(), width: 1600);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ViewerMenuTile));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerPage), findsOneWidget);
    });
  });
}
