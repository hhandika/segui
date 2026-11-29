// Temporary preview of timescale bands on whole-tree shapes. Not for commit.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/viewers/tree/tree_view.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/frb_generated.dart';
import 'package:segui/styles/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _tree = String.fromEnvironment('PREVIEW_TREE');
const String _out = String.fromEnvironment('PREVIEW_DIR');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await RustLib.init();
  });

  testWidgets('Preview shape timescale', (tester) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);
    final TreeViewData data =
        await tester.runAsync(() => loadTreeView(_tree, 0)) as TreeViewData;
    await tester.runAsync(() => container.read(timescaleChartProvider.future));
    final GlobalKey key = GlobalKey();

    Future<void> shot(String name) async {
      for (int i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final ui.Image image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(p.join(_out, '$name.png'))
            .writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    Future<void> pumpPage({bool dark = false}) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: dark ? SeguiTheme.darkTheme() : SeguiTheme.lightTheme(),
              home: Scaffold(
                body: TreeExplorer(fileName: 'tree_summary.nwk', data: data),
              ),
            ),
          ),
        ),
      );
    }

    final style = container.read(treeViewStyleProvider.notifier);
    final timescale = container.read(timescaleSettingsProvider.notifier);
    TreeViewStyle current() => container.read(treeViewStyleProvider);

    await pumpPage();
    style.update(current().copyWith(shape: TreeViewShape.vertical));
    await shot('v1-vertical');

    await timescale.update(
      const TimescaleSettings(
        shading: true,
        ranks: [TimescaleRank.epoch, TimescaleRank.age],
      ),
    );
    style.update(current().copyWith(shape: TreeViewShape.verticalUp));
    await shot('v2-up-shading');

    await timescale.update(const TimescaleSettings());
    style.update(current().copyWith(shape: TreeViewShape.circular));
    await shot('c1-circular');

    style.update(current().copyWith(openAngle: 270));
    await timescale.update(
      const TimescaleSettings(theme: TimescaleThemeKind.segul),
    );
    await pumpPage(dark: true);
    await shot('c2-circular-270-dark');
  });
}
