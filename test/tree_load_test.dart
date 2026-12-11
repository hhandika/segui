import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/screens/viewers/tree/tree_loading.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/tree_load.dart';
import 'package:segui/src/rust/api/tree_load.dart';
import 'package:segui/styles/themes.dart';

const int _mb = 1024 * 1024;

TreeLoadStatus _status(TreeLoadStage stage, int read, int total) {
  return TreeLoadStatus(
    stage: stage,
    bytesRead: BigInt.from(read),
    totalBytes: BigInt.from(total),
  );
}

void main() {
  group('Tree load text', () {
    test('Waits before the first bytes arrive', () {
      for (final TreeLoadStatus? status in [
        null,
        _status(TreeLoadStage.waiting, 0, 300 * _mb),
      ]) {
        final TreeLoadText text = treeLoadText(status);
        expect(text.label, 'Opening tree');
        expect(text.isWaiting, isTrue);
        expect(text.fraction, isNull);
      }
    });

    test('Shows bytes read while reading', () {
      final TreeLoadText text =
          treeLoadText(_status(TreeLoadStage.reading, 120 * _mb, 300 * _mb));
      expect(text.label, 'Reading tree');
      expect(text.detail, '120.0 MB of 300.0 MB');
      expect(text.fraction, closeTo(0.4, 1e-9));
      expect(text.isWaiting, isFalse);
    });

    test('Reads without a known size', () {
      final TreeLoadText text =
          treeLoadText(_status(TreeLoadStage.reading, 2 * _mb, 0));
      expect(text.detail, '2.0 MB read');
      expect(text.fraction, isNull);
    });

    test('Lays out after reading', () {
      final TreeLoadText text =
          treeLoadText(_status(TreeLoadStage.building, 300 * _mb, 300 * _mb));
      expect(text.label, 'Laying out tree');
      expect(text.detail, isNull);
      expect(text.fraction, isNull);
    });
  });

  group('Tree loading indicator', () {
    const ({String path, int index}) key = (path: 'big.nwk', index: 0);

    Future<ProviderContainer> pump(WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: SeguiTheme.lightTheme(),
          home: const Scaffold(body: TreeLoadingIndicator(treeKey: key)),
        ),
      ));
      return ProviderScope.containerOf(
        tester.element(find.byType(TreeLoadingIndicator)),
      );
    }

    testWidgets('Follows the stages of a large tree', (tester) async {
      final ProviderContainer container = await pump(tester);
      expect(find.text('Opening tree'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      container.read(treeLoadStatusProvider(key)).value =
          _status(TreeLoadStage.reading, 120 * _mb, 300 * _mb);
      await tester.pump();
      expect(find.text('Reading tree'), findsOneWidget);
      expect(find.text('120.0 MB of 300.0 MB'), findsOneWidget);
      final LinearProgressIndicator bar =
          tester.widget(find.byType(LinearProgressIndicator));
      expect(bar.value, closeTo(0.4, 1e-9));

      await tester.pump(fileLoadingHintDelay);
      expect(find.text('Reading tree (2 s)'), findsOneWidget);
      // The file is arriving, so the cloud note stays hidden.
      expect(find.text('The file may still be downloading'), findsNothing);

      container.read(treeLoadStatusProvider(key)).value =
          _status(TreeLoadStage.building, 300 * _mb, 300 * _mb);
      await tester.pump();
      expect(find.text('Laying out tree (2 s)'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('Mentions cloud storage while no bytes arrive', (tester) async {
      await pump(tester);
      await tester.pump(fileLoadingHintDelay);
      expect(find.text('Opening tree (2 s)'), findsOneWidget);
      expect(
        find.text('The file may still be downloading'),
        findsOneWidget,
      );
    });
  });
}
