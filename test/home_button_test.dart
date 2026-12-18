import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/home_button.dart';

void main() {
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  Widget page(String name, {bool canPop = true}) {
    return PopScope(
      canPop: canPop,
      child: Scaffold(
        appBar: AppBar(title: Text(name), actions: const [HomeButton()]),
      ),
    );
  }

  Future<void> push(WidgetTester tester, Widget child) async {
    navigatorKey.currentState!.push(MaterialPageRoute<void>(
      builder: (context) => child,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> pumpHome(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      home: page('Home'),
    ));
  }

  testWidgets('Home is hidden on the home screen', (tester) async {
    await pumpHome(tester);
    expect(find.byKey(const ValueKey('home-button')), findsNothing);
  });

  testWidgets('Home closes every screen above it', (tester) async {
    await pumpHome(tester);
    await push(tester, page('Composer'));
    await push(tester, page('Viewer'));
    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Viewer'), findsNothing);
    expect(find.text('Composer'), findsNothing);
  });

  testWidgets('Home stops at a screen that asks before closing',
      (tester) async {
    await pumpHome(tester);
    await push(tester, page('Viewer', canPop: false));
    await push(tester, page('Composer'));
    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Viewer'), findsOneWidget);
    expect(find.text('Composer'), findsNothing);
  });
}
