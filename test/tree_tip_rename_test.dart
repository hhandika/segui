import 'package:flutter_test/flutter_test.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/tree_view.dart';

void main() {
  group('Tip rename', () {
    // Checks patterns like the viewer's memory source.
    final MemoryTreeSource source = MemoryTreeSource(const [
      MemoryTreeNode(),
      MemoryTreeNode(parent: 0, label: 'A_1'),
      MemoryTreeNode(parent: 0, label: 'B_2'),
    ]);
    bool isValid(TreeTipFormat format) => source.tipFormatError(format) == null;

    TreeViewStyle rename(String find, String replace) => withTipRename(
          const TreeViewStyle(tipAllMatches: false),
          find,
          replace,
          isValid: isValid,
        );

    test('Plain text is found as written', () {
      final TreeViewStyle style = rename('-', ' ');
      expect(style.tipFind, '-');
      expect(style.tipReplace, ' ');
      expect(style.tipRegex, isFalse);
      expect(rename('sp.', '').tipRegex, isFalse);
    });

    test('Regex patterns replace every match', () {
      final TreeViewStyle style = rename(r'(\w+)_(\w+)', r'$2 $1');
      expect(style.tipRegex, isTrue);
      expect(style.tipAllMatches, isTrue);
      expect(rename(r'_\d+$', '').tipRegex, isTrue);
    });

    test('An invalid regex falls back to text', () {
      final TreeViewStyle style = rename('(', '');
      expect(style.tipRegex, isFalse);
      expect(style.tipFind, '(');
    });
  });
}
