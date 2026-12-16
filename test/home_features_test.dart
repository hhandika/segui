import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/home/home.dart';
import 'package:segui/screens/home/components/workflows.dart';
import 'package:segui/screens/home/components/tool_catalog.dart';
import 'package:segui/services/home_features.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/types.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ProviderContainer container;
  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
  });

  tearDown(() {
    container.dispose();
  });

  test('Home lists every operation exactly once', () {
    final operations = homeTools.map((tool) => tool.operation).toSet();
    expect(operations, {
      ...GenomicOperationType.values,
      ...AlignmentOperationType.values,
      ...SequenceOperationType.values,
      ...TreeOperationType.values,
    });
    expect(operations.length, homeTools.length);
  });

  test('Workflow steps come from the home tool list', () {
    for (final workflow in homeWorkflows) {
      expect(workflow.steps.length, greaterThan(1));
      expect(homeTools, containsAll(workflow.steps));
    }
  });

  test('Every tool has a bundled SVG and a matching font glyph', () {
    for (final tool in homeTools) {
      // Asset keys always use POSIX separators.
      final List<String> parts = p.posix.split(tool.svgAsset);
      expect(parts.take(2), ['assets', 'icons'], reason: tool.title);
      expect(File(p.joinAll(parts)).existsSync(), isTrue, reason: tool.title);
      expect(tool.icon.fontFamily, 'SeguiIcons', reason: tool.title);
      expect(tool.filledIcon.fontFamily, 'SeguiIcons', reason: tool.title);
      expect(tool.filledIcon, isNot(tool.icon), reason: tool.title);
    }
    expect(homeTools.map((tool) => tool.svgAsset).toSet(),
        hasLength(homeTools.length));
    expect(homeTools.map((tool) => tool.icon).toSet(),
        hasLength(homeTools.length));
  });

  test('Tool search matches titles, descriptions, and categories', () {
    expect(filterHomeTools(ToolCategory.alignment, ''), hasLength(9));
    expect(
      filterHomeTools(ToolCategory.alignment, ' phylip ').map((t) => t.title),
      ['Convert alignments'],
    );
    expect(filterHomeTools(ToolCategory.sequence, 'sequences'), hasLength(8));
    expect(
      filterHomeTools(ToolCategory.genomics, 'maf').map((t) => t.title),
      ['Convert MAF alignments', 'Summarize MAF alignments'],
    );
    expect(
      filterHomeTools(ToolCategory.alignment, 'k2p').map((t) => t.title),
      ['Compute genetic distances'],
    );
    expect(filterHomeTools(ToolCategory.genomics, 'translate'), isEmpty);
  });

  test('Opening a tool selects its page and operation', () {
    final navigator = container.read(homeToolNavigatorProvider);
    navigator.open(translationTool);
    expect(container.read(tabSelectionProvider), 3);
    expect(
      container.read(sequenceOperationSelectionProvider),
      SequenceOperationType.translation,
    );

    navigator.open(contigSummaryTool);
    expect(container.read(tabSelectionProvider), 1);
    expect(
      container.read(genomicOperationSelectionProvider),
      GenomicOperationType.contigSummary,
    );

    navigator.open(splitTool);
    expect(container.read(tabSelectionProvider), 2);
    expect(
      container.read(alignmentOperationSelectionProvider),
      AlignmentOperationType.split,
    );

    navigator.open(mafConversionTool);
    expect(container.read(tabSelectionProvider), 1);
    expect(
      container.read(genomicOperationSelectionProvider),
      GenomicOperationType.mafConversion,
    );

    navigator.open(mafSummaryTool);
    expect(
      container.read(genomicOperationSelectionProvider),
      GenomicOperationType.mafSummary,
    );

    navigator.open(distanceTool);
    expect(container.read(tabSelectionProvider), 2);
    expect(
      container.read(alignmentOperationSelectionProvider),
      AlignmentOperationType.distance,
    );

    navigator.open(transpositionTool);
    expect(container.read(tabSelectionProvider), 3);
    expect(
      container.read(sequenceOperationSelectionProvider),
      SequenceOperationType.transposition,
    );
  });

  test('Home view defaults to tools and persists the choice', () async {
    expect(container.read(homeViewProvider), HomeView.tools);
    await container.read(homeViewProvider.notifier).setView(HomeView.workflows);
    expect(preferences.getString('homeView'), 'workflows');

    final restored = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(restored.dispose);
    expect(restored.read(homeViewProvider), HomeView.workflows);
  });

  testWidgets('Home toggles between tools and workflows', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: HomePage())),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Translate sequences'), findsOneWidget);
    expect(find.text('Common workflows'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nexus');
    await tester.pumpAndSettle();
    expect(find.text('Translate sequences'), findsNothing);
    expect(find.text('Convert alignments'), findsOneWidget);

    await tester.tap(find.text('Workflows'));
    await tester.pumpAndSettle();
    expect(find.text('Common workflows'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(container.read(homeViewProvider), HomeView.workflows);

    final translateChip =
        find.widgetWithText(ActionChip, 'Translate sequences');
    await tester.ensureVisible(translateChip);
    await tester.pumpAndSettle();
    await tester.tap(translateChip);
    await tester.pumpAndSettle();
    expect(container.read(tabSelectionProvider), 3);
    expect(tester.takeException(), isNull);
  });

  for (final (String name, Size size) in [
    ('large', const Size(1400, 700)),
    ('phone', const Size(390, 800)),
  ]) {
    testWidgets('The $name home search sticks to the top', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: HomePage())),
      ));
      await tester.pumpAndSettle();

      final Finder search = find.byType(TextField);
      double top() => tester.getTopLeft(search).dy;
      final double start = top();
      final ScrollPosition position =
          tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(top(), lessThan(start));
      expect(top(), inInclusiveRange(0, 40));
      expect(find.byType(HomeHeader).hitTestable(), findsNothing);

      // Searching from further down shows the first match.
      await tester.enterText(search, 'a');
      await tester.pumpAndSettle();
      expect(top(), inInclusiveRange(0, 40));
      expect(
        tester.getTopLeft(find.byType(ToolCategorySection).first).dy,
        greaterThan(tester.getBottomLeft(search).dy),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Home fills the screen height when content is short',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await preferences.setString('homeView', 'workflows');

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: Center(child: HomePage()))),
    ));
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byType(HomePage)).height, 2400);
    expect(tester.getBottomLeft(find.text('Documentation')).dy,
        greaterThan(2400 - 100));
  });

  testWidgets('Tool cards share one size on a 1440p monitor', (tester) async {
    tester.view.physicalSize = const Size(2240, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: HomePage())),
    ));
    await tester.pumpAndSettle();

    final sizes = tester
        .widgetList<ToolCard>(find.byType(ToolCard))
        .map((card) => tester.getSize(find.byWidget(card)))
        .toSet();
    expect(find.byType(ToolCard), findsNWidgets(homeTools.length));
    expect(sizes, hasLength(1));
    // Six columns: alignment tools fill whole rows of six.
    final alignmentCards = tester
        .widgetList<ToolCard>(find.byType(ToolCard))
        .where((card) => card.tool.category == ToolCategory.alignment)
        .toList();
    final rows = alignmentCards
        .map((card) => tester.getTopLeft(find.byWidget(card)).dy)
        .toSet();
    expect(rows, hasLength((alignmentCards.length / 6).ceil()));
    expect(tester.takeException(), isNull);
  });

  testWidgets('All tools panel matches the workflow height and scrolls',
      (tester) async {
    // Wide enough for three workflow columns, which are shorter than the list.
    tester.view.physicalSize = const Size(2400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await preferences.setString('homeView', 'workflows');

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: HomePage())),
    ));
    await tester.pumpAndSettle();

    final Rect workflows = tester.getRect(find.byType(WorkflowList));
    final Rect tools = tester.getRect(find.byType(ToolIndex));
    expect(tools.top, workflows.top);
    expect(tools.bottom, workflows.bottom);
    expect(
        find.descendant(
            of: find.byType(ToolIndex), matching: find.text('All tools')),
        findsOneWidget);
    final ScrollableState list = tester.state(find.descendant(
      of: find.byType(ToolIndex),
      matching: find.byType(Scrollable),
    ));
    expect(list.position.maxScrollExtent, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('All tools panel shows every tool below narrow workflows',
      (tester) async {
    tester.view.physicalSize = const Size(700, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await preferences.setString('homeView', 'workflows');

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: HomePage())),
    ));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
          of: find.byType(ToolIndex), matching: find.byType(Scrollable)),
      findsNothing,
    );
    expect(find.byType(ToolIndexTile), findsNWidgets(homeTools.length));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Workflow cards share one size', (tester) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await preferences.setString('homeView', 'workflows');

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: HomePage())),
    ));
    await tester.pumpAndSettle();

    final sizes = tester
        .widgetList<WorkflowCard>(find.byType(WorkflowCard))
        .map((card) => tester.getSize(find.byWidget(card)))
        .toSet();
    expect(find.byType(WorkflowCard), findsNWidgets(homeWorkflows.length));
    expect(sizes, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  test('Every tool links to its guide on the website', () {
    final String docs =
        p.join('website', 'src', 'content', 'docs', 'docs', 'gui-usage');
    for (final HomeTool tool in homeTools) {
      expect(File(p.join(docs, '${tool.guide}.mdoc')).existsSync(), isTrue,
          reason: '${tool.title} has no guide page ${tool.guide}');
      expect(
          tool.guideUrl, 'https://www.segul.app/docs/gui-usage/${tool.guide}/');
    }
  });
}
