import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

void main() {
  testWidgets('Text inputs use the rounded form outline', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SeguiTheme.lightTheme(),
        home: const Scaffold(body: TextField()),
      ),
    );
    final InputDecorator decorator = tester.widget(find.byType(InputDecorator));
    final InputDecoration decoration = decorator.decoration;
    final InputBorder? border = decoration.enabledBorder;
    expect(border, isA<OutlineInputBorder>());
    expect(
      (border! as OutlineInputBorder).borderRadius,
      BorderRadius.circular(SeguiFormLayout.fieldRadius),
    );
    expect(decoration.filled, isTrue);
  });
}
