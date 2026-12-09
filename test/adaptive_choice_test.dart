import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/report/sheet_controls.dart';

void main() {
  Future<List<String?>> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final List<String?> picked = [];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdaptiveChoice<String?>(
          title: 'Overview',
          value: null,
          choices: const [
            (value: null, label: 'None'),
            (value: 'a', label: 'Alpha'),
          ],
          onSelected: picked.add,
        ),
      ),
    ));
    return picked;
  }

  testWidgets('Wide screens show a labeled dropdown', (tester) async {
    final List<String?> picked = await pump(tester, const Size(1200, 800));
    expect(find.byType(DropdownButton<int>), findsOneWidget);
    expect(find.text('Overview'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alpha').last);
    await tester.pumpAndSettle();
    expect(picked, ['a']);
  });

  testWidgets('Phones pick from a sheet, null values included', (tester) async {
    final List<String?> picked = await pump(tester, const Size(400, 800));
    expect(find.byType(DropdownButton<int>), findsNothing);
    expect(find.text('Overview: None'), findsOneWidget);
    await tester.tap(find.text('Overview: None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(picked, ['a']);
  });
}
