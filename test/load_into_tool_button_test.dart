import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/styles/themes.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) {
    return tester.pumpWidget(MaterialApp(
      theme: SeguiTheme.lightTheme(),
      home: Scaffold(body: Center(child: child)),
    ));
  }

  testWidgets('Load into tool shows a spinner and waits while loading',
      (tester) async {
    int taps = 0;
    await pump(tester, LoadIntoToolButton(onPressed: () => taps++));
    expect(find.text('Load into tool'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.byType(LoadIntoToolButton));
    expect(taps, 1);

    await pump(
      tester,
      LoadIntoToolButton(onPressed: () => taps++, isLoading: true),
    );
    expect(find.text('Loading...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byType(LoadIntoToolButton));
    expect(taps, 1);
  });
}
