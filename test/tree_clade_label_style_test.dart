import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';

void main() {
  TreeCladeMark label({
    int textSize = 100,
    bool bold = false,
    bool italic = false,
    int barWidth = 100,
    bool shade = false,
  }) {
    return TreeCladeMark(
      node: 0,
      style: TreeMarkStyle.label,
      label: 'Clade',
      color: 0xFF000000,
      x: 0,
      tipsX: 0,
      reach: TreeBoxReach.names,
      radius: 0,
      align: TreeLabelAlign.center,
      alignTo: TreeMarkAlign.clade,
      topY: 0,
      bottomY: 1,
      column: 0,
      textSize: textSize,
      bold: bold,
      italic: italic,
      barWidth: barWidth,
      shade: shade,
      namesX: 0,
      nodes: Uint32List(0),
      nameTips: const [],
    );
  }

  // Tip names drawn bold, as with Bold tip names on.
  const TextStyle tips = TextStyle(fontSize: 10, fontWeight: FontWeight.bold);

  test('Labels scale from the tip names and style on their own', () {
    final TextStyle plain = treeCladeLabelStyle(tips, label());
    expect(plain.fontSize, 10);
    // Bold tip names leave labels plain, as in exported figures.
    expect(plain.fontWeight, FontWeight.normal);
    expect(plain.fontStyle, FontStyle.normal);
    final TextStyle styled = treeCladeLabelStyle(
      tips,
      label(textSize: 150, bold: true, italic: true),
    );
    expect(styled.fontSize, 15);
    expect(styled.fontWeight, FontWeight.bold);
    expect(styled.fontStyle, FontStyle.italic);
  });

  test('Bars widen from the usual bar, within range', () {
    expect(treeCladeBarWidth(label()), SeguiTreeLayout.cladeBar);
    expect(
        treeCladeBarWidth(label(barWidth: 200)), SeguiTreeLayout.cladeBar * 2);
    expect(
        treeCladeBarWidth(label(barWidth: 9000)), SeguiTreeLayout.cladeBar * 4);
  });
}
