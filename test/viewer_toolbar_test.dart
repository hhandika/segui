import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/viewer_toolbar.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

void main() {
  testWidgets('Group dividers share one height whatever the groups hold',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(
          body: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ViewerToolbarGroup(
                isFirst: true,
                label: 'Zoom',
                child: IconButton(
                  icon: const Icon(Icons.zoom_in_rounded),
                  onPressed: () {},
                ),
              ),
              ViewerToolbarGroup(
                label: 'Burn-in',
                child: SizedBox(
                  width: 160,
                  child: Slider(value: 0.5, onChanged: (_) {}),
                ),
              ),
              ViewerToolbarGroup(
                label: 'Color by',
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Topology')),
                    ButtonSegment(value: 1, label: Text('Heatmap')),
                  ],
                  selected: const {0},
                  onSelectionChanged: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final Finder dividers =
        find.byKey(const ValueKey('viewer-toolbar-divider'));
    // The first group has none.
    expect(dividers, findsNWidgets(2));
    for (final Element divider in dividers.evaluate()) {
      expect(
        tester.getSize(find.byWidget(divider.widget)).height,
        SeguiControlSize.toolbarDivider,
      );
    }
  });

  Widget groups() => ViewerToolbar(
        children: [
          for (int i = 0; i < 8; i++)
            ViewerToolbarGroup(
              isFirst: i == 0,
              label: 'Group $i',
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Rectangular')),
                  ButtonSegment(value: 1, label: Text('Slanted')),
                ],
                selected: const {0},
                onSelectionChanged: (_) {},
              ),
            ),
        ],
      );

  Future<void> pumpAt(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: Scaffold(body: groups()),
      ),
    );
  }

  testWidgets('Narrow toolbars scroll on one line', (tester) async {
    await pumpAt(tester, 400);
    expect(tester.takeException(), isNull);
    final Finder scroll = find.byKey(const ValueKey('viewer-toolbar-scroll'));
    expect(scroll, findsOneWidget);
    final double first = tester.getCenter(find.text('Group 0')).dy;
    expect(tester.getCenter(find.text('Group 7')).dy, first);
    final ScrollableState scrollable = tester.state(
      find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pump();
    expect(tester.getRect(find.text('Group 7')).right, lessThanOrEqualTo(400));
  });

  testWidgets('Wide toolbars wrap', (tester) async {
    await pumpAt(tester, 1000);
    expect(find.byKey(const ValueKey('viewer-toolbar-scroll')), findsNothing);
    expect(
      tester.getCenter(find.text('Group 7')).dy,
      greaterThan(tester.getCenter(find.text('Group 0')).dy),
    );
  });
}
